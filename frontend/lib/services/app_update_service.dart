import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'api_service.dart';

class AppReleaseInfo {
  final String version;
  final String releaseNotes;
  final String downloadUrl;
  final String assetName;
  final bool hasUpdate;
  final String installedVersion;

  const AppReleaseInfo({
    required this.version,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.assetName,
    required this.hasUpdate,
    this.installedVersion = '',
  });
}

class InAppUpdateResult {
  final bool launchedInstaller;
  final bool needsInstallPermission;
  final String message;

  const InAppUpdateResult({
    required this.launchedInstaller,
    this.needsInstallPermission = false,
    required this.message,
  });
}

/// Checks GitHub Releases (and companion backend fallback) for new versions and downloads + launches
/// the native installer directly inside the running app without forcing a browser round-trip.
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._internal();
  factory AppUpdateService() => _instance;
  AppUpdateService._internal();

  static const String currentVersion = '1.1.67';
  static const int currentBuildNumber = 67;
  static const String _githubLatestUrl =
      'https://api.github.com/repos/ejhay26/watch2gether/releases/latest';
  static const MethodChannel _androidChannel = MethodChannel(
    'watch2gether/updater',
  );

  String? _runtimeVersion;
  String? _downloadedFilePath;
  String? _downloadedVersion;

  /// Resolves the actual running app version from platform package metadata so the
  /// updater never drifts out of sync with `pubspec.yaml`.
  Future<String> getInstalledVersion() async {
    if (_runtimeVersion != null && _runtimeVersion!.isNotEmpty) {
      return _runtimeVersion!;
    }
    try {
      final info = await PackageInfo.fromPlatform();
      final clean = info.version.split('+').first.trim();
      if (clean.isNotEmpty) {
        _runtimeVersion = clean;
        return clean;
      }
    } catch (_) {}
    return currentVersion;
  }

  String get displayInstalledVersion => _runtimeVersion ?? currentVersion;

  /// Strips GitHub release download tables, HTML tags, and markdown clutter
  /// so the in-app update dialog presents only concise release notes.
  static String sanitizeReleaseNotes(String raw) {
    if (raw.trim().isEmpty) return '';
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final cleaned = <String>[];

    for (int i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      final lower = trimmed.toLowerCase();

      // Stop before download tables or asset sections
      if (lower.startsWith('### direct application downloads') ||
          lower.startsWith('## direct application downloads') ||
          lower == '## downloads' ||
          lower == '### downloads' ||
          lower.startsWith('| platform') ||
          trimmed.startsWith('|---') ||
          trimmed.startsWith('|:---') ||
          lower.startsWith('<table')) {
        break;
      }

      // Skip redundant top release heading lines ("### What's Changed in v...")
      if (cleaned.isEmpty &&
          (lower.startsWith("### what's changed") ||
              lower.startsWith("## what's changed") ||
              lower.startsWith("# what's changed"))) {
        continue;
      }

      var line = trimmed;
      line = line.replaceAll(RegExp(r'<[^>]+>'), '');
      line = line.replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\([^)]+\)'),
        (m) => m.group(1) ?? '',
      );
      line = line.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
      line = line.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
      line = line.replaceFirst(RegExp(r'^[-*]\s+'), '• ');
      line = line.replaceAllMapped(
        RegExp(r'\*([^*\n]+)\*'),
        (m) => m.group(1) ?? '',
      );
      line = line.replaceAll(RegExp(r'\s{2,}'), ' ').trim();

      if (line.isEmpty) {
        if (cleaned.isNotEmpty && cleaned.last.isNotEmpty) {
          cleaned.add('');
        }
        continue;
      }
      cleaned.add(line);
    }

    while (cleaned.isNotEmpty && cleaned.last.isEmpty) {
      cleaned.removeLast();
    }
    return cleaned.join('\n').trim();
  }

  static int compareVersions(String candidate, String baseline) {
    final cClean = candidate
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .trim();
    final bClean = baseline
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .trim();
    final cParts = cClean
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'\D'), '')) ?? 0)
        .toList();
    final bParts = bClean
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'\D'), '')) ?? 0)
        .toList();
    final len = cParts.length > bParts.length ? cParts.length : bParts.length;
    for (int i = 0; i < len; i++) {
      final cv = i < cParts.length ? cParts[i] : 0;
      final bv = i < bParts.length ? bParts[i] : 0;
      if (cv != bv) return cv.compareTo(bv);
    }
    return 0;
  }

  String _preferredAssetName() {
    if (kIsWeb) return '';
    if (Platform.isAndroid) return 'watch2gether-android-universal.apk';
    if (Platform.isWindows) return 'watch2gether-windows-x64-setup.exe';
    if (Platform.isMacOS) return 'watch2gether-macos-universal.dmg';
    if (Platform.isLinux) return 'watch2gether-linux-x86_64.AppImage';
    return '';
  }

  Future<bool> hasAndroidInstallPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      return await _androidChannel.invokeMethod<bool>(
            'canRequestPackageInstalls',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<AppReleaseInfo?> checkForUpdate({String? baselineVersion}) async {
    final effectiveBaseline =
        (baselineVersion != null && baselineVersion.trim().isNotEmpty)
        ? baselineVersion.trim()
        : await getInstalledVersion();
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        headers: {
          'Accept': 'application/vnd.github+json',
          'Cache-Control': 'no-cache',
          'User-Agent': 'JakiFlix/$effectiveBaseline',
        },
      ),
    );

    AppReleaseInfo buildFromGitHubRelease(Map<String, dynamic> data) {
      final tag = data['tag_name'].toString().trim();
      final latestClean = tag.replaceFirst(RegExp(r'^[vV]'), '');
      final hasUpdate = compareVersions(latestClean, effectiveBaseline) > 0;
      final rawNotes = (data['body']?.toString() ?? '').trim();
      final notes = sanitizeReleaseNotes(rawNotes);

      final assets = (data['assets'] as List<dynamic>?) ?? const [];
      final preferred = _preferredAssetName();
      String pickedUrl = '';
      String pickedName = preferred;

      for (final asset in assets) {
        if (asset is Map && asset['name']?.toString() == preferred) {
          pickedUrl = asset['browser_download_url']?.toString() ?? '';
          pickedName = preferred;
          break;
        }
      }
      // Windows MSI / portable fallback if setup asset wasn't matched
      if (pickedUrl.isEmpty && !kIsWeb && Platform.isWindows) {
        for (final fallbackName in [
          'watch2gether-windows-x64.msi',
          'watch2gether-windows-x64-portable.exe',
        ]) {
          for (final asset in assets) {
            if (asset is Map && asset['name']?.toString() == fallbackName) {
              pickedUrl = asset['browser_download_url']?.toString() ?? '';
              pickedName = fallbackName;
              break;
            }
          }
          if (pickedUrl.isNotEmpty) break;
        }
      }
      if (pickedUrl.isEmpty && preferred.isNotEmpty) {
        pickedUrl =
            'https://github.com/ejhay26/watch2gether/releases/latest/download/$preferred';
      }

      return AppReleaseInfo(
        version: latestClean,
        releaseNotes: notes.isEmpty ? 'Update v$latestClean available.' : notes,
        downloadUrl: pickedUrl,
        assetName: pickedName,
        hasUpdate: hasUpdate,
        installedVersion: effectiveBaseline,
      );
    }

    try {
      final resp = await dio.get<Map<String, dynamic>>(_githubLatestUrl);
      final data = resp.data;
      if (data != null && data['tag_name'] != null) {
        return buildFromGitHubRelease(data);
      }
    } catch (_) {}

    // Fallback to GitHub releases list to find the newest non-draft release reliably
    try {
      final listResp = await dio.get<List<dynamic>>(
        'https://api.github.com/repos/ejhay26/watch2gether/releases?per_page=5',
      );
      final listData = listResp.data;
      if (listData != null) {
        Map<String, dynamic>? newest;
        for (final raw in listData) {
          if (raw is! Map<String, dynamic>) continue;
          if (raw['draft'] == true || raw['prerelease'] == true) continue;
          if (raw['tag_name'] == null) continue;
          if (newest == null) {
            newest = raw;
          } else {
            final curTag = raw['tag_name'].toString().replaceFirst(
              RegExp(r'^[vV]'),
              '',
            );
            final bestTag = newest['tag_name'].toString().replaceFirst(
              RegExp(r'^[vV]'),
              '',
            );
            if (compareVersions(curTag, bestTag) > 0) {
              newest = raw;
            }
          }
        }
        if (newest != null) {
          return buildFromGitHubRelease(newest);
        }
      }
    } catch (_) {}

    // Companion backend fallback
    final backendInfo = await ApiService().checkAppVersion();
    if (backendInfo != null) {
      final ver = (backendInfo['version']?.toString() ?? '').trim();
      final hasUpdate =
          ver.isNotEmpty && compareVersions(ver, effectiveBaseline) > 0;
      String url = '';
      if (!kIsWeb) {
        if (Platform.isAndroid)
          url = backendInfo['android_apk']?.toString() ?? '';
        if (Platform.isWindows) {
          url = (backendInfo['windows_setup']?.toString().isNotEmpty == true)
              ? backendInfo['windows_setup'].toString()
              : (backendInfo['windows_exe']?.toString() ?? '');
        }
        if (Platform.isMacOS) url = backendInfo['macos_dmg']?.toString() ?? '';
        if (Platform.isLinux)
          url = backendInfo['linux_appimage']?.toString() ?? '';
      }
      return AppReleaseInfo(
        version: ver.isEmpty ? effectiveBaseline : ver,
        releaseNotes: sanitizeReleaseNotes(
          backendInfo['release_notes']?.toString() ?? '',
        ),
        downloadUrl: url,
        assetName: _preferredAssetName(),
        hasUpdate: hasUpdate,
        installedVersion: effectiveBaseline,
      );
    }

    return null;
  }

  /// Streams a binary release asset using [HttpClient] with explicit redirect following,
  /// per-chunk inactivity timeout, atomic `.part` staging, and optional header magic validation.
  Future<File> downloadFileToPath(
    String url,
    String savePath, {
    void Function(double progress, String status)? onProgress,
    CancelToken? cancelToken,
    bool verifyBinaryMagic = true,
  }) async {
    final targetFile = File(savePath);
    await targetFile.parent.create(recursive: true);
    final partFile = File('$savePath.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }
    if (await targetFile.exists()) {
      await targetFile.delete();
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..autoUncompress = false;

    bool aborted = false;
    void abortClient() {
      if (aborted) return;
      aborted = true;
      try {
        client.close(force: true);
      } catch (_) {}
    }

    cancelToken?.whenCancel.then((_) => abortClient());

    IOSink? sink;
    try {
      Uri currentUri = Uri.parse(url);
      HttpClientResponse? finalResp;

      for (int hop = 0; hop < 10; hop++) {
        if (cancelToken?.isCancelled ?? false) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: currentUri.toString()),
            reason: cancelToken?.cancelError?.message ?? 'Download cancelled',
          );
        }

        final req = await client
            .getUrl(currentUri)
            .timeout(const Duration(seconds: 20));
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'JakiFlix/$displayInstalledVersion',
        );
        req.headers.set(
          HttpHeaders.acceptHeader,
          'application/octet-stream, */*',
        );

        final resp = await req.close().timeout(const Duration(seconds: 25));
        final code = resp.statusCode;

        if (code == 301 ||
            code == 302 ||
            code == 303 ||
            code == 307 ||
            code == 308) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>();
          if (loc == null || loc.trim().isEmpty) {
            throw HttpException(
              'Redirect HTTP $code missing Location header',
              uri: currentUri,
            );
          }
          currentUri = currentUri.resolve(loc.trim());
          continue;
        }

        if (code != HttpStatus.ok) {
          await resp.drain<void>();
          throw HttpException(
            'Release download returned HTTP $code',
            uri: currentUri,
          );
        }

        finalResp = resp;
        break;
      }

      if (finalResp == null) {
        throw HttpException(
          'Too many redirects downloading update',
          uri: currentUri,
        );
      }

      final totalBytes = finalResp.contentLength;
      sink = partFile.openWrite();
      int received = 0;
      final List<int> magicHead = [];
      final sw = Stopwatch()..start();
      int lastEmitMs = -1000;
      int lastSpeedSampleBytes = 0;
      int lastSpeedSampleMs = 0;
      double smoothedMbps = 0.0;

      onProgress?.call(
        totalBytes > 0 ? 0.02 : 0.05,
        totalBytes > 0
            ? 'Downloading 0.0 / ${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB...'
            : 'Downloading installer...',
      );

      await for (final chunk in finalResp.timeout(
        const Duration(seconds: 30),
      )) {
        if (cancelToken?.isCancelled ?? false) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: currentUri.toString()),
            reason: cancelToken?.cancelError?.message ?? 'Download cancelled',
          );
        }

        if (magicHead.length < 4) {
          final need = 4 - magicHead.length;
          magicHead.addAll(chunk.take(need));
        }

        sink.add(chunk);
        received += chunk.length;

        final nowMs = sw.elapsedMilliseconds;
        if (nowMs - lastEmitMs >= 120 ||
            (totalBytes > 0 && received >= totalBytes)) {
          final deltaMs = nowMs - lastSpeedSampleMs;
          if (deltaMs >= 300) {
            final instMbps =
                ((received - lastSpeedSampleBytes) / (1024 * 1024)) /
                (deltaMs / 1000.0);
            smoothedMbps = smoothedMbps <= 0
                ? instMbps
                : (smoothedMbps * 0.65 + instMbps * 0.35);
            lastSpeedSampleBytes = received;
            lastSpeedSampleMs = nowMs;
          }
          lastEmitMs = nowMs;

          final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
          final speedStr = smoothedMbps >= 0.1
              ? ' • ${smoothedMbps.toStringAsFixed(1)} MB/s'
              : '';
          if (totalBytes > 0) {
            final ratio = (received / totalBytes).clamp(0.0, 1.0);
            final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call(
              ratio,
              'Downloading $mbDone / $mbTotal MB$speedStr',
            );
          } else {
            onProgress?.call(0.35, 'Downloading $mbDone MB$speedStr');
          }
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received == 0) {
        throw const HttpException('Downloaded file is empty (0 bytes).');
      }
      if (totalBytes > 0 && received != totalBytes) {
        throw HttpException(
          'Incomplete download: received $received of $totalBytes bytes.',
        );
      }

      if (verifyBinaryMagic) {
        final lower = savePath.toLowerCase();
        if (lower.endsWith('.apk') &&
            (magicHead.length < 2 ||
                magicHead[0] != 0x50 ||
                magicHead[1] != 0x4B)) {
          throw const HttpException(
            'Downloaded APK is corrupted or not a valid Android package.',
          );
        }
        if (lower.endsWith('.exe') &&
            (magicHead.length < 2 ||
                magicHead[0] != 0x4D ||
                magicHead[1] != 0x5A)) {
          throw const HttpException(
            'Downloaded installer is not a valid Windows executable.',
          );
        }
      }

      await partFile.rename(savePath);
      onProgress?.call(1.0, 'Download complete');
      return File(savePath);
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      rethrow;
    } finally {
      abortClient();
    }
  }

  Future<InAppUpdateResult> downloadAndInstall(
    AppReleaseInfo info, {
    void Function(double progress, String status)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (kIsWeb) {
      return const InAppUpdateResult(
        launchedInstaller: false,
        message: 'Reload this web page to apply latest release.',
      );
    }
    if (info.downloadUrl.isEmpty) {
      return const InAppUpdateResult(
        launchedInstaller: false,
        message: 'No installer asset found for this platform.',
      );
    }

    try {
      String savePath = '';
      if (_downloadedFilePath != null &&
          _downloadedVersion == info.version &&
          await File(_downloadedFilePath!).exists() &&
          await File(_downloadedFilePath!).length() > 0) {
        savePath = _downloadedFilePath!;
        onProgress?.call(1.0, 'Installer ready');
      } else {
        String downloadDirPath =
            '${Directory.systemTemp.path}${Platform.pathSeparator}tomo_updates';
        if (Platform.isAndroid) {
          final nativeDir = await _androidChannel.invokeMethod<String>(
            'getDownloadDir',
          );
          if (nativeDir != null && nativeDir.isNotEmpty) {
            downloadDirPath = nativeDir;
          }
        }
        final dir = Directory(downloadDirPath);
        await dir.create(recursive: true);

        // Remove stale update downloads to preserve storage
        try {
          await for (final entity in dir.list()) {
            if (entity is File) {
              await entity.delete();
            }
          }
        } catch (_) {}

        final safeName = info.assetName.isNotEmpty
            ? info.assetName
            : _preferredAssetName();
        final versionToken = info.version.replaceAll(
          RegExp(r'[^0-9A-Za-z._-]'),
          '_',
        );
        final saveName = Platform.isAndroid
            ? 'jakiflix-update-v${versionToken.isEmpty ? "latest" : versionToken}.apk'
            : safeName;
        savePath = '${dir.path}${Platform.pathSeparator}$saveName';

        onProgress?.call(0.01, 'Connecting to GitHub release CDN...');
        await downloadFileToPath(
          info.downloadUrl,
          savePath,
          onProgress: onProgress,
          cancelToken: cancelToken,
          verifyBinaryMagic: true,
        );

        _downloadedFilePath = savePath;
        _downloadedVersion = info.version;
      }

      if (Platform.isAndroid) {
        final canInstall = await hasAndroidInstallPermission();
        if (!canInstall) {
          await _androidChannel.invokeMethod('openUnknownSourcesSettings');
          return const InAppUpdateResult(
            launchedInstaller: false,
            needsInstallPermission: true,
            message:
                'Allow "Install unknown apps" for JakiFlix, then return here to install automatically.',
          );
        }
        onProgress?.call(1.0, 'Launching Android package installer...');
        await _androidChannel.invokeMethod('installApk', {'path': savePath});
        return InAppUpdateResult(
          launchedInstaller: true,
          message: 'Installer opened for v${info.version}.',
        );
      }

      if (Platform.isWindows) {
        onProgress?.call(1.0, 'Launching Windows installer...');
        if (savePath.toLowerCase().endsWith('.msi')) {
          await Process.start('msiexec', [
            '/i',
            savePath,
          ], mode: ProcessStartMode.detached);
        } else {
          await Process.start(savePath, [
            '/CLOSEAPPLICATIONS',
          ], mode: ProcessStartMode.detached);
        }
        return InAppUpdateResult(
          launchedInstaller: true,
          message: 'Installer launched for v${info.version}.',
        );
      }

      if (Platform.isMacOS) {
        onProgress?.call(1.0, 'Mounting macOS disk image...');
        await Process.start('open', [
          savePath,
        ], mode: ProcessStartMode.detached);
        return InAppUpdateResult(
          launchedInstaller: true,
          message: 'Opened ${info.assetName} to install v${info.version}.',
        );
      }

      if (Platform.isLinux) {
        onProgress?.call(1.0, 'Preparing Linux AppImage...');
        await Process.run('chmod', ['+x', savePath]);
        String launchPath = savePath;
        final currentAppImage = Platform.environment['APPIMAGE']?.trim() ?? '';
        if (currentAppImage.isNotEmpty) {
          try {
            final currentFile = File(currentAppImage);
            if (await currentFile.exists()) {
              final staged = '$currentAppImage.new';
              await File(savePath).copy(staged);
              await Process.run('chmod', ['+x', staged]);
              await File(staged).rename(currentAppImage);
              launchPath = currentAppImage;
            }
          } catch (_) {
            launchPath = savePath;
          }
        }
        await Process.start(launchPath, [], mode: ProcessStartMode.detached);
        return InAppUpdateResult(
          launchedInstaller: true,
          message: launchPath == currentAppImage && currentAppImage.isNotEmpty
              ? 'Updated AppImage in place and launched v${info.version}.'
              : 'Started v${info.version} AppImage.',
        );
      }

      return const InAppUpdateResult(
        launchedInstaller: false,
        message: 'Unsupported platform for native in-app install.',
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        return const InAppUpdateResult(
          launchedInstaller: false,
          message: 'Update download cancelled.',
        );
      }
      return InAppUpdateResult(
        launchedInstaller: false,
        message: 'Download failed: ${e.message ?? e.type.name}',
      );
    } on TimeoutException {
      return const InAppUpdateResult(
        launchedInstaller: false,
        message:
            'Download timed out waiting for GitHub CDN. Check your connection and retry.',
      );
    } on HttpException catch (e) {
      return InAppUpdateResult(
        launchedInstaller: false,
        message: 'Download error: ${e.message}',
      );
    } catch (e) {
      return InAppUpdateResult(
        launchedInstaller: false,
        message: 'Update error: $e',
      );
    }
  }
}
