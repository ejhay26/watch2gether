import 'dart:io';
import 'package:animated_theme_switcher/animated_theme_switcher.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:variable_blur/variable_blur.dart';
import 'package:window_manager/window_manager.dart';

import 'constants/theme.dart';
import 'models/settings_model.dart';
import 'services/auth_service.dart';
import 'services/detached_player_service.dart';
import 'services/download_service.dart';
import 'services/local_store_service.dart';
import 'services/p2p_mesh_service.dart';
import 'services/room_service.dart';
import 'services/playback_service.dart';
import 'services/settings_service.dart';
import 'services/volume_control_service.dart';
import 'ui/components/apple_controls.dart';
import 'ui/components/volume_hud_overlay.dart';
import 'ui/player/detached_player_window.dart';
import 'ui/splash/splash_loading_screen.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final detachedPath = DetachedPlayerService.resolveStartupPayloadPath(args);
  if (detachedPath != null) {
    final payload = DetachedPlayerService.readPayloadFile(detachedPath);
    if (payload != null) {
      await windowManager.ensureInitialized();
      windowManager.waitUntilReadyToShow(
        WindowOptions(
          size: const Size(480, 270),
          minimumSize: const Size(320, 180),
          alwaysOnTop: payload.alwaysOnTop,
          backgroundColor: Colors.black,
          titleBarStyle: TitleBarStyle.hidden,
          title: 'JakiFlix Player',
        ),
        () async {
          await windowManager.setAlwaysOnTop(payload.alwaysOnTop);
          await windowManager.setAlignment(Alignment.bottomRight);
          try {
            final pos = await windowManager.getPosition();
            await windowManager.setPosition(
              Offset(
                pos.dx > 24 ? pos.dx - 24 : pos.dx,
                pos.dy > 48 ? pos.dy - 48 : pos.dy,
              ),
            );
          } catch (_) {}
          await windowManager.show();
          await windowManager.focus();
        },
      );
      runApp(DetachedPlayerApp(payload: payload, payloadPath: detachedPath));
      return;
    }
  }

  await LocalStoreService().init();

  bool initialDarkMode = true;
  UiSurfaceStyle initialSurfaceStyle = UiSurfaceStyle.frosted;
  double? initialLgBlur;
  double? initialLgDepth;
  double? initialLgDispersion;
  double? initialLgMagnification;
  try {
    final prefs = await SharedPreferences.getInstance();
    initialDarkMode = prefs.getBool('settings_dark_mode') ?? true;
    final legacyGlass = prefs.getBool('settings_liquid_glass') ?? true;
    initialSurfaceStyle = UiSurfaceStyle.fromStorage(
      prefs.getString('settings_ui_surface_style'),
      fallbackGlass: legacyGlass,
    );
    initialLgBlur = prefs.getDouble('settings_lg_blur');
    initialLgDepth = prefs.getDouble('settings_lg_depth');
    initialLgDispersion = prefs.getDouble('settings_lg_dispersion');
    initialLgMagnification = prefs.getDouble('settings_lg_magnification');
  } catch (_) {}

  try {
    await VariableBlur.precacheShaders();
  } catch (_) {}
  try {
    await LiquidGlassShaders.ensureLoaded();
  } catch (_) {}

  // Configure liquid_glass_easy for fast single-pass GPU shader blur & shape caching.
  // Keeping shaderBlurDispersion off cuts texture reads 3x per blur tap on mobile GPUs.
  LiquidGlassConfiguration.blurMethod = LiquidGlassBlurMethod.shader;
  LiquidGlassConfiguration.batchBlurMethod = LiquidGlassBlurMethod.shader;
  LiquidGlassConfiguration.batchMode = LiquidGlassBatchMode.singlePass;
  LiquidGlassConfiguration.shapeCache = true;
  LiquidGlassConfiguration.shaderBlurDispersion = false;
  LiquidGlassConfiguration.batchShaderBlurDispersion = false;

  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    await windowManager.ensureInitialized();
    windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: Size(1280, 720),
        minimumSize: Size(800, 500),
        center: true,
        backgroundColor: Colors.black,
        title: 'JakiFlix',
      ),
      () async {
        await windowManager.show();
        // Windows blocks background apps from taking the foreground; a short always-on-top
        // pulse brings the window in front of Explorer and other apps on launch.
        await windowManager.setAlwaysOnTop(true);
        await windowManager.focus();
        await Future.delayed(const Duration(milliseconds: 350));
        await windowManager.setAlwaysOnTop(false);
        await windowManager.focus();
      },
    );
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LocalStoreService()),
        ChangeNotifierProvider(create: (_) => AuthService()),
        ChangeNotifierProvider(create: (_) => P2PMeshService()),
        ChangeNotifierProvider(create: (_) => RoomService()),
        ChangeNotifierProvider(create: (_) => PlaybackService()),
        ChangeNotifierProvider(
          create: (_) => SettingsService(
            initialDarkMode: initialDarkMode,
            initialSurfaceStyle: initialSurfaceStyle,
            initialLiquidGlassBlur: initialLgBlur,
            initialLiquidGlassDepth: initialLgDepth,
            initialLiquidGlassDispersion: initialLgDispersion,
            initialLiquidGlassMagnification: initialLgMagnification,
          ),
        ),
        ChangeNotifierProvider(create: (_) => DownloadService()),
        ChangeNotifierProvider(create: (_) => VolumeControlService()),
      ],
      child: Watch2GetherApp(initialDarkMode: initialDarkMode),
    ),
  );
}

class Watch2GetherApp extends StatelessWidget {
  final bool initialDarkMode;

  const Watch2GetherApp({super.key, this.initialDarkMode = true});

  @override
  Widget build(BuildContext context) {
    final initTheme = initialDarkMode
        ? AppTheme.darkTheme()
        : AppTheme.lightTheme();
    return ThemeProvider(
      initTheme: initTheme,
      duration: const Duration(milliseconds: 560),
      builder: (context, activeTheme) {
        final overlayStyle = activeTheme.brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark;
        return MaterialApp(
          title: 'JakiFlix',
          debugShowCheckedModeBanner: false,
          theme: activeTheme,
          themeMode: activeTheme.brightness == Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light,
          scrollBehavior: const AppleScrollBehavior(),
          builder: (context, child) {
            final appChild = child ?? const SizedBox.shrink();
            final useMobileVolumeHud =
                !kIsWeb && (Platform.isAndroid || Platform.isIOS);
            final playback = context.watch<PlaybackService>();
            final pipCtrl =
                (!kIsWeb && Platform.isAndroid && playback.isInAndroidPip)
                ? playback.effectivePipController
                : null;
            final layeredApp = pipCtrl == null
                ? appChild
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      appChild,
                      // Always sits above modals, preview dialogs, and sheets when entering Android PiP
                      Positioned.fill(
                        child: ColoredBox(
                          color: Colors.black,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Center(
                                child: Video(
                                  controller: pipCtrl,
                                  controls: NoVideoControls,
                                  fit: BoxFit.contain,
                                ),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: StreamBuilder<Duration>(
                                  stream: pipCtrl.player.stream.position,
                                  initialData: pipCtrl.player.state.position,
                                  builder: (context, posSnap) {
                                    final durMs = pipCtrl
                                        .player
                                        .state
                                        .duration
                                        .inMilliseconds;
                                    if (durMs <= 0) {
                                      return const SizedBox.shrink();
                                    }
                                    final posMs =
                                        (posSnap.data ??
                                                pipCtrl.player.state.position)
                                            .inMilliseconds;
                                    final bufMs = pipCtrl
                                        .player
                                        .state
                                        .buffer
                                        .inMilliseconds;
                                    final played = (posMs / durMs).clamp(
                                      0.0,
                                      1.0,
                                    );
                                    final buffered = (bufMs / durMs).clamp(
                                      0.0,
                                      1.0,
                                    );
                                    return SizedBox(
                                      height: 2.5,
                                      child: LayoutBuilder(
                                        builder: (context, constraints) {
                                          final w = constraints.maxWidth;
                                          return Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              const ColoredBox(
                                                color: Color(0x33FFFFFF),
                                              ),
                                              Align(
                                                alignment: Alignment.centerLeft,
                                                child: SizedBox(
                                                  width: w * buffered,
                                                  height: 2.5,
                                                  child: const ColoredBox(
                                                    color: Color(0x55FFFFFF),
                                                  ),
                                                ),
                                              ),
                                              Align(
                                                alignment: Alignment.centerLeft,
                                                child: SizedBox(
                                                  width: w * played,
                                                  height: 2.5,
                                                  child: const ColoredBox(
                                                    color:
                                                        AppColors.accentBright,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
            return ThemeSwitchingArea(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayStyle,
                child: useMobileVolumeHud
                    ? VolumeHudOverlay(child: layeredApp)
                    : layeredApp,
              ),
            );
          },
          home: const SplashLoadingScreen(),
        );
      },
    );
  }
}
