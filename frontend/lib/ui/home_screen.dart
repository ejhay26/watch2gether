import 'dart:async';
import '../models/history_model.dart';
import '../models/room_models.dart';
import '../services/app_update_service.dart';
import '../services/room_service.dart';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import '../constants/theme.dart';
import '../models/media_item.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/local_store_service.dart';
import '../services/p2p_mesh_service.dart';
import '../services/playback_service.dart';
import 'components/active_party_card.dart';
import 'components/app_toast.dart';
import 'components/in_app_update_dialog.dart';
import 'components/liquid_glass.dart';
import 'components/profile_name_modal.dart';
import 'auth/auth_modal.dart';
import 'auth/profile_dialog.dart';
import 'media/media_overview_modal.dart';
import 'player/player_screen.dart';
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

  List<MediaItem> _items = [];
  List<WatchHistoryItem> _recentHistory = [];
  final List<({String title, String category, int page, List<MediaItem> items})> _discoveryShelves = [];
  int _nextShelfCursor = 0;
  bool _isLoadingNextShelf = false;
  int _consecutiveEmptyShelves = 0;
  bool _isLoading = true;
  String? _error;
  int _selectedFilter = 0; // 0: All / Trending, 1: Anime & Animation, 2: Movies, 3: TV Series
  String _selectedGenre = "All";
  String _selectedYear = "All Years";

  static const List<({String category, String title})> _categoryCatalog = [
    (category: 'popular_movies', title: 'Popular Movies Now'),
    (category: 'popular_tv', title: 'Trending Series Now'),
    (category: 'anime_series', title: 'Popular Anime Now'),
    (category: 'asian_dramas', title: 'Asian Dramas & Series'),
    (category: 'philippine_cinema', title: 'Philippine Cinema'),
    (category: 'korean_dramas', title: 'Korean Dramas'),
    (category: 'thai_chinese_asian', title: 'Thai, Chinese & Indonesian'),
    (category: 'asian_movies', title: 'Asian Films Spotlight'),
    (category: 'philippine_series', title: 'Philippine Series'),
    (category: 'action_thrillers', title: 'Action & Thrillers'),
    (category: 'scifi_fantasy', title: 'Sci-Fi & Fantasy'),
    (category: 'top_rated_movies', title: 'Critically Acclaimed Films'),
    (category: 'comedy_hits', title: 'Comedy Hits'),
    (category: 'drama_series', title: 'Modern Drama Series'),
    (category: 'animation_picks', title: 'Animation Spotlight'),
    (category: 'horror_nights', title: 'Horror & Suspense'),
    (category: 'top_rated_tv', title: 'Top Rated TV'),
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

  List<MediaItem> get _filteredItems {
    return _items.where((it) {
      // 1. Genre filter
      if (_selectedGenre != "All") {
        final query = _selectedGenre.toLowerCase();
        final title = it.title.toLowerCase();
        final overview = (it.overview ?? "").toLowerCase();
        if (!title.contains(query) && !overview.contains(query)) {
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
        if (_selectedYear == "2020-2022" && (y < 2020 || y > 2022)) return false;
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
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _scrollController.addListener(_onHomeScroll);
    _loadTrending();
    _loadRecentHistory();
    _seedInitialDiscoveryShelves();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final roomService = Provider.of<RoomService>(context, listen: false);
      roomService.onPartyPlayPrompt = (mediaId, title, streamUrl, episodeId, headers) {
        if (!mounted) return;
        _showPartyPromptBanner(mediaId, title, streamUrl, episodeId, headers);
      };
      _runAfterIntro(_handleStartupPrompts);
    });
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
    Future.delayed(const Duration(milliseconds: 2400), () {
      if (!executed) {
        executed = true;
        SplashLoadingScreen.introCompleted.removeListener(listener);
        if (mounted) action();
      }
    });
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
    if (_isLoadingNextShelf || !_scrollController.hasClients) return;
    if (_selectedFilter != 0 || _selectedGenre != 'All' || _selectedYear != 'All Years' || _searchController.text.trim().isNotEmpty) {
      return;
    }
    final pos = _scrollController.position;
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
    } catch (_) {}
  }

  Future<void> _seedInitialDiscoveryShelves() async {
    if (_isLoadingNextShelf) return;
    setState(() {
      _isLoadingNextShelf = true;
      _discoveryShelves.clear();
      _nextShelfCursor = 0;
      _consecutiveEmptyShelves = 0;
    });

    const initialCount = 4;
    final descs = List.generate(initialCount, (i) {
      final idx = i % _categoryCatalog.length;
      final page = (i ~/ _categoryCatalog.length) + 1;
      return (desc: _categoryCatalog[idx], page: page);
    });
    _nextShelfCursor = initialCount;

    try {
      final batches = await Future.wait(
        descs.map((d) => _api.getDiscoverCategory(d.desc.category, page: d.page)),
      );
      if (!mounted) return;
      int emptyRun = 0;
      setState(() {
        for (int i = 0; i < descs.length; i++) {
          final batch = batches[i];
          if (batch.isEmpty) {
            emptyRun++;
          } else {
            emptyRun = 0;
            _discoveryShelves.add((
              title: descs[i].page > 1 ? '${descs[i].desc.title} • More' : descs[i].desc.title,
              category: descs[i].desc.category,
              page: descs[i].page,
              items: batch,
            ));
          }
        }
        _consecutiveEmptyShelves = emptyRun;
        _isLoadingNextShelf = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureScrollableViewportFilled());
    } catch (_) {
      if (mounted) setState(() => _isLoadingNextShelf = false);
    }
  }

  void _ensureScrollableViewportFilled() {
    if (!mounted || _isLoadingNextShelf || _consecutiveEmptyShelves >= 3) return;
    if (_selectedFilter != 0 || _selectedGenre != 'All' || _selectedYear != 'All Years' || _searchController.text.trim().isNotEmpty) {
      return;
    }
    if (_discoveryShelves.length >= 6 || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent < 240) {
      _loadNextDiscoveryShelf();
    }
  }

  Future<void> _loadNextDiscoveryShelf() async {
    if (_isLoadingNextShelf || _consecutiveEmptyShelves >= 3) return;
    setState(() => _isLoadingNextShelf = true);

    final desc = _categoryCatalog[_nextShelfCursor % _categoryCatalog.length];
    final page = (_nextShelfCursor ~/ _categoryCatalog.length) + 1;
    _nextShelfCursor++;

    try {
      final batch = await _api.getDiscoverCategory(desc.category, page: page);
      if (!mounted) return;
      if (batch.isEmpty) {
        _consecutiveEmptyShelves++;
        setState(() => _isLoadingNextShelf = false);
        return;
      }
      _consecutiveEmptyShelves = 0;
      setState(() {
        _discoveryShelves.add((
          title: page > 1 ? '${desc.title} • More' : desc.title,
          category: desc.category,
          page: page,
          items: batch,
        ));
        _isLoadingNextShelf = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureScrollableViewportFilled());
    } catch (_) {
      if (mounted) setState(() => _isLoadingNextShelf = false);
    }
  }

  @override
  void dispose() {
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
        if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
          windowManager.isFullScreen().then((isFull) {
            windowManager.setFullScreen(!isFull);
          });
        }
      }
    }
  }

  Future<void> _selectFilter(int index) async {
    setState(() {
      _selectedFilter = index;
      _isLoading = true;
      _error = null;
    });
    try {
      if (index == 0) {
        final items = await _api.getTrending();
        setState(() {
          _items = items;
          _isLoading = false;
        });
      } else if (index == 1) {
        final results = await _api.search('Anime');
        setState(() {
          _items = results;
          _isLoading = false;
        });
      } else if (index == 2) {
        final items = await _api.getTrending();
        setState(() {
          _items = items.where((it) => it.type == 'movie').toList();
          _isLoading = false;
        });
      } else if (index == 3) {
        final items = await _api.getTrending();
        setState(() {
          _items = items.where((it) => it.type == 'tv' || it.id.startsWith('anime-')).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Failed to load content';
        _isLoading = false;
      });
    }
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


  void _showPartyPromptBanner(String mediaId, String title, String streamUrl, String episodeId, Map<String, String>? headers) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 15),
        backgroundColor: const Color(0xFF1E2235),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
        content: Row(
          children: [
            const Icon(Icons.movie_filter_rounded, color: AppColors.accent, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Party Started Watching!", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(title, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
        action: SnackBarAction(
          label: "JOIN STREAM",
          textColor: AppColors.accent,
          onPressed: () {
            final rs = Provider.of<RoomService>(context, listen: false);
            final streamRes = StreamResult(
              sources: [StreamSource(url: streamUrl, quality: "1080p", isM3U8: true)],
              subtitles: [],
              headers: headers ?? {},
            );
            Navigator.of(context).push(
              PlayerScreen.createRoute(
                title: title,
                streamUrl: streamUrl,
                mediaId: mediaId,
                episodeId: episodeId,
                initialRoomCode: rs.currentRoomId,
                streamResult: streamRes,
              ),
            );
          },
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

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Watch Party',
      barrierColor: Colors.black.withOpacity(0.75),
      transitionDuration: const Duration(milliseconds: 240),
      transitionBuilder: (ctx, anim, secondaryAnim, child) {
        final curve = CurvedAnimation(parent: anim, curve: AppMotion.easeOut);
        return ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curve),
          child: FadeTransition(
            opacity: curve,
            child: child,
          ),
        );
      },
      pageBuilder: (ctx, anim1, anim2) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF161928),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Colors.white12),
          ),
          title: const Row(
            children: [
              Icon(Icons.groups_rounded, color: AppColors.accent, size: 22),
              SizedBox(width: 10),
              Text("Watch Party", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
              Spacer(),
              Icon(Icons.lock_rounded, color: Colors.greenAccent, size: 16),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Mode Toggle Bar (Online Worldwide vs Local LAN)
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C0E1A),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setDialogState(() => isLanMode = false),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: !isLanMode ? AppColors.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.public_rounded, size: 15, color: !isLanMode ? Colors.white : Colors.white70),
                                const SizedBox(width: 6),
                                Text(
                                  "Worldwide Cloud",
                                  style: TextStyle(
                                    color: !isLanMode ? Colors.white : Colors.white70,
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
                              color: isLanMode ? AppColors.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.wifi_rounded, size: 15, color: isLanMode ? Colors.white : Colors.white70),
                                const SizedBox(width: 6),
                                Text(
                                  "Local LAN",
                                  style: TextStyle(
                                    color: isLanMode ? Colors.white : Colors.white70,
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
                      : "Direct peer-to-peer playback sync over your local Wi-Fi network without requiring internet. Encrypted with AES-256.",
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.0, height: 1.35),
                ),
                const SizedBox(height: 14),

                // Display Name Input Field
                const Text(
                  "YOUR DISPLAY NAME",
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.person_outline_rounded, color: AppColors.accent, size: 18),
                    hintText: "Enter your name",
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: const Color(0xFF0F111D),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 14),

                // Host LAN Network Indicator (Shown only in LAN mode)
                if (isLanMode && roomService.availableHostIps.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F111D),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.wifi_rounded, color: Colors.greenAccent, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Physical LAN IP: ${roomService.hostIpAddress ?? roomService.availableHostIps.first}",
                            style: const TextStyle(color: Colors.white70, fontSize: 11, fontFamily: 'monospace'),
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
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: isCreating
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Icon(!isLanMode ? Icons.public_rounded : Icons.add_circle_outline_rounded, size: 20),
                  label: Text(
                    isCreating
                        ? "Initializing Encrypted Party..."
                        : (!isLanMode ? "Host Worldwide Party" : "Host Local LAN Party"),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  onPressed: isCreating ? null : () async {
                    final customName = nameController.text.trim();
                    if (customName.isNotEmpty) {
                      localStore.updateUsername(customName);
                    }
                    setDialogState(() => isCreating = true);
                    final code = await roomService.startParty(
                      username: customName.isNotEmpty ? customName : localStore.username,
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

                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      Expanded(child: Divider(color: Colors.white12)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Text("OR JOIN PARTY", style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.0)),
                      ),
                      Expanded(child: Divider(color: Colors.white12)),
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
                    color: AppColors.accent,
                    fontSize: 15,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: InputDecoration(
                    hintText: "ROOM CODE (e.g. SKY-942) OR IP",
                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 13, letterSpacing: 0.5),
                    counterText: "",
                    prefixIcon: const Icon(Icons.pin_rounded, color: AppColors.textSecondary, size: 18),
                    filled: true,
                    fillColor: const Color(0xFF0F111D),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text("Join Party", style: TextStyle(fontWeight: FontWeight.bold)),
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
              ],
            ),
          ),
          actions: [
            TextButton(
              child: const Text("Cancel", style: TextStyle(color: AppColors.textSecondary)),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  void _showMeshStatusSheet(BuildContext context, P2PMeshService mesh) {
    final localStore = Provider.of<LocalStoreService>(context, listen: false);
    final mode = mesh.mode;
    final ip = mesh.localIpAddress ?? "127.0.0.1";
    final port = localStore.meshDirectPort;
    final peerId = localStore.peerId;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.all(16),
            child: LiquidGlassCard(
              borderRadius: 24,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.hub_rounded, color: AppColors.accent, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "Peer-to-Peer Mesh Node",
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                            Text(
                              mode == MeshConnectionMode.directLanHost
                                  ? "Hosting Direct LAN Mesh Room"
                                  : mode == MeshConnectionMode.directLanClient
                                      ? "Connected to LAN Peer Node"
                                      : "Local Sovereign Standalone Node",
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white60),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F111D),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text("Local IP Address", style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            Row(
                              children: [
                                Text(ip, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontFamily: 'monospace', fontSize: 13)),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: ip));
                                    AppToast.show(context, "IP $ip copied to clipboard", type: ToastType.success);
                                  },
                                  child: const Icon(Icons.copy_rounded, size: 14, color: AppColors.accent),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Divider(color: Colors.white10, height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text("Mesh Port", style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            Text("$port", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontFamily: 'monospace', fontSize: 13)),
                          ],
                        ),
                        const Divider(color: Colors.white10, height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text("Node Peer ID", style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            Text(peerId, style: const TextStyle(color: AppColors.accentBright, fontWeight: FontWeight.bold, fontFamily: 'monospace', fontSize: 12)),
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
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text("Refresh IP"),
                          onPressed: () async {
                            await mesh.detectLocalIp();
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (mounted) AppToast.show(context, "IP refreshed: ${mesh.localIpAddress ?? 'N/A'}", type: ToastType.info);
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
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.groups_rounded, size: 18),
                          label: const Text("Watch Party", style: TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _showPartyDialog();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMeshStatusBadge(BuildContext context, bool isMobile) {
    return Consumer<P2PMeshService>(
      builder: (context, mesh, _) {
        final isConnected = mesh.isConnected;
        final mode = mesh.mode;

        Color dotColor;
        String label;

        if (mode == MeshConnectionMode.directLanHost) {
          dotColor = Colors.greenAccent;
          label = isMobile ? "HOST" : "MESH HOST (:8888)";
        } else if (mode == MeshConnectionMode.directLanClient) {
          dotColor = Colors.cyanAccent;
          label = isMobile ? "PEER" : "MESH PEER";
        } else {
          dotColor = AppColors.textMuted;
          label = isMobile ? "P2P" : "SOVEREIGN P2P";
        }

        return AnimatedPressable(
          pressedScale: 0.94,
          onTap: () => _showMeshStatusSheet(context, mesh),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 8 : 10,
              vertical: isMobile ? 5 : 6,
            ),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isConnected
                    ? dotColor.withValues(alpha: 0.6)
                    : Colors.white.withValues(alpha: 0.12),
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
                    color: isConnected ? Colors.white : AppColors.textSecondary,
                    fontSize: isMobile ? 10 : 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _joinActivePartyStream(RoomStateData room) async {
    final roomService = Provider.of<RoomService>(context, listen: false);
    StreamResult? streamRes;
    if (room.headers != null && room.headers!.isNotEmpty) {
      streamRes = StreamResult(
        sources: [StreamSource(url: room.streamUrl, quality: "1080p", isM3U8: true)],
        subtitles: [],
        headers: room.headers!,
      );
    } else if (room.mediaId.isNotEmpty) {
      try {
        final srvId = room.episodeId.isNotEmpty ? room.episodeId : room.mediaId;
        final servers = await _api.getServers(srvId, title: room.title);
        if (servers.isNotEmpty) {
          streamRes = await _api.getSources(servers.first.id, title: room.title);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: room.title,
        streamUrl: (streamRes != null && streamRes.sources.isNotEmpty) ? streamRes.sources.first.url : room.streamUrl,
        mediaId: room.mediaId,
        episodeId: room.episodeId,
        initialRoomCode: roomService.currentRoomId,
        streamResult: streamRes,
      ),
    );
  }

  Widget _buildActivePartyStreamBanner(BuildContext context, RoomService roomService, bool isMobile) {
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
            child: const Icon(Icons.movie_filter_rounded, color: AppColors.accent, size: 22),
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
    if (room != null && room.streamUrl.isNotEmpty && mounted) {
      StreamResult? streamRes;
      if (room.headers != null && room.headers!.isNotEmpty) {
        streamRes = StreamResult(
          sources: [StreamSource(url: room.streamUrl, quality: "1080p", isM3U8: true)],
          subtitles: [],
          headers: room.headers!,
        );
      } else if (room.mediaId.isNotEmpty) {
        try {
          final srvId = room.episodeId.isNotEmpty ? room.episodeId : room.mediaId;
          final servers = await _api.getServers(srvId, title: room.title);
          if (servers.isNotEmpty) {
            streamRes = await _api.getSources(servers.first.id, title: room.title);
          }
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.of(context).push(
        PlayerScreen.createRoute(
          title: room.title,
          streamUrl: (streamRes != null && streamRes.sources.isNotEmpty) ? streamRes.sources.first.url : room.streamUrl,
          mediaId: room.mediaId,
          episodeId: room.episodeId,
          initialRoomCode: code,
          streamResult: streamRes,
        ),
      );
    } else if (mounted) {
      AppToast.show(
        context,
        "Joined party $code",
        type: ToastType.success,
      );
    }
  }

  void _showActivePartySheet(BuildContext context, RoomService roomService) {
    final code = roomService.currentRoomId ?? "";
    final parts = roomService.state?.participants ?? [];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161928),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.groups_rounded, color: AppColors.accent, size: 24),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("Party Session", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
                        Text("Party Code: $code", style: const TextStyle(color: AppColors.accentBright, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1.5)),
                      ],
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 20),
                  tooltip: "Copy Party Code",
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    AppToast.show(
                      context,
                      "Party Code $code copied to clipboard!",
                      type: ToastType.success,
                    );
                  },
                ),
              ],
            ),
            const Divider(color: Colors.white12, height: 24),
            if (roomService.state != null && roomService.state!.streamUrl.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F111D),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.movie_filter_rounded, color: AppColors.accent, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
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
                                "CURRENTLY STREAMING",
                                style: TextStyle(
                                  color: AppColors.accent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            roomService.state!.title.isNotEmpty ? roomService.state!.title : "Film",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label: const Text(
                        "Rejoin",
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _joinActivePartyStream(roomService.state!);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            Text("Members Online (${parts.length})", style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: parts.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, i) {
                  final p = parts[i];
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F111D),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: p.isHost ? AppColors.accent : Colors.white24,
                          child: Text(p.username.isNotEmpty ? p.username[0].toUpperCase() : "U", style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(p.username, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        if (p.isHost)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text("HOST", style: TextStyle(color: AppColors.accentBright, fontSize: 9.5, fontWeight: FontWeight.bold)),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                label: const Text("Leave Party", style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () {
                  roomService.leaveParty();
                  Navigator.of(ctx).pop();
                  AppToast.show(
                    context,
                    "Left watch party",
                    type: ToastType.info,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMobileFiltersSheet() {
    final sheetPalette = AppColors.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: sheetPalette.surfaceElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final palette = AppColors.of(context);
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: palette.surfaceBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text("Filter Content", style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _selectedFilter = 0;
                            _selectedGenre = "All";
                            _selectedYear = "All Years";
                          });
                          setSheetState(() {});
                          _loadTrending();
                          Navigator.of(ctx).pop();
                        },
                        child: const Text("Reset All", style: TextStyle(color: AppColors.accentBright, fontSize: 13)),
                      ),
                    ],
                  ),
                  Divider(color: palette.surfaceBorder),
                  Text("Category", style: TextStyle(color: palette.textSecondary, fontWeight: FontWeight.bold, fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildSheetFilterChip(0, "All", _selectedFilter == 0, () {
                        setState(() => _selectedFilter = 0);
                        setSheetState(() {});
                        _selectFilter(0);
                      }),
                      _buildSheetFilterChip(1, "Anime & Animation", _selectedFilter == 1, () {
                        setState(() => _selectedFilter = 1);
                        setSheetState(() {});
                        _selectFilter(1);
                      }),
                      _buildSheetFilterChip(2, "Movies", _selectedFilter == 2, () {
                        setState(() => _selectedFilter = 2);
                        setSheetState(() {});
                        _selectFilter(2);
                      }),
                      _buildSheetFilterChip(3, "TV Series", _selectedFilter == 3, () {
                        setState(() => _selectedFilter = 3);
                        setSheetState(() {});
                        _selectFilter(3);
                      }),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text("Genre", style: TextStyle(color: palette.textSecondary, fontWeight: FontWeight.bold, fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _genres.map((g) {
                      final sel = _selectedGenre == g;
                      return _buildSheetFilterChip(0, g, sel, () {
                        setState(() => _selectedGenre = g);
                        setSheetState(() {});
                        if (g != "All") {
                          _api.search(g).then((res) {
                            if (mounted) setState(() => _items = res);
                          });
                        }
                      });
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Text("Release Year", style: TextStyle(color: palette.textSecondary, fontWeight: FontWeight.bold, fontSize: 12)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _years.map((y) {
                    final sel = _selectedYear == y;
                    return _buildSheetFilterChip(0, y, sel, () {
                      setState(() => _selectedYear = y);
                      setSheetState(() {});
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
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text("Apply Filters", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSheetFilterChip(int idx, String label, bool isSelected, VoidCallback onTap) {
    final palette = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accent : palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isSelected ? AppColors.accent : palette.surfaceBorder),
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

    if (roomService.isInParty) {
      final code = roomService.currentRoomId ?? "";
      final memberCount = roomService.state?.participants.length ?? 1;

      return InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showActivePartySheet(context, roomService),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF2A2D4A), Color(0xFF1E2135)],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.6), width: 1.2),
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
              const Icon(Icons.groups_rounded, color: AppColors.accentBright, size: 16),
              const SizedBox(width: 4),
              Text(
                "Party: $code ($memberCount)",
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.textSecondary, size: 16),
            ],
          ),
        ),
      );
    }

    if (isMobile) {
      return IconButton(
        icon: const Icon(Icons.group_add_rounded, color: AppColors.accentBright, size: 21),
        tooltip: "Watch Party",
        onPressed: _showPartyDialog,
      );
    }

    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.accentBright,
        side: BorderSide(color: AppColors.accentMid.withValues(alpha: 0.65)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      ),
      icon: const Icon(Icons.group_add_rounded, size: 18),
      label: const Text("Watch Party", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      onPressed: _showPartyDialog,
    );
  }

  Widget _buildCategoryChip(int index, String label) {
    final isSelected = _selectedFilter == index;
    final palette = AppColors.of(context);
    return InkWell(
      onTap: () => _selectFilter(index),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accent : palette.surfaceElevated,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? AppColors.accent : palette.surfaceBorder,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : palette.textSecondary,
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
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

  Widget _buildFloatingMiniPlayer(PlaybackService playbackService) {
    // Hosted globally in MainNavigationShell across Home, Search, History & Settings
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final playbackService = Provider.of<PlaybackService>(context);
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
          children: [
            Positioned.fill(
              child: ProgressiveBlurScrollRegion(
                topExtent: topPad + kToolbarHeight + 8,
                sigma: 22.0,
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
                        child: SizedBox(height: topPad + kToolbarHeight + 14),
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

                  // Category & Genre Filters
                  SliverToBoxAdapter(
                    child: isMobile
                        ? Padding(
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
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: (_selectedGenre != "All" || _selectedYear != "All Years" || _selectedFilter != 0)
                                        ? AppColors.accent.withValues(alpha: 0.15)
                                        : palette.surfaceElevated,
                                    foregroundColor: (_selectedGenre != "All" || _selectedYear != "All Years" || _selectedFilter != 0)
                                        ? AppColors.accentBright
                                        : palette.textPrimary,
                                    side: BorderSide(
                                      color: (_selectedGenre != "All" || _selectedYear != "All Years" || _selectedFilter != 0)
                                          ? AppColors.accentMid
                                          : palette.surfaceBorder,
                                    ),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  ),
                                  icon: Icon(
                                    Icons.tune_rounded,
                                    size: 15,
                                    color: (_selectedGenre != "All" || _selectedYear != "All Years" || _selectedFilter != 0)
                                        ? AppColors.accentBright
                                        : palette.textSecondary,
                                  ),
                                  label: Text(
                                    (_selectedGenre != "All" || _selectedYear != "All Years" || _selectedFilter != 0)
                                        ? "Filters • Active"
                                        : "Filters",
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: _showMobileFiltersSheet,
                                ),
                              ],
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 6.0),
                            child: Row(
                              children: [
                                _buildCategoryChip(0, "All"),
                                const SizedBox(width: 8),
                                _buildCategoryChip(1, "Anime"),
                                const SizedBox(width: 8),
                                _buildCategoryChip(2, "Movies"),
                                const SizedBox(width: 8),
                                _buildCategoryChip(3, "TV Series"),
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
                                        return Padding(
                                          padding: const EdgeInsets.only(right: 6),
                                          child: FilterChip(
                                            showCheckmark: false,
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(AppRadii.pill),
                                            ),
                                            side: BorderSide(
                                              color: isSel ? AppColors.accent : palette.surfaceBorder,
                                            ),
                                            label: Text(g),
                                            selected: isSel,
                                            selectedColor: AppColors.accent,
                                            backgroundColor: palette.surfaceElevated,
                                            labelStyle: TextStyle(
                                              color: isSel ? Colors.white : palette.textPrimary,
                                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                              fontSize: 11.5,
                                            ),
                                            onSelected: (val) {
                                              setState(() => _selectedGenre = val ? g : "All");
                                              if (val && g != "All") {
                                                _api.search(g).then((res) {
                                                  if (mounted) setState(() => _items = res);
                                                });
                                              }
                                            },
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: palette.surfaceElevated,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: palette.surfaceBorder),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: _selectedYear,
                                      dropdownColor: palette.surfaceElevated,
                                      icon: const Icon(Icons.arrow_drop_down, color: AppColors.accent),
                                      style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 12),
                                      items: _years.map((y) => DropdownMenuItem(value: y, child: Text(y))).toList(),
                                      onChanged: (val) {
                                        if (val != null) setState(() => _selectedYear = val);
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),

                  // Filtered/Error/Loading or Infinite Lazy Category Shelves
                  if (_isLoading && _items.isEmpty && _discoveryShelves.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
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
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent.withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.cloud_off_rounded, color: Colors.redAccent, size: 36),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  "Connection Interrupted",
                                  style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
                                ),
                                const SizedBox(height: 20),
                                AnimatedPressable(
                                  pressedScale: 0.94,
                                  onTap: () {
                                    _loadTrending();
                                    _seedInitialDiscoveryShelves();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: AppColors.accent,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.refresh_rounded, size: 18, color: Colors.white),
                                        SizedBox(width: 8),
                                        Text(
                                          "Retry Connection",
                                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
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
                  else if (_selectedFilter != 0 || _selectedGenre != 'All' || _selectedYear != 'All Years' || _searchController.text.trim().isNotEmpty) ...[
                    if (_filteredItems.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 440),
                            margin: const EdgeInsets.all(24),
                            child: LiquidGlassCard(
                              borderRadius: 20,
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.search_off_rounded, color: AppColors.accent, size: 36),
                                  const SizedBox(height: 12),
                                  Text(
                                    "No titles match filters",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
                                  ),
                                  const SizedBox(height: 16),
                                  TextButton.icon(
                                    icon: Icon(Icons.refresh_rounded, size: 16, color: palette.textSecondary),
                                    label: Text("Reset All Filters", style: TextStyle(color: palette.textSecondary, fontSize: 12)),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {
                                        _selectedFilter = 0;
                                        _selectedGenre = "All";
                                        _selectedYear = "All Years";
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
                        padding: EdgeInsets.fromLTRB(isMobile ? 12 : 20, 8, isMobile ? 12 : 20, 20),
                        sliver: SliverGrid(
                          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: isMobile ? 180 : 220,
                            childAspectRatio: 0.65,
                            crossAxisSpacing: isMobile ? 10 : 16,
                            mainAxisSpacing: isMobile ? 10 : 16,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => _buildMediaCard(_filteredItems[index]),
                            childCount: _filteredItems.length,
                          ),
                        ),
                      ),
                  ] else ...[
                    // Infinite Lazy Category Shelves
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, idx) {
                          final shelf = _discoveryShelves[idx];
                          return _buildCategoryShelf(shelf.title, shelf.items, isMobile);
                        },
                        childCount: _discoveryShelves.length,
                      ),
                    ),
                    // Trending Spotlight tail when backend discover yields nothing yet
                    if (_discoveryShelves.isEmpty && _filteredItems.isNotEmpty)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(isMobile ? 12 : 20, 8, isMobile ? 12 : 20, 20),
                        sliver: SliverGrid(
                          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: isMobile ? 180 : 220,
                            childAspectRatio: 0.65,
                            crossAxisSpacing: isMobile ? 10 : 16,
                            mainAxisSpacing: isMobile ? 10 : 16,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => _buildMediaCard(_filteredItems[index]),
                            childCount: _filteredItems.length,
                          ),
                        ),
                      ),
                    if (_isLoadingNextShelf)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                            ),
                          ),
                        ),
                      ),
                  ],

                  SliverToBoxAdapter(
                    child: SizedBox(height: playbackService.isFloating ? 250 : 110),
                  ),
                ],
              ),
            ),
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
                    padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: palette.background.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: AppColors.accentMid.withValues(alpha: 0.45)),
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
                                    text: 'To',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                      letterSpacing: -0.3,
                                      shadows: palette.isDark ? AppColors.frostedTextShadows : null,
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'mo',
                                    style: TextStyle(
                                      color: palette.accentBright,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17,
                                      letterSpacing: -0.3,
                                      shadows: palette.isDark ? AppColors.frostedTextShadows : null,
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
                                  shadows: palette.isDark ? AppColors.frostedTextShadows : null,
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
                            return InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => ProfileNameModal.show(context),
                              child: Container(
                                padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: palette.surfaceElevated.withValues(alpha: 0.84),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: palette.surfaceBorder),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 12,
                                      backgroundColor: AppColors.accent,
                                      child: Text(
                                        uname.isNotEmpty ? uname[0].toUpperCase() : 'U',
                                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    if (!isMobile) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        uname,
                                        style: TextStyle(color: palette.textPrimary, fontSize: 13, fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Floating Mini-Player (PiP on Home screen)
            _buildFloatingMiniPlayer(playbackService),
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
          padding: EdgeInsets.fromLTRB(isMobile ? 14 : 20, 14, isMobile ? 14 : 20, 8),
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
                  const Icon(Icons.chevron_right_rounded, color: AppColors.accentBright, size: 20),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          height: isMobile ? 146 : 162,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20),
            itemCount: visible.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (ctx, idx) {
              final hist = visible[idx];
              final item = MediaItem(
                id: hist.mediaId,
                title: hist.title,
                type: hist.mediaId.contains('tv') || hist.mediaId.startsWith('anime-') ? 'tv' : 'movie',
                poster: hist.poster,
              );
              return GestureDetector(
                onTap: () => MediaOverviewModal.show(context, item),
                child: SizedBox(
                  width: isMobile ? 114 : 132,
                  child: Container(
                    decoration: BoxDecoration(
                      color: palette.surface,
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
                                      errorBuilder: (_, __, ___) => _buildPlaceholderPoster(item),
                                    )
                                  : _buildPlaceholderPoster(item),
                              Positioned(
                                bottom: 0,
                                left: 0,
                                right: 0,
                                child: LinearProgressIndicator(
                                  value: hist.progressPercent,
                                  minHeight: 3,
                                  backgroundColor: Colors.black54,
                                  valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Text(
                            hist.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: palette.textPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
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
      ],
    );
  }

  Widget _buildCategoryShelf(String title, List<MediaItem> items, bool isMobile) {
    if (items.isEmpty) return const SizedBox.shrink();
    final palette = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(isMobile ? 14 : 20, 14, isMobile ? 14 : 20, 8),
          child: Text(
            title,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        ),
        SizedBox(
          height: isMobile ? 216 : 246,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (ctx, idx) => SizedBox(
              width: isMobile ? 132 : 154,
              child: _buildMediaCard(items[idx]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlaceholderPoster(MediaItem item) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1E2238),
            Color(0xFF111422),
          ],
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
            if (item.year != null && item.year!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                item.year!,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                ),
              ),
            ],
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
          border: Border.all(color: palette.surfaceBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: palette.isDark ? 0.35 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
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
                          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                            if (wasSynchronouslyLoaded) return child;
                            return AnimatedOpacity(
                              opacity: frame == null ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 240),
                              curve: AppMotion.easeOut,
                              child: child,
                            );
                          },
                          errorBuilder: (context, error, stackTrace) => _buildPlaceholderPoster(item),
                        )
                      : _buildPlaceholderPoster(item),

                  // Overlay gradient
                  Positioned.fill(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.transparent, Color(0xDD000000)],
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
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star_rounded, color: Colors.amber, size: 12),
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
                        border: Border.all(color: AppColors.accentBright.withValues(alpha: 0.65), width: 1.0),
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18),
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
                      if (item.year != null && item.year!.isNotEmpty)
                        Text(
                          item.year!,
                          style: TextStyle(color: palette.textMuted, fontSize: 11),
                        ),
                      if (item.duration != null && item.duration!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          item.duration!,
                          style: TextStyle(color: palette.textMuted, fontSize: 11),
                        ),
                      ] else if (item.type == 'tv') ...[
                        const SizedBox(width: 6),
                        const Text(
                          'Series',
                          style: TextStyle(color: AppColors.accentBright, fontSize: 11, fontWeight: FontWeight.bold),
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

class _PopularCarouselState extends State<_PopularCarousel> with SingleTickerProviderStateMixin {
  late final PageController _pageController;
  late final AnimationController _progressController;
  int _currentPage = 0;
  bool _isInteracting = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.92);
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..addStatusListener((status) {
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
      if (!_isInteracting && !_progressController.isAnimating) {
        _progressController.forward(from: 0.0);
      }
    } else {
      _progressController.stop();
    }
  }

  void _advanceToNextPage() {
    if (!mounted || widget.items.length <= 1 || !_pageController.hasClients || _isInteracting) {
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
    _isInteracting = true;
    _progressController.stop();
    _progressController.value = 0.0;
  }

  void _restartProgress() {
    _isInteracting = false;
    if (!mounted || widget.items.length <= 1) return;
    _progressController.forward(from: 0.0);
  }

  @override
  void dispose() {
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
            style: TextStyle(color: palette.textPrimary, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.2),
          ),
        ),
        SizedBox(
          height: widget.height,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _pauseAndResetProgress(),
            onPointerUp: (_) => _restartProgress(),
            onPointerCancel: (_) => _restartProgress(),
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollStartNotification && notification.dragDetails != null) {
                  _pauseAndResetProgress();
                } else if (notification is ScrollEndNotification) {
                  _restartProgress();
                }
                return false;
              },
              child: PageView.builder(
                controller: _pageController,
                itemCount: widget.items.length,
                onPageChanged: (idx) {
                  setState(() => _currentPage = idx);
                  if (!_isInteracting) {
                    _progressController.forward(from: 0.0);
                  }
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
                        _restartProgress();
                        MediaOverviewModal.show(context, item);
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.lg),
                        child: Container(
                          decoration: BoxDecoration(
                            color: palette.surface,
                            border: Border.all(color: palette.surfaceBorder),
                            borderRadius: BorderRadius.circular(AppRadii.lg),
                          ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (imgUrl.isNotEmpty)
                            Image.network(
                              imgUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                            ),
                          Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xCC0D0C11), Color(0xF20D0C11)],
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
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.amber.withValues(alpha: 0.18),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.star_rounded, color: AppColors.ratingAmber, size: 12),
                                            const SizedBox(width: 3),
                                            Text(
                                              rating,
                                              style: const TextStyle(color: AppColors.ratingAmber, fontSize: 11, fontWeight: FontWeight.w700),
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (year.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Text(year, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                    ],
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.10),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item.type == 'tv' ? 'Series' : 'Movie',
                                        style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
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
                ),
              );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        AnimatedBuilder(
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
                    _pageController.animateToPage(
                      idx,
                      duration: const Duration(milliseconds: 520),
                      curve: AppMotion.easeOut,
                    );
                    _restartProgress();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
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
                                    ? _progressController.value.clamp(0.0, 1.0)
                                    : 1.0,
                                heightFactor: 1.0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppColors.accentBright.withValues(alpha: 0.88),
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
      ],
    );
  }
}
