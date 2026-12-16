import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/models/media_item.dart';
import 'package:watch2gether/services/app_update_service.dart';
import 'package:watch2gether/services/download_service.dart';
import 'package:watch2gether/services/local_store_service.dart';
import 'package:watch2gether/services/settings_service.dart';

class _RealLoopbackHttpOverrides extends HttpOverrides {}

Directory _createTestTempDir(String prefix) {
  final preferredRoot = Directory(r'G:\watchtogether_build\gotmp2');
  if (preferredRoot.existsSync()) {
    return preferredRoot.createTempSync(prefix);
  }
  return Directory.systemTemp.createTempSync(prefix);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('SettingsService playback settings default and persistence test', () async {
    final settings = SettingsService();
    await Future.delayed(const Duration(milliseconds: 50));

    expect(settings.seekDurationSeconds, 10);
    expect(settings.autoHideControlsSeconds, 3.5);
    expect(settings.autoPlayNextEpisode, true);
    expect(settings.subtitleFontSize, 30.0);
    expect(settings.subtitleTextColor, 0xFFFFFFFF);
    expect(settings.subtitleBackgroundOpacity, 0.5);
    expect(settings.defaultQuality, 'Auto');
    expect(settings.showIntimateContent, false);

    await settings.setSeekDurationSeconds(15);
    expect(settings.seekDurationSeconds, 15);

    await settings.setAutoHideControlsSeconds(5.0);
    expect(settings.autoHideControlsSeconds, 5.0);

    await settings.setSubtitleFontSize(34.0);
    expect(settings.subtitleFontSize, 34.0);

    await settings.setSubtitleTextColor(0xFFFFD700);
    expect(settings.subtitleTextColor, 0xFFFFD700);

    await settings.setDefaultQuality('480p');
    expect(settings.defaultQuality, '480p');

    expect(settings.subtitleBottomPadding, 24.0);
    expect(settings.subtitleDelaySeconds, 0.0);
    expect(settings.autoPipEnabled, true);

    await settings.setSubtitleBackgroundOpacity(0.8);
    expect(settings.subtitleBackgroundOpacity, 0.8);

    await settings.setSubtitleBottomPadding(44.0);
    expect(settings.subtitleBottomPadding, 44.0);

    await settings.setSubtitleDelaySeconds(-0.8);
    expect(settings.subtitleDelaySeconds, -0.8);

    await settings.setAutoPipEnabled(false);
    expect(settings.autoPipEnabled, false);

    expect(settings.darkMode, true);
    await settings.setDarkMode(false);
    expect(settings.darkMode, false);
  });

  test('AppUpdateService semver comparison handles v prefixes and builds', () {
    expect(AppUpdateService.compareVersions('v1.1.64', AppUpdateService.currentVersion), greaterThan(0));
    expect(AppUpdateService.compareVersions('${AppUpdateService.currentVersion}+63', AppUpdateService.currentVersion), 0);
    expect(AppUpdateService.compareVersions('v1.1.60', AppUpdateService.currentVersion), lessThan(0));
  });

  test('AppUpdateService.sanitizeReleaseNotes strips download tables and HTML markup', () {
    const raw = '''
### What's Changed in v1.1.54
- **Splash Identity**: Matched Tomo logo seamlessly.
- **Fullscreen Morph**: Removed double-rotation glitch.

### Direct Application Downloads

| Platform | Target Architecture | Direct Download Link | Format |
|:---:|:---|:---|:---:|
| <img src="https://cdn.example/android.svg" width="20" /> | Android 7.0+ | [Download Android Universal APK](https://example.com/app.apk) | `.apk` |
''';

    final clean = AppUpdateService.sanitizeReleaseNotes(raw);
    expect(clean, contains('Splash Identity: Matched Tomo logo seamlessly.'));
    expect(clean, contains('Fullscreen Morph: Removed double-rotation glitch.'));
    expect(clean, isNot(contains('Direct Application Downloads')));
    expect(clean, isNot(contains('| Platform')));
    expect(clean, isNot(contains('<img')));
  });

  test('AppUpdateService downloads through HTTP redirects and reports live progress', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final payload = <int>[0x50, 0x4B, 0x03, 0x04, ...List<int>.filled(4092, 0x41)];
      server.listen((req) async {
        if (req.uri.path == '/latest.apk') {
          req.response.statusCode = HttpStatus.movedTemporarily;
          req.response.headers.set(HttpHeaders.locationHeader, '/cdn/tomo.apk');
          await req.response.close();
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.contentLength = payload.length;
          req.response.add(payload);
          await req.response.close();
        }
      });

      final tempDir = _createTestTempDir('tomo_update_test_');
      addTearDown(() async {
        await server.close(force: true);
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final outPath = '${tempDir.path}${Platform.pathSeparator}test.apk';
      final progressEvents = <double>[];
      final file = await AppUpdateService().downloadFileToPath(
        'http://127.0.0.1:${server.port}/latest.apk',
        outPath,
        onProgress: (p, _) => progressEvents.add(p),
        verifyBinaryMagic: true,
      );

      expect(await file.exists(), isTrue);
      expect(await file.readAsBytes(), payload);
      expect(progressEvents.isNotEmpty, isTrue);
      expect(progressEvents.last, 1.0);
    }, _RealLoopbackHttpOverrides());
  });

  test('DownloadService packages multi-quality HLS playlist into self-contained offline files', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final path = req.uri.path;
        if (path == '/master.m3u8') {
          req.response.write('''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
720p/media.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=854x480
480p/media.m3u8
''');
        } else if (path == '/480p/media.m3u8') {
          req.response.write('''#EXTM3U
#EXT-X-TARGETDURATION:4
#EXTINF:4.0,
seg0.ts
#EXTINF:4.0,
seg1.ts
#EXT-X-ENDLIST
''');
        } else if (path.endsWith('.ts')) {
          req.response.add([0x47, 0x40, 0x11, 0x10]);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final tempDir = _createTestTempDir('tomo_hls_dl_test_');
      addTearDown(() async {
        await server.close(force: true);
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dlSvc = DownloadService.isolated(storageDirOverride: tempDir);
      final indexPath = await dlSvc.downloadHlsPlaylistToDir(
        playlistUrl: 'http://127.0.0.1:${server.port}/master.m3u8',
        outputDir: Directory('${tempDir.path}${Platform.pathSeparator}item'),
        preferredQuality: '480p',
      );

      final indexFile = File(indexPath);
      expect(await indexFile.exists(), isTrue);
      final playlistText = await indexFile.readAsString();
      expect(playlistText, contains('seg_00000.ts'));
      expect(playlistText, contains('seg_00001.ts'));
      expect(File('${indexFile.parent.path}${Platform.pathSeparator}seg_00000.ts').existsSync(), isTrue);
      expect(File('${indexFile.parent.path}${Platform.pathSeparator}seg_00001.ts').existsSync(), isTrue);
    }, _RealLoopbackHttpOverrides());
  });

  test('pickPreferredQualitySource honors data-saver resolution cap and concrete flag', () {
    final sources = [
      StreamSource(url: 'https://cdn/master.m3u8', quality: 'Auto (Adaptive)', isM3U8: true),
      StreamSource(url: 'https://cdn/1080.m3u8', quality: '1080p HD', isM3U8: true),
      StreamSource(url: 'https://cdn/720.m3u8', quality: '720p HD', isM3U8: true),
      StreamSource(url: 'https://cdn/480.m3u8', quality: '480p SD', isM3U8: true),
    ];
    expect(pickPreferredQualitySource(sources, 'Auto').quality, 'Auto (Adaptive)');
    expect(pickPreferredQualitySource(sources, 'Auto', preferConcrete: true).quality, '1080p HD');
    expect(pickPreferredQualitySource(sources, '480p').quality, '480p SD');
    expect(pickPreferredQualitySource(sources, '360p').quality, '480p SD');
  });

  test('Server model with flag, audio, badge deserialization test', () {
    final json = {
      'id': 'yoru',
      'name': 'Yoru',
      'quality': '1080p / 4K',
      'url': 'https://stream.provider/yoru',
      'flag': 'US',
      'audio': 'Original audio. May have 4K',
      'badge': 'Original',
    };

    final server = Server.fromJson(json);
    expect(server.id, 'yoru');
    expect(server.name, 'Yoru');
    expect(server.flag, 'US');
    expect(server.audio, 'Original audio. May have 4K');
    expect(server.badge, 'Original');
  });

  test('SubtitleTrack model deserialization and online subtitle selection test', () {
    final json = {
      'url': '/api/v1/subtitles/proxy?url=https%3A%2F%2Fsubs.strem.io%2F123&title=Kimi&lang=English',
      'lang': 'English [CC]',
    };

    final track = SubtitleTrack.fromJson(json);
    expect(track.url, contains('/api/v1/subtitles/proxy'));
    expect(track.lang, 'English [CC]');
  });

  test('LocalStoreService preserves existing poster and backfills missing history posters', () async {
    final store = LocalStoreService();
    await store.init();
    await store.clearWatchHistory();

    await store.saveWatchHistory(
      mediaId: 'tmdb-movie-1339713',
      title: 'Obsession',
      poster: 'https://image.tmdb.org/t/p/w500/obsession.jpg',
      timestampSeconds: 120,
      durationSeconds: 5400,
    );
    await store.saveWatchHistory(
      mediaId: 'tmdb-movie-1339713',
      title: 'Obsession',
      poster: '',
      timestampSeconds: 300,
      durationSeconds: 5400,
    );

    final afterEmptySave = await store.getWatchHistory();
    expect(afterEmptySave.first.poster, 'https://image.tmdb.org/t/p/w500/obsession.jpg');
    expect(afterEmptySave.first.timestampSeconds, 300);

    await store.saveWatchHistory(
      mediaId: 'tmdb-tv-66515',
      title: 'Ang Probinsyano',
      poster: '',
      timestampSeconds: 45,
      durationSeconds: 2700,
    );
    await store.updateHistoryPoster(
      'tmdb-tv-66515',
      'https://image.tmdb.org/t/p/w500/probinsyano.jpg',
    );
    final afterBackfill = await store.getWatchHistory();
    final ph = afterBackfill.firstWhere((e) => e.mediaId == 'tmdb-tv-66515');
    expect(ph.poster, 'https://image.tmdb.org/t/p/w500/probinsyano.jpg');
  });
}
