import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show Player, PlayerState;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/models/media_item.dart' hide SubtitleTrack;
import 'package:watch2gether/models/settings_model.dart';
import 'package:watch2gether/services/api_service.dart';
import 'package:watch2gether/services/app_update_service.dart';
import 'package:watch2gether/services/settings_service.dart';
import 'package:watch2gether/services/volume_control_service.dart';
import 'package:watch2gether/ui/components/app_toast.dart';
import 'package:watch2gether/ui/components/floating_mini_player.dart';
import 'package:watch2gether/ui/components/floating_nav_bar.dart';
import 'package:watch2gether/ui/components/liquid_glass.dart';
import 'package:watch2gether/ui/components/volume_hud_overlay.dart';
import 'package:watch2gether/ui/player/player_screen.dart';
import 'package:watch2gether/ui/player/player_settings_modal.dart';
import 'package:watch2gether/utils/video_zoom_controller.dart';

class _FakePlayer implements Player {
  @override
  PlayerState get state => const PlayerState();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('VideoZoomController snap detents and hysteresis', () {
    const phoneLandscape = Size(844, 390);

    test('computes snap stops at 1.0x, 1.5x, and screen fit ratio', () {
      final fit = VideoZoomController.computeFitScale(phoneLandscape);
      expect(fit, closeTo(2.164 / (16 / 9), 0.02));
      final stops = VideoZoomController.snapStopsFor(phoneLandscape);
      expect(stops, containsAll([1.0, 1.5]));
      expect(stops.any((s) => (s - fit).abs() < 0.02), isTrue);
    });

    test('locks at 1.5x snap stop until hysteresis breakout delta is exceeded', () {
      final zoom = VideoZoomController();
      zoom.beginPinch();

      // Pinch close to 1.5x -> locks cleanly and signals justSnapped
      final snapped = zoom.updatePinch(1.48, viewportSize: phoneLandscape);
      expect(snapped.justSnapped, isTrue);
      expect(snapped.scale, 1.5);

      // Small move (1.55 < 1.5 + 0.16) stays locked at 1.5x
      final held = zoom.updatePinch(1.55, viewportSize: phoneLandscape);
      expect(held.scale, 1.5);
      expect(held.justUnlocked, isFalse);

      // Force past breakout threshold (1.72 >= 1.5 + 0.16) unlocks
      final unlocked = zoom.updatePinch(1.72, viewportSize: phoneLandscape);
      expect(unlocked.justUnlocked, isTrue);
      expect(unlocked.scale, closeTo(1.72, 0.01));

      zoom.endPinch();
      zoom.reset();
      expect(zoom.scale, 1.0);
      expect(zoom.pan, Offset.zero);
    });
  });

  group('Content filter & subtitle default settings', () {
    test('defaults subtitleFontSize=30.0 and showIntimateContent=false and syncs ApiService', () async {
      final model = const UserSettingsModel();
      expect(model.subtitleFontSize, 30.0);
      expect(model.showIntimateContent, isFalse);
      expect(model.toJson()['show_intimate_content'], isFalse);

      final settings = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(settings.subtitleFontSize, 30.0);
      expect(settings.showIntimateContent, isFalse);
      expect(ApiService().includeIntimateContent, isFalse);

      await settings.setShowIntimateContent(true);
      expect(settings.showIntimateContent, isTrue);
      expect(ApiService().includeIntimateContent, isTrue);
    });
  });

  group('PlayerSettingsModal Quality checkmark & Audio iOS subpages', () {
    testWidgets('Quality tab checkmarks active single source and Audio tab slides into subpages with Back button',
        (tester) async {
      final settings = SettingsService();
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: SizedBox(
                height: 540,
                child: PlayerSettingsModal(
                  player: _FakePlayer(),
                  title: 'Test Feature',
                  servers: [Server(id: 'srv-1', name: 'VidMoly HD')],
                  currentServer: Server(id: 'srv-1', name: 'VidMoly HD'),
                  sources: [StreamSource(url: 'https://cdn.example/1080.m3u8', quality: '1080p HD (VidMoly)', isM3U8: true)],
                  currentQuality: 'Auto',
                  availableSubtitles: const ['Off', 'English'],
                  currentSubtitle: 'Off',
                  availableAudioTracks: const ['English'],
                  currentAudioTrack: 'English',
                  serverStatuses: const {},
                  favoriteServers: const {},
                  initialTab: PlayerSettingsTab.quality,
                  onSelectServer: (_) {},
                  onSelectQuality: (_) {},
                  onSelectSubtitle: (_) {},
                  onSelectAudioTrack: (_) {},
                  onToggleFavoriteServer: (_) {},
                  onUploadSubtitle: (_, _) async {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );

      // Single source with active playback gets checkmark
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      // Switch to Audio tab -> grouped menu items visible
      await tester.tap(find.text('Audio'));
      await tester.pumpAndSettle();
      expect(find.text('Audio Track & Language'), findsOneWidget);
      expect(find.text('Volume Boost'), findsOneWidget);
      expect(find.text('Sound Equalizer'), findsOneWidget);

      // Tap Volume Boost -> enters subpage with '< Audio' back button while tab bar stays intact
      await tester.tap(find.text('Volume Boost'));
      await tester.pumpAndSettle();
      expect(find.text('Audio'), findsNWidgets(2)); // tab label + '< Audio' back button
      expect(find.text('100%'), findsWidgets);
      expect(find.text('Quality'), findsOneWidget);

      // Back to Audio menu
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Surround Virtualizer'), findsOneWidget);
    });
  });

  group('UI Polish: Nav bar, Volume HUD slide, & Mini Player capsule', () {
    testWidgets('VolumeHudOverlay exits strictly by slide with zero AnimatedOpacity wrapper', (tester) async {
      final vol = VolumeControlService();
      await tester.pumpWidget(
        ChangeNotifierProvider<VolumeControlService>.value(
          value: vol,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(
              body: VolumeHudOverlay(
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      vol.showExpanded();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.descendant(of: find.byType(VolumeHudOverlay), matching: find.byType(AnimatedSlide)), findsOneWidget);
      expect(find.ancestor(of: find.byType(AnimatedSlide), matching: find.byType(AnimatedOpacity)), findsNothing);

      await tester.pump(const Duration(seconds: 4));
      vol.dispose();
    });

    testWidgets('FloatingNavBar dark-mode Frosted pill uses faint translucent white instead of solid white',
        (tester) async {
      final settings = SettingsService(
        initialDarkMode: true,
        initialSurfaceStyle: UiSurfaceStyle.frosted,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: FloatingNavBar(
                currentIndex: 0,
                onTap: (_) {},
              ),
            ),
          ),
        ),
      );

      final pillAlign = tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));
      final fracBox = pillAlign.child! as FractionallySizedBox;
      final container = fracBox.child! as Container;
      final dec = container.decoration! as BoxDecoration;
      expect(dec.color!.a, lessThan(0.25));
      expect(dec.color!.a, greaterThan(0.05));
    });

    test('FloatingMiniPlayer geometry uses stadium pill proportions with 16:9 preview frame', () {
      final r = FloatingMiniPlayer.computeTargetRects(const Size(390, 844), EdgeInsets.zero);
      expect(r.barHeight, 68.0);
      expect(r.videoRect.width / r.videoRect.height, closeTo(16 / 9, 0.01));
    });
  });

  group('v1.1.63 Polish: Resolution display, Frosted UI, Pinned Headers, AppToast & Updater Notes', () {
    test('PlayerScreen.formatResolutionHeight maps pixel heights to clean badges', () {
      expect(PlayerScreen.formatResolutionHeight(2160), '2160p 4K');
      expect(PlayerScreen.formatResolutionHeight(1440), '1440p QHD');
      expect(PlayerScreen.formatResolutionHeight(1080), '1080p HD');
      expect(PlayerScreen.formatResolutionHeight(720), '720p HD');
      expect(PlayerScreen.formatResolutionHeight(480), '480p SD');
      expect(PlayerScreen.formatResolutionHeight(360), '360p SD');
    });

    testWidgets('PlayerSettingsModal displays Active Stream resolution and Auto (actual) label', (tester) async {
      final settings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.frosted);
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: SizedBox(
                height: 540,
                child: PlayerSettingsModal(
                  player: _FakePlayer(),
                  title: 'Obsession',
                  servers: [Server(id: 'srv-1', name: 'Castle HD')],
                  currentServer: Server(id: 'srv-1', name: 'Castle HD'),
                  sources: [
                    StreamSource(url: 'https://cdn.example/master.m3u8', quality: 'Auto (Adaptive)', isM3U8: true),
                    StreamSource(url: 'https://cdn.example/720.m3u8', quality: '720p HD', isM3U8: true),
                  ],
                  currentQuality: 'Auto (Adaptive)',
                  actualPlayingQuality: '1080p HD',
                  availableSubtitles: const ['Off', 'English'],
                  currentSubtitle: 'Off',
                  availableAudioTracks: const ['English'],
                  currentAudioTrack: 'English',
                  serverStatuses: const {},
                  favoriteServers: const {},
                  initialTab: PlayerSettingsTab.quality,
                  onSelectServer: (_) {},
                  onSelectQuality: (_) {},
                  onSelectSubtitle: (_) {},
                  onSelectAudioTrack: (_) {},
                  onToggleFavoriteServer: (_) {},
                  onUploadSubtitle: (_, _) async {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Active Stream: 1080p HD'), findsOneWidget);
      expect(find.text('Auto (1080p HD)'), findsOneWidget);
      // PlayerSettingsModal uses BackdropFilter in Frosted mode when not a bottom sheet
      expect(find.descendant(of: find.byType(PlayerSettingsModal), matching: find.byType(BackdropFilter)), findsOneWidget);
    });

    testWidgets('buildAppAlertDialog applies real BackdropFilter in Frosted mode without frosting inner buttons',
        (tester) async {
      final settings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.frosted);
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Builder(
              builder: (ctx) => buildAppAlertDialog(
                context: ctx,
                title: const Text('Update Check'),
                content: const Text('Frosted body'),
                actions: [
                  buildAppDialogAction(context: ctx, label: 'OK', isPrimary: true, onPressed: () {}),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.descendant(of: find.byType(Dialog), matching: find.byType(BackdropFilter)), findsOneWidget);
      expect(find.text('Update Check'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('AppToast renders and auto-dismisses cleanly in Frosted and Solid modes', (tester) async {
      for (final mode in [UiSurfaceStyle.frosted, UiSurfaceStyle.solid]) {
        final settings = SettingsService(initialSurfaceStyle: mode);
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settings,
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => AppToast.show(
                      ctx,
                      'Quality synced ($mode)',
                      type: ToastType.success,
                      duration: const Duration(seconds: 2),
                    ),
                    child: const Text('Toast'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Toast'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Quality synced ($mode)'), findsOneWidget);

        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Quality synced ($mode)'), findsNothing);
      }
    });

    test('AppUpdateService.sanitizeReleaseNotes preserves newer release bullets and strips download table', () {
      const sampleRaw = '''
### What's Changed in v1.1.64
- **New Feature**: Instant quality track selection
- Fixed Obsession 2026 source resolver

### Direct Application Downloads
| Platform | Link |
|:---|:---|
| Android | [APK](https://example.com) |
''';
      final cleaned = AppUpdateService.sanitizeReleaseNotes(sampleRaw);
      expect(cleaned, contains('Instant quality track selection'));
      expect(cleaned, contains('Fixed Obsession 2026 source resolver'));
      expect(cleaned, isNot(contains('Direct Application Downloads')));
      expect(cleaned, isNot(contains('| Platform')));
      expect(cleaned, isNot(contains("What's Changed in v1.1.64")));
    });
  });
}
