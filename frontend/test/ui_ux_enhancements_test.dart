import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/models/media_item.dart';
import 'package:watch2gether/services/auth_service.dart';
import 'package:watch2gether/services/download_service.dart';
import 'package:watch2gether/services/local_store_service.dart';
import 'package:watch2gether/services/p2p_mesh_service.dart';
import 'package:watch2gether/services/playback_service.dart';
import 'package:watch2gether/services/room_service.dart';
import 'package:watch2gether/services/settings_service.dart';
import 'package:watch2gether/services/volume_control_service.dart';
import 'package:watch2gether/ui/components/app_toast.dart';
import 'package:watch2gether/ui/components/apple_controls.dart';
import 'package:watch2gether/ui/components/floating_mini_player.dart';
import 'package:watch2gether/ui/components/liquid_glass.dart';
import 'package:watch2gether/ui/components/floating_nav_bar.dart';
import 'package:watch2gether/ui/components/profile_name_modal.dart';
import 'package:watch2gether/ui/components/theme_reveal_shell.dart';
import 'package:watch2gether/ui/components/volume_hud_overlay.dart';
import 'package:watch2gether/ui/explore/explore_screen.dart';
import 'package:watch2gether/ui/home_screen.dart';
import 'package:watch2gether/ui/main_navigation_shell.dart';
import 'package:watch2gether/ui/media/media_overview_modal.dart';
import 'package:watch2gether/ui/player/desktop_hud.dart';
import 'package:watch2gether/ui/player/mobile_gestures.dart';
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

    testWidgets('LiquidGlassCard optical and matte modes render without errors', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                LiquidGlassCard(
                  borderRadius: 20,
                  forceLiquidGlass: true,
                  child: Text('Glass Card Fast'),
                ),
                SizedBox(height: 12),
                LiquidGlassCard(
                  borderRadius: 20,
                  forceLiquidGlass: true,
                  blurBackdrop: true,
                  child: Text('Glass Floating Overlay'),
                ),
                SizedBox(height: 12),
                LiquidGlassCard(
                  borderRadius: 20,
                  forceLiquidGlass: false,
                  child: Text('Glass Off'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Glass Card Fast'), findsOneWidget);
      expect(find.text('Glass Floating Overlay'), findsOneWidget);
      expect(find.text('Glass Off'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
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
      expect(mobileRects.videoRect.width, 108.0);
      expect(mobileRects.videoRect.top, greaterThan(mobileRects.barRect.top));

      final desktopRects = FloatingMiniPlayer.computeTargetRects(const Size(1280, 720), EdgeInsets.zero);
      expect(desktopRects.isNarrow, isFalse);
      expect(desktopRects.barRect.width, 390.0);
      expect(desktopRects.videoRect.width, 116.0);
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

    testWidgets('CircularThemeRevealShell animates Dark <-> Light live from top-right without blocking UI', (WidgetTester tester) async {
      bool isDark = true;
      int taps = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              theme: AppTheme.darkTheme(),
              builder: (ctx, child) => CircularThemeRevealShell(
                darkMode: isDark,
                child: child ?? const SizedBox.shrink(),
              ),
              home: Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ElevatedButton(
                        onPressed: () => setState(() => isDark = !isDark),
                        child: const Text('Toggle Theme'),
                      ),
                      ElevatedButton(
                        onPressed: () => setState(() => taps++),
                        child: const Text('Live Tap'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('Toggle Theme'));
      await tester.pump(const Duration(milliseconds: 280));
      expect(find.byType(ClipPath), findsWidgets);

      await tester.tap(find.text('Live Tap'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, 1);
      expect(isDark, isFalse);

      await tester.tap(find.text('Toggle Theme'));
      await tester.pumpAndSettle();
      expect(isDark, isTrue);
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

    testWidgets('ProgressiveBlurScrollRegion renders child content visibly in frosted and matte modes', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: ProgressiveBlurScrollRegion(
                    topExtent: 88.0,
                    sigma: 22.0,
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
                    sigma: 22.0,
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
      expect(find.byType(BackdropFilter), findsNWidgets(3));
      expect(tester.takeException(), isNull);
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

      expect(find.text('Welcome to Tomo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MainNavigationShell renders HomeScreen visibly with non-zero viewport, Tomo header, and zero overflow', (WidgetTester tester) async {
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
        find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'Tomo'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
