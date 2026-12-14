import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'constants/theme.dart';
import 'services/auth_service.dart';
import 'services/download_service.dart';
import 'services/local_store_service.dart';
import 'services/p2p_mesh_service.dart';
import 'services/room_service.dart';
import 'services/playback_service.dart';
import 'services/settings_service.dart';
import 'ui/components/apple_controls.dart';
import 'ui/splash/splash_loading_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await LocalStoreService().init();

  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
  }

  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    await windowManager.ensureInitialized();
    windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: Size(1280, 720),
        minimumSize: Size(800, 500),
        center: true,
        backgroundColor: Colors.black,
        title: 'Tomo',
      ),
      () async {
        await windowManager.show();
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
        ChangeNotifierProvider(create: (_) => SettingsService()),
        ChangeNotifierProvider(create: (_) => DownloadService()),
      ],
      child: const Watch2GetherApp(),
    ),
  );
}

class Watch2GetherApp extends StatelessWidget {
  const Watch2GetherApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tomo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      scrollBehavior: const AppleScrollBehavior(),
      home: const SplashLoadingScreen(),
    );
  }
}
