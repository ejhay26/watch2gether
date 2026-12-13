import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'api_service.dart';

class AppReleaseInfo {
  final String version;
  final String releaseNotes;
  final String downloadUrl;
  final String assetName;
  final bool hasUpdate;

  const AppReleaseInfo({
    required this.version,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.assetName,
    required this.hasUpdate,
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

  static const String currentVersion = '1.1.51';
  static const int currentBuildNumber = 51;
  static const String _githubLatestUrl =
      'https://api.github.com/repos/ejhay26/watch2gether/releases/latest';
  static const MethodChannel _androidChannel = MethodChannel('watch2gether/updater');

  String? _downloadedFilePath;
  String? _downloadedVersion;

  static int compareVersions(String candidate, String baseline) {
    final cClean = candidate.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.trim();
    final bClean = baseline.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.trim();
    final cParts = cClean.split('.').map((p) => int.tryParse(p.replaceAll(RegExp(r'\D'), '')) ?? 0).toList();
    final bParts = bClean.split('.').map((p) => int.tryParse(p.replaceAll(RegExp(r'\D'), '')) ?? 0).toList();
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

  Future<AppReleaseInfo?> checkForUpdate({String baselineVersion = currentVersion}) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Watch2Gether/$baselineVersion',
        },
      ),
    );

    try {
      final resp = await dio.get<Map<String, dynamic>>(_githubLatestUrl);
      final data = resp.data;
      if (data != null && data['tag_name'] != null) {
        final tag = data['tag_name'].toString().trim();
        final latestClean = tag.replaceFirst(RegExp(r'^[vV]'), '');
        final hasUpdate = compareVersions(latestClean, baselineVersion) > 0;
        final notes = (data['body']?.toString() ?? '').trim();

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
          pickedUrl = 'https://github.com/ejhay26/watch2gether/releases/latest/download/$preferred';
        }

        return AppReleaseInfo(
          version: latestClean,
          releaseNotes: notes.isEmpty ? 'Update v$latestClean available.' : notes,
          downloadUrl: pickedUrl,
          assetName: pickedName,
          hasUpdate: hasUpdate,
        );
      }
    } catch (_) {}

    // Companion backend fallback
    final backendInfo = await ApiService().checkAppVersion();
    if (backendInfo != null) {
      final ver = (backendInfo['version']?.toString() ?? '').trim();
      final hasUpdate = ver.isNotEmpty && compareVersions(ver, baselineVersion) > 0;
      String url = '';
      if (!kIsWeb) {
        if (Platform.isAndroid) url = backendInfo['android_apk']?.toString() ?? '';
        if (Platform.isWindows) {
          url = (backendInfo['windows_setup']?.toString().isNotEmpty == true)
              ? backendInfo['windows_setup'].toString()
              : (backendInfo['windows_exe']?.toString() ?? '');
        }
        if (Platform.isMacOS) url = backendInfo['macos_dmg']?.toString() ?? '';
        if (Platform.isLinux) url = backendInfo['linux_appimage']?.toString() ?? '';
      }
      return AppReleaseInfo(
        version: ver.isEmpty ? baselineVersion : ver,
        releaseNotes: backendInfo['release_notes']?.toString() ?? '',
        downloadUrl: url,
        assetName: _preferredAssetName(),
        hasUpdate: hasUpdate,
      );
    }

    return null;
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
          await File(_downloadedFilePath!).exists()) {
        savePath = _downloadedFilePath!;
        onProgress?.call(1.0, 'Installer ready');
      } else {
        String downloadDirPath = Directory.systemTemp.path;
        if (Platform.isAndroid) {
          final nativeDir = await _androidChannel.invokeMethod<String>('getDownloadDir');
          if (nativeDir != null && nativeDir.isNotEmpty) {
            downloadDirPath = nativeDir;
          }
        }
        final safeName = info.assetName.isNotEmpty ? info.assetName : _preferredAssetName();
        savePath = '$downloadDirPath${Platform.pathSeparator}$safeName';

        final file = File(savePath);
        if (await file.exists()) {
          await file.delete();
        }

        onProgress?.call(0.02, 'Connecting to GitHub release CDN...');
        final dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(minutes: 10),
            followRedirects: true,
            maxRedirects: 8,
            headers: {'User-Agent': 'Watch2Gether/$currentVersion'},
          ),
        );

        await dio.download(
          info.downloadUrl,
          savePath,
          cancelToken: cancelToken,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              final ratio = (received / total).clamp(0.0, 1.0);
              final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
              final mbTotal = (total / (1024 * 1024)).toStringAsFixed(1);
              onProgress?.call(ratio, 'Downloading $mbDone / $mbTotal MB...');
            } else {
              final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
              onProgress?.call(0.35, 'Downloading $mbDone MB...');
            }
          },
        );

        _downloadedFilePath = savePath;
        _downloadedVersion = info.version;
      }

      if (Platform.isAndroid) {
        final canInstall = await _androidChannel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
        if (!canInstall) {
          await _androidChannel.invokeMethod('openUnknownSourcesSettings');
          return const InAppUpdateResult(
            launchedInstaller: false,
            needsInstallPermission: true,
            message: 'Allow "Install unknown apps", then tap Install Update again.',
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
          await Process.start('msiexec', ['/i', savePath], mode: ProcessStartMode.detached);
        } else {
          await Process.start(savePath, [], mode: ProcessStartMode.detached);
        }
        return InAppUpdateResult(
          launchedInstaller: true,
          message: 'Installer launched for v${info.version}.',
        );
      }

      if (Platform.isMacOS) {
        onProgress?.call(1.0, 'Mounting macOS disk image...');
        await Process.start('open', [savePath], mode: ProcessStartMode.detached);
        return InAppUpdateResult(
          launchedInstaller: true,
          message: 'Opened ${info.assetName} to install v${info.version}.',
        );
      }

      if (Platform.isLinux) {
        onProgress?.call(1.0, 'Preparing Linux AppImage...');
        await Process.run('chmod', ['+x', savePath]);
        await Process.start(savePath, [], mode: ProcessStartMode.detached);
        return InAppUpdateResult(
          launchedInstaller: true,
          message: 'Started v${info.version} AppImage.',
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
    } catch (e) {
      return InAppUpdateResult(
        launchedInstaller: false,
        message: 'Update error: $e',
      );
    }
  }
}
