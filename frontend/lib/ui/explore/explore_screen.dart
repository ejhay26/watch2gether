import 'package:flutter/material.dart';
import '../../constants/theme.dart';
import '../../models/media_item.dart';
import '../../services/api_service.dart';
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
  bool _isLoading = true;
  String _activeFilter = 'All';
  String _lastQuery = '';

  static const _filters = ['All', 'Movies', 'TV Shows', 'Anime'];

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
    return _results;
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredResults;
    final mq = MediaQuery.of(context);
    final screenWidth = mq.size.width;
    final topPad = mq.padding.top;
    final crossAxisCount = screenWidth > 1100 ? 6 : (screenWidth > 750 ? 4 : 3);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Positioned.fill(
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
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadii.md),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                      ),
                      child: TextField(
                        controller: _searchController,
                        focusNode: _focusNode,
                        style: const TextStyle(color: Colors.white, fontSize: 14.5),
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _performSearch(),
                        decoration: InputDecoration(
                          hintText: 'Search movies, series, anime...',
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 14),
                          prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54, size: 20),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {});
                                    _loadInitialExplore();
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
                    onTap: () => setState(() => _activeFilter = f),
                    child: AnimatedContainer(
                      duration: AppMotion.fast,
                      curve: AppMotion.easeOut,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? AppColors.accent.withValues(alpha: 0.22) : AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(
                          color: selected ? AppColors.accent : Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        f,
                        style: TextStyle(
                          color: selected ? Colors.white : Colors.white60,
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
                style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),

            // Results Grid
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: AppColors.accent))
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
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topPad + 18,
            child: const IgnorePointer(
              child: FadedBlurAppBarBackground(),
            ),
          ),
        ],
      ),
    );
  }
}
