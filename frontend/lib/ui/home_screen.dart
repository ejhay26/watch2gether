import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import '../models/history_model.dart';
import '../models/room_models.dart';
import '../services/app_update_service.dart';
import '../services/room_service.dart';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import '../constants/theme.dart';
import '../models/media_item.dart';
import '../models/settings_model.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/local_store_service.dart';
import '../services/p2p_mesh_service.dart';
import '../services/playback_service.dart';
import '../services/settings_service.dart';
import 'components/active_party_card.dart';
import 'components/app_skeleton.dart';
import 'components/app_toast.dart';
import 'components/in_app_update_dialog.dart';
import 'components/liquid_glass.dart';
import 'components/profile_name_modal.dart';
import 'components/shelf_widgets.dart';
import 'components/glass_dropdown.dart';
import 'auth/auth_modal.dart';
import 'auth/profile_dialog.dart';
import 'media/media_overview_modal.dart';
import 'player/player_screen.dart';
import 'player/room_chat_drawer.dart';
import 'splash/splash_loading_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onNavigateHistory;

  const HomeScreen({super.key, this.onNavigateHistory});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _api = ApiService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _keyboardFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _filterAnchorKey = GlobalKey();
  bool _isFilterBarPinned = false;
  bool _showBackToTop = false;

  List<MediaItem> _items = [];
  List<WatchHistoryItem> _recentHistory = [];
  final List<({String title, String category, int page, List<MediaItem> items})>
  _discoveryShelves = [];
  final Set<String> _usedDynamicKeys = {};
  final math.Random _rng = math.Random();
  List<({String category, String title})>? _shuffledDynPool;
  int _dynPoolCursor = 0;
  int _nextShelfCursor = 0;
  bool _isLoadingNextShelf = false;
  bool? _lastShowIntimate;
  bool _isLoading = true;
  String? _error;
  int _selectedFilter =
      0; // 0: All / Trending, 1: Anime & Animation, 2: Movies, 3: TV Series
  String _selectedGenre = "All";
  String _selectedYear = "All Years";
  bool _usingBackendFilteredItems = false;

  static const List<({String category, String title})> _categoryCatalog = [
    (category: 'trending_week_movies', title: 'Trending Movies Worldwide'),
    (category: 'trending_week_tv', title: 'Trending Shows Worldwide'),
    (category: 'now_playing_theaters', title: 'In Theaters & New Releases'),
    (category: 'popular_movies', title: 'Popular Movies Now'),
    (category: 'popular_tv', title: 'Popular Series Now'),
    (category: 'anime_series', title: 'Popular Anime Now'),
    (category: 'anime_movies', title: 'Anime Feature Films'),
    (category: 'anime_dark_fantasy', title: 'Dark Fantasy Anime'),
    (category: 'ai_short_series', title: 'AI Drama Series'),
    (category: 'zombie_survival', title: 'Zombie & Survival'),
    (category: 'zombie_series', title: 'Zombie & Outbreak Series'),
    (category: 'asian_dramas', title: 'Asian Dramas & Series'),
    (category: 'philippine_cinema', title: 'Philippine Cinema'),
    (category: 'korean_dramas', title: 'Korean Dramas'),
    (category: 'korean_movies', title: 'Korean Movies Spotlight'),
    (category: 'thai_chinese_asian', title: 'Thai, Chinese & Indonesian'),
    (category: 'asian_movies', title: 'Asian Films Spotlight'),
    (category: 'japanese_dramas', title: 'Japanese Series'),
    (category: 'philippine_series', title: 'Philippine Series'),
    (category: 'action_thrillers', title: 'Action & Thrillers'),
    (category: 'survival_thrillers', title: 'Survival Thrillers'),
    (category: 'cyberpunk_dystopia', title: 'Cyberpunk & Dystopia'),
    (category: 'crime_mystery', title: 'Crime & Mystery'),
    (category: 'heist_crime', title: 'Heist & Crime'),
    (category: 'psychological_thrillers', title: 'Psychological Thrillers'),
    (category: 'scifi_fantasy', title: 'Sci-Fi & Fantasy'),
    (category: 'space_opera', title: 'Space & Interstellar'),
    (category: 'time_travel_scifi', title: 'Time Travel & Paradox'),
    (category: 'binge_thrillers_tv', title: 'Binge-Worthy Thrillers'),
    (category: 'scifi_series_tv', title: 'Sci-Fi & Fantasy Series'),
    (category: 'martial_arts', title: 'Martial Arts & Combat'),
    (category: 'supernatural_occult', title: 'Supernatural & Occult'),
    (category: 'monster_creature', title: 'Monster & Creature Features'),
    (category: 'top_rated_movies', title: 'Critically Acclaimed Films'),
    (category: 'comedy_hits', title: 'Comedy Hits'),
    (category: 'standup_specials', title: 'Comedy Specials'),
    (category: 'romance_picks', title: 'Romance Picks'),
    (category: 'adventure_epics', title: 'Adventure Epics'),
    (category: 'drama_series', title: 'Modern Drama Series'),
    (category: 'animation_picks', title: 'Animation Spotlight'),
    (category: 'horror_nights', title: 'Horror & Suspense'),
    (category: 'war_history', title: 'War & Historical'),
    (category: 'sports_underdogs', title: 'Sports & Underdogs'),
    (category: 'top_rated_tv', title: 'Top Rated TV'),
    (category: 'classic_2000s', title: '2000s Classics'),
    (category: 'classic_90s', title: '90s Essentials'),
    (category: 'indie_gems', title: 'Hidden Indie Gems'),
    (category: 'family_favorites', title: 'Family Favorites'),
    (category: 'documentaries', title: 'Documentaries'),
  ];

  final List<String> _genres = const [
    "All",
    "Horror",
    "Zombie",
    "Survival",
    "Action",
    "Sci-Fi",
    "Thriller",
    "Comedy",
    "Romance",
    "Drama",
  ];

  final List<String> _years = const [
    "All Years",
    "2026",
    "2025",
    "2024",
    "2023",
    "2020-2022",
    "2010s",
    "2000s",
  ];

  // Sticky top Watch Party invitation state (replaces lingering bottom SnackBar)
  Map<String, dynamic>? _pendingPartyInvite;
  int _partyInviteCountdown = 0;
  Timer? _partyInviteTimer;

  List<MediaItem> get _filteredItems {
    return _items.where((it) {
      // 1. Genre filter (skip substring check when backend filtered results are loaded)
      if (!_usingBackendFilteredItems && _selectedGenre != "All") {
        final query = _selectedGenre.toLowerCase();
        final title = it.title.toLowerCase();
        final overview = (it.overview ?? "").toLowerCase();
        final genres = (it.genres ?? const []).map((g) => g.toLowerCase());
        if (!title.contains(query) &&
            !overview.contains(query) &&
            !genres.any((g) => g.contains(query))) {
          return false;
        }
      }

      // 2. Year filter
      if (_selectedYear != "All Years") {
        final y = int.tryParse(it.year ?? "");
        if (y == null) return false;
        if (_selectedYear == "2026" && y != 2026) return false;
        if (_selectedYear == "2025" && y != 2025) return false;
        if (_selectedYear == "2024" && y != 2024) return false;
        if (_selectedYear == "2023" && y != 2023) return false;
        if (_selectedYear == "2020-2022" && (y < 2020 || y > 2022))
          return false;
        if (_selectedYear == "2010s" && (y < 2010 || y > 2019)) return false;
        if (_selectedYear == "2000s" && (y < 2000 || y > 2009)) return false;
      }

      return true;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _scrollController.addListener(_onHomeScroll);
    LocalStoreService().addListener(_onHomeLocalStoreChanged);
    _loadTrending();
    _loadRecentHistory();
    _seedInitialDiscoveryShelves();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final roomService = Provider.of<RoomService>(context, listen: false);
      roomService.onPartyPlayPrompt =
          (
            mediaId,
            title,
            streamUrl,
            episodeId,
            headers, {
            String? serverId,
            String? serverName,
            String? hostName,
            String? sessionId,
          }) {
            if (!mounted) return;
            _showPartyPromptBanner(
              mediaId,
              title,
              streamUrl,
              episodeId,
              headers,
              serverId: serverId,
              serverName: serverName,
              hostName: hostName,
              sessionId: sessionId,
            );
          };
      roomService.onKickedFromRoom = () {
        if (!mounted) return;
        AppToast.show(
          context,
          'You were removed from the Watch Party',
          type: ToastType.warning,
          duration: const Duration(seconds: 3),
        );
      };
      roomService.onJoinMemberStreamRequested = (stream) {
        if (!mounted) return;
        _joinSpecificMemberStream(stream);
      };
      _runAfterIntro(_handleStartupPrompts);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = Provider.of<SettingsService>(context);
    final showIntimate = settings.showIntimateContent;
    if (_lastShowIntimate != null && _lastShowIntimate != showIntimate) {
      _lastShowIntimate = showIntimate;
      _api.setIncludeIntimateContent(showIntimate);
      _loadTrending();
      _seedInitialDiscoveryShelves();
    } else {
      _lastShowIntimate ??= showIntimate;
      _api.setIncludeIntimateContent(showIntimate);
    }
  }

  void _runAfterIntro(VoidCallback action) {
    if (SplashLoadingScreen.introCompleted.value) {
      action();
      return;
    }
    bool executed = false;
    late VoidCallback listener;
    listener = () {
      if (SplashLoadingScreen.introCompleted.value && !executed) {
        executed = true;
        SplashLoadingScreen.introCompleted.removeListener(listener);
        if (mounted) action();
      }
    };
    SplashLoadingScreen.introCompleted.addListener(listener);
  }

  void _handleStartupPrompts() {
    if (!mounted) return;
    if (_items.isEmpty && !_isLoading) {
      _loadTrending();
    }
    if (_discoveryShelves.isEmpty && !_isLoadingNextShelf) {
      _seedInitialDiscoveryShelves();
    }
    _checkForAppUpdate();
    final localStore = Provider.of<LocalStoreService>(context, listen: false);
    if (!localStore.hasCustomUsername) {
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted && !localStore.hasCustomUsername) {
          ProfileNameModal.show(context, isFirstBoot: true);
        }
      });
    }
  }

  void _onHomeScroll() {
    if (!mounted || !_scrollController.hasClients) return;
    final pos = _scrollController.position;

    // 1. Toggle Back-to-Top button visibility.
    final wantTop = pos.pixels > 360;
    if (wantTop != _showBackToTop) {
      setState(() => _showBackToTop = wantTop);
    }

    // 2. Check whether the inline filter pill row has reached the header dock line.
    final anchorCtx = _filterAnchorKey.currentContext;
    if (anchorCtx != null) {
      final ro = anchorCtx.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final topPad = MediaQuery.of(context).padding.top;
        final dockY = topPad + kToolbarHeight + 2.0;
        final anchorY = ro.localToGlobal(Offset.zero).dy;
        final shouldPin = anchorY <= dockY;
        if (shouldPin != _isFilterBarPinned) {
          setState(() => _isFilterBarPinned = shouldPin);
        }
      }
    }

    if (_isLoadingNextShelf) return;
    if (_selectedFilter != 0 ||
        _selectedGenre != 'All' ||
        _selectedYear != 'All Years' ||
        _searchController.text.trim().isNotEmpty) {
      return;
    }
    if (pos.pixels >= pos.maxScrollExtent - 550) {
      _loadNextDiscoveryShelf();
    }
  }

  Future<void> _loadRecentHistory() async {
    try {
      final list = await _api.getWatchHistory();
      if (mounted) {
        setState(() => _recentHistory = list);
      }
      _backfillRecentHistoryPosters(list);
    } catch (_) {}
  }

  Future<void> _backfillRecentHistoryPosters(
    List<WatchHistoryItem> items,
  ) async {
    final missingIds = items
        .where(
          (it) => it.poster.trim().isEmpty && it.mediaId.startsWith('tmdb-'),
        )
        .map((it) => it.mediaId)
        .toSet()
        .take(12)
        .toList();
    if (missingIds.isEmpty) return;
    bool updatedAny = false;
    for (final id in missingIds) {
      if (!mounted) return;
      try {
        final details = await _api.getDetails(id);
        final p = details?.poster.trim() ?? '';
        if (p.isNotEmpty) {
          await LocalStoreService().updateHistoryPoster(id, p);
          updatedAny = true;
        }
      } catch (_) {}
    }
    if (updatedAny && mounted) {
      try {
        final refreshed = await _api.getWatchHistory();
        if (mounted) setState(() => _recentHistory = refreshed);
      } catch (_) {}
    }
  }

  List<({String category, String title})> _buildDynamicCategoryPool() {
    const movieGenres = [
      (id: '28', label: 'Action'),
      (id: '53', label: 'Thriller'),
      (id: '27', label: 'Horror'),
      (id: '878', label: 'Sci-Fi'),
      (id: '14', label: 'Fantasy'),
      (id: '35', label: 'Comedy'),
      (id: '80', label: 'Crime'),
      (id: '10749', label: 'Romance'),
      (id: '9648', label: 'Mystery'),
      (id: '18', label: 'Drama'),
      (id: '12', label: 'Adventure'),
    ];
    const tvGenres = [
      (id: '18', label: 'Drama Series'),
      (id: '9648', label: 'Mystery Series'),
      (id: '10759', label: 'Action Series'),
      (id: '10765', label: 'Sci-Fi Series'),
      (id: '80', label: 'Crime Series'),
      (id: '35', label: 'Comedy Series'),
    ];
    const regions = [
      (code: 'any', label: ''),
      (code: 'US', label: 'Hollywood'),
      (code: 'KR', label: 'Korean'),
      (code: 'JP', label: 'Japanese'),
      (code: 'PH', label: 'Filipino'),
      (code: 'GB', label: 'British'),
      (code: 'TH', label: 'Thai'),
    ];
    const decades = [
      (code: 'any', label: ''),
      (code: '2020s', label: '2020s'),
      (code: '2010s', label: '2010s'),
      (code: '2000s', label: '2000s'),
    ];
    const sorts = [
      (code: 'pop', label: 'Popular'),
      (code: 'top', label: 'Top Rated'),
    ];

    final pool = <({String category, String title})>[];
    for (final g in movieGenres) {
      for (final r in regions) {
        for (final d in decades) {
          for (final s in sorts) {
            final parts = <String>[
              if (s.code == 'top') 'Top Rated',
              if (d.label.isNotEmpty) d.label,
              if (r.label.isNotEmpty) r.label,
              g.label,
              if (r.label.isEmpty && s.code == 'pop') 'Movies',
            ];
            pool.add((
              category: 'dyn_movie_${g.id}_${r.code}_${d.code}_${s.code}',
              title: parts.join(' '),
            ));
          }
        }
      }
    }
    for (final g in tvGenres) {
      for (final r in regions) {
        for (final d in decades.take(3)) {
          final parts = <String>[
            if (d.label.isNotEmpty) d.label,
            if (r.label.isNotEmpty) r.label,
            g.label,
          ];
          pool.add((
            category: 'dyn_tv_${g.id}_${r.code}_${d.code}_pop',
            title: parts.join(' '),
          ));
        }
      }
    }
    pool.shuffle(_rng);
    return pool;
  }

  ({({String category, String title}) desc, int page, String shelfKey})
  _nextDiscoveryDescriptor() {
    if (_nextShelfCursor < _categoryCatalog.length) {
      final desc = _categoryCatalog[_nextShelfCursor];
      _nextShelfCursor++;
      return (desc: desc, page: 1, shelfKey: '${desc.category}_1');
    }

    _shuffledDynPool ??= _buildDynamicCategoryPool();
    final pool = _shuffledDynPool!;
    for (int tries = 0; tries < pool.length * 2; tries++) {
      final idx = _dynPoolCursor % pool.length;
      final cycle = _dynPoolCursor ~/ pool.length;
      _dynPoolCursor++;
      final base = pool[idx];
      final page = (cycle % 4) + 1;
      final key = '${base.category}_$page';
      if (!_usedDynamicKeys.contains(key)) {
        _usedDynamicKeys.add(key);
        final title = page > 1 ? '${base.title} • More' : base.title;
        return (
          desc: (category: base.category, title: title),
          page: page,
          shelfKey: key,
        );
      }
    }
    final fallbackIdx = _nextShelfCursor % _categoryCatalog.length;
    final page = (_nextShelfCursor ~/ _categoryCatalog.length) + 1;
    _nextShelfCursor++;
    final d = _categoryCatalog[fallbackIdx];
    return (
      desc: (category: d.category, title: '${d.title} • Page $page'),
      page: page,
      shelfKey: '${d.category}_$page',
    );
  }

  Future<void> _seedInitialDiscoveryShelves() async {
    if (_isLoadingNextShelf) return;
    setState(() {
      _isLoadingNextShelf = true;
      _discoveryShelves.clear();
      _nextShelfCursor = 0;
      _dynPoolCursor = 0;
      _usedDynamicKeys.clear();
    });

    const initialCount = 4;
    final descs = List.generate(
      initialCount,
      (_) => _nextDiscoveryDescriptor(),
    );

    try {
      final batches = await Future.wait(
        descs.map(
          (d) => _api.getDiscoverCategory(d.desc.category, page: d.page),
        ),
      );
      if (!mounted) return;
      bool addedAny = false;
      setState(() {
        for (int i = 0; i < descs.length; i++) {
          final batch = batches[i];
          if (batch.isNotEmpty) {
            addedAny = true;
            _discoveryShelves.add((
              title: descs[i].desc.title,
              category: descs[i].desc.category,
              page: descs[i].page,
              items: batch,
            ));
          }
        }
        _isLoadingNextShelf = false;
      });
      if (addedAny) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _ensureScrollableViewportFilled(),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingNextShelf = false);
    }
  }

  void _ensureScrollableViewportFilled() {
    if (!mounted || _isLoadingNextShelf) return;
    if (_selectedFilter != 0 ||
        _selectedGenre != 'All' ||
        _selectedYear != 'All Years' ||
        _searchController.text.trim().isNotEmpty) {
      return;
    }
    if (_discoveryShelves.length >= 6 || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent < 240) {
      _loadNextDiscoveryShelf();
    }
  }

  Future<void> _loadNextDiscoveryShelf() async {
    if (_isLoadingNextShelf) return;
    setState(() => _isLoadingNextShelf = true);

    try {
      for (int attempt = 0; attempt < 3; attempt++) {
        final next = _nextDiscoveryDescriptor();
        final batch = await _api.getDiscoverCategory(
          next.desc.category,
          page: next.page,
        );
        if (!mounted) return;
        if (batch.isNotEmpty) {
          setState(() {
            _discoveryShelves.add((
              title: next.desc.title,
              category: next.desc.category,
              page: next.page,
              items: batch,
            ));
            _isLoadingNextShelf = false;
          });
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _ensureScrollableViewportFilled(),
          );
          return;
        }
      }
      if (mounted) setState(() => _isLoadingNextShelf = false);
    } catch (_) {
      if (mounted) setState(() => _isLoadingNextShelf = false);
    }
  }

  @override
  void _onHomeLocalStoreChanged() {
    if (!mounted) return;
    setState(() {
      _recentHistory = List<WatchHistoryItem>.from(LocalStoreService().history);
    });
  }

  void _joinSpecificMemberStream(ActiveMemberStream stream) {
    final rs = Provider.of<RoomService>(context, listen: false);
    final syncedSrv = (stream.serverId != null && stream.serverId!.isNotEmpty)
        ? Server(
            id: stream.serverId!,
            name: stream.serverName ?? 'Synced Server',
          )
        : null;
    final streamRes = StreamResult(
      sources: [
        StreamSource(url: stream.streamUrl, quality: '1080p', isM3U8: true),
      ],
      subtitles: [],
      headers: stream.headers ?? {},
      provider: stream.serverName ?? 'Synced Server',
    );
    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: stream.title,
        streamUrl: stream.streamUrl,
        mediaId: stream.mediaId,
        episodeId: stream.episodeId,
        initialRoomCode: rs.currentRoomId,
        streamResult: streamRes,
        selectedServer: syncedSrv,
        initialPositionSeconds: stream.positionSeconds.round(),
      ),
    );
  }

  void dispose() {
    LocalStoreService().removeListener(_onHomeLocalStoreChanged);
    _partyInviteTimer?.cancel();
    _scrollController.dispose();
    _searchFocusNode.dispose();
    _keyboardFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      // Keybind: Slash '/' focuses search bar (only on explore page, when not already focused)
      if (event.logicalKey == LogicalKeyboardKey.slash) {
        if (!_searchFocusNode.hasFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _searchFocusNode.requestFocus();
            _searchController.selection = TextSelection.fromPosition(
              TextPosition(offset: _searchController.text.length),
            );
          });
        }
      } else if (event.logicalKey == LogicalKeyboardKey.escape) {
        if (_searchFocusNode.hasFocus) {
          _searchFocusNode.unfocus();
        }
      } else if (event.logicalKey == LogicalKeyboardKey.f11) {
        if (!kIsWeb &&
            (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
          windowManager.isFullScreen().then((isFull) {
            windowManager.setFullScreen(!isFull);
          });
        }
      }
    }
  }

  Future<void> _applyHomeFilters() async {
    if (_selectedFilter == 0 &&
        _selectedGenre == 'All' &&
        _selectedYear == 'All Years') {
      _usingBackendFilteredItems = false;
      await _loadTrending();
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final typeParam = switch (_selectedFilter) {
      1 => 'anime',
      2 => 'movie',
      3 => 'tv',
      _ => 'all',
    };
    final genreParam = _selectedGenre == 'All'
        ? ''
        : _selectedGenre.toLowerCase();
    final yearParam = _selectedYear == 'All Years' ? '' : _selectedYear;
    try {
      final results = await _api.discoverFiltered(
        type: typeParam,
        genre: genreParam,
        year: yearParam,
      );
      if (mounted) {
        setState(() {
          _items = results;
          _usingBackendFilteredItems = true;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load filtered content';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _selectFilter(int index) async {
    setState(() => _selectedFilter = index);
    await _applyHomeFilters();
  }

  Future<void> _loadTrending() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final items = await _api.getTrending();
      setState(() {
        _items = items;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Failed to load content';
        _isLoading = false;
      });
    }
  }

  Future<void> _performSearch(String query) async {
    if (query.trim().isEmpty) {
      _loadTrending();
      return;
    }
    setState(() {
      _isLoading = true;
    });
    try {
      final results = await _api.search(query);
      setState(() {
        _items = results;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _showPartyPromptBanner(
    String mediaId,
    String title,
    String streamUrl,
    String episodeId,
    Map<String, String>? headers, {
    String? serverId,
    String? serverName,
    String? hostName,
    String? sessionId,
  }) {
    _partyInviteTimer?.cancel();
    setState(() {
      _pendingPartyInvite = {
        'mediaId': mediaId,
        'title': title,
        'streamUrl': streamUrl,
        'episodeId': episodeId,
        'headers': headers,
        'serverId': serverId,
        'serverName': serverName,
        'sessionId': sessionId,
        'hostName': (hostName != null && hostName.trim().isNotEmpty)
            ? hostName.trim()
            : 'Party',
      };
      _partyInviteCountdown = 12;
    });
    _partyInviteTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _pendingPartyInvite == null) {
        t.cancel();
        return;
      }
      if (_partyInviteCountdown <= 1) {
        t.cancel();
        setState(() {
          _pendingPartyInvite = null;
          _partyInviteCountdown = 0;
        });
        AppToast.show(
          context,
          'Tap the Groups indicator anytime to join',
          type: ToastType.info,
          duration: const Duration(seconds: 3),
        );
      } else {
        setState(() => _partyInviteCountdown--);
      }
    });
  }

  void _dismissPartyInvite({bool showHint = true}) {
    _partyInviteTimer?.cancel();
    if (_pendingPartyInvite != null && mounted) {
      setState(() {
        _pendingPartyInvite = null;
        _partyInviteCountdown = 0;
      });
      if (showHint) {
        AppToast.show(
          context,
          'Tap the Groups indicator anytime to join',
          type: ToastType.info,
          duration: const Duration(seconds: 3),
        );
      }
    }
  }

  void _acceptPartyInvite() {
    final inv = _pendingPartyInvite;
    if (inv == null) return;
    _dismissPartyInvite(showHint: false);
    final rs = Provider.of<RoomService>(context, listen: false);
    rs.confirmPartyInviteJoin(sessionId: inv['sessionId'] as String?);
    final serverId = inv['serverId'] as String?;
    final serverName = inv['serverName'] as String?;
    final effectiveSrvId = (serverId != null && serverId.isNotEmpty)
        ? serverId
        : (rs.state?.serverId ?? '');
    final effectiveSrvName = (serverName != null && serverName.isNotEmpty)
        ? serverName
        : (rs.state?.serverName ?? 'Synced Server');
    final syncedSrv = effectiveSrvId.isNotEmpty
        ? Server(id: effectiveSrvId, name: effectiveSrvName)
        : null;
    final streamUrl = inv['streamUrl'] as String? ?? '';
    final headers = inv['headers'] as Map<String, String>?;
    final streamRes = StreamResult(
      sources: [StreamSource(url: streamUrl, quality: "1080p", isM3U8: true)],
      subtitles: [],
      headers: headers ?? {},
      provider: effectiveSrvName,
    );
    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: inv['title'] as String? ?? 'Party Stream',
        streamUrl: streamUrl,
        mediaId: inv['mediaId'] as String? ?? '',
        episodeId: inv['episodeId'] as String? ?? '',
        initialRoomCode: rs.currentRoomId,
        streamResult: streamRes,
        selectedServer: syncedSrv,
      ),
    );
  }

  Widget _buildStickyPartyInviteCard(double topPad) {
    final inv = _pendingPartyInvite;
    if (inv == null) return const SizedBox.shrink();
    return Positioned(
      top: topPad + kToolbarHeight + 6,
      left: 14,
      right: 14,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 260),
            curve: AppMotion.easeOut,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, (1.0 - t) * -14),
                child: child,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.90),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.accentBright.withValues(alpha: 0.55),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.35),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.movie_filter_rounded,
                              color: AppColors.accentBright,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${inv['hostName']} started watching',
                                  style: const TextStyle(
                                    color: AppColors.accentBright,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  inv['title'] as String? ?? 'Movie',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${_partyInviteCountdown}s',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Builder(
                            builder: (ctx) {
                              final liveRs = Provider.of<RoomService>(ctx);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accent.withValues(
                                    alpha: 0.28,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppColors.accentBright.withValues(
                                      alpha: 0.4,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.people_alt_rounded,
                                      size: 12,
                                      color: AppColors.accentBright,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '${liveRs.inviteConfirmedCount}/${liveRs.totalMemberCount} joined',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => _dismissPartyInvite(),
                            child: const Text(
                              'Cancel',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                            ),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 17,
                            ),
                            label: const Text(
                              'Join',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            onPressed: _acceptPartyInvite,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showPartyDialog() {
    final roomService = Provider.of<RoomService>(context, listen: false);
    final localStore = Provider.of<LocalStoreService>(context, listen: false);
    final controller = TextEditingController();
    final nameController = TextEditingController(text: localStore.username);
    bool isCreating = false;
    bool isLanMode = false;

    showAppGlassDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Watch Party',
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final palette = AppColors.of(context);
          final fieldFill = (palette.isDark ? Colors.black : Colors.white)
              .withValues(alpha: 0.28);
          return buildAppGlassDialogContainer(
            context: context,
            width: 440,
            borderRadius: 26,
            padding: const EdgeInsets.all(22),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.groups_rounded,
                        color: AppColors.accentBright,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        "Watch Party",
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.lock_rounded,
                        color: Colors.greenAccent,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: palette.iconMuted,
                          size: 20,
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Mode Toggle Bar (Online Worldwide vs Local LAN)
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: fieldFill,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.glassBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () =>
                                setDialogState(() => isLanMode = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: !isLanMode
                                    ? AppColors.accent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.public_rounded,
                                    size: 15,
                                    color: !isLanMode
                                        ? Colors.white
                                        : palette.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    "Worldwide Cloud",
                                    style: TextStyle(
                                      color: !isLanMode
                                          ? Colors.white
                                          : palette.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setDialogState(() => isLanMode = true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: isLanMode
                                    ? AppColors.accent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.wifi_rounded,
                                    size: 15,
                                    color: isLanMode
                                        ? Colors.white
                                        : palette.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    "Local LAN",
                                    style: TextStyle(
                                      color: isLanMode
                                          ? Colors.white
                                          : palette.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  Text(
                    !isLanMode
                        ? "Watch together with friends anywhere in the world on 4G/5G or Wi-Fi using short 6-character room codes. Encrypted end-to-end with AES-256."
                        : "Direct group playback sync over your local Wi-Fi network without requiring internet. Encrypted with AES-256.",
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.0,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Display Name Input Field
                  Text(
                    "YOUR DISPLAY NAME",
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameController,
                    style: TextStyle(color: palette.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(
                        Icons.person_outline_rounded,
                        color: AppColors.accentBright,
                        size: 18,
                      ),
                      hintText: "Enter your name",
                      hintStyle: TextStyle(color: palette.textMuted),
                      filled: true,
                      fillColor: fieldFill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Host LAN Network Indicator (Shown only in LAN mode)
                  if (isLanMode && roomService.availableHostIps.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: fieldFill,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: palette.glassBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.wifi_rounded,
                            color: Colors.greenAccent,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              "Physical LAN IP: ${roomService.hostIpAddress ?? roomService.availableHostIps.first}",
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Start Party Button
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: isCreating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            !isLanMode
                                ? Icons.public_rounded
                                : Icons.add_circle_outline_rounded,
                            size: 20,
                          ),
                    label: Text(
                      isCreating
                          ? "Initializing Encrypted Party..."
                          : (!isLanMode
                                ? "Host Worldwide Party"
                                : "Host Local LAN Party"),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    onPressed: isCreating
                        ? null
                        : () async {
                            final customName = nameController.text.trim();
                            if (customName.isNotEmpty) {
                              localStore.updateUsername(customName);
                            }
                            setDialogState(() => isCreating = true);
                            final code = await roomService.startParty(
                              username: customName.isNotEmpty
                                  ? customName
                                  : localStore.username,
                              userId: localStore.peerId,
                              title: "Watch Party",
                              forceLan: isLanMode,
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (code != null && mounted) {
                              AppToast.show(
                                context,
                                "Party created! Share code: $code",
                                type: ToastType.success,
                              );
                            }
                          },
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        Expanded(child: Divider(color: palette.divider)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            "OR JOIN PARTY",
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: palette.divider)),
                      ],
                    ),
                  ),

                  // Join Code or IP Input
                  TextField(
                    controller: controller,
                    autofocus: false,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 28,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) async {
                      final customName = nameController.text.trim();
                      if (customName.isNotEmpty) {
                        localStore.updateUsername(customName);
                      }
                      final code = controller.text.trim().toUpperCase();
                      if (code.isNotEmpty) {
                        Navigator.of(ctx).pop();
                        await _handleJoinPartyCode(code);
                      }
                    },
                    style: const TextStyle(
                      color: AppColors.accentBright,
                      fontSize: 15,
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      hintText: "ROOM CODE (e.g. SKY-942) OR IP",
                      hintStyle: TextStyle(
                        color: palette.textMuted,
                        fontSize: 13,
                        letterSpacing: 0.5,
                      ),
                      counterText: "",
                      prefixIcon: Icon(
                        Icons.pin_rounded,
                        color: palette.textSecondary,
                        size: 18,
                      ),
                      filled: true,
                      fillColor: fieldFill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          child: Text(
                            "Cancel",
                            style: TextStyle(color: palette.textSecondary),
                          ),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.textPrimary,
                            side: BorderSide(color: palette.glassBorder),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            "Join Party",
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          onPressed: () async {
                            final customName = nameController.text.trim();
                            if (customName.isNotEmpty) {
                              localStore.updateUsername(customName);
                            }
                            final code = controller.text.trim().toUpperCase();
                            if (code.isNotEmpty) {
                              Navigator.of(ctx).pop();
                              await _handleJoinPartyCode(code);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showMeshStatusSheet(BuildContext context, P2PMeshService mesh) {
    final localStore = Provider.of<LocalStoreService>(context, listen: false);
    final mode = mesh.mode;
    final ip = mesh.localIpAddress ?? "127.0.0.1";
    final port = localStore.meshDirectPort;
    final peerId = localStore.peerId;

    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      builder: (ctx) {
        final palette = AppColors.of(ctx);
        final cardFill = (palette.isDark ? Colors.black : Colors.white)
            .withValues(alpha: 0.25);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.hub_rounded,
                    color: AppColors.accentBright,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Local Watch Group",
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        mode == MeshConnectionMode.directLanHost
                            ? "Hosting Local Network Group"
                            : mode == MeshConnectionMode.directLanClient
                            ? "Connected to Local Group"
                            : "Ready for Local Network Groups",
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: palette.iconMuted),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardFill,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.glassBorder),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Local IP Address",
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            ip,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: ip));
                              AppToast.show(
                                context,
                                "IP $ip copied to clipboard",
                                type: ToastType.success,
                              );
                            },
                            child: const Icon(
                              Icons.copy_rounded,
                              size: 14,
                              color: AppColors.accentBright,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Divider(color: palette.divider, height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Group Sync Port",
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        "$port",
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  Divider(color: palette.divider, height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Your Group ID",
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        peerId,
                        style: const TextStyle(
                          color: AppColors.accentBright,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.textPrimary,
                      side: BorderSide(color: palette.glassBorder),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text("Refresh IP"),
                    onPressed: () async {
                      await mesh.detectLocalIp();
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted)
                        AppToast.show(
                          context,
                          "IP refreshed: ${mesh.localIpAddress ?? 'N/A'}",
                          type: ToastType.info,
                        );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.groups_rounded, size: 18),
                    label: const Text(
                      "Watch Party",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _showPartyDialog();
                    },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildMeshStatusBadge(BuildContext context, bool isMobile) {
    final styleMode = resolveAppSurfaceStyle(context);
    final isGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final palette = AppColors.of(context);
    return Consumer<P2PMeshService>(
      builder: (context, mesh, _) {
        final isConnected = mesh.isConnected;
        final mode = mesh.mode;

        Color dotColor;
        String label;

        if (mode == MeshConnectionMode.directLanHost) {
          dotColor = Colors.greenAccent;
          label = isMobile ? "HOST" : "GROUP HOST (:8888)";
        } else if (mode == MeshConnectionMode.directLanClient) {
          dotColor = Colors.cyanAccent;
          label = isMobile ? "GUEST" : "GROUP GUEST";
        } else {
          dotColor = palette.textMuted;
          label = isMobile ? "Groups" : "LOCAL GROUPS";
        }

        final badgeInner = Container(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 8 : 10,
            vertical: isMobile ? 5 : 6,
          ),
          decoration: BoxDecoration(
            color: isGlass
                ? palette.glassFill.withValues(
                    alpha: palette.isDark ? 0.25 : 0.45,
                  )
                : (isFrosted
                      ? (palette.isDark
                            ? const Color(0x9E1C0A12)
                            : const Color(0xB8FFFFFF))
                      : palette.surfaceElevated.withValues(alpha: 0.85)),
            borderRadius: BorderRadius.circular(16),
            border: isGlass
                ? null
                : Border.all(
                    color: isConnected
                        ? dotColor.withValues(alpha: 0.6)
                        : (isFrosted
                              ? (palette.isDark
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : Colors.white.withValues(alpha: 0.85))
                              : palette.surfaceBorder),
                    width: 1.0,
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: isConnected
                      ? [
                          BoxShadow(
                            color: dotColor.withValues(alpha: 0.8),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isConnected ? Colors.white : palette.textSecondary,
                  fontSize: isMobile ? 10 : 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        );

        return AnimatedPressable(
          pressedScale: 0.94,
          onTap: () => _showMeshStatusSheet(context, mesh),
          child: _wrapFrostedSurface(
            radius: 16,
            isGlass: isGlass,
            isFrosted: isFrosted,
            child: badgeInner,
          ),
        );
      },
    );
  }

  Future<void> _joinActivePartyStream(RoomStateData room) async {
    final roomService = Provider.of<RoomService>(context, listen: false);
    final roomServerId = room.serverId ?? '';
    final roomServerName = room.serverName ?? '';
    StreamResult? streamRes;
    Server? syncedSrv = roomServerId.isNotEmpty
        ? Server(
            id: roomServerId,
            name: roomServerName.isNotEmpty ? roomServerName : 'Synced Server',
          )
        : null;
    if (room.streamUrl.isNotEmpty) {
      streamRes = StreamResult(
        sources: [
          StreamSource(url: room.streamUrl, quality: "1080p", isM3U8: true),
        ],
        subtitles: [],
        headers: room.headers ?? {},
        provider: roomServerName.isNotEmpty ? roomServerName : null,
      );
    } else if (room.mediaId.isNotEmpty) {
      try {
        if (roomServerId.isNotEmpty) {
          streamRes = await _api.getSources(roomServerId, title: room.title);
        }
        if (streamRes == null || streamRes.sources.isEmpty) {
          final srvId = room.episodeId.isNotEmpty
              ? room.episodeId
              : room.mediaId;
          final servers = await _api.getServers(srvId, title: room.title);
          if (servers.isNotEmpty) {
            syncedSrv ??= servers.first;
            streamRes = await _api.getSources(
              servers.first.id,
              title: room.title,
            );
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: room.title,
        streamUrl: room.streamUrl.isNotEmpty
            ? room.streamUrl
            : ((streamRes != null && streamRes.sources.isNotEmpty)
                  ? streamRes.sources.first.url
                  : ''),
        mediaId: room.mediaId,
        episodeId: room.episodeId,
        initialRoomCode: roomService.currentRoomId,
        streamResult: streamRes,
        selectedServer: syncedSrv,
      ),
    );
  }

  Widget _buildActivePartyStreamBanner(
    BuildContext context,
    RoomService roomService,
    bool isMobile,
  ) {
    final room = roomService.state;
    if (!roomService.isInParty || room == null || room.streamUrl.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.movie_filter_rounded,
              color: AppColors.accent,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Colors.greenAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      "CURRENTLY STREAMING IN PARTY",
                      style: TextStyle(
                        color: AppColors.accentBright,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  room.title.isNotEmpty ? room.title : "Movie",
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: Text(
              isMobile ? "Rejoin" : "Rejoin Stream",
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
            onPressed: () => _joinActivePartyStream(room),
          ),
        ],
      ),
    );
  }

  Future<void> _checkForAppUpdate() async {
    try {
      final release = await AppUpdateService().checkForUpdate();
      if (release != null && release.hasUpdate && mounted) {
        await InAppUpdateDialog.show(context, release);
      }
    } catch (_) {}
  }

  Future<void> _handleJoinPartyCode(String code) async {
    final roomService = Provider.of<RoomService>(context, listen: false);
    final localStore = Provider.of<LocalStoreService>(context, listen: false);

    AppToast.show(
      context,
      "Connecting to party $code...",
      type: ToastType.info,
    );

    final success = await roomService.joinParty(
      code,
      username: localStore.username,
      userId: localStore.peerId,
    );

    if (!success) {
      if (mounted) {
        AppToast.show(
          context,
          "Could not connect to room. Verify the room code and internet/Wi-Fi connection.",
          type: ToastType.error,
          duration: const Duration(seconds: 4),
        );
      }
      return;
    }

    if (mounted) {
      AppToast.show(
        context,
        "Connected to party! Live sync active.",
        type: ToastType.success,
      );
    }

    final room = roomService.state;
    if (room != null &&
        (room.streamUrl.isNotEmpty || room.mediaId.isNotEmpty) &&
        mounted) {
      final roomServerId = room.serverId ?? '';
      final roomServerName = room.serverName ?? '';
      StreamResult? streamRes;
      Server? syncedSrv = roomServerId.isNotEmpty
          ? Server(
              id: roomServerId,
              name: roomServerName.isNotEmpty
                  ? roomServerName
                  : 'Synced Server',
            )
          : null;
      if (room.streamUrl.isNotEmpty) {
        streamRes = StreamResult(
          sources: [
            StreamSource(url: room.streamUrl, quality: "1080p", isM3U8: true),
          ],
          subtitles: [],
          headers: room.headers ?? {},
          provider: roomServerName.isNotEmpty ? roomServerName : null,
        );
      } else if (room.mediaId.isNotEmpty) {
        try {
          if (roomServerId.isNotEmpty) {
            streamRes = await _api.getSources(roomServerId, title: room.title);
          }
          if (streamRes == null || streamRes.sources.isEmpty) {
            final srvId = room.episodeId.isNotEmpty
                ? room.episodeId
                : room.mediaId;
            final servers = await _api.getServers(srvId, title: room.title);
            if (servers.isNotEmpty) {
              syncedSrv ??= servers.first;
              streamRes = await _api.getSources(
                servers.first.id,
                title: room.title,
              );
            }
          }
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.of(context).push(
        PlayerScreen.createRoute(
          title: room.title,
          streamUrl: room.streamUrl.isNotEmpty
              ? room.streamUrl
              : ((streamRes != null && streamRes.sources.isNotEmpty)
                    ? streamRes.sources.first.url
                    : ''),
          mediaId: room.mediaId,
          episodeId: room.episodeId,
          initialRoomCode: code,
          streamResult: streamRes,
          selectedServer: syncedSrv,
        ),
      );
    } else if (mounted) {
      AppToast.show(
        context,
        "Joined party $code",
        type: ToastType.success,
        duration: const Duration(seconds: 2),
      );
    }
  }

  void _showActivePartySheet(
    BuildContext context,
    RoomService roomService, {
    bool openChat = false,
  }) {
    final code = roomService.currentRoomId ?? "";
    int activeTab = openChat ? 1 : 0; // 0 = Members, 1 = Chat

    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final liveRs = Provider.of<RoomService>(sheetCtx);
          final parts = liveRs.state?.participants ?? [];
          final palette = AppColors.of(sheetCtx);
          final cardFill = (palette.isDark ? Colors.black : Colors.white)
              .withValues(alpha: 0.25);
          return SizedBox(
            height:
                MediaQuery.of(sheetCtx).size.height *
                (activeTab == 1 ? 0.68 : 0.56),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.groups_rounded,
                          color: AppColors.accentBright,
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Party $code",
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5,
                              ),
                            ),
                            Text(
                              "${parts.length} online",
                              style: const TextStyle(
                                color: AppColors.accentBright,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.copy_rounded,
                            color: palette.iconMuted,
                            size: 19,
                          ),
                          tooltip: "Copy Party Code",
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: code));
                            AppToast.show(
                              context,
                              "Party code copied",
                              type: ToastType.success,
                              duration: const Duration(seconds: 2),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Members | Chat Segmented Switcher
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.glassBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setSheetState(() => activeTab = 0),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: activeTab == 0
                                  ? AppColors.accent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Members (${parts.length})',
                              style: TextStyle(
                                color: activeTab == 0
                                    ? Colors.white
                                    : palette.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setSheetState(() => activeTab = 1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: activeTab == 1
                                  ? AppColors.accent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Chat',
                                  style: TextStyle(
                                    color: activeTab == 1
                                        ? Colors.white
                                        : palette.textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (liveRs.unreadCount > 0 &&
                                    activeTab != 1) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.accentBright,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${liveRs.unreadCount}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: activeTab == 1
                      ? RoomChatDrawer(
                          roomService: liveRs,
                          embeddedInSheet: true,
                          onClose: () => Navigator.of(sheetCtx).pop(),
                        )
                      : ListView(
                          children: [
                            if (liveRs.state != null &&
                                liveRs.state!.streamUrl.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: cardFill,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.accent.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.movie_filter_rounded,
                                      color: AppColors.accentBright,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        liveRs.state!.title.isNotEmpty
                                            ? liveRs.state!.title
                                            : 'Film',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.accent,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Rejoin',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                      onPressed: () {
                                        Navigator.of(sheetCtx).pop();
                                        _joinActivePartyStream(liveRs.state!);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            for (final p in parts)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: cardFill,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: palette.glassBorder,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 13,
                                      backgroundColor: p.isHost
                                          ? AppColors.accent
                                          : palette.surfaceBorder,
                                      child: Text(
                                        p.username.isNotEmpty
                                            ? p.username[0].toUpperCase()
                                            : 'U',
                                        style: TextStyle(
                                          color: p.isHost
                                              ? Colors.white
                                              : palette.textPrimary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.username,
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          if (p.activityStatus != null &&
                                              p.activityStatus!.isNotEmpty)
                                            Text(
                                              p.activityStatus!,
                                              style: TextStyle(
                                                color: palette.textSecondary,
                                                fontSize: 11,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (p.isHost)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent.withValues(
                                            alpha: 0.3,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: const Text(
                                          'HOST',
                                          style: TextStyle(
                                            color: AppColors.accentBright,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(color: Colors.redAccent),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.exit_to_app_rounded, size: 17),
                    label: const Text(
                      "Leave Party",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      liveRs.leaveParty();
                      Navigator.of(sheetCtx).pop();
                      AppToast.show(
                        context,
                        "Left watch party",
                        type: ToastType.info,
                        duration: const Duration(seconds: 2),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showMobileFiltersSheet() {
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final palette = AppColors.of(context);
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "Filter Content",
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _selectedFilter = 0;
                          _selectedGenre = "All";
                          _selectedYear = "All Years";
                          _usingBackendFilteredItems = false;
                        });
                        setSheetState(() {});
                        _loadTrending();
                        Navigator.of(ctx).pop();
                      },
                      child: const Text(
                        "Reset All",
                        style: TextStyle(
                          color: AppColors.accentBright,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                Divider(color: palette.divider),
                Text(
                  "Category",
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildSheetFilterChip(0, "All", _selectedFilter == 0, () {
                      setState(() => _selectedFilter = 0);
                      setSheetState(() {});
                      _applyHomeFilters();
                    }),
                    _buildSheetFilterChip(
                      1,
                      "Anime & Animation",
                      _selectedFilter == 1,
                      () {
                        setState(() => _selectedFilter = 1);
                        setSheetState(() {});
                        _applyHomeFilters();
                      },
                    ),
                    _buildSheetFilterChip(
                      2,
                      "Movies",
                      _selectedFilter == 2,
                      () {
                        setState(() => _selectedFilter = 2);
                        setSheetState(() {});
                        _applyHomeFilters();
                      },
                    ),
                    _buildSheetFilterChip(
                      3,
                      "TV Series",
                      _selectedFilter == 3,
                      () {
                        setState(() => _selectedFilter = 3);
                        setSheetState(() {});
                        _applyHomeFilters();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  "Genre",
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _genres.map((g) {
                    final sel = _selectedGenre == g;
                    return _buildSheetFilterChip(0, g, sel, () {
                      setState(() => _selectedGenre = g);
                      setSheetState(() {});
                      _applyHomeFilters();
                    });
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Text(
                  "Release Year",
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _years.map((y) {
                    final sel = _selectedYear == y;
                    return _buildSheetFilterChip(0, y, sel, () {
                      setState(() => _selectedYear = y);
                      setSheetState(() {});
                      _applyHomeFilters();
                    });
                  }).toList(),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      "Apply Filters",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSheetFilterChip(
    int idx,
    String label,
    bool isSelected,
    VoidCallback onTap,
  ) {
    final palette = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accent : palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.accent : palette.surfaceBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : palette.textPrimary,
            fontWeight: FontWeight.w500,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildPartyWidget(BuildContext context, bool isMobile) {
    final roomService = Provider.of<RoomService>(context);
    final styleMode = resolveAppSurfaceStyle(context);
    final isGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final palette = AppColors.of(context);

    if (roomService.isInParty) {
      final code = roomService.currentRoomId ?? "";
      final memberCount = roomService.state?.participants.length ?? 1;

      final activePill = InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showActivePartySheet(context, roomService),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: (isGlass || isFrosted)
                ? palette.glassFill.withValues(
                    alpha: palette.isDark ? 0.42 : 0.72,
                  )
                : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.accentBright.withValues(alpha: 0.55),
              width: 1.1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: Colors.greenAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.groups_rounded,
                color: AppColors.accentBright,
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                "Party: $code ($memberCount)",
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              if (roomService.unreadCount > 0) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentBright,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    roomService.unreadCount > 9
                        ? '9+'
                        : '${roomService.unreadCount}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: palette.textSecondary,
                size: 16,
              ),
            ],
          ),
        ),
      );
      return _wrapFrostedSurface(
        radius: 20,
        isGlass: isGlass,
        isFrosted: isFrosted,
        child: activePill,
      );
    }

    if (isMobile) {
      return IconButton(
        icon: const Icon(
          Icons.group_add_rounded,
          color: AppColors.accentBright,
          size: 21,
        ),
        tooltip: "Watch Party",
        onPressed: _showPartyDialog,
      );
    }

    final desktopBtn = InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: _showPartyDialog,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isGlass
              ? palette.glassFill.withValues(
                  alpha: palette.isDark ? 0.25 : 0.45,
                )
              : (isFrosted
                    ? (palette.isDark
                          ? const Color(0x9E1C0A12)
                          : const Color(0xB8FFFFFF))
                    : Colors.transparent),
          borderRadius: BorderRadius.circular(20),
          border: isGlass
              ? null
              : Border.all(color: AppColors.accentMid.withValues(alpha: 0.65)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.group_add_rounded,
              color: AppColors.accentBright,
              size: 18,
            ),
            SizedBox(width: 7),
            Text(
              "Watch Party",
              style: TextStyle(
                color: AppColors.accentBright,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
    return _wrapFrostedSurface(
      radius: 20,
      isGlass: isGlass,
      isFrosted: isFrosted,
      child: desktopBtn,
    );
  }

  Widget _wrapFrostedSurface({
    required Widget child,
    required double radius,
    required bool isGlass,
    required bool isFrosted,
    bool blurBackdrop = true,
  }) {
    if (isGlass) {
      return LiquidGlassCard(
        borderRadius: radius,
        blurBackdrop: blurBackdrop,
        includeShadow: false,
        child: child,
      );
    }
    if (isFrosted) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
          child: child,
        ),
      );
    }
    return child;
  }

  Widget _buildCategoryChip(int index, String label, {bool isPinned = false}) {
    final isSelected = _selectedFilter == index;
    final palette = AppColors.of(context);
    final styleMode = resolveAppSurfaceStyle(context);
    final isGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final isFrosted = styleMode == UiSurfaceStyle.frosted;

    final innerLabel = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.accent.withValues(
                alpha: (isGlass || isFrosted) ? 0.78 : 1.0,
              )
            : (isGlass
                  ? palette.glassFill.withValues(
                      alpha: palette.isDark ? 0.25 : 0.45,
                    )
                  : (isFrosted
                        ? (palette.isDark
                              ? Colors.white.withValues(alpha: 0.10)
                              : Colors.white.withValues(alpha: 0.56))
                        : palette.surfaceElevated)),
        borderRadius: BorderRadius.circular(18),
        border: isGlass
            ? null
            : Border.all(
                color: isSelected
                    ? AppColors.accentBright.withValues(alpha: 0.75)
                    : (isFrosted
                          ? Colors.white.withValues(
                              alpha: palette.isDark ? 0.20 : 0.78,
                            )
                          : palette.surfaceBorder),
              ),
      ),
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : palette.textPrimary,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            shadows: ((isGlass || isFrosted) && palette.isDark)
                ? AppColors.frostedTextShadows
                : null,
          ),
        ),
      ),
    );

    return AnimatedPressable(
      onTap: () => _selectFilter(index),
      child: _wrapFrostedSurface(
        radius: 18,
        isGlass: isGlass,
        isFrosted: isFrosted,
        blurBackdrop: isPinned || isFrosted,
        child: innerLabel,
      ),
    );
  }

  Widget _buildFilterBarContent(
    BuildContext context,
    bool isMobile, {
    required bool isPinned,
  }) {
    final palette = AppColors.of(context);
    final styleMode = resolveAppSurfaceStyle(context);
    final isGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final hasActiveFilter =
        _selectedGenre != "All" ||
        _selectedYear != "All Years" ||
        _selectedFilter != 0;

    Widget wrapBatch(Widget child) =>
        isGlass ? LiquidGlassBatch(child: child) : child;

    if (isMobile) {
      final pillChild = InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _showMobileFiltersSheet,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: hasActiveFilter
                ? AppColors.accent.withValues(
                    alpha: (isGlass || isFrosted) ? 0.72 : 0.22,
                  )
                : (isGlass
                      ? Colors.transparent
                      : (isFrosted
                            ? (palette.isDark
                                  ? Colors.white.withValues(alpha: 0.11)
                                  : Colors.white.withValues(alpha: 0.56))
                            : palette.surfaceElevated)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isGlass
                  ? Colors.white.withValues(alpha: 0.22)
                  : (hasActiveFilter
                        ? AppColors.accentBright.withValues(alpha: 0.72)
                        : (isFrosted
                              ? Colors.white.withValues(
                                  alpha: palette.isDark ? 0.22 : 0.78,
                                )
                              : palette.surfaceBorder)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.tune_rounded,
                size: 15,
                color: hasActiveFilter
                    ? ((isGlass || isFrosted)
                          ? Colors.white
                          : AppColors.accentBright)
                    : palette.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                hasActiveFilter ? "Filters • Active" : "Filters",
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: hasActiveFilter
                      ? ((isGlass || isFrosted)
                            ? Colors.white
                            : AppColors.accentBright)
                      : palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      );

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 6.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                _searchController.text.trim().isNotEmpty
                    ? 'Results for "${_searchController.text.trim()}"'
                    : _selectedGenre != "All"
                    ? "$_selectedGenre Titles"
                    : _selectedFilter == 1
                    ? "Anime & Animation"
                    : _selectedFilter == 2
                    ? "Movies"
                    : _selectedFilter == 3
                    ? "TV Series"
                    : "Discover Categories",
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  letterSpacing: -0.2,
                  shadows: palette.isDark ? AppColors.frostedTextShadows : null,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            _wrapFrostedSurface(
              radius: 20,
              isGlass: isGlass && isPinned,
              isFrosted: isFrosted,
              blurBackdrop: true,
              child: pillChild,
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 6.0),
      child: wrapBatch(
        Row(
          children: [
            _buildCategoryChip(0, "All", isPinned: isPinned),
            const SizedBox(width: 8),
            _buildCategoryChip(1, "Anime", isPinned: isPinned),
            const SizedBox(width: 8),
            _buildCategoryChip(2, "Movies", isPinned: isPinned),
            const SizedBox(width: 8),
            _buildCategoryChip(3, "TV Series", isPinned: isPinned),
            const SizedBox(width: 12),
            Container(height: 20, width: 1, color: palette.surfaceBorder),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: _genres.map((g) {
                    final isSel = _selectedGenre == g;
                    final chipInner = Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isSel
                            ? AppColors.accent.withValues(
                                alpha: (isGlass || isFrosted) ? 0.78 : 1.0,
                              )
                            : (isGlass
                                  ? palette.glassFill.withValues(
                                      alpha: palette.isDark ? 0.25 : 0.45,
                                    )
                                  : (isFrosted
                                        ? (palette.isDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.10,
                                                )
                                              : Colors.white.withValues(
                                                  alpha: 0.56,
                                                ))
                                        : palette.surfaceElevated)),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: isGlass
                            ? null
                            : Border.all(
                                color: isSel
                                    ? AppColors.accentBright.withValues(
                                        alpha: 0.75,
                                      )
                                    : (isFrosted
                                          ? Colors.white.withValues(
                                              alpha: palette.isDark
                                                  ? 0.20
                                                  : 0.78,
                                            )
                                          : palette.surfaceBorder),
                              ),
                      ),
                      child: Center(
                        child: Text(
                          g,
                          style: TextStyle(
                            color: isSel ? Colors.white : palette.textPrimary,
                            fontWeight: isSel
                                ? FontWeight.bold
                                : FontWeight.w500,
                            fontSize: 11.5,
                            shadows: ((isGlass || isFrosted) && palette.isDark)
                                ? AppColors.frostedTextShadows
                                : null,
                          ),
                        ),
                      ),
                    );
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: AnimatedPressable(
                        onTap: () {
                          final val = !isSel || g == "All";
                          setState(() => _selectedGenre = val ? g : "All");
                          _applyHomeFilters();
                        },
                        child: _wrapFrostedSurface(
                          radius: 18,
                          isGlass: isGlass,
                          isFrosted: isFrosted,
                          blurBackdrop: isPinned || isFrosted,
                          child: chipInner,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GlassDropdown<String>(
              value: _selectedYear,
              items: _years,
              labelOf: (y) => y,
              onChanged: (val) {
                setState(() => _selectedYear = val);
                _applyHomeFilters();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _restoreFromFloating(PlaybackService playbackService) {
    final player = playbackService.player;
    final controller = playbackService.controller;
    final mediaId = playbackService.mediaId ?? '';
    final epId = playbackService.episodeId;
    final title = playbackService.title ?? '';
    final subtitle = playbackService.subtitle;
    final streamUrl = playbackService.streamUrl ?? '';
    final streamResult = playbackService.streamResult;

    playbackService.restore();

    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: title,
        subtitle: subtitle,
        streamUrl: streamUrl,
        mediaId: mediaId,
        episodeId: epId,
        streamResult: streamResult,
        existingPlayer: player,
        existingController: controller,
        animateFromMiniPlayer: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final playbackService = Provider.of<PlaybackService>(context);
    final roomService = Provider.of<RoomService>(context);
    final palette = AppColors.of(context);
    final mq = MediaQuery.of(context);
    final screenWidth = mq.size.width;
    final topPad = mq.padding.top;
    final isMobile = screenWidth < 600;

    return KeyboardListener(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: ProgressiveBlurScrollRegion(
                topExtent: _isFilterBarPinned
                    ? topPad + kToolbarHeight + 76
                    : topPad + kToolbarHeight + 8,
                sigma: 28.0,
                edgeIntensity: _isFilterBarPinned ? 0.22 : 0.16,
                child: RefreshIndicator(
                  color: AppColors.accentBright,
                  backgroundColor: palette.surfaceElevated,
                  edgeOffset: topPad + kToolbarHeight,
                  onRefresh: () async {
                    await _loadTrending();
                    await _loadRecentHistory();
                    await _seedInitialDiscoveryShelves();
                  },
                  child: CustomScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: SizedBox(height: topPad + kToolbarHeight + 22),
                      ),
                      // Row 1: Top Popular Today Auto-Cycling Carousel
                      if (_items.isNotEmpty)
                        SliverToBoxAdapter(
                          child: _PopularCarousel(
                            items: _items.take(6).toList(),
                            height: isMobile ? 185 : 230,
                          ),
                        ),

                      // Row 2: Recently Watched >
                      if (_recentHistory.isNotEmpty)
                        SliverToBoxAdapter(
                          child: _buildRecentlyWatchedRow(isMobile),
                        ),

                      // Active Party Stream Card & Live Members
                      SliverToBoxAdapter(
                        child: Consumer<RoomService>(
                          builder: (context, rs, _) {
                            if (!rs.isInParty) return const SizedBox.shrink();
                            return const ActivePartyCard();
                          },
                        ),
                      ),

                      // Category & Genre Filters (pinned below header once scrolled past)
                      SliverToBoxAdapter(
                        child: KeyedSubtree(
                          key: _filterAnchorKey,
                          child: Visibility(
                            visible: !_isFilterBarPinned,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: _buildFilterBarContent(
                              context,
                              isMobile,
                              isPinned: false,
                            ),
                          ),
                        ),
                      ),

                      // Filtered/Error/Loading or Infinite Lazy Category Shelves
                      if (_isLoading &&
                          _items.isEmpty &&
                          _discoveryShelves.isEmpty)
                        SliverToBoxAdapter(
                          child: HomeFeedSkeleton(isMobile: isMobile),
                        )
                      else if (_error != null && _items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 420),
                              margin: const EdgeInsets.all(24),
                              child: LiquidGlassCard(
                                borderRadius: 20,
                                blurBackdrop: true,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 28,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: Colors.redAccent.withValues(
                                          alpha: 0.15,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.cloud_off_rounded,
                                        color: Colors.redAccent,
                                        size: 36,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      "Connection Interrupted",
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 17,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    AnimatedPressable(
                                      pressedScale: 0.94,
                                      onTap: () {
                                        _loadTrending();
                                        _seedInitialDiscoveryShelves();
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 22,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.refresh_rounded,
                                              size: 18,
                                              color: Colors.white,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              "Retry Connection",
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        )
                      else if (_selectedFilter != 0 ||
                          _selectedGenre != 'All' ||
                          _selectedYear != 'All Years' ||
                          _searchController.text.trim().isNotEmpty) ...[
                        if (_filteredItems.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: Container(
                                constraints: const BoxConstraints(
                                  maxWidth: 440,
                                ),
                                margin: const EdgeInsets.all(24),
                                child: LiquidGlassCard(
                                  borderRadius: 20,
                                  blurBackdrop: true,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 28,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.search_off_rounded,
                                        color: AppColors.accent,
                                        size: 36,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        "No titles match filters",
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      TextButton.icon(
                                        icon: Icon(
                                          Icons.refresh_rounded,
                                          size: 16,
                                          color: palette.textSecondary,
                                        ),
                                        label: Text(
                                          "Reset All Filters",
                                          style: TextStyle(
                                            color: palette.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() {
                                            _selectedFilter = 0;
                                            _selectedGenre = "All";
                                            _selectedYear = "All Years";
                                            _usingBackendFilteredItems = false;
                                          });
                                          _loadTrending();
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              isMobile ? 12 : 20,
                              8,
                              isMobile ? 12 : 20,
                              20,
                            ),
                            sliver: SliverGrid(
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: isMobile ? 180 : 220,
                                    childAspectRatio: 0.65,
                                    crossAxisSpacing: isMobile ? 10 : 16,
                                    mainAxisSpacing: isMobile ? 10 : 16,
                                  ),
                              delegate: SliverChildBuilderDelegate(
                                (context, index) =>
                                    _buildMediaCard(_filteredItems[index]),
                                childCount: _filteredItems.length,
                              ),
                            ),
                          ),
                      ] else ...[
                        // Infinite Lazy Category Shelves
                        SliverList(
                          delegate: SliverChildBuilderDelegate((context, idx) {
                            final shelf = _discoveryShelves[idx];
                            return _buildCategoryShelf(
                              shelf.title,
                              shelf.items,
                              isMobile,
                            );
                          }, childCount: _discoveryShelves.length),
                        ),
                        // Trending Spotlight tail when backend discover yields nothing yet
                        if (_discoveryShelves.isEmpty &&
                            _filteredItems.isNotEmpty)
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              isMobile ? 12 : 20,
                              8,
                              isMobile ? 12 : 20,
                              20,
                            ),
                            sliver: SliverGrid(
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: isMobile ? 180 : 220,
                                    childAspectRatio: 0.65,
                                    crossAxisSpacing: isMobile ? 10 : 16,
                                    mainAxisSpacing: isMobile ? 10 : 16,
                                  ),
                              delegate: SliverChildBuilderDelegate(
                                (context, index) =>
                                    _buildMediaCard(_filteredItems[index]),
                                childCount: _filteredItems.length,
                              ),
                            ),
                          ),
                        if (_isLoadingNextShelf)
                          SliverToBoxAdapter(
                            child: CategoryShelfSkeleton(isMobile: isMobile),
                          ),
                      ],

                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: playbackService.isFloating ? 250 : 110,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            if (_isFilterBarPinned)
              Positioned(
                top: topPad + kToolbarHeight,
                left: 0,
                right: 0,
                child: _buildFilterBarContent(
                  context,
                  isMobile,
                  isPinned: true,
                ),
              ),

            if (_pendingPartyInvite != null)
              _buildStickyPartyInviteCard(topPad),

            if (roomService.isInParty && roomService.latestPopupMessage != null)
              Positioned(
                right: 14,
                top:
                    topPad +
                    kToolbarHeight +
                    (_pendingPartyInvite != null ? 108.0 : 8.0),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      roomService.dismissPopup();
                      _showActivePartySheet(
                        context,
                        roomService,
                        openChat: true,
                      );
                    },
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 260),
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated.withValues(
                          alpha: 0.94,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.accentBright.withValues(alpha: 0.55),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.chat_bubble_rounded,
                            color: AppColors.accentBright,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  roomService.latestPopupMessage!.username,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.accentBright,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  roomService.latestPopupMessage!.isSpoiler
                                      ? 'Spoiler • Tap to open'
                                      : roomService.latestPopupMessage!.message,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: Colors.white60,
                            ),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 24,
                              minHeight: 24,
                            ),
                            onPressed: roomService.dismissPopup,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            Positioned(
              right: 16,
              bottom: (isMobile ? 96.0 : 84.0) + mq.padding.bottom,
              child: BackToTopGlassButton(
                visible: _showBackToTop,
                onPressed: () {
                  if (_scrollController.hasClients) {
                    _scrollController.animateTo(
                      0,
                      duration: const Duration(milliseconds: 520),
                      curve: Curves.easeOutCubic,
                    );
                  }
                },
              ),
            ),

            // Translucent header controls over single-pass progressive fade blur
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: kToolbarHeight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 12 : 20,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: palette.background.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: AppColors.accentMid.withValues(
                                alpha: 0.45,
                              ),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.accent.withValues(alpha: 0.35),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.all(5),
                          child: Image.asset(
                            'assets/branding/logo_primary.png',
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RichText(
                              text: TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'Jaki',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                      letterSpacing: -0.3,
                                      shadows: palette.isDark
                                          ? AppColors.frostedTextShadows
                                          : null,
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'Flix',
                                    style: TextStyle(
                                      color: palette.accentBright,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17,
                                      letterSpacing: -0.3,
                                      shadows: palette.isDark
                                          ? AppColors.frostedTextShadows
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!isMobile)
                              Text(
                                'SHARED CINEMA & SYNC PARTY',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 8.5,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w700,
                                  shadows: palette.isDark
                                      ? AppColors.frostedTextShadows
                                      : null,
                                ),
                              ),
                          ],
                        ),
                        const Spacer(),
                        _buildMeshStatusBadge(context, isMobile),
                        const SizedBox(width: 8),
                        _buildPartyWidget(context, isMobile),
                        const SizedBox(width: 8),
                        Consumer<LocalStoreService>(
                          builder: (context, localStore, _) {
                            final uname = localStore.username;
                            final styleMode = resolveAppSurfaceStyle(context);
                            final isGlass =
                                styleMode == UiSurfaceStyle.liquidGlass;
                            final isFrosted =
                                styleMode == UiSurfaceStyle.frosted;
                            final profilePill = InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => ProfileNameModal.show(context),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: isMobile ? 8 : 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isGlass
                                      ? palette.glassFill.withValues(
                                          alpha: palette.isDark ? 0.25 : 0.45,
                                        )
                                      : (isFrosted
                                            ? (palette.isDark
                                                  ? const Color(0x9E1C0A12)
                                                  : const Color(0xB8FFFFFF))
                                            : palette.surfaceElevated
                                                  .withValues(alpha: 0.84)),
                                  borderRadius: BorderRadius.circular(20),
                                  border: isGlass
                                      ? null
                                      : Border.all(
                                          color: isFrosted
                                              ? (palette.isDark
                                                    ? Colors.white.withValues(
                                                        alpha: 0.16,
                                                      )
                                                    : Colors.white.withValues(
                                                        alpha: 0.85,
                                                      ))
                                              : palette.surfaceBorder,
                                        ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 12,
                                      backgroundColor: AppColors.accent,
                                      child: Text(
                                        uname.isNotEmpty
                                            ? uname[0].toUpperCase()
                                            : 'U',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    if (!isMobile) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        uname,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                            return _wrapFrostedSurface(
                              radius: 20,
                              isGlass: isGlass,
                              isFrosted: isFrosted,
                              child: profilePill,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentlyWatchedRow(bool isMobile) {
    final visible = _recentHistory.take(12).toList();
    final palette = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            isMobile ? 14 : 20,
            14,
            isMobile ? 14 : 20,
            8,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: widget.onNavigateHistory,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Recently Watched',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.accentBright,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        ScrollableShelf(
          height: isMobile ? 146 : 162,
          padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20),
          itemCount: visible.length,
          itemBuilder: (ctx, idx) {
            final hist = visible[idx];
            final item = MediaItem(
              id: hist.mediaId,
              title: hist.title,
              type:
                  (hist.mediaId.contains('movie') ||
                      hist.mediaId.startsWith('dm-') ||
                      ((hist.episodeId ?? '').isEmpty &&
                          !hist.mediaId.contains('tv')))
                  ? 'movie'
                  : 'tv',
              poster: hist.poster,
            );
            return GestureDetector(
              onTap: () =>
                  MediaOverviewModal.show(context, item, resumeItem: hist),
              child: SizedBox(
                width: isMobile ? 114 : 132,
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: palette.surfaceBorder),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            hist.poster.isNotEmpty
                                ? Image.network(
                                    hist.poster,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        _buildPlaceholderPoster(item),
                                  )
                                : _buildPlaceholderPoster(item),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: hist.watchedInParty
                                      ? AppColors.accent.withValues(alpha: 0.9)
                                      : Colors.black.withValues(alpha: 0.68),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: hist.watchedInParty
                                        ? AppColors.accentBright.withValues(
                                            alpha: 0.7,
                                          )
                                        : Colors.white.withValues(alpha: 0.2),
                                    width: 0.7,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      hist.watchedInParty
                                          ? Icons.groups_rounded
                                          : Icons.person_rounded,
                                      size: 9.5,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 2.5),
                                    Text(
                                      hist.watchedInParty ? 'Party' : 'Solo',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: LinearProgressIndicator(
                                value: hist.progressPercent,
                                minHeight: 3,
                                backgroundColor: Colors.black54,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppColors.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text(
                          hist.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildCategoryShelf(
    String title,
    List<MediaItem> items,
    bool isMobile,
  ) {
    if (items.isEmpty) return const SizedBox.shrink();
    return ExpandableShelf(
      key: ValueKey('shelf-$title'),
      title: title,
      isMobile: isMobile,
      itemCount: items.length,
      itemBuilder: (ctx, idx) => _buildMediaCard(items[idx]),
    );
  }

  Widget _buildPlaceholderPoster(MediaItem item) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E2238), Color(0xFF111422)],
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.movie_filter_rounded,
                color: AppColors.accent,
                size: 28,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              item.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              (item.year != null && item.year!.trim().isNotEmpty)
                  ? item.year!.trim()
                  : 'TBA',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaCard(MediaItem item) {
    final rating = item.rating ?? '7.5';
    final palette = AppColors.of(context);

    return AnimatedPressable(
      pressedScale: 0.96,
      onTap: () => MediaOverviewModal.show(context, item),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(AppRadii.md),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.35 : 0.08,
              ),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: palette.surfaceBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Poster
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  item.poster.isNotEmpty
                      ? Image.network(
                          item.poster,
                          fit: BoxFit.cover,
                          frameBuilder:
                              (context, child, frame, wasSynchronouslyLoaded) {
                                if (wasSynchronouslyLoaded) return child;
                                return AnimatedOpacity(
                                  opacity: frame == null ? 0.0 : 1.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: AppMotion.easeOut,
                                  child: child,
                                );
                              },
                          errorBuilder: (context, error, stackTrace) =>
                              _buildPlaceholderPoster(item),
                        )
                      : _buildPlaceholderPoster(item),

                  // Overlay gradient
                  Positioned.fill(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.transparent,
                            Color(0xDD000000),
                          ],
                          stops: [0.0, 0.5, 1.0],
                        ),
                      ),
                    ),
                  ),

                  // Quality Tag (bottom-left to avoid colliding with top rating badge on narrow cards)
                  if (item.quality != null)
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          item.quality!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),

                  // Rating badge (top left)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Colors.amber,
                            size: 12,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            rating,
                            style: const TextStyle(
                              color: Colors.amber,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Age Rating badge (top right, before tap)
                  if (buildAgeRatingBadge(item.ageRating) case final ageBadge?)
                    Positioned(top: 8, right: 8, child: ageBadge),

                  // Play Button hint
                  Positioned(
                    bottom: 8,
                    right: 8,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.accentBright.withValues(alpha: 0.65),
                          width: 1.0,
                        ),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Title & Meta Info
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        (item.year != null && item.year!.trim().isNotEmpty)
                            ? item.year!.trim()
                            : 'TBA',
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 11,
                        ),
                      ),
                      if (item.duration != null &&
                          item.duration!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          item.duration!,
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ] else if (item.type == 'tv') ...[
                        const SizedBox(width: 6),
                        const Text(
                          'Series',
                          style: TextStyle(
                            color: AppColors.accentBright,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PopularCarousel extends StatefulWidget {
  final List<MediaItem> items;
  final double height;

  const _PopularCarousel({required this.items, required this.height});

  @override
  State<_PopularCarousel> createState() => _PopularCarouselState();
}

class _PopularCarouselState extends State<_PopularCarousel>
    with SingleTickerProviderStateMixin {
  late final PageController _pageController;
  late final AnimationController _progressController;
  int _currentPage = 0;
  bool _isPointerDown = false;
  bool _isScrolling = false;
  Timer? _restartDebounce;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.92);
    _progressController =
        AnimationController(vsync: this, duration: const Duration(seconds: 5))
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _advanceToNextPage();
            }
          });
    if (widget.items.length > 1) {
      _progressController.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant _PopularCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.length > 1) {
      if (!_isPointerDown &&
          !_isScrolling &&
          !_progressController.isAnimating) {
        _progressController.forward(from: 0.0);
      }
    } else {
      _progressController.stop();
    }
  }

  void _advanceToNextPage() {
    if (!mounted ||
        widget.items.length <= 1 ||
        !_pageController.hasClients ||
        _isPointerDown ||
        _isScrolling) {
      return;
    }
    final next = (_currentPage + 1) % widget.items.length;
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 780),
      curve: AppMotion.easeOut,
    );
    _progressController.forward(from: 0.0);
  }

  void _pauseAndResetProgress() {
    _restartDebounce?.cancel();
    _progressController.stop();
    _progressController.value = 0.0;
  }

  void _scheduleSingleRestart() {
    _restartDebounce?.cancel();
    if (!mounted || widget.items.length <= 1 || _isPointerDown || _isScrolling)
      return;
    _restartDebounce = Timer(const Duration(milliseconds: 55), () {
      if (!mounted ||
          widget.items.length <= 1 ||
          _isPointerDown ||
          _isScrolling)
        return;
      _progressController.forward(from: 0.0);
    });
  }

  @override
  void dispose() {
    _restartDebounce?.cancel();
    _progressController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final palette = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Text(
            'Top Popular Today',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
        SizedBox(
          height: widget.height,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              _isPointerDown = true;
              _pauseAndResetProgress();
            },
            onPointerUp: (_) {
              _isPointerDown = false;
              if (!_isScrolling) {
                _scheduleSingleRestart();
              }
            },
            onPointerCancel: (_) {
              _isPointerDown = false;
              if (!_isScrolling) {
                _scheduleSingleRestart();
              }
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollStartNotification) {
                  _isScrolling = true;
                  _pauseAndResetProgress();
                } else if (notification is ScrollEndNotification) {
                  _isScrolling = false;
                  if (!_isPointerDown) {
                    _scheduleSingleRestart();
                  }
                }
                return false;
              },
              child: PageView.builder(
                controller: _pageController,
                itemCount: widget.items.length,
                onPageChanged: (idx) {
                  setState(() => _currentPage = idx);
                },
                itemBuilder: (ctx, idx) {
                  final item = widget.items[idx];
                  final banner = item.banner ?? '';
                  final imgUrl = banner.isNotEmpty ? banner : item.poster;
                  final rating = item.rating ?? '';
                  final year = item.year ?? '';
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: GestureDetector(
                      onTap: () {
                        _scheduleSingleRestart();
                        MediaOverviewModal.show(context, item);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(AppRadii.lg),
                        ),
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadii.lg),
                          border: Border.all(color: palette.surfaceBorder),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (imgUrl.isNotEmpty)
                              Image.network(
                                imgUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Color(0xCC0D0C11),
                                    Color(0xF20D0C11),
                                  ],
                                  stops: [0.35, 0.78, 1.0],
                                ),
                              ),
                            ),
                            Positioned(
                              left: 14,
                              right: 14,
                              bottom: 12,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      if (rating.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.amber.withValues(
                                              alpha: 0.18,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: Colors.amber.withValues(
                                                alpha: 0.45,
                                              ),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.star_rounded,
                                                color: AppColors.ratingAmber,
                                                size: 12,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                rating,
                                                style: const TextStyle(
                                                  color: AppColors.ratingAmber,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      const SizedBox(width: 8),
                                      Text(
                                        year.trim().isNotEmpty
                                            ? year.trim()
                                            : 'TBA',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.10,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          item.type == 'tv'
                                              ? 'Series'
                                              : 'Movie',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _progressController,
            builder: (context, _) {
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.items.length, (idx) {
                  final active = idx == _currentPage;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (!_pageController.hasClients) return;
                      _pauseAndResetProgress();
                      _pageController.animateToPage(
                        idx,
                        duration: const Duration(milliseconds: 520),
                        curve: AppMotion.easeOut,
                      );
                      _scheduleSingleRestart();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 4,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        width: active ? 28 : 6,
                        height: 5,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: active
                              ? AppColors.accent.withValues(alpha: 0.28)
                              : (palette.isDark
                                    ? Colors.white.withValues(alpha: 0.20)
                                    : Colors.black.withValues(alpha: 0.16)),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: active
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: widget.items.length > 1
                                      ? _progressController.value.clamp(
                                          0.0,
                                          1.0,
                                        )
                                      : 1.0,
                                  heightFactor: 1.0,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppColors.accentBright.withValues(
                                        alpha: 0.88,
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ],
    );
  }
}
