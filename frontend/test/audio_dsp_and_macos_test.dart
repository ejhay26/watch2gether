import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/models/settings_model.dart';
import 'package:watch2gether/services/detached_player_service.dart';
import 'package:watch2gether/services/settings_service.dart';
import 'package:watch2gether/ui/components/audio_equalizer_controls.dart';
import 'package:watch2gether/ui/components/liquid_glass.dart';
import 'package:watch2gether/utils/audio_dsp.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AudioDsp & Equalizer Filter Builder', () {
    test('neutral settings produce empty mpv audio filter', () {
      expect(AudioDsp.buildMpvAudioFilter(), isEmpty);
    });

    test('volume boost and tone controls build valid lavfi chain', () {
      final filter = AudioDsp.buildMpvAudioFilter(
        volumeBoostPercent: 180,
        bassGainDb: 4.5,
        midGainDb: -2.0,
        trebleGainDb: 3.0,
      );
      expect(filter, startsWith('lavfi=['));
      expect(filter, contains('bass=g=4.5:f=100:w=0.6'));
      expect(filter, contains('equalizer=f=1000:t=q:w=1.0:g=-2.0'));
      expect(filter, contains('treble=g=3.0:f=6000:w=0.6'));
      expect(filter, contains('volume=1.80,alimiter=limit=0.95'));
    });

    test('10-band and 15-band EQ resampling and presets preserve band counts', () {
      final bass15 = AudioDsp.presetBandsFor('Bass Boost', 15);
      expect(bass15.length, 15);
      expect(bass15.first, greaterThan(0));

      final backTo10 = AudioDsp.resampleEqBands(bass15, 10);
      expect(backTo10.length, 10);

      final filter15 = AudioDsp.buildMpvAudioFilter(
        eqEnabled: true,
        eqBandCount: 15,
        eqBandGains: bass15,
      );
      expect(filter15, contains('equalizer=f=25:t=q:w=2.2:g='));
      expect(filter15, contains('equalizer=f=630:'));
    });

    test('surround modes build expected spatial filters', () {
      final cinema = AudioDsp.buildMpvAudioFilter(surroundMode: 'cinema', surroundStrength: 0.7);
      expect(cinema, contains('extrastereo=m='));
      expect(cinema, contains('aecho='));

      final headphone = AudioDsp.buildMpvAudioFilter(surroundMode: 'headphone', surroundStrength: 0.8);
      expect(headphone, contains('stereowiden='));

      final off = AudioDsp.buildMpvAudioFilter(surroundMode: 'off', surroundStrength: 0.9);
      expect(off, isEmpty);
    });

    test('effectiveMpvVolume scales boosted levels cleanly without libmpv filter dependency', () {
      expect(AudioDsp.effectiveMpvVolume(baseVolume: 1.0, volumeBoostPercent: 100), 100.0);
      expect(AudioDsp.effectiveMpvVolume(baseVolume: 1.0, volumeBoostPercent: 200), 200.0);
      expect(AudioDsp.effectiveMpvVolume(baseVolume: 0.5, volumeBoostPercent: 250), 125.0);
      expect(AudioDsp.effectiveMpvVolume(baseVolume: 0.0, volumeBoostPercent: 250), 0.0);
    });

    test('buildSafeMpvAudioFilter stays empty on Windows, macOS, and Android', () {
      final safe = AudioDsp.buildSafeMpvAudioFilter(
        volumeBoostPercent: 220,
        eqEnabled: true,
        eqBandCount: 10,
        eqBandGains: AudioDsp.presetBandsFor('Cinema', 10),
        bassGainDb: 6.0,
        midGainDb: 2.0,
        trebleGainDb: 4.0,
        surroundMode: 'cinema',
      );
      if (AudioDsp.supportsFullLavfiAudioFilters) {
        expect(safe, isNotEmpty);
      } else {
        expect(safe, isEmpty);
      }
    });

    test('computeAndroidHardwareBandLevels maps 10/15-band EQ and tone controls within hardware limits', () {
      final levels = AudioDsp.computeAndroidHardwareBandLevels(
        bandCenterFreqsHz: const [60, 230, 910, 3600, 14000],
        minLevelMb: -1500,
        maxLevelMb: 1500,
        eqEnabled: true,
        eqBandCount: 10,
        eqBandGains: const [6.0, 4.0, 2.0, 0.0, 0.0, 1.0, 2.0, 3.0, 4.0, 5.0],
        bassGainDb: 4.0,
        midGainDb: -1.0,
        trebleGainDb: 3.0,
      );
      expect(levels.length, 5);
      expect(levels.first, greaterThan(500));
      expect(levels.last, greaterThan(500));
      for (final lvl in levels) {
        expect(lvl, inInclusiveRange(-1500, 1500));
      }
    });
  });

  group('SettingsService Audio DSP & Mini-Player Top Pin', () {
    test('updates and clamps audio DSP and alwaysOnTopMiniPlayer settings', () async {
      final svc = SettingsService();
      await Future<void>.delayed(Duration.zero);

      expect(svc.alwaysOnTopMiniPlayer, isTrue);
      await svc.setAlwaysOnTopMiniPlayer(false);
      expect(svc.alwaysOnTopMiniPlayer, isFalse);

      await svc.setVolumeBoostPercent(310);
      expect(svc.volumeBoostPercent, 250);

      await svc.setEqBandCount(15);
      expect(svc.eqBandCount, 15);
      expect(svc.eqBandGains.length, 15);

      await svc.applyEqPreset('Cinema');
      expect(svc.eqEnabled, isTrue);
      expect(svc.eqPreset, 'Cinema');

      await svc.setEqBandGain(0, 8.0);
      expect(svc.eqPreset, 'Custom');
      expect(svc.eqBandGains[0], 8.0);

      await svc.setBassGainDb(5.0);
      await svc.setMidGainDb(-1.5);
      await svc.setTrebleGainDb(4.0);
      await svc.setSurroundMode('concert');
      expect(svc.bassGainDb, 5.0);
      expect(svc.midGainDb, -1.5);
      expect(svc.trebleGainDb, 4.0);
      expect(svc.surroundMode, 'concert');

      await svc.resetAudioEq();
      expect(svc.eqEnabled, isFalse);
      expect(svc.eqPreset, 'Flat');
    });
  });

  group('DetachedPlayerPayload Serialization & Light Header Solid Scrim', () {
    test('DetachedPlayerPayload roundtrips alwaysOnTop, hardwareAccel, and audioFilter', () {
      const payload = DetachedPlayerPayload(
        ipcPort: 9123,
        streamUrl: 'https://example.com/video.mp4',
        title: 'Test Film',
        mediaId: 'tmdb-movie-1',
        alwaysOnTop: false,
        hardwareAccel: false,
        audioFilter: 'lavfi=[volume=1.50]',
      );
      final roundtrip = DetachedPlayerPayload.fromJson(payload.toJson());
      expect(roundtrip.alwaysOnTop, isFalse);
      expect(roundtrip.hardwareAccel, isFalse);
      expect(roundtrip.audioFilter, 'lavfi=[volume=1.50]');
    });

    testWidgets('AudioEqualizerControls renders cleanly without overflow', (tester) async {
      final svc = SettingsService(
        initialDarkMode: false,
        initialSurfaceStyle: UiSurfaceStyle.solid,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: svc,
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: AudioEqualizerControls(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Volume Boost'), findsOneWidget);
      expect(find.text('Bass, Mid & Treble'), findsOneWidget);
      expect(find.text('Surround Virtualizer'), findsOneWidget);
      expect(find.text('10 Bands'), findsOneWidget);
      expect(find.text('15 Bands'), findsOneWidget);
      expect(find.text('Cinema'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Solid Light Mode ProgressiveBlurScrollRegion avoids black transparent ramp', (tester) async {
      final svc = SettingsService(
        initialDarkMode: false,
        initialSurfaceStyle: UiSurfaceStyle.solid,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: svc,
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Scaffold(
              body: ProgressiveBlurScrollRegion(
                topExtent: 80,
                child: ListView(children: const [SizedBox(height: 400)]),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final boxes = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox)).where(
        (b) => b.decoration is BoxDecoration && (b.decoration as BoxDecoration).gradient is LinearGradient,
      );
      expect(boxes, isNotEmpty);
      final grad = (boxes.first.decoration as BoxDecoration).gradient! as LinearGradient;
      expect(
        grad.colors.last.toARGB32(),
        equals(AppColors.lightPalette.background.withValues(alpha: 0.0).toARGB32()),
      );
    });
  });
}
