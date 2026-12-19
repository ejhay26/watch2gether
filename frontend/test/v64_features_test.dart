import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watch2gether/constants/theme.dart';
import 'package:watch2gether/models/media_item.dart';
import 'package:watch2gether/models/room_models.dart';
import 'package:watch2gether/services/settings_service.dart';
import 'package:watch2gether/ui/components/ambient_video_backdrop.dart';
import 'package:watch2gether/ui/components/rubbery_modal_wrapper.dart';
import 'package:watch2gether/utils/video_zoom_controller.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('v1.1.64 Features', () {
    const landscapeViewport = Size(844, 390);

    test('VideoZoomController locks pan at 1.5x and allows pan outside [1.41, 1.59]', () {
      final lockedZoom = VideoZoomController();
      lockedZoom.beginPinch();
      final snapped = lockedZoom.updatePinch(1.48, viewportSize: landscapeViewport);
      expect(snapped.scale, closeTo(1.5, 0.001));
      expect(lockedZoom.isPanLockedAt15x, isTrue);
      expect(lockedZoom.updatePan(const Offset(50, 30), landscapeViewport), Offset.zero);
      expect(lockedZoom.pan, Offset.zero);

      final freeZoom = VideoZoomController();
      freeZoom.beginPinch();
      final below14 = freeZoom.updatePinch(1.35, viewportSize: landscapeViewport);
      expect(below14.scale, closeTo(1.35, 0.001));
      expect(freeZoom.isPanLockedAt15x, isFalse);
      final pannedBelow = freeZoom.updatePan(const Offset(36, 18), landscapeViewport);
      expect(pannedBelow, const Offset(36, 18));

      final above16 = freeZoom.updatePinch(1.65, viewportSize: landscapeViewport);
      expect(above16.scale, closeTo(1.65, 0.001));
      expect(freeZoom.isPanLockedAt15x, isFalse);
      final pannedAbove = freeZoom.updatePan(const Offset(24, 12), landscapeViewport);
      expect(pannedAbove.dx, closeTo(60, 0.001));
      expect(pannedAbove.dy, closeTo(30, 0.001));
    });

    test('RoomStateData serializes and preserves serverId and serverName', () {
      final initial = RoomStateData(
        roomId: 'ROOM64',
        hostId: 'host-1',
        mediaId: 'tmdb-1234',
        title: 'Avengers: Doomsday',
        streamUrl: 'https://cdn.example/master.m3u8',
        episodeId: 'ep-1',
        serverId: 'vixsrc-movie-1234',
        serverName: 'VixSrc HD',
        playbackPosition: 412.5,
        isPlaying: true,
        participants: [Participant(id: 'host-1', username: 'Jaki', isHost: true)],
        recentChat: const [],
      );

      final roundTripped = RoomStateData.fromJson(initial.toJson());
      expect(roundTripped.serverId, 'vixsrc-movie-1234');
      expect(roundTripped.serverName, 'VixSrc HD');
      expect(roundTripped.playbackPosition, closeTo(412.5, 0.001));

      final switched = roundTripped.copyWith(
        serverId: 'moviebox-777',
        serverName: 'MovieBox HD',
      );
      expect(switched.serverId, 'moviebox-777');
      expect(switched.serverName, 'MovieBox HD');
    });

    test('MediaItem.fromJson parses rich castMembers, director, studio, and release metadata', () {
      final item = MediaItem.fromJson({
        'id': 'tmdb-9999',
        'title': 'Obsession',
        'type': 'movie',
        'poster': 'https://image.tmdb.org/t/p/w500/poster.jpg',
        'year': '2026',
        'tagline': 'Be careful what you wish for.',
        'director': 'Curry Barker',
        'status': 'Released',
        'release_date': '2026-05-15',
        'studio': 'Blumhouse Productions',
        'countries': ['United States'],
        'spoken_languages': ['English'],
        'vote_count': 1280,
        'total_episodes': 1,
        'cast': ['Michael Johnston', 'Inde Navarrette'],
        'cast_members': [
          {
            'name': 'Michael Johnston',
            'character': 'Bear',
            'profile': 'https://image.tmdb.org/t/p/w185/actor1.jpg',
          },
          {
            'name': 'Inde Navarrette',
            'character': 'Nikki',
            'profile': 'https://image.tmdb.org/t/p/w185/actor2.jpg',
          },
        ],
      });

      expect(item.year, '2026');
      expect(item.tagline, 'Be careful what you wish for.');
      expect(item.director, 'Curry Barker');
      expect(item.status, 'Released');
      expect(item.releaseDate, '2026-05-15');
      expect(item.studio, 'Blumhouse Productions');
      expect(item.countries, ['United States']);
      expect(item.spokenLanguages, ['English']);
      expect(item.voteCount, 1280);
      expect(item.totalEpisodes, 1);
      expect(item.cast, ['Michael Johnston', 'Inde Navarrette']);
      expect(item.castMembers, hasLength(2));
      expect(item.castMembers!.first.name, 'Michael Johnston');
      expect(item.castMembers!.first.character, 'Bear');
    });

    test('SettingsService persists ambientMode setting', () async {
      final settings = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(settings.ambientMode, isTrue);

      await settings.setAmbientMode(false);
      expect(settings.ambientMode, isFalse);

      final reloaded = SettingsService();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(reloaded.ambientMode, isFalse);
    });

    testWidgets('RubberyPullModal renders child cleanly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: RubberyPullModal(
              onPullDismiss: () {},
              child: const SingleChildScrollView(
                physics: ClampingScrollPhysics(),
                child: SizedBox(
                  height: 200,
                  child: Center(child: Text('Rubbery Sheet Content')),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Rubbery Sheet Content'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AmbientVideoBackdrop activates only in dark mode when enabled', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: SizedBox(
              width: 320,
              height: 180,
              child: AmbientVideoBackdrop(
                imageUrl: null,
                enabled: true,
                isPlaying: false,
              ),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(AmbientVideoBackdrop),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(
            body: SizedBox(
              width: 320,
              height: 180,
              child: AmbientVideoBackdrop(
                imageUrl: null,
                enabled: true,
                isPlaying: false,
              ),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(AmbientVideoBackdrop),
          matching: find.byType(RepaintBoundary),
        ),
        findsNothing,
      );
    });
  });
}
