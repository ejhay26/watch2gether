import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/models/media_item.dart';
import 'package:watch2gether/services/app_update_service.dart';
import 'package:watch2gether/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('SettingsService playback settings default and persistence test', () async {
    final settings = SettingsService();
    // Allow asynchronous constructor load to complete
    await Future.delayed(const Duration(milliseconds: 50));

    // Default seek duration is 10s
    expect(settings.seekDurationSeconds, 10);
    // Default auto-hide controls is 3.5s
    expect(settings.autoHideControlsSeconds, 3.5);
    // Default auto-play next episode is true
    expect(settings.autoPlayNextEpisode, true);
    // Default subtitle font size is 18.0
    expect(settings.subtitleFontSize, 18.0);
    // Default text color is 0xFFFFFFFF
    expect(settings.subtitleTextColor, 0xFFFFFFFF);
    // Default background opacity is 0.5
    expect(settings.subtitleBackgroundOpacity, 0.5);

    // Update settings
    await settings.setSeekDurationSeconds(15);
    expect(settings.seekDurationSeconds, 15);

    await settings.setAutoHideControlsSeconds(5.0);
    expect(settings.autoHideControlsSeconds, 5.0);

    await settings.setSubtitleFontSize(24.0);
    expect(settings.subtitleFontSize, 24.0);

    await settings.setSubtitleTextColor(0xFFFFD700);
    expect(settings.subtitleTextColor, 0xFFFFD700);

    // Default subtitle bottom padding is 24.0, delay is 0.0, auto-PiP is true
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
  });

  test('AppUpdateService semver comparison handles v prefixes and builds', () {
    expect(AppUpdateService.compareVersions('v1.1.53', AppUpdateService.currentVersion), greaterThan(0));
    expect(AppUpdateService.compareVersions('${AppUpdateService.currentVersion}+52', AppUpdateService.currentVersion), 0);
    expect(AppUpdateService.compareVersions('v1.1.51', AppUpdateService.currentVersion), lessThan(0));
  });

  test('Server model with flag, audio, badge deserialization test', () {
    final json = {
      'id': 'yoru',
      'name': 'Yoru',
      'quality': '1080p / 4K',
      'url': 'https://stream.provider/yoru',
      'flag': '🇺🇸',
      'audio': 'Original audio. May have 4K',
      'badge': 'Original',
    };

    final server = Server.fromJson(json);
    expect(server.id, 'yoru');
    expect(server.name, 'Yoru');
    expect(server.flag, '🇺🇸');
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
}
