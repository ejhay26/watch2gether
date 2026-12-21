import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import '../../constants/theme.dart';
import '../../models/media_item.dart';
import '../../models/settings_model.dart';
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
  final ScrollController _scrollController = ScrollController();
  late final FocusNode _focusNode;
  List<MediaItem> _results = [];
  List<MediaItem> _asianBrowseItems = [];
  bool _isLoading = true;
  bool _loadingAsianBrowse = false;
  bool _showBackToTop = false;
  String _activeFilter = 'All';
  String _selectedGenre = 'All';
  String _selectedYear = 'All Years';
  String _selectedSort = 'popular';
  String _lastQuery = '';
  String? _didYouMean;

  static const _filters = [
    'All',
    'Movies',
    'TV Shows',
    'Anime',
    'Asian',
    'AI Dramas',
  ];
  static const _genres = [
    'All',
    'Zombie',
    'Survival',
    'Horror',
    'Action',
    'Sci-Fi',
    'Thriller',
    'Crime',
    'Comedy',
    'Romance',
    'Drama',
    'Fantasy',
    'Animation',
    'Mystery',
    'Documentary',
  ];
  static const _years = [
    'All Years',
    '2026',
    '2025',
    '2024',
    '2023',
    '2020-2022',
    '2010s',
    '2000s',
    '1990s',
  ];
  static const List<({String id, String label})> _sorts = [
    (id: 'popular', label: 'Popular'),
    (id: 'top_rated', label: 'Top Rated'),
    (id: 'newest', label: 'Newest'),
  ];

  bool get _hasAdvancedFilters =>
      _selectedGenre != 'All' ||
      _selectedYear != 'All Years' ||
      _selectedSort != 'popular';

  String get _backendType => switch (_activeFilter) {
    'Movies' => 'movie',
    'TV Shows' => 'tv',
    'Anime' => 'anime',
    'Asian' => 'asian',
    'AI Dramas' => 'ai_shorts',
    _ => 'all',
  };

  @override
  void initState() {
    super.initState();
    _focusNode = widget.searchFocusNode ?? FocusNode();
    _scrollController.addListener(_onScroll);
    _loadInitialExplore();
  }

  void _onScroll() {
    if (!mounted || !_scrollController.hasClients) return;
    final wantTop = _scrollController.offset > 360;
    if (wantTop != _showBackToTop) {
      setState(() => _showBackToTop = wantTop);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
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
      final maxLen = lists.fold<int>(
        0,
        (prev, l) => l.length > prev ? l.length : prev,
      );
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
      _didYouMean = null;
      await _applyExploreFilters();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _lastQuery = q;
      _didYouMean = null;
    });
    try {
      final res = await ApiService().searchDetailed(
        q,
        type: _backendType == 'all' ? null : _backendType,
        genre: _selectedGenre == 'All' ? null : _selectedGenre.toLowerCase(),
        year: _selectedYear == 'All Years' ? null : _selectedYear,
        sort: _selectedSort,
      );
      if (mounted) {
        setState(() {
          _results = res.items;
          _didYouMean = res.didYouMean;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applySuggestedCorrectionWithoutReload() {
    final suggestion = _didYouMean;
    if (suggestion == null || suggestion.isEmpty) return;
    setState(() {
      _searchController.text = suggestion;
      _searchController.selection = TextSelection.collapsed(
        offset: suggestion.length,
      );
      _lastQuery = suggestion;
      _didYouMean = null;
    });
  }

  Future<void> _applyExploreFilters() async {
    final q = _searchController.text.trim();
    if (q.isNotEmpty) {
      await _performSearch();
      return;
    }
    if (!_hasAdvancedFilters) {
      if (_activeFilter == 'All') {
        await _loadInitialExplore();
        return;
      }
      if (_activeFilter == 'Asian') {
        if (_asianBrowseItems.isEmpty) {
          await _loadAsianBrowseItems();
        } else {
          setState(() => _isLoading = false);
        }
        return;
      }
    }
    setState(() => _isLoading = true);
    try {
      var items = await ApiService().discoverFiltered(
        type: _backendType,
        genre: _selectedGenre == 'All' ? '' : _selectedGenre.toLowerCase(),
        year: _selectedYear == 'All Years' ? '' : _selectedYear,
        sort: _selectedSort,
      );
      if (items.isEmpty &&
          _activeFilter == 'AI Dramas' &&
          !_hasAdvancedFilters) {
        items = await ApiService().getDiscoverCategory('ai_short_series');
      }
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

  void _showFiltersSheet() {
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final palette = AppColors.of(ctx);
          Widget buildChip(String label, bool selected, VoidCallback onTap) {
            return AnimatedPressable(
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: selected ? AppColors.accent : palette.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? AppColors.accentBright
                        : palette.surfaceBorder,
                  ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : palette.textPrimary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            );
          }

          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Explore Filters',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _activeFilter = 'All';
                          _selectedGenre = 'All';
                          _selectedYear = 'All Years';
                          _selectedSort = 'popular';
                        });
                        setSheetState(() {});
                        Navigator.of(ctx).pop();
                        _applyExploreFilters();
                      },
                      child: const Text(
                        'Reset All',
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
                  'Genre',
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
                  children: _genres
                      .map(
                        (g) => buildChip(g, _selectedGenre == g, () {
                          setState(() => _selectedGenre = g);
                          setSheetState(() {});
                        }),
                      )
                      .toList(),
                ),
                const SizedBox(height: 16),
                Text(
                  'Release Year',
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
                  children: _years
                      .map(
                        (y) => buildChip(y, _selectedYear == y, () {
                          setState(() => _selectedYear = y);
                          setSheetState(() {});
                        }),
                      )
                      .toList(),
                ),
                const SizedBox(height: 16),
                Text(
                  'Sort By',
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
                  children: _sorts
                      .map(
                        (s) => buildChip(s.label, _selectedSort == s.id, () {
                          setState(() => _selectedSort = s.id);
                          setSheetState(() {});
                        }),
                      )
                      .toList(),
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
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _applyExploreFilters();
                    },
                    child: const Text(
                      'Apply Filters',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<MediaItem> get _filteredResults {
    if (_activeFilter == 'Asian' &&
        _lastQuery.isEmpty &&
        !_hasAdvancedFilters) {
      return _asianBrowseItems;
    }
    if (_hasAdvancedFilters ||
        _activeFilter == 'AI Dramas' ||
        _activeFilter == 'Asian') {
      return _results;
    }
    if (_activeFilter == 'Movies') {
      return _results.where((e) => e.type == 'movie').toList();
    }
    if (_activeFilter == 'TV Shows') {
      return _results.where((e) => e.type == 'tv').toList();
    }
    if (_activeFilter == 'Anime') {
      return _results
          .where(
            (e) =>
                e.id.startsWith('anime-') ||
                (e.genres ?? []).any((g) => g.toLowerCase().contains('anime')),
          )
          .toList();
    }
    return _results;
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredResults;
    final mq = MediaQuery.of(context);
    final palette = AppColors.of(context);
    final styleMode = resolveAppSurfaceStyle(context);
    final isGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final screenWidth = mq.size.width;
    final topPad = mq.padding.top;
    final crossAxisCount = screenWidth > 1100 ? 6 : (screenWidth > 750 ? 4 : 3);
    final headerClearance = topPad + 150.0;

    final searchFieldWrapper = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
        child: Container(
          decoration: BoxDecoration(
            color: palette.isDark
                ? const Color(0x9E160B1E)
                : const Color(0xB8FFFFFF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: palette.isDark
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.85),
            ),
          ),
          child: TextField(
            controller: _searchController,
            focusNode: _focusNode,
            style: TextStyle(color: palette.textPrimary, fontSize: 14.5),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _performSearch(),
            decoration: InputDecoration(
              hintText: 'Search movies, series, anime, shorts...',
              hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: palette.iconMuted,
                        size: 18,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        _lastQuery = '';
                        _didYouMean = null;
                        setState(() {});
                        _applyExploreFilters();
                      },
                    )
                  : null,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ),
    );

    final Widget searchFieldWidget = Container(
      decoration: BoxDecoration(
        color: isGlass ? Colors.transparent : palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: isGlass ? null : Border.all(color: palette.surfaceBorder),
      ),
      child: TextField(
        controller: _searchController,
        focusNode: _focusNode,
        style: TextStyle(color: palette.textPrimary, fontSize: 14.5),
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _performSearch(),
        decoration: InputDecoration(
          hintText: 'Search movies, series, anime, shorts...',
          hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: palette.iconMuted,
                    size: 18,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    _lastQuery = '';
                    _didYouMean = null;
                    setState(() {});
                    _applyExploreFilters();
                  },
                )
              : null,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );

    final Widget searchSubmitContent = Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 15),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(
          alpha: (isGlass || isFrosted) ? 0.72 : 1.0,
        ),
        borderRadius: BorderRadius.circular(16),
        border: isFrosted
            ? Border.all(color: Colors.white.withValues(alpha: 0.20))
            : null,
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_rounded, color: Colors.white, size: 19),
          SizedBox(width: 6),
          Text(
            'Search',
            style: TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );

    final Widget floatingHeaderRow = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: isGlass
                    ? LiquidGlassCard(
                        borderRadius: 16,
                        blurBackdrop: true,
                        includeShadow: false,
                        child: searchFieldWidget,
                      )
                    : (isFrosted ? searchFieldWrapper : searchFieldWidget),
              ),
              const SizedBox(width: 10),
              AnimatedPressable(
                pressedScale: 0.94,
                onTap: _performSearch,
                child: isGlass
                    ? LiquidGlassCard(
                        borderRadius: 16,
                        blurBackdrop: true,
                        includeShadow: false,
                        height: 48,
                        child: searchSubmitContent,
                      )
                    : (isFrosted
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(
                                  sigmaX: 16.0,
                                  sigmaY: 16.0,
                                ),
                                child: searchSubmitContent,
                              ),
                            )
                          : searchSubmitContent),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _filters.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, idx) {
              if (idx == _filters.length) {
                final active = _hasAdvancedFilters;
                final filterBtnInner = AnimatedContainer(
                  duration: AppMotion.fast,
                  curve: AppMotion.easeOut,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? AppColors.accent.withValues(
                            alpha: (isGlass || isFrosted) ? 0.78 : 1.0,
                          )
                        : (isGlass
                              ? Colors.transparent
                              : (isFrosted
                                    ? (palette.isDark
                                          ? Colors.white.withValues(alpha: 0.10)
                                          : Colors.white.withValues(
                                              alpha: 0.56,
                                            ))
                                    : palette.surface)),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: isGlass
                        ? null
                        : Border.all(
                            color: active
                                ? AppColors.accentBright.withValues(alpha: 0.75)
                                : (isFrosted
                                      ? Colors.white.withValues(
                                          alpha: palette.isDark ? 0.20 : 0.78,
                                        )
                                      : palette.surfaceBorder),
                          ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 14,
                        color: active ? Colors.white : AppColors.accentBright,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        active ? 'Filters • Active' : 'Filters',
                        style: TextStyle(
                          color: active ? Colors.white : palette.textPrimary,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w600,
                          fontSize: 12.5,
                          shadows: ((isGlass || isFrosted) && palette.isDark)
                              ? AppColors.frostedTextShadows
                              : null,
                        ),
                      ),
                    ],
                  ),
                );
                return AnimatedPressable(
                  onTap: _showFiltersSheet,
                  child: isGlass
                      ? LiquidGlassCard(
                          borderRadius: AppRadii.pill,
                          blurBackdrop: true,
                          includeShadow: false,
                          child: filterBtnInner,
                        )
                      : (isFrosted
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: 14.0,
                                    sigmaY: 14.0,
                                  ),
                                  child: filterBtnInner,
                                ),
                              )
                            : filterBtnInner),
                );
              }

              final f = _filters[idx];
              final selected = _activeFilter == f;
              final pillInner = AnimatedContainer(
                duration: AppMotion.fast,
                curve: AppMotion.easeOut,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(
                          alpha: (isGlass || isFrosted) ? 0.78 : 1.0,
                        )
                      : (isGlass
                            ? Colors.transparent
                            : (isFrosted
                                  ? (palette.isDark
                                        ? Colors.white.withValues(alpha: 0.10)
                                        : Colors.white.withValues(alpha: 0.56))
                                  : palette.surface)),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: isGlass
                      ? null
                      : Border.all(
                          color: selected
                              ? AppColors.accentBright.withValues(alpha: 0.75)
                              : (isFrosted
                                    ? Colors.white.withValues(
                                        alpha: palette.isDark ? 0.20 : 0.78,
                                      )
                                    : palette.surfaceBorder),
                        ),
                ),
                alignment: Alignment.center,
                child: Text(
                  f,
                  style: TextStyle(
                    color: selected ? Colors.white : palette.textPrimary,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    fontSize: 12.5,
                    shadows: ((isGlass || isFrosted) && palette.isDark)
                        ? AppColors.frostedTextShadows
                        : null,
                  ),
                ),
              );
              return AnimatedPressable(
                onTap: () {
                  setState(() => _activeFilter = f);
                  _applyExploreFilters();
                },
                child: isGlass
                    ? LiquidGlassCard(
                        borderRadius: AppRadii.pill,
                        blurBackdrop: true,
                        includeShadow: false,
                        child: pillInner,
                      )
                    : (isFrosted
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(
                                  sigmaX: 14.0,
                                  sigmaY: 14.0,
                                ),
                                child: pillInner,
                              ),
                            )
                          : pillInner),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child:
              (_didYouMean != null &&
                  _didYouMean!.isNotEmpty &&
                  _lastQuery.isNotEmpty)
              ? Text.rich(
                  TextSpan(
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      shadows: palette.isDark
                          ? AppColors.frostedTextShadows
                          : null,
                    ),
                    children: [
                      TextSpan(
                        text:
                            'Search result found for "$_lastQuery", did you mean ',
                      ),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: GestureDetector(
                          onTap: _applySuggestedCorrectionWithoutReload,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Text(
                              _didYouMean!,
                              style: TextStyle(
                                color: AppColors.accentBright,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                decoration: TextDecoration.underline,
                                decorationColor: AppColors.accentBright,
                                shadows: palette.isDark
                                    ? AppColors.frostedTextShadows
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const TextSpan(text: '?'),
                      if (_selectedGenre != 'All')
                        TextSpan(text: ' • $_selectedGenre'),
                      if (_selectedYear != 'All Years')
                        TextSpan(text: ' • $_selectedYear'),
                      if (_selectedSort != 'popular')
                        TextSpan(
                          text: _selectedSort == 'top_rated'
                              ? ' • Top Rated'
                              : ' • Newest',
                        ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                )
              : Text(
                  [
                    _lastQuery.isEmpty
                        ? (_activeFilter == 'All'
                              ? 'Explore Popular'
                              : 'Explore $_activeFilter')
                        : 'Results for "$_lastQuery"',
                    if (_selectedGenre != 'All') _selectedGenre,
                    if (_selectedYear != 'All Years') _selectedYear,
                    if (_selectedSort != 'popular')
                      _selectedSort == 'top_rated' ? 'Top Rated' : 'Newest',
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    shadows: palette.isDark
                        ? AppColors.frostedTextShadows
                        : null,
                  ),
                ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: ProgressiveBlurScrollRegion(
              topExtent: headerClearance + 4,
              sigma: 28.0,
              edgeIntensity: 0.14,
              child: _isLoading
                  ? ExploreGridSkeleton(
                      crossAxisCount: crossAxisCount,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        headerClearance + 4,
                        16,
                        110,
                      ),
                    )
                  : items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.only(top: headerClearance),
                        child: Text(
                          'No titles found.',
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        headerClearance + 4,
                        16,
                        110,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        childAspectRatio: 0.67,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: items.length,
                      itemBuilder: (ctx, idx) {
                        final item = items[idx];
                        final ageBadge = buildAgeRatingBadge(item.ageRating);
                        return GestureDetector(
                          onTap: () => MediaOverviewModal.show(context, item),
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(AppRadii.md),
                            ),
                            foregroundDecoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadii.md),
                              border: Border.all(color: palette.surfaceBorder),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (item.poster.isNotEmpty)
                                  Image.network(
                                    item.poster,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const Center(
                                      child: Icon(
                                        Icons.movie_rounded,
                                        color: Colors.white24,
                                        size: 32,
                                      ),
                                    ),
                                  ),
                                if (ageBadge != null)
                                  Positioned(top: 6, right: 6, child: ageBadge),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      22,
                                      8,
                                      8,
                                    ),
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.transparent,
                                          Colors.black87,
                                        ],
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          item.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          children: [
                                            Text(
                                              (item.year != null &&
                                                      item.year!
                                                          .trim()
                                                          .isNotEmpty)
                                                  ? item.year!.trim()
                                                  : 'TBA',
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '• ${item.id.startsWith('dm-') ? 'AI Drama' : (item.type == 'tv' ? 'Series' : 'Movie')}',
                                              style: const TextStyle(
                                                color: AppColors.accentBright,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (item.rating != null &&
                                                item.rating!
                                                    .trim()
                                                    .isNotEmpty) ...[
                                              const Spacer(),
                                              const Icon(
                                                Icons.star_rounded,
                                                color: AppColors.ratingAmber,
                                                size: 11,
                                              ),
                                              const SizedBox(width: 2),
                                              Text(
                                                item.rating!,
                                                style: const TextStyle(
                                                  color: AppColors.ratingAmber,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),

          // Sharp floating search bar + filter pills seated cleanly above progressive scroll blur
          Positioned(
            top: topPad,
            left: 0,
            right: 0,
            child: isGlass
                ? LiquidGlassBatch(child: floatingHeaderRow)
                : floatingHeaderRow,
          ),

          Positioned(
            right: 16,
            bottom: (screenWidth < 600 ? 96.0 : 84.0) + mq.padding.bottom,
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
        ],
      ),
    );
  }
}
