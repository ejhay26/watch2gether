import 'package:flutter/material.dart';
import '../../constants/theme.dart';
import '../../models/media_item.dart';
import '../../services/api_service.dart';
import '../components/app_skeleton.dart';
import '../components/liquid_glass.dart';
import '../media/media_overview_modal.dart';

class ExploreScreen extends StatefulWidget {
  final FocusNode? searchFocusNode;

  const ExploreScreen({super.key, this.searchFocusNode});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final TextEditingController _searchController = TextEditingController();
  late final FocusNode _focusNode;
  List<MediaItem> _results = [];
  List<MediaItem> _asianBrowseItems = [];
  bool _isLoading = true;
  bool _loadingAsianBrowse = false;
  String _activeFilter = 'All';
  String _lastQuery = '';

  static const _filters = ['All', 'Movies', 'TV Shows', 'Anime', 'Asian'];

  @override
  void initState() {
    super.initState();
    _focusNode = widget.searchFocusNode ?? FocusNode();
    _loadInitialExplore();
  }

  @override
  void dispose() {
    _searchController.dispose();
    if (widget.searchFocusNode == null) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialExplore() async {
    setState(() => _isLoading = true);
    try {
      final items = await ApiService().getTrending();
      if (mounted) {
        setState(() {
          _results = items;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadAsianBrowseItems() async {
    if (_loadingAsianBrowse) return;
    setState(() {
      _loadingAsianBrowse = true;
      _isLoading = true;
    });
    try {
      final lists = await Future.wait([
        ApiService().getDiscoverCategory('asian_dramas'),
        ApiService().getDiscoverCategory('philippine_cinema'),
        ApiService().getDiscoverCategory('asian_movies'),
      ]);
      final merged = <MediaItem>[];
      final seen = <String>{};
      final maxLen = lists.fold<int>(0, (prev, l) => l.length > prev ? l.length : prev);
      for (int i = 0; i < maxLen; i++) {
        for (final list in lists) {
          if (i < list.length) {
            final it = list[i];
            if (seen.add(it.id)) {
              merged.add(it);
            }
          }
        }
      }
      if (mounted) {
        setState(() {
          _asianBrowseItems = merged;
          _isLoading = false;
          _loadingAsianBrowse = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadingAsianBrowse = false;
        });
      }
    }
  }

  Future<void> _performSearch() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) {
      _lastQuery = '';
      await _loadInitialExplore();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _lastQuery = q;
    });
    try {
      final items = await ApiService().search(q);
      if (mounted) {
        setState(() {
          _results = items;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<MediaItem> get _filteredResults {
    if (_activeFilter == 'All') return _results;
    if (_activeFilter == 'Movies') {
      return _results.where((e) => e.type == 'movie').toList();
    }
    if (_activeFilter == 'TV Shows') {
      return _results.where((e) => e.type == 'tv').toList();
    }
    if (_activeFilter == 'Anime') {
      return _results.where((e) => e.id.startsWith('anime-') || (e.genres ?? []).any((g) => g.toLowerCase().contains('anime'))).toList();
    }
    if (_activeFilter == 'Asian' && _lastQuery.isEmpty) {
      return _asianBrowseItems;
    }
    return _results;
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredResults;
    final mq = MediaQuery.of(context);
    final palette = AppColors.of(context);
    final screenWidth = mq.size.width;
    final topPad = mq.padding.top;
    final crossAxisCount = screenWidth > 1100 ? 6 : (screenWidth > 750 ? 4 : 3);

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: ProgressiveBlurScrollRegion(
              topExtent: topPad + 64,
              sigma: 18.0,
              edgeIntensity: 0.08,
              child: SafeArea(
                bottom: false,
                child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Search Bar with dedicated Submit/Search button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(AppRadii.md),
                        border: Border.all(color: palette.surfaceBorder),
                      ),
                      child: TextField(
                        controller: _searchController,
                        focusNode: _focusNode,
                        style: TextStyle(color: palette.textPrimary, fontSize: 14.5),
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _performSearch(),
                        decoration: InputDecoration(
                          hintText: 'Search movies, series, anime...',
                          hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
                          prefixIcon: Icon(Icons.search_rounded, color: palette.iconMuted, size: 20),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: Icon(Icons.close_rounded, color: palette.iconMuted, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    _lastQuery = '';
                                    setState(() {});
                                    if (_activeFilter == 'Asian' && _asianBrowseItems.isEmpty) {
                                      _loadAsianBrowseItems();
                                    } else {
                                      _loadInitialExplore();
                                    }
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _performSearch,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                      ),
                      child: const Icon(Icons.arrow_forward_rounded, size: 20),
                    ),
                  ),
                ],
              ),
            ),

            // Filter Pills
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _filters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, idx) {
                  final f = _filters[idx];
                  final selected = _activeFilter == f;
                  return AnimatedPressable(
                    onTap: () {
                      setState(() => _activeFilter = f);
                      if (f == 'Asian' && _lastQuery.isEmpty && _asianBrowseItems.isEmpty) {
                        _loadAsianBrowseItems();
                      }
                    },
                    child: AnimatedContainer(
                      duration: AppMotion.fast,
                      curve: AppMotion.easeOut,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? AppColors.accent : palette.surface,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(
                          color: selected ? AppColors.accentBright.withValues(alpha: 0.65) : palette.surfaceBorder,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        f,
                        style: TextStyle(
                          color: selected ? Colors.white : palette.textSecondary,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                _lastQuery.isEmpty ? 'Explore Popular' : 'Results for "$_lastQuery"',
                style: TextStyle(color: palette.textSecondary, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),

            // Results Grid
            Expanded(
              child: _isLoading
                  ? ExploreGridSkeleton(crossAxisCount: crossAxisCount)
                  : items.isEmpty
                      ? const Center(
                          child: Text(
                            'No titles found.',
                            style: TextStyle(color: Colors.white38, fontSize: 14),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            childAspectRatio: 0.67,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 12,
                          ),
                          itemCount: items.length,
                          itemBuilder: (ctx, idx) {
                            final item = items[idx];
                            return GestureDetector(
                              onTap: () => MediaOverviewModal.show(context, item),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(AppRadii.md),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.surface,
                                    borderRadius: BorderRadius.circular(AppRadii.md),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (item.poster.isNotEmpty)
                                        Image.network(
                                          item.poster,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Center(
                                            child: Icon(Icons.movie_rounded, color: Colors.white24, size: 32),
                                          ),
                                        ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
                                          decoration: const BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [Colors.transparent, Colors.black87],
                                            ),
                                          ),
                                          child: Text(
                                            item.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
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
            ),
          ],
        ),
            ),
            ),
          ),
        ],
      ),
    );
  }
}
