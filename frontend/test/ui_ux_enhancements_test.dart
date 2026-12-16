import 'dart:math' as math;
import 'package:animated_theme_switcher/animated_theme_switcher.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:variable_blur/variable_blur.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/models/media_item.dart';
import 'package:watch2gether/models/settings_model.dart';
import 'package:watch2gether/services/auth_service.dart';
import 'package:watch2gether/services/detached_player_service.dart';
import 'package:watch2gether/services/download_service.dart';
import 'package:watch2gether/services/local_store_service.dart';
import 'package:watch2gether/services/p2p_mesh_service.dart';
import 'package:watch2gether/services/playback_service.dart';
import 'package:watch2gether/services/room_service.dart';
import 'package:watch2gether/services/settings_service.dart';
import 'package:watch2gether/services/volume_control_service.dart';
import 'package:watch2gether/ui/components/app_skeleton.dart';
import 'package:watch2gether/ui/components/app_toast.dart';
import 'package:watch2gether/ui/components/apple_controls.dart';
import 'package:watch2gether/ui/components/floating_mini_player.dart';
import 'package:watch2gether/ui/components/liquid_glass.dart';
import 'package:watch2gether/ui/components/floating_nav_bar.dart';
import 'package:watch2gether/ui/components/profile_name_modal.dart';
import 'package:watch2gether/ui/components/shelf_widgets.dart';
import 'package:watch2gether/ui/components/subtitle_adjustment_controls.dart';
import 'package:watch2gether/ui/components/volume_hud_overlay.dart';
import 'package:watch2gether/ui/explore/explore_screen.dart';
import 'package:watch2gether/ui/home_screen.dart';
import 'package:watch2gether/ui/main_navigation_shell.dart';
import 'package:watch2gether/ui/media/media_overview_modal.dart';
import 'package:watch2gether/ui/player/desktop_hud.dart';
import 'package:watch2gether/ui/player/mobile_gestures.dart';
import 'package:watch2gether/ui/settings/playback_settings_screen.dart';
import 'package:watch2gether/ui/splash/splash_loading_screen.dart';

void main() {
  group('UI/UX & Model Serialization Tests', () {
    test('MediaItem toJson and fromJson roundtrip serialization test', () {
      final original = MediaItem(
        id: 'movie-matrix',
        title: 'The Matrix',
        type: 'movie',
        poster: 'https://images.example.com/matrix.jpg',
        banner: 'https://images.example.com/matrix_banner.jpg',
        quality: '4K HDR',
        rating: '8.7',
        ratingSource: 'IMDB',
        year: '1999',
        duration: '2h 16m',
        overview: 'A computer hacker learns about the true nature of reality.',
        genres: ['Action', 'Sci-Fi'],
        seasons: [1],
      );

      final json = original.toJson();
      expect(json['id'], 'movie-matrix');
      expect(json['title'], 'The Matrix');
      expect(json['quality'], '4K HDR');
      expect(json['rating_source'], 'IMDB');
      expect(json['overview'], contains('computer hacker'));
      expect(json['genres'], contains('Sci-Fi'));

      final restored = MediaItem.fromJson(json);
      expect(restored.id, original.id);
      expect(restored.title, original.title);
      expect(restored.type, original.type);
      expect(restored.rating, original.rating);
      expect(restored.ratingSource, original.ratingSource);
      expect(restored.quality, original.quality);
      expect(restored.year, original.year);
      expect(restored.duration, original.duration);
    });

    test('AppMotion design engineering specifications adhere to heuristics', () {
      // Slower, expressive iOS fluid timing curves
      expect(AppMotion.fast.inMilliseconds, lessThanOrEqualTo(320));
      expect(AppMotion.normal.inMilliseconds, lessThanOrEqualTo(480));
      expect(AppMotion.modal.inMilliseconds, lessThanOrEqualTo(550));

      // Ease out curves with smooth deceleration
      expect(AppMotion.easeOut, isA<Cubic>());
      expect(AppMotion.easeDrawer, isA<Cubic>());
    });

    testWidgets('AnimatedPressable scale and tap response test', (WidgetTester tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AnimatedPressable(
                pressedScale: 0.95,
                onTap: () => tapped = true,
                child: const Text('Press Me'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Press Me'), findsOneWidget);

      // Perform tap gesture
      await tester.tap(find.text('Press Me'));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    testWidgets('LiquidGlassCard supports Solid, Frosted, and Liquid Glass modes cleanly', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                LiquidGlassCard(
                  borderRadius: 20,
                  forceSurfaceStyle: UiSurfaceStyle.solid,
                  child: Text('Surface Solid'),
                ),
                SizedBox(height: 10),
                LiquidGlassCard(
                  borderRadius: 20,
                  forceSurfaceStyle: UiSurfaceStyle.frosted,
                  child: Text('Surface Frosted Fast'),
                ),
                SizedBox(height: 10),
                LiquidGlassCard(
                  borderRadius: 20,
                  forceSurfaceStyle: UiSurfaceStyle.frosted,
                  blurBackdrop: true,
                  child: Text('Surface Frosted Blur'),
                ),
                SizedBox(height: 10),
                LiquidGlassCard(
                  borderRadius: 20,
                  forceSurfaceStyle: UiSurfaceStyle.liquidGlass,
                  child: Text('Surface Liquid Lite'),
                ),
                SizedBox(height: 10),
                LiquidGlassCard(
                  borderRadius: 20,
                  forceSurfaceStyle: UiSurfaceStyle.liquidGlass,
                  blurBackdrop: true,
                  child: Text('Surface Liquid Lens'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Surface Solid'), findsOneWidget);
      expect(find.text('Surface Frosted Fast'), findsOneWidget);
      expect(find.text('Surface Frosted Blur'), findsOneWidget);
      expect(find.text('Surface Liquid Lite'), findsOneWidget);
      expect(find.text('Surface Liquid Lens'), findsOneWidget);
      expect(find.byType(LiquidGlassLite), findsNWidgets(2));
      expect(find.byType(LiquidGlassLens), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppToast displays full multi-line error messages without truncation', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const longMsg =
          'no playable stream found for Permafrost: FlixHQ returned no stream and Direct 1080p reported missing source manifest after checking all mirrors.';

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () {
                  AppToast.show(
                    ctx,
                    longMsg,
                    type: ToastType.error,
                    actionLabel: 'Try Direct 1080p',
                    onAction: () {},
                  );
                },
                child: const Text('Trigger Toast'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger Toast'));
      await tester.pump();

      expect(find.text(longMsg), findsOneWidget);
      expect(find.text('Try Direct 1080p'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Flush AppToast auto-dismiss timer cleanly
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('FloatingNavBar responsive width clamping test on mobile', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: FloatingNavBar(
              currentIndex: 0,
              onTap: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MediaOverviewModal mobile responsiveness test', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final testItem = MediaItem(
        id: 'interstellar',
        title: 'Interstellar',
        type: 'movie',
        poster: '',
        quality: '4K Ultra HD',
        rating: '8.6',
        ratingSource: 'IMDB',
        year: '2014',
        duration: '2h 49m',
        overview: 'A team of explorers travel through a wormhole in space in an attempt to ensure humanity\'s survival.',
        genres: ['Adventure', 'Drama', 'Sci-Fi'],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: MediaOverviewModal(item: testItem),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Interstellar'), findsOneWidget);
      expect(find.text('Play Solo'), findsOneWidget);
      expect(find.text('Watch Together'), findsOneWidget);
      expect(find.text('Auto'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DesktopHUD mobile viewport zero-overflow test', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: DesktopHUD(
              isVisible: true,
              title: 'Mobile Stream Test Title Very Long Name That Could Truncate',
              subtitle: '1080p Stream',
              isPlaying: true,
              position: const Duration(minutes: 10),
              buffered: const Duration(minutes: 25),
              duration: const Duration(minutes: 45),
              volume: 1.0,
              isMuted: false,
              isFullscreen: false,
              isRoom: true,
              roomCode: 'MESH99',
              participantCount: 2,
              isChatOpen: false,
              onPlayPause: () {},
              onSeek: (_) {},
              onVolumeChange: (_) {},
              onToggleMute: () {},
              onToggleFullscreen: () {},
              onToggleChat: () {},
              onBack: () {},
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('Mobile Stream Test'), findsOneWidget);
      expect(find.byIcon(Icons.pause_rounded), findsWidgets);
      expect(find.byIcon(Icons.forward_5_rounded), findsOneWidget);
      expect(find.byIcon(Icons.replay_5_rounded), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider).first);
      expect(slider.secondaryTrackValue, closeTo(25.0 / 45.0, 0.01));
      expect(tester.takeException(), isNull);
    });

    test('FloatingMiniPlayer.computeTargetRects calculates consistent mobile and desktop rects', () {
      final mobileRects = FloatingMiniPlayer.computeTargetRects(const Size(390, 844), EdgeInsets.zero);
      expect(mobileRects.isNarrow, isTrue);
      expect(mobileRects.barRect.left, 14.0);
      expect(mobileRects.barHeight, 68.0);
      expect(mobileRects.videoRect.width / mobileRects.videoRect.height, closeTo(16 / 9, 0.02));
      expect(mobileRects.videoRect.top, greaterThan(mobileRects.barRect.top));

      final desktopRects = FloatingMiniPlayer.computeTargetRects(const Size(1280, 720), EdgeInsets.zero);
      expect(desktopRects.isNarrow, isFalse);
      expect(desktopRects.barRect.width, 400.0);
      expect(desktopRects.barHeight, 72.0);
      expect(desktopRects.videoRect.width / desktopRects.videoRect.height, closeTo(16 / 9, 0.02));
    });

    testWidgets('FadedBlurAppBarBackground renders single-pass BackdropFilter without ShaderMask', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 110,
                  child: FadedBlurAppBarBackground(),
                ),
              ],
            ),
          ),
        ),
      );

      final blurFinder = find.descendant(
        of: find.byType(FadedBlurAppBarBackground),
        matching: find.byType(BackdropFilter),
      );
      final shaderFinder = find.descendant(
        of: find.byType(FadedBlurAppBarBackground),
        matching: find.byType(ShaderMask),
      );
      expect(blurFinder, findsOneWidget);
      expect(shaderFinder, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppleToggleSwitch toggles state on tap', (WidgetTester tester) async {
      bool toggled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => AppleToggleSwitch(
                value: toggled,
                onChanged: (val) => setState(() => toggled = val),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(AppleToggleSwitch));
      await tester.pumpAndSettle();
      expect(toggled, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Nav tab transitions fade out previous tabs and keep switched tabs interactive', (WidgetTester tester) async {
      int activeTab = 0;
      int homeTaps = 0;
      int historyTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: StatefulBuilder(
            builder: (context, setState) {
              Widget buildTab(int idx, Widget child) {
                final isActive = activeTab == idx;
                return IgnorePointer(
                  ignoring: !isActive,
                  child: AnimatedOpacity(
                    opacity: isActive ? 1.0 : 0.0,
                    duration: AppMotion.fast,
                    curve: AppMotion.easeOut,
                    child: AnimatedScale(
                      scale: isActive ? 1.0 : 0.985,
                      duration: AppMotion.fast,
                      curve: AppMotion.easeOut,
                      child: TickerMode(
                        enabled: isActive,
                        child: child,
                      ),
                    ),
                  ),
                );
              }

              return Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    buildTab(
                      0,
                      Center(
                        child: ElevatedButton(
                          onPressed: () => setState(() => homeTaps++),
                          child: const Text('Tab 0 Action'),
                        ),
                      ),
                    ),
                    buildTab(1, const Center(child: Text('Explore Page'))),
                    buildTab(
                      2,
                      Center(
                        child: ElevatedButton(
                          onPressed: () => setState(() => historyTaps++),
                          child: const Text('Tab 2 Action'),
                        ),
                      ),
                    ),
                    buildTab(3, const Center(child: Text('Settings Page'))),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 12,
                      child: FloatingNavBar(
                        currentIndex: activeTab,
                        onTap: (idx) => setState(() => activeTab = idx),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(activeTab, 3);

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(activeTab, 0);
      await tester.tap(find.text('Tab 0 Action'));
      await tester.pumpAndSettle();
      expect(homeTaps, 1);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(activeTab, 2);
      await tester.tap(find.text('Tab 2 Action'));
      await tester.pumpAndSettle();
      expect(historyTaps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProgressiveBlurScrollRegion renders single-pass enabled and matte fallback without errors', (WidgetTester tester) async {
      for (final enabled in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: ProgressiveBlurScrollRegion(
                topExtent: 88.0,
                sigma: 22.0,
                enabled: enabled,
                child: ListView.builder(
                  itemCount: 8,
                  itemBuilder: (_, idx) => SizedBox(
                    height: 70,
                    child: Center(child: Text('Item $idx ($enabled)')),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Item 0 ($enabled)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('ThemeProvider + ThemeSwitcher engulfs Dark <-> Light without button color-inversion filters', (WidgetTester tester) async {
      Brightness? observedBrightness;

      await tester.pumpWidget(
        ThemeProvider(
          initTheme: AppTheme.darkTheme(),
          duration: const Duration(milliseconds: 300),
          builder: (context, activeTheme) {
            return MaterialApp(
              theme: activeTheme,
              builder: (ctx, child) => ThemeSwitchingArea(
                child: child ?? const SizedBox.shrink(),
              ),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) {
                    observedBrightness = Theme.of(ctx).brightness;
                    return Center(
                      child: ThemeSwitcher.withTheme(
                        clipper: const ThemeSwitcherCircleClipper(),
                        builder: (switchCtx, switcher, theme) => ElevatedButton(
                          onPressed: () {
                            final nextDark = theme.brightness != Brightness.dark;
                            switcher.changeTheme(
                              theme: nextDark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
                              isReversed: !nextDark,
                            );
                          },
                          child: const Text('Toggle Theme'),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      );

      expect(observedBrightness, Brightness.dark);
      await tester.tap(find.text('Toggle Theme'));
      await tester.pumpAndSettle();
      expect(observedBrightness, Brightness.light);
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.tap(find.text('Toggle Theme'));
      await tester.pumpAndSettle();
      expect(observedBrightness, Brightness.dark);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MobileGesturesOverlay anchors double-tap seek strictly left or right and never centers', (WidgetTester tester) async {
      int leftTaps = 0;
      int rightTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 300,
                child: MobileGesturesOverlay(
                  seekDurationSeconds: 15,
                  onTap: () {},
                  onDoubleTapLeft: () => leftTaps++,
                  onDoubleTapRight: () => rightTaps++,
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
            ),
          ),
        ),
      );

      final origin = tester.getTopLeft(find.byType(MobileGesturesOverlay));
      // Left side double tap
      await tester.tapAt(origin + const Offset(70, 150));
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(origin + const Offset(70, 150));
      await tester.pump(const Duration(milliseconds: 50));

      expect(leftTaps, 1);
      expect(find.byKey(const Key('seek_indicator_left')), findsOneWidget);
      expect(find.text('-15s'), findsOneWidget);
      expect(tester.getCenter(find.byKey(const Key('seek_indicator_left'))).dx - origin.dx, lessThan(160.0));
      await tester.pump(const Duration(milliseconds: 800));

      // Right side double tap
      await tester.tapAt(origin + const Offset(340, 150));
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(origin + const Offset(340, 150));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rightTaps, 1);
      expect(find.byKey(const Key('seek_indicator_right')), findsOneWidget);
      expect(find.text('+15s'), findsOneWidget);
      expect(tester.getCenter(find.byKey(const Key('seek_indicator_right'))).dx - origin.dx, greaterThan(240.0));
      await tester.pump(const Duration(milliseconds: 800));

      // Center double tap -> no indicator at center
      await tester.tapAt(origin + const Offset(200, 150));
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(origin + const Offset(200, 150));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('seek_indicator_left')), findsNothing);
      expect(find.byKey(const Key('seek_indicator_right')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VolumeHudOverlay shows expanded 34px pill and thins to 10px on continuous press or drag', (WidgetTester tester) async {
      final volSvc = VolumeControlService();
      addTearDown(volSvc.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<VolumeControlService>.value(
          value: volSvc,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            builder: (context, child) => VolumeHudOverlay(
              child: child ?? const SizedBox.shrink(),
            ),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );

      volSvc.handleHardwareVolumeKey(volume: 0.75, delta: 1, repeatCount: 0);
      await tester.pumpAndSettle();
      expect(volSvc.isVisible, isTrue);
      expect(volSvc.isCondensed, isFalse);
      expect(tester.getSize(find.byKey(const Key('volume_hud_pill'))).width, closeTo(34.0, 0.5));

      volSvc.handleHardwareVolumeKey(volume: 0.85, delta: 1, repeatCount: 2);
      await tester.pumpAndSettle();
      expect(volSvc.isCondensed, isTrue);
      expect(tester.getSize(find.byKey(const Key('volume_hud_pill'))).width, closeTo(10.0, 0.5));

      volSvc.beginDrag();
      volSvc.updateDragDelta(-0.25);
      await tester.pumpAndSettle();
      expect(volSvc.volume, closeTo(0.60, 0.02));
      expect(volSvc.isCondensed, isTrue);
      expect(tester.getSize(find.byKey(const Key('volume_hud_pill'))).width, closeTo(10.0, 0.5));

      volSvc.endDrag();
      await tester.pump(const Duration(seconds: 2));
      expect(volSvc.isVisible, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProgressiveBlurScrollRegion mounts VariableBlur when enabled and solid scrim when disabled', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: ProgressiveBlurScrollRegion(
                    topExtent: 88.0,
                    sigma: 20.0,
                    enabled: true,
                    child: ListView(
                      children: const [
                        SizedBox(height: 100),
                        Text('Frosted Child Visible'),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ProgressiveBlurScrollRegion(
                    topExtent: 88.0,
                    sigma: 20.0,
                    enabled: false,
                    child: ListView(
                      children: const [
                        SizedBox(height: 100),
                        Text('Matte Child Visible'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Frosted Child Visible'), findsOneWidget);
      expect(find.text('Matte Child Visible'), findsOneWidget);
      expect(find.byType(VariableBlur), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Skeletonizer content loaders render without overflow on narrow mobile screens', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: ListView(
              children: const [
                HomeFeedSkeleton(isMobile: true),
                SizedBox(height: 360, child: ExploreGridSkeleton(crossAxisCount: 2)),
                HistoryListSkeleton(isMobile: true),
                EpisodeListSkeleton(count: 3),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(AppSkeletonizer), findsWidgets);
      expect(find.byWidgetPredicate((w) => w is Skeletonizer), findsWidgets);
      expect(find.byWidgetPredicate((w) => w is Bone), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    test('SettingsService persists Solid, Frosted, and Liquid Glass UI styles', () async {
      SharedPreferences.setMockInitialValues({});
      final s1 = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(s1.surfaceStyle, UiSurfaceStyle.frosted);

      await s1.setSurfaceStyle(UiSurfaceStyle.liquidGlass);
      expect(s1.surfaceStyle, UiSurfaceStyle.liquidGlass);
      expect(s1.isLiquidGlassEngine, isTrue);

      await s1.setSurfaceStyle(UiSurfaceStyle.solid);
      expect(s1.surfaceStyle, UiSurfaceStyle.solid);
      expect(s1.liquidGlass, isFalse);

      final s2 = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(s2.surfaceStyle, UiSurfaceStyle.solid);
    });

    testWidgets('ExploreScreen renders Asian filter pill without overflow or exceptions', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const ExploreScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('All'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(-180, 0));
      await tester.pump();
      expect(find.text('Asian'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VolumeHudOverlay unmounts BackdropFilter when hidden', (WidgetTester tester) async {
      final volSvc = VolumeControlService();
      addTearDown(volSvc.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<VolumeControlService>.value(
          value: volSvc,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            builder: (context, child) => VolumeHudOverlay(
              child: child ?? const SizedBox.shrink(),
            ),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );

      // Zero BackdropFilters when idle
      expect(find.byType(BackdropFilter), findsNothing);

      volSvc.handleHardwareVolumeKey(volume: 0.5, delta: 1, repeatCount: 0);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(volSvc.isVisible, isFalse);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProfileNameModal renders cleanly at 360px width without RenderFlex overflow', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      await LocalStoreService().init();
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ChangeNotifierProvider<LocalStoreService>.value(
          value: LocalStoreService(),
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(
              body: ProfileNameModal(isFirstBoot: true),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Welcome to JakiFlix'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MainNavigationShell renders HomeScreen visibly with non-zero viewport, JakiFlix header, and zero overflow', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({'custom_username': 'Tester'});
      await LocalStoreService().init();
      SplashLoadingScreen.introCompleted.value = true;
      addTearDown(() => SplashLoadingScreen.introCompleted.value = false);

      final volSvc = VolumeControlService();
      addTearDown(volSvc.dispose);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LocalStoreService>.value(value: LocalStoreService()),
            ChangeNotifierProvider<AuthService>.value(value: AuthService()),
            ChangeNotifierProvider<P2PMeshService>.value(value: P2PMeshService()),
            ChangeNotifierProvider<RoomService>.value(value: RoomService()),
            ChangeNotifierProvider<PlaybackService>.value(value: PlaybackService()),
            ChangeNotifierProvider<SettingsService>.value(value: SettingsService()),
            ChangeNotifierProvider<DownloadService>.value(value: DownloadService()),
            ChangeNotifierProvider<VolumeControlService>.value(value: volSvc),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const MainNavigationShell(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final homeViewportFinder = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byType(Viewport),
      );
      expect(homeViewportFinder, findsOneWidget);
      final viewportRo = tester.renderObject<RenderViewport>(homeViewportFinder);
      expect(viewportRo.size.height, greaterThan(400.0));
      expect(find.text('Discover Categories'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'JakiFlix'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    test('SettingsService persists, clamps, and resets Liquid Glass optical tuning', () async {
      SharedPreferences.setMockInitialValues({});
      final s1 = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));

      expect(s1.liquidGlassBlur, closeTo(2.2, 0.001));
      expect(s1.liquidGlassDepth, closeTo(1.26, 0.001));
      expect(s1.liquidGlassDispersion, closeTo(2.4, 0.001));
      expect(s1.liquidGlassMagnification, closeTo(1.04, 0.001));

      await s1.setLiquidGlassBlur(25.0);
      await s1.setLiquidGlassDepth(2.5);
      await s1.setLiquidGlassDispersion(-2.0);
      await s1.setLiquidGlassMagnification(1.9);

      expect(s1.liquidGlassBlur, 10.0);
      expect(s1.liquidGlassDepth, 1.5);
      expect(s1.liquidGlassDispersion, 0.0);
      expect(s1.liquidGlassMagnification, 1.15);

      final s2 = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(s2.liquidGlassBlur, 10.0);
      expect(s2.liquidGlassDepth, 1.5);
      expect(s2.liquidGlassDispersion, 0.0);
      expect(s2.liquidGlassMagnification, 1.15);

      await s2.resetLiquidGlassDefaults();
      expect(s2.liquidGlassBlur, closeTo(2.2, 0.001));
      expect(s2.liquidGlassDepth, closeTo(1.26, 0.001));
      expect(s2.liquidGlassDispersion, closeTo(2.4, 0.001));
      expect(s2.liquidGlassMagnification, closeTo(1.04, 0.001));

      final s3 = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(s3.liquidGlassBlur, closeTo(2.2, 0.001));
      expect(s3.liquidGlassDepth, closeTo(1.26, 0.001));
    });

    testWidgets('PlaybackSettingsScreen and SubtitleAdjustmentControls use CupertinoSlider with zero Material Sliders', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.frosted);
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const PlaybackSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoSlider), findsAtLeastNWidgets(4));
      expect(find.byType(Slider), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SubtitleAdjustmentControls(settings: settings),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoSlider), findsNWidgets(4));
      expect(find.byType(Slider), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppleGroupedContainer is borderless in Liquid Glass and bordered in Solid mode', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_ui_surface_style': UiSurfaceStyle.liquidGlass.storageValue,
      });
      final glassSettings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.liquidGlass);
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: glassSettings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(
              body: AppleGroupedContainer(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Glass Grouped Section'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final glassContainer = tester.widget<Container>(
        find.descendant(
          of: find.byType(AppleGroupedContainer),
          matching: find.byType(Container),
        ).first,
      );
      final glassBox = glassContainer.decoration! as BoxDecoration;
      expect(glassBox.border, isNull);

      SharedPreferences.setMockInitialValues({
        'settings_ui_surface_style': UiSurfaceStyle.solid.storageValue,
      });
      final solidSettings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.solid);
      await solidSettings.setSurfaceStyle(UiSurfaceStyle.solid);
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: solidSettings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(
              body: AppleGroupedContainer(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Solid Grouped Section'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final solidContainer = tester.widget<Container>(
        find.descendant(
          of: find.byType(AppleGroupedContainer),
          matching: find.byType(Container),
        ).first,
      );
      final solidBox = solidContainer.decoration! as BoxDecoration;
      expect(solidBox.border, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TopRightThemeCircleClipper expands from top-right corner across full diagonal', (WidgetTester tester) async {
      const clipper = TopRightThemeCircleClipper();
      const size = Size(400, 800);
      final clipZero = clipper.getClip(size, null, 0.0);
      expect(clipZero.getBounds().isEmpty, isTrue);

      final clipMid = clipper.getClip(size, null, 0.5);
      final midBounds = clipMid.getBounds();
      expect(midBounds.center.dx, closeTo(size.width, 0.5));
      expect(midBounds.center.dy, closeTo(0.0, 0.5));

      final clipFull = clipper.getClip(size, null, 1.0);
      final fullBounds = clipFull.getBounds();
      final diag = math.sqrt(size.width * size.width + size.height * size.height);
      expect(fullBounds.width / 2.0, greaterThanOrEqualTo(diag - 0.5));
      expect(clipFull.contains(Offset(0.0, size.height)), isTrue);

      Brightness? activeBrightness;
      await tester.pumpWidget(
        ThemeProvider(
          initTheme: AppTheme.darkTheme(),
          duration: const Duration(milliseconds: 250),
          builder: (context, activeTheme) {
            return MaterialApp(
              theme: activeTheme,
              builder: (ctx, child) => ThemeSwitchingArea(
                child: child ?? const SizedBox.shrink(),
              ),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) {
                    activeBrightness = Theme.of(ctx).brightness;
                    return ThemeSwitcher.withTheme(
                      clipper: const TopRightThemeCircleClipper(),
                      builder: (switchCtx, switcher, theme) => ElevatedButton(
                        onPressed: () {
                          final nextDark = theme.brightness != Brightness.dark;
                          switcher.changeTheme(
                            theme: nextDark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
                            isReversed: !nextDark,
                          );
                        },
                        child: const Text('Toggle TopRight Theme'),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      );

      expect(activeBrightness, Brightness.dark);
      await tester.tap(find.text('Toggle TopRight Theme'));
      await tester.pumpAndSettle();
      expect(activeBrightness, Brightness.light);
      expect(tester.takeException(), isNull);
    });

    testWidgets('FloatingNavBar switches tabs with bounce across Solid, Frosted, and Liquid Glass', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      for (final mode in UiSurfaceStyle.values) {
        SharedPreferences.setMockInitialValues({
          'settings_ui_surface_style': mode.storageValue,
        });
        final settings = SettingsService(initialSurfaceStyle: mode);
        int selected = 0;

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settings,
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              home: StatefulBuilder(
                builder: (context, setState) => Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: FloatingNavBar(
                      currentIndex: selected,
                      onTap: (idx) => setState(() => selected = idx),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Explore').last, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 120));
        expect(selected, 1);

        await tester.tap(find.text('History').last, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 220));
        expect(selected, 2);

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('SplashLoadingScreen keeps home child single-mounted and finishes 1700ms intro', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      int initCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: SplashLoadingScreen(
            homeOverride: _SplashSingleMountProbe(
              onInit: () => initCount++,
            ),
          ),
        ),
      );

      expect(initCount, 1);
      expect(SplashLoadingScreen.introCompleted.value, isFalse);

      // Advance cleanly past soft boot wait + 1700ms splash timeline
      for (int i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }

      expect(initCount, 1);
      expect(find.text('Single Mount OK'), findsOneWidget);
      expect(SplashLoadingScreen.introCompleted.value, isTrue);
      expect(tester.takeException(), isNull);
    });

    test('DetachedPlayerPayload JSON roundtrip serialization preserves playback state', () {
      const payload = DetachedPlayerPayload(
        ipcPort: 54321,
        streamUrl: 'https://cdn.example.com/master.m3u8',
        headers: {'Referer': 'https://example.com'},
        title: 'Inception',
        subtitle: '2010',
        positionMs: 124500,
        isPlaying: true,
        volume: 0.85,
        speed: 1.25,
        subtitleUrl: 'https://cdn.example.com/en.vtt',
        mediaId: 'tmdb-movie-27205',
      );
      final restored = DetachedPlayerPayload.fromJson(payload.toJson());
      expect(restored.ipcPort, 54321);
      expect(restored.streamUrl, payload.streamUrl);
      expect(restored.headers['Referer'], 'https://example.com');
      expect(restored.title, 'Inception');
      expect(restored.positionMs, 124500);
      expect(restored.isPlaying, isTrue);
      expect(restored.volume, closeTo(0.85, 0.001));
      expect(restored.speed, closeTo(1.25, 0.001));
      expect(restored.subtitleUrl, payload.subtitleUrl);
      expect(restored.mediaId, 'tmdb-movie-27205');
    });

    testWidgets('ProgressiveBlurScrollRegion preserves ListView scroll offset when surface style changes', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_ui_surface_style': UiSurfaceStyle.liquidGlass.storageValue,
      });
      final settings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.liquidGlass);
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: ProgressiveBlurScrollRegion(
                topExtent: 88.0,
                sigma: 18.0,
                child: ListView.builder(
                  controller: scrollCtrl,
                  itemCount: 40,
                  itemBuilder: (_, idx) => SizedBox(
                    height: 60,
                    child: Text('Row $idx'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      scrollCtrl.jumpTo(420.0);
      await tester.pump();
      expect(scrollCtrl.offset, closeTo(420.0, 1.0));

      await settings.setSurfaceStyle(UiSurfaceStyle.solid);
      await tester.pump();
      expect(scrollCtrl.offset, closeTo(420.0, 1.0));

      await settings.setSurfaceStyle(UiSurfaceStyle.frosted);
      await tester.pump();
      expect(scrollCtrl.offset, closeTo(420.0, 1.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppleSlider uses LiquidGlassSlider in Liquid Glass mode and CupertinoSlider in Solid', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_ui_surface_style': UiSurfaceStyle.liquidGlass.storageValue,
      });
      final glassSettings = SettingsService(initialSurfaceStyle: UiSurfaceStyle.liquidGlass);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: glassSettings,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: AppleSlider(
                  value: 5.0,
                  min: 0.0,
                  max: 10.0,
                  divisions: 10,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LiquidGlassSlider), findsOneWidget);
      expect(find.byType(Slider), findsNothing);

      SharedPreferences.setMockInitialValues({
        'settings_ui_surface_style': UiSurfaceStyle.solid.storageValue,
      });
      await glassSettings.setSurfaceStyle(UiSurfaceStyle.solid);
      await tester.pump();
      expect(find.byType(CupertinoSlider), findsOneWidget);
      expect(find.byType(LiquidGlassSlider), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BackToTopGlassButton unmounts lens when hidden and triggers scroll callback when tapped', (WidgetTester tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Stack(
              children: [
                BackToTopGlassButton(
                  visible: false,
                  onPressed: () => tapped = true,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Stack(
              children: [
                BackToTopGlassButton(
                  visible: true,
                  onPressed: () => tapped = true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ExploreScreen floats Search bar outside ProgressiveBlurScrollRegion with logical Search button', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const ExploreScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Search'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
      final searchInsideBlur = find.descendant(
        of: find.byType(ProgressiveBlurScrollRegion),
        matching: find.byType(TextField),
      );
      expect(searchInsideBlur, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MediaOverviewModal displays age rating badge and dismisses cleanly via barrierDismissible', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final item = MediaItem(
        id: 'tmdb-movie-999',
        title: 'Mature Test Film',
        type: 'movie',
        poster: '',
        rating: '8.4',
        year: '2026',
        ageRating: '16+',
        quality: '1080p HD',
        overview: 'Preview test overview.',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => MediaOverviewModal.show(ctx, item),
                  child: const Text('Open Preview'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pumpAndSettle();
      expect(find.text('Mature Test Film'), findsOneWidget);
      expect(find.text('16+'), findsOneWidget);

      // Tap outside modal at top-left outside safe modal inset to dismiss
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Mature Test Film'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('buildAgeRatingBadge and ExpandableShelf render mature badge and animated grid expansion', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (buildAgeRatingBadge('16+') case final b?) b,
                Expanded(
                  child: SingleChildScrollView(
                    child: ExpandableShelf(
                      title: 'Popular Movies Now',
                      itemCount: 4,
                      isMobile: true,
                      itemBuilder: (ctx, i) => Container(
                        color: Colors.black26,
                        child: Text('Item $i'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('16+'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(2));
      await tester.tap(find.text('Popular Movies Now'));
      await tester.pumpAndSettle();
      expect(find.text('Item 0'), findsOneWidget);
      expect(find.text('Item 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _SplashSingleMountProbe extends StatefulWidget {
  final VoidCallback onInit;

  const _SplashSingleMountProbe({required this.onInit});

  @override
  State<_SplashSingleMountProbe> createState() => _SplashSingleMountProbeState();
}

class _SplashSingleMountProbeState extends State<_SplashSingleMountProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Single Mount OK')),
    );
  }
}
