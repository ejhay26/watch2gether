import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/models/download_model.dart';
import 'package:watch2gether/services/download_service.dart';
import 'package:watch2gether/services/settings_service.dart';
import 'package:watch2gether/ui/components/ambient_video_backdrop.dart';
import 'package:watch2gether/ui/player/desktop_hud.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('v1.1.65 Features', () {
    test('SettingsService persists preferOfflineDownloads and ambientMode', () async {
      final settings = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(settings.preferOfflineDownloads, isTrue);
      expect(settings.ambientMode, isTrue);

      await settings.setPreferOfflineDownloads(false);
      await settings.setAmbientMode(false);
      expect(settings.preferOfflineDownloads, isFalse);
      expect(settings.ambientMode, isFalse);

      final reloaded = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(reloaded.preferOfflineDownloads, isFalse);
      expect(reloaded.ambientMode, isFalse);
    });

    test('DownloadService detects playlist URLs and corrupt 11 KB m3u8 saved as mp4', () async {
      expect(DownloadService.looksLikeM3U8Url('https://cdn.example/master.m3u8'), isTrue);
      expect(DownloadService.looksLikeM3U8Url('https://vixsrc.to/playlist/12345'), isTrue);
      expect(DownloadService.looksLikeM3U8Url('https://cdn.example/video.mp4'), isFalse);

      final tmp = await Directory.systemTemp.createTemp('jakiflix_dl_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final tinyPlaylistMp4 = File('${tmp.path}${Platform.pathSeparator}fake.mp4');
      await tinyPlaylistMp4.writeAsString('#EXTM3U\n#EXT-X-VERSION:3\n');
      expect(DownloadService.isCorruptOrPlaylistFile(tinyPlaylistMp4), isTrue);

      final validMp4 = File('${tmp.path}${Platform.pathSeparator}good.mp4');
      final buf = Uint8List(80 * 1024);
      buf[4] = 0x66; // 'f'
      buf[5] = 0x74; // 't'
      buf[6] = 0x79; // 'y'
      buf[7] = 0x70; // 'p'
      await validMp4.writeAsBytes(buf);
      expect(DownloadService.isCorruptOrPlaylistFile(validMp4), isFalse);
    });

    test('LocalOfflineMediaServer serves m3u8/ts/key files and blocks path traversal', () async {
      final tmp = await Directory.systemTemp.createTemp('jakiflix_hls_srv_');
      addTearDown(() async {
        await LocalOfflineMediaServer.instance.stop();
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final m3u8 = File('${tmp.path}${Platform.pathSeparator}index.m3u8');
      await m3u8.writeAsString('#EXTM3U\n#EXTINF:5.0,\nseg_00000.ts\n#EXT-X-ENDLIST\n');
      final ts = File('${tmp.path}${Platform.pathSeparator}seg_00000.ts');
      await ts.writeAsBytes(Uint8List.fromList([0x47, 0x40, 0x11, 0x10, 0x00, 0x42]));
      final key = File('${tmp.path}${Platform.pathSeparator}key_0.bin');
      await key.writeAsBytes(Uint8List(16));

      final url = await LocalOfflineMediaServer.instance.registerPlaylistFile(m3u8.path);
      expect(LocalOfflineMediaServer.isLoopbackOfflineUrl(url), isTrue);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final m3u8Resp = await (await client.getUrl(Uri.parse(url))).close();
      expect(m3u8Resp.statusCode, HttpStatus.ok);
      expect(
        m3u8Resp.headers.value(HttpHeaders.contentTypeHeader),
        contains('application/vnd.apple.mpegurl'),
      );
      final m3u8Text = await utf8.decodeStream(m3u8Resp);
      expect(m3u8Text, contains('seg_00000.ts'));

      final segUrl = Uri.parse(url).resolve('seg_00000.ts');
      final tsResp = await (await client.getUrl(segUrl)).close();
      expect(tsResp.statusCode, HttpStatus.ok);
      expect(tsResp.headers.value(HttpHeaders.contentTypeHeader), contains('video/mp2t'));
      await tsResp.drain<void>();

      final keyUrl = Uri.parse(url).resolve('key_0.bin');
      final keyResp = await (await client.getUrl(keyUrl)).close();
      expect(keyResp.statusCode, HttpStatus.ok);
      await keyResp.drain<void>();

      final travUri = Uri.parse(
        '${url.substring(0, url.lastIndexOf('/') + 1)}..%2Fsecret.txt',
      );
      final travResp = await (await client.getUrl(travUri)).close();
      expect(travResp.statusCode, HttpStatus.forbidden);
      await travResp.drain<void>();
    });

    test('DesktopHUD.snapDesktopVolume allows smooth <=100% dragging with +/-3% snap', () {
      expect(DesktopHUD.snapDesktopVolume(0.0), closeTo(0.0, 0.001));
      expect(DesktopHUD.snapDesktopVolume(0.42), closeTo(0.42, 0.001));
      expect(DesktopHUD.snapDesktopVolume(0.85), closeTo(0.85, 0.001));
      expect(DesktopHUD.snapDesktopVolume(0.98), closeTo(1.0, 0.001));
      expect(DesktopHUD.snapDesktopVolume(1.02), closeTo(1.0, 0.001));
      expect(DesktopHUD.snapDesktopVolume(1.5), closeTo(1.5, 0.001));
      expect(DesktopHUD.snapDesktopVolume(2.5), closeTo(2.5, 0.001));
    });

    test('AmbientVideoBackdrop.extractZoneColorsFromRgba extracts distinct live zone colors', () {
      const width = 9;
      const height = 2;
      final rgba = Uint8List(width * height * 4);

      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          if (x < 3) {
            rgba[i] = 220;
            rgba[i + 1] = 40;
            rgba[i + 2] = 40;
          } else if (x < 6) {
            rgba[i] = 40;
            rgba[i + 1] = 200;
            rgba[i + 2] = 60;
          } else {
            rgba[i] = 40;
            rgba[i + 1] = 80;
            rgba[i + 2] = 230;
          }
          rgba[i + 3] = 255;
        }
      }

      final zones = AmbientVideoBackdrop.extractZoneColorsFromRgba(rgba, width, height);
      expect(zones.left.r, greaterThan(zones.left.b));
      expect(zones.center.g, greaterThan(zones.center.r));
      expect(zones.right.b, greaterThan(zones.right.r));

      final black = Uint8List(width * height * 4);
      final fallback = AmbientVideoBackdrop.extractZoneColorsFromRgba(black, width, height);
      expect(fallback.left.a, greaterThan(0.0));
      expect(fallback.center.a, greaterThan(0.0));
      expect(fallback.right.a, greaterThan(0.0));
    });

    test('DownloadTask serializes serverName and matches per-server offline downloads', () {
      final task = DownloadTask(
        id: 'dl_tmdb-movie-1003596_movie',
        mediaId: 'tmdb-movie-1003596',
        title: 'Avengers: Doomsday',
        status: DownloadStatus.completed,
        serverId: 'tmdb-movie-1003596-srv-vixsrc',
        serverName: 'VixSrc HD',
        createdAt: DateTime.utc(2026, 12, 19),
      );
      final restored = DownloadTask.fromJson(task.toJson());
      expect(restored.serverId, 'tmdb-movie-1003596-srv-vixsrc');
      expect(restored.serverName, 'VixSrc HD');
      expect(
        restored.matchesServerIdOrName('tmdb-movie-1003596-srv-vixsrc', 'VixSrc'),
        isTrue,
      );
      expect(
        restored.matchesServerIdOrName('other-id', 'VixSrc HD'),
        isTrue,
      );
      expect(
        restored.matchesServerIdOrName('tmdb-movie-1003596-srv-moviebox', 'MovieBox HD'),
        isFalse,
      );
    });
  });
}
