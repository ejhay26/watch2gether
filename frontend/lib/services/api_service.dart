import 'dart:io' show Platform, Socket, SocketException;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../models/history_model.dart';
import '../models/settings_model.dart';
import '../models/media_item.dart';
import '../models/room_models.dart';
import '../models/user_model.dart';
import 'local_store_service.dart';
import 'p2p_mesh_service.dart';

class SearchResponse {
  final List<MediaItem> items;
  final String? didYouMean;

  const SearchResponse({required this.items, this.didYouMean});
}

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;

  late Dio _dio;
  String _baseUrl = 'http://127.0.0.1:8080';
  String? _authToken;
  bool _includeIntimateContent = false;

  String get baseUrl => _baseUrl;
  String? get authToken => _authToken;
  bool get includeIntimateContent => _includeIntimateContent;

  void setIncludeIntimateContent(bool value) {
    _includeIntimateContent = value;
  }

  ApiService._internal() {
    _baseUrl = 'http://127.0.0.1:8080';

    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 35),
        headers: {
          'ngrok-skip-browser-warning': 'true',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers['ngrok-skip-browser-warning'] = 'true';
          if (_authToken != null && _authToken!.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $_authToken';
          }
          return handler.next(options);
        },
      ),
    );
  }

  void updateBaseUrl(String url) {
    _baseUrl = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    _dio.options.baseUrl = _baseUrl;
  }

  /// Automatically tests whether the embedded localhost companion server is active,
  /// falling back to Android emulator host loopback if needed.
  Future<void> autoDetectBaseUrl() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          8080,
          timeout: const Duration(milliseconds: 250),
        );
        socket.destroy();
        updateBaseUrl('http://127.0.0.1:8080');
        final store = LocalStoreService();
        if (store.companionBackendUrl == 'http://10.0.2.2:8080' ||
            store.companionBackendUrl.isEmpty) {
          await store.updateCompanionBackendUrl('http://127.0.0.1:8080');
        }
        return;
      } catch (_) {}

      try {
        final socket = await Socket.connect(
          '10.0.2.2',
          8080,
          timeout: const Duration(milliseconds: 250),
        );
        socket.destroy();
        updateBaseUrl('http://10.0.2.2:8080');
        return;
      } catch (_) {}
    }
  }

  void setAuthToken(String? token) {
    _authToken = token;
  }

  // --- Auth Endpoints (Local Peer Sovereignty) ---
  Future<Map<String, dynamic>?> login({
    required String username,
    required String password,
  }) async {
    // If local companion Go backend is running, attempt login; otherwise generate local peer token
    try {
      final res = await _dio.post(
        '/api/v1/auth/login',
        data: {'username': username, 'password': password},
      );
      return res.data as Map<String, dynamic>?;
    } catch (_) {
      // Local fallback
      final peerId = LocalStoreService().peerId;
      await LocalStoreService().updateUsername(username);
      return {
        'token': 'peer_token_$peerId',
        'user': {
          'id': peerId,
          'username': username,
          'email': '$username@local.mesh',
          'role': 'peer',
        },
      };
    }
  }

  Future<Map<String, dynamic>?> register({
    required String username,
    required String email,
    required String password,
  }) async {
    try {
      final res = await _dio.post(
        '/api/v1/auth/register',
        data: {'username': username, 'email': email, 'password': password},
      );
      return res.data as Map<String, dynamic>?;
    } catch (_) {
      final peerId = LocalStoreService().peerId;
      await LocalStoreService().updateUsername(username);
      return {
        'token': 'peer_token_$peerId',
        'user': {
          'id': peerId,
          'username': username,
          'email': email,
          'role': 'peer',
        },
      };
    }
  }

  Future<UserModel?> getMe() async {
    final peerId = LocalStoreService().peerId;
    final username = LocalStoreService().username;
    return UserModel(
      id: peerId,
      username: username,
      email: '$username@local.mesh',
      role: 'peer',
      createdAt: DateTime.now(),
    );
  }

  // --- Media Catalog Endpoints (Scraper API) ---
  Future<List<MediaItem>> getTrending() async {
    try {
      final res = await _dio.get(
        '/api/v1/trending',
        queryParameters: {
          'include_intimate': _includeIntimateContent ? '1' : '0',
        },
      );
      final items = (res.data['items'] as List<dynamic>?) ?? [];
      return items.map((e) => MediaItem.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<List<MediaItem>> getDiscoverCategory(
    String category, {
    int page = 1,
  }) async {
    try {
      final res = await _dio.get(
        '/api/v1/discover',
        queryParameters: {
          'category': category,
          'page': page,
          'include_intimate': _includeIntimateContent ? '1' : '0',
        },
      );
      final items = (res.data['items'] as List<dynamic>?) ?? [];
      return items.map((e) => MediaItem.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<MediaItem>> discoverFiltered({
    String type = 'all',
    String genre = '',
    String year = '',
    String sort = 'popular',
    int page = 1,
  }) async {
    try {
      final res = await _dio.get(
        '/api/v1/discover',
        queryParameters: {
          'category': 'filtered',
          if (type.isNotEmpty) 'type': type,
          if (genre.isNotEmpty && genre.toLowerCase() != 'all') 'genre': genre,
          if (year.isNotEmpty && year.toLowerCase() != 'all years')
            'year': year,
          if (sort.isNotEmpty) 'sort': sort,
          'page': page,
          'include_intimate': _includeIntimateContent ? '1' : '0',
        },
      );
      final items = (res.data['items'] as List<dynamic>?) ?? [];
      return items.map((e) => MediaItem.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<MediaItem>> getRecommendations(String id) async {
    try {
      final res = await _dio.get(
        '/api/v1/recommendations',
        queryParameters: {
          'id': id,
          'include_intimate': _includeIntimateContent ? '1' : '0',
        },
      );
      final items = (res.data['items'] as List<dynamic>?) ?? [];
      final list = items.map((e) => MediaItem.fromJson(e)).toList();
      if (list.isNotEmpty) return list;
      return getTrending();
    } catch (e) {
      return getTrending();
    }
  }

  Future<SearchResponse> searchDetailed(
    String query, {
    String? type,
    String? genre,
    String? year,
    String? sort,
  }) async {
    try {
      final res = await _dio.get(
        '/api/v1/search',
        queryParameters: {
          'q': query,
          if (type != null && type.isNotEmpty && type.toLowerCase() != 'all')
            'type': type,
          if (genre != null && genre.isNotEmpty && genre.toLowerCase() != 'all')
            'genre': genre,
          if (year != null &&
              year.isNotEmpty &&
              year.toLowerCase() != 'all years')
            'year': year,
          if (sort != null && sort.isNotEmpty) 'sort': sort,
          'include_intimate': _includeIntimateContent ? '1' : '0',
        },
      );
      final items = (res.data['items'] as List<dynamic>?) ?? [];
      final rawDym = (res.data['did_you_mean'] ?? '').toString().trim();
      return SearchResponse(
        items: items.map((e) => MediaItem.fromJson(e)).toList(),
        didYouMean: rawDym.isEmpty ? null : rawDym,
      );
    } catch (e) {
      return const SearchResponse(items: []);
    }
  }

  Future<List<MediaItem>> search(
    String query, {
    String? type,
    String? genre,
    String? year,
    String? sort,
  }) async {
    final res = await searchDetailed(
      query,
      type: type,
      genre: genre,
      year: year,
      sort: sort,
    );
    return res.items;
  }

  Future<MediaItem?> getDetails(String id) async {
    try {
      final res = await _dio.get(
        '/api/v1/details',
        queryParameters: {'id': id},
      );
      return MediaItem.fromJson(res.data);
    } catch (e) {
      return null;
    }
  }

  Future<List<Episode>> getEpisodes(String id, {int season = 1}) async {
    try {
      final res = await _dio.get(
        '/api/v1/episodes',
        queryParameters: {'id': id, 'season': season.toString()},
      );
      final eps = (res.data['episodes'] as List<dynamic>?) ?? [];
      return eps.map((e) => Episode.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<List<SkipSegment>> getSkipTimes({
    required String mediaId,
    String? title,
    int season = 1,
    int episode = 1,
    double durationSeconds = 0,
    bool isAnime = false,
  }) async {
    try {
      final res = await _dio.get(
        '/api/v1/skip-times',
        queryParameters: {
          'id': mediaId,
          if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
          'season': season.toString(),
          'episode': episode.toString(),
          if (durationSeconds > 0)
            'duration': durationSeconds.round().toString(),
          if (isAnime) 'anime': '1',
        },
        options: Options(receiveTimeout: const Duration(seconds: 6)),
      );
      final raw = (res.data['segments'] as List<dynamic>?) ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(SkipSegment.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<Server>> getServers(String episodeId, {String? title}) async {
    try {
      final queryParams = <String, dynamic>{'episodeId': episodeId};
      if (title != null && title.isNotEmpty) {
        queryParams['title'] = title;
      }
      final res = await _dio.get(
        '/api/v1/servers',
        queryParameters: queryParams,
      );
      final srvs = (res.data['servers'] as List<dynamic>?) ?? [];
      return srvs.map((e) => Server.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  String _describeError(Object e) {
    if (e is DioException) {
      if (e.type == DioExceptionType.connectionError ||
          e.error is SocketException) {
        return 'Backend engine unreachable at $_baseUrl (companion server not responding).';
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        return 'Timed out waiting for streaming providers at $_baseUrl.';
      }
      final data = e.response?.data;
      if (data is Map &&
          data['error'] != null &&
          data['error'].toString().trim().isNotEmpty) {
        return data['error'].toString().trim();
      }
      final status = e.response?.statusCode;
      if (status != null) {
        return 'Backend returned HTTP $status.';
      }
      if (e.message != null && e.message!.trim().isNotEmpty) {
        return e.message!.trim();
      }
    }
    return e.toString();
  }

  Future<({StreamResult? result, String? error})> getSourcesDetailed(
    String serverId, {
    String? title,
  }) async {
    try {
      final queryParams = <String, dynamic>{'serverId': serverId};
      if (title != null && title.isNotEmpty) {
        queryParams['title'] = title;
      }
      final res = await _dio.get(
        '/api/v1/sources',
        queryParameters: queryParams,
        options: Options(receiveTimeout: const Duration(seconds: 40)),
      );
      if (res.data is Map) {
        final map = res.data as Map;
        if (map['error'] != null && map['error'].toString().trim().isNotEmpty) {
          return (result: null, error: map['error'].toString().trim());
        }
        final parsed = StreamResult.fromJson(Map<String, dynamic>.from(map));
        if (parsed.sources.isEmpty) {
          return (
            result: null,
            error: 'Backend returned 0 playable stream sources.',
          );
        }
        return (result: parsed, error: null);
      }
      return (result: null, error: 'Unexpected response format from backend.');
    } catch (e) {
      return (result: null, error: _describeError(e));
    }
  }

  Future<StreamResult?> getSources(String serverId, {String? title}) async {
    final detailed = await getSourcesDetailed(serverId, title: title);
    return detailed.result;
  }

  Future<List<SubtitleTrack>> searchSubtitles(
    String query, {
    String? imdbId,
    String? lang,
  }) async {
    try {
      final queryParams = <String, dynamic>{'q': query};
      if (imdbId != null && imdbId.isNotEmpty) queryParams['imdb'] = imdbId;
      if (lang != null && lang.isNotEmpty) queryParams['lang'] = lang;
      final res = await _dio.get(
        '/api/v1/subtitles/search',
        queryParameters: queryParams,
      );
      final subs = (res.data['subtitles'] as List<dynamic>?) ?? [];
      return subs.map((e) => SubtitleTrack.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<Map<String, dynamic>?> getSourceConfig() async {
    try {
      final res = await _dio.get('/api/v1/sources/config');
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> updateSourceConfig({
    String? configUrl,
    Map<String, String>? providers,
  }) async {
    try {
      final res = await _dio.post(
        '/api/v1/sources/update',
        data: {
          if (configUrl != null && configUrl.isNotEmpty)
            'config_url': configUrl,
          if (providers != null && providers.isNotEmpty) 'providers': providers,
        },
      );
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      return {'error': _describeError(e)};
    }
  }

  // --- Watch Room Endpoints (Decentralized Mesh + Local Host) ---
  Future<String?> createRoom({
    String mediaId = '',
    String title = 'Watch Party',
    String streamUrl = '',
    String episodeId = '',
    Map<String, String>? headers,
  }) async {
    final code = await P2PMeshService().hostDirectParty(
      hostUserId: LocalStoreService().peerId,
      hostUsername: LocalStoreService().username,
      title: title,
    );
    return code;
  }

  Future<RoomStateData?> getRoom(String roomId) async {
    if (P2PMeshService().state != null &&
        P2PMeshService().activeRoomCode == roomId) {
      return P2PMeshService().state;
    }
    try {
      final res = await _dio.get('/api/v1/rooms/$roomId');
      return RoomStateData.fromJson(res.data);
    } catch (e) {
      return null;
    }
  }

  // --- Watch History Endpoints (100% Local-First) ---
  Future<List<WatchHistoryItem>> getWatchHistory() async {
    return await LocalStoreService().getWatchHistory();
  }

  Future<bool> saveWatchHistory({
    required String mediaId,
    required String title,
    String poster = '',
    String episodeId = '',
    required int timestampSeconds,
    required int durationSeconds,
    bool? isWatched,
    String? serverId,
    String? serverName,
    String? subtitleTrack,
    String? subtitleUrl,
    String? audioTrack,
    bool? watchedInParty,
    String? partyCode,
  }) async {
    return await LocalStoreService().saveWatchHistory(
      mediaId: mediaId,
      title: title,
      poster: poster,
      episodeId: episodeId,
      timestampSeconds: timestampSeconds,
      durationSeconds: durationSeconds,
      isWatched: isWatched,
      serverId: serverId,
      serverName: serverName,
      subtitleTrack: subtitleTrack,
      subtitleUrl: subtitleUrl,
      audioTrack: audioTrack,
      watchedInParty: watchedInParty,
      partyCode: partyCode,
    );
  }

  Future<bool> deleteWatchHistory({
    required String mediaId,
    String? episodeId,
  }) async {
    return await LocalStoreService().deleteWatchHistory(
      mediaId: mediaId,
      episodeId: episodeId ?? '',
    );
  }

  Future<bool> clearAllWatchHistory() async {
    await LocalStoreService().clearWatchHistory();
    return true;
  }

  // --- Settings Endpoints (Local-First) ---
  Future<UserSettingsModel?> getUserSettings() async {
    // User settings are maintained locally in SettingsService & SharedPreferences
    return null;
  }

  Future<bool> saveUserSettings(UserSettingsModel settings) async {
    return true;
  }

  // --- App Version & In-App Update ---
  Future<Map<String, dynamic>?> checkAppVersion() async {
    try {
      final res = await _dio.get('/api/v1/app/version');
      return res.data as Map<String, dynamic>?;
    } catch (_) {
      return null;
    }
  }
}
