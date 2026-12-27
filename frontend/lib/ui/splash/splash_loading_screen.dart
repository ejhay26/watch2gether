import 'dart:async';
import 'dart:io'
    show Directory, File, Platform, Process, ProcessStartMode, Socket;
import 'dart:math' as math;
import 'dart:ui' as ui show Gradient;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/api_service.dart';
import '../../services/local_store_service.dart';
import '../../services/p2p_mesh_service.dart';
import '../../services/settings_service.dart';
import '../main_navigation_shell.dart';

/// Cold-start Tomo intro animation: pure black canvas -> obsidian-plum app icon
/// squircle springs in -> upright gradient hollow play mark settles with double-beat
/// magenta ripples (600ms, 850ms) -> zooms past the camera -> reveals [MainNavigationShell].
class SplashLoadingScreen extends StatefulWidget {
  final Widget? homeOverride;

  /// Broadcasts once the cold-start reveal finishes so startup prompts
  /// on [HomeScreen] never overlap the animation.
  static final ValueNotifier<bool> introCompleted = ValueNotifier<bool>(false);

  const SplashLoadingScreen({super.key, this.homeOverride});

  @override
  State<SplashLoadingScreen> createState() => _SplashLoadingScreenState();
}

class _SplashLoadingScreenState extends State<SplashLoadingScreen>
    with SingleTickerProviderStateMixin {
  static const double _totalMs = 1700.0;
  static const double _zoomStart = 1000.0;
  static const double _zoomEnd = 1480.0;
  static const double _revealStart = 1400.0;
  static const double _rippleMs = 600.0;
  static const double _pulseMs = 220.0;
  static const List<double> _beatsMs = [600.0, 850.0];
  static const double _maxStepMs = 34.0;
  static const double _softBootWaitMs = 2400.0;

  final GlobalKey _shellKey = GlobalKey();
  late final Ticker _ticker;
  Duration? _lastTickElapsed;
  double _timelineMs = 0.0;
  double _wallMs = 0.0;
  int _beatsFired = 0;

  bool _bootCompleted = false;
  bool _introFinished = false;

  @override
  void initState() {
    super.initState();
    SplashLoadingScreen.introCompleted.value = false;
    _ticker = createTicker(_onTick);
    final isDesktopColdStart =
        widget.homeOverride == null &&
        !kIsWeb &&
        (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    if (isDesktopColdStart) {
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted && !_introFinished && !_ticker.isActive) {
          _ticker.start();
        }
      });
    } else {
      _ticker.start();
    }
    _startServerSequence();
  }

  void _onTick(Duration elapsed) {
    if (!mounted || _introFinished) return;

    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (prev == null) return;

    final rawStep = (elapsed - prev).inMicroseconds / 1000.0;
    final dt = rawStep.clamp(0.0, _maxStepMs);
    if (dt <= 0) return;

    _wallMs += dt;

    // Hold cleanly before the final camera zoom until local store/companion probe finishes
    // (capped at _softBootWaitMs so slow network never traps cold start).
    final readyForZoom = _bootCompleted || _wallMs >= _softBootWaitMs;
    if (!readyForZoom && _timelineMs >= 960.0) {
      return;
    }

    final nextMs = (_timelineMs + dt).clamp(0.0, _totalMs);

    // Fire haptic ticks on double heartbeat at 600ms & 850ms
    while (_beatsFired < _beatsMs.length && nextMs >= _beatsMs[_beatsFired]) {
      _beatsFired++;
      _triggerBeatHaptic();
    }

    setState(() {
      _timelineMs = nextMs;
      if (_timelineMs >= _totalMs) {
        _introFinished = true;
        SplashLoadingScreen.introCompleted.value = true;
        _ticker.stop();
      }
    });
  }

  void _triggerBeatHaptic() {
    if (kIsWeb) return;
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }

  Future<void> _startServerSequence() async {
    try {
      await LocalStoreService().init();
    } catch (_) {}

    await _ensureCompanionServer();
    await ApiService().autoDetectBaseUrl();

    try {
      P2PMeshService();
    } catch (_) {}

    if (mounted) {
      setState(() => _bootCompleted = true);
    }
  }

  Future<void> _ensureCompanionServer() async {
    if (kIsWeb) return;

    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        8080,
        timeout: const Duration(milliseconds: 200),
      );
      socket.destroy();
      return;
    } catch (_) {}

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final serverName = Platform.isWindows ? 'server.exe' : 'server';
      final candidates = [
        '$exeDir/$serverName',
        '$exeDir/../Resources/$serverName',
        '$exeDir/backend/$serverName',
        '$exeDir/../../backend/bin/$serverName',
      ];
      final writableCwd = Platform.isWindows ? null : Directory.systemTemp.path;
      for (final path in candidates) {
        if (File(path).existsSync()) {
          try {
            await Process.start(
              path,
              const [],
              workingDirectory: writableCwd,
              mode: ProcessStartMode.detached,
            );
            for (int i = 0; i < 12; i++) {
              await Future.delayed(const Duration(milliseconds: 120));
              try {
                final s = await Socket.connect(
                  '127.0.0.1',
                  8080,
                  timeout: const Duration(milliseconds: 180),
                );
                s.destroy();
                return;
              } catch (_) {}
            }
            break;
          } catch (_) {}
        }
      }
    }
  }

  Widget _buildShellOrFallback(BuildContext context) {
    if (widget.homeOverride != null) {
      return widget.homeOverride!;
    }
    try {
      Provider.of<SettingsService>(context, listen: false);
      return const MainNavigationShell();
    } catch (_) {
      return const ColoredBox(color: AppColors.background);
    }
  }

  @override
  void dispose() {
    if (!_introFinished) {
      SplashLoadingScreen.introCompleted.value = true;
    }
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = KeyedSubtree(
      key: _shellKey,
      child: _buildShellOrFallback(context),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        shell,
        if (!_introFinished)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: _timelineMs >= _revealStart,
                child: CustomPaint(
                  painter: _TomoIntroPainter(timelineMs: _timelineMs),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TomoIntroPainter extends CustomPainter {
  final double timelineMs;

  const _TomoIntroPainter({required this.timelineMs});

  static double _phase(double ms, double start, double end) {
    if (end <= start) return ms >= end ? 1.0 : 0.0;
    return ((ms - start) / (end - start)).clamp(0.0, 1.0);
  }

  static double _outCubic(double t) {
    final inv = 1.0 - t;
    return 1.0 - inv * inv * inv;
  }

  static double _inCubic(double t) => t * t * t;

  static double _outBack(double t, [double overshoot = 1.4]) {
    final u = t - 1.0;
    return 1.0 + u * u * ((overshoot + 1.0) * u + overshoot);
  }

  static double _pulse(double localT) {
    if (localT <= 0.0 || localT >= 1.0) return 0.0;
    return math.sin(localT * math.pi);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final cx = size.width / 2.0;
    final cy = size.height / 2.0;
    final center = Offset(cx, cy);
    final shortSide = math.min(size.width, size.height);
    final diagHalf = math.sqrt(cx * cx + cy * cy);

    // Reveal hole cuts out from center outward during 1400..1700ms
    final revealT = _outCubic(
      _phase(
        timelineMs,
        _SplashLoadingScreenState._revealStart,
        _SplashLoadingScreenState._totalMs,
      ),
    );

    if (revealT > 0.0) {
      final holeRadius = diagHalf * 1.05 * revealT;
      final clipPath = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(Rect.fromCircle(center: center, radius: holeRadius));
      canvas.save();
      canvas.clipPath(clipPath);
    }

    // Pure black cold-start backdrop
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000),
    );

    final squircleEnter = _outBack(_phase(timelineMs, 0.0, 450.0));
    final glyphEnter = _outBack(_phase(timelineMs, 100.0, 520.0));
    final zoomT = _inCubic(
      _phase(
        timelineMs,
        _SplashLoadingScreenState._zoomStart,
        _SplashLoadingScreenState._zoomEnd,
      ),
    );

    final baseSquircleSize = (shortSide * 0.28).clamp(88.0, 152.0);

    // 2 beat heart-throb pulse (600ms & 850ms) + concentric RRect ripples
    double squirclePulse = 0.0;
    double glyphPulse = 0.0;
    for (final beatMs in _SplashLoadingScreenState._beatsMs) {
      final pT = _phase(
        timelineMs,
        beatMs,
        beatMs + _SplashLoadingScreenState._pulseMs,
      );
      final pVal = _pulse(pT);
      squirclePulse += pVal * 0.045;
      glyphPulse += pVal * 0.095;

      // Concentric rose-magenta beat ripple expanding outward from squircle
      final rT = _phase(
        timelineMs,
        beatMs,
        beatMs + _SplashLoadingScreenState._rippleMs,
      );
      if (rT > 0.0 && rT < 1.0 && zoomT < 0.35) {
        final eased = _outCubic(rT);
        final rippleSize = baseSquircleSize * (1.0 + eased * 1.15);
        final rippleAlpha = ((1.0 - eased) * 0.48 * (1.0 - zoomT * 2.5)).clamp(
          0.0,
          1.0,
        );
        if (rippleAlpha > 0.0) {
          final rippleRRect = RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center,
              width: rippleSize,
              height: rippleSize,
            ),
            Radius.circular(rippleSize * 0.24),
          );
          canvas.drawRRect(
            rippleRRect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = (2.2 * (1.0 - eased)).clamp(0.6, 2.2)
              ..color = const Color(0xFFD94B7F).withValues(alpha: rippleAlpha),
          );
        }
      }
    }

    // Obsidian-plum app icon squircle matching launcher icon (fades under engulfing zoom)
    final squircleSize =
        baseSquircleSize *
        math.max(0.0, squircleEnter) *
        (1.0 + squirclePulse) *
        (1.0 + zoomT * 0.55);
    final squircleFade = zoomT > 0.7
        ? ((1.0 - zoomT) / 0.3).clamp(0.0, 1.0)
        : 1.0;

    if (squircleSize > 1.0 && squircleFade > 0.01) {
      final squircleRect = Rect.fromCenter(
        center: center,
        width: squircleSize,
        height: squircleSize,
      );
      final squircleRRect = RRect.fromRectAndRadius(
        squircleRect,
        Radius.circular(squircleSize * 0.24),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center,
            width: squircleSize + 14.0,
            height: squircleSize + 14.0,
          ),
          Radius.circular((squircleSize + 14.0) * 0.24),
        ),
        Paint()
          ..color = const Color(
            0xFF6B0032,
          ).withValues(alpha: 0.34 * squircleFade * (1.0 - zoomT))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18.0),
      );
      canvas.drawRRect(
        squircleRRect,
        Paint()
          ..color = const Color(0xFF0E0509).withValues(alpha: squircleFade),
      );
      canvas.drawRRect(
        squircleRRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(
            0xFF9E104E,
          ).withValues(alpha: 0.52 * squircleFade),
      );
    }

    // Upright hollow play mark matching icon gradient (#A3124F -> #6B0032)
    final zoomTarget = math.max(17.5, diagHalf / (baseSquircleSize * 0.14));
    final glyphScale =
        math.max(0.0, glyphEnter) *
        (1.0 + glyphPulse) *
        (1.0 + zoomTarget * zoomT);
    final enterAngleDeg =
        -18.0 * (1.0 - _outCubic(_phase(timelineMs, 100.0, 520.0)));
    final zoomAngleDeg = 18.0 * zoomT;
    final totalAngleRad = (enterAngleDeg + zoomAngleDeg) * math.pi / 180.0;

    if (glyphScale > 0.01) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(totalAngleRad);
      canvas.scale(glyphScale);

      final emblemHalf = baseSquircleSize * 0.44;
      final playPath = _buildWatchPlayMonogram(emblemHalf);
      final gradShader = ui.Gradient.linear(
        Offset(-emblemHalf, -emblemHalf),
        Offset(emblemHalf, emblemHalf),
        const [Color(0xFFA3124F), Color(0xFF6B0032)],
      );
      canvas.drawPath(
        playPath,
        Paint()
          ..shader = gradShader
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );

      canvas.restore();
    }

    if (revealT > 0.0) {
      canvas.restore();
    }
  }

  /// Hollow rounded play-triangle matching the Tomo brand mark (watch2gether-mark-app-icon.svg).
  static Path _buildWatchPlayMonogram(double r) {
    final scale = (r * 2.0) / 256.0;
    final path = Path()..fillType = PathFillType.evenOdd;

    double sx(double x) => (x - 128.0) * scale;
    double sy(double y) => (y - 129.8) * scale;

    // Outer rounded play triangle
    path.moveTo(sx(48), sy(64));
    path.cubicTo(sx(48), sy(46.3), sx(67.2), sy(35.3), sx(82.5), sy(44.1));
    path.lineTo(sx(196.5), sy(109.9));
    path.cubicTo(
      sx(211.8),
      sy(118.7),
      sx(211.8),
      sy(140.9),
      sx(196.5),
      sy(149.7),
    );
    path.lineTo(sx(82.5), sy(215.5));
    path.cubicTo(sx(67.2), sy(224.3), sx(48), sy(213.3), sx(48), sy(195.6));
    path.close();

    // Inner hollow cutout triangle
    path.moveTo(sx(88), sy(80));
    path.cubicTo(sx(88), sy(74.2), sx(94.3), sy(70.6), sx(99.3), sy(73.5));
    path.lineTo(sx(168.6), sy(113.5));
    path.cubicTo(
      sx(173.6),
      sy(116.4),
      sx(173.6),
      sy(123.6),
      sx(168.6),
      sy(126.5),
    );
    path.lineTo(sx(99.3), sy(166.5));
    path.cubicTo(sx(94.3), sy(169.4), sx(88), sy(165.8), sx(88), sy(160));
    path.close();

    return path;
  }

  @override
  bool shouldRepaint(covariant _TomoIntroPainter oldDelegate) {
    return oldDelegate.timelineMs != timelineMs;
  }
}
