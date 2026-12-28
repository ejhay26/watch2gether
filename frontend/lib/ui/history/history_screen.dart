import 'dart:io' show Platform;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/download_model.dart';
import '../../models/history_model.dart';
import '../../models/media_item.dart';
import '../../models/settings_model.dart';
import '../../services/api_service.dart';
import '../../services/download_service.dart';
import '../../services/local_store_service.dart';
import '../../services/playback_service.dart';
import '../components/app_skeleton.dart';
import '../components/app_toast.dart';
import '../components/liquid_glass.dart';
import '../media/media_overview_modal.dart';
import '../player/player_screen.dart';

class HistoryScreen extends StatefulWidget {
  final VoidCallback onNavigateHome;

  const HistoryScreen({super.key, required this.onNavigateHome});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final ApiService _api = ApiService();
  List<WatchHistoryItem> _items = [];
  bool _isLoading = true;
  String? _error;
  int _filterIndex = 0; // 0: All, 1: In Progress, 2: Watched
  int _activeSection = 0; // 0: Watch History, 1: Offline Downloads
  String? _downloadsDirPath;

  DownloadService? _tryDownloadService(BuildContext ctx, {bool listen = true}) {
    try {
      return Provider.of<DownloadService>(ctx, listen: listen);
    } catch (_) {
      return null;
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1.0) return '${gb.toStringAsFixed(2)} GB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1.0) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).round()} KB';
  }

  void _playOfflineDownload(DownloadTask task) {
    final path = task.localVideoPath;
    if (path == null || path.isEmpty) return;
    try {
      final playback = Provider.of<PlaybackService>(context, listen: false);
      if (playback.isFloating) {
        playback.stopFloating();
      }
    } catch (_) {}
    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: task.title,
        subtitle: task.subtitle,
        poster: task.poster,
        streamUrl: path,
        localSubtitlePath: task.localSubtitlePath,
        mediaId: task.mediaId,
        episodeId: task.episodeId,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    LocalStoreService().addListener(_onLocalStoreChanged);
    _loadHistory();
    _loadDownloadsDir();
  }

  @override
  void dispose() {
    LocalStoreService().removeListener(_onLocalStoreChanged);
    super.dispose();
  }

  void _onLocalStoreChanged() {
    if (!mounted) return;
    final live = LocalStoreService().history;
    setState(() {
      _items = List<WatchHistoryItem>.from(live);
      _isLoading = false;
      _error = null;
    });
  }

  Future<void> _loadDownloadsDir() async {
    if (kIsWeb) return;
    try {
      final dirPath = await DownloadService().getDownloadsDirectoryPath();
      if (mounted) {
        setState(() => _downloadsDirPath = dirPath);
      }
    } catch (_) {}
  }

  Future<void> _loadHistory() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final list = await _api.getWatchHistory();
      if (mounted) {
        setState(() {
          _items = list;
          _isLoading = false;
        });
      }
      _backfillHistoryPosters(list);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load watch history';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _backfillHistoryPosters(List<WatchHistoryItem> items) async {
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
        if (mounted) setState(() => _items = refreshed);
      } catch (_) {}
    }
  }

  List<WatchHistoryItem> get _filteredItems {
    if (_filterIndex == 1) {
      return _items
          .where((it) => !it.isWatched && it.progressPercent > 0.0)
          .toList();
    } else if (_filterIndex == 2) {
      return _items
          .where((it) => it.isWatched || it.progressPercent >= 0.90)
          .toList();
    }
    return _items;
  }

  Future<void> _toggleWatched(WatchHistoryItem item) async {
    final newWatched = !item.isWatched;
    final success = await _api.saveWatchHistory(
      mediaId: item.mediaId,
      title: item.title,
      poster: item.poster,
      episodeId: item.episodeId ?? '',
      timestampSeconds: newWatched
          ? (item.durationSeconds > 0 ? item.durationSeconds : 1)
          : 0,
      durationSeconds: item.durationSeconds,
      isWatched: newWatched,
      watchedInParty: item.watchedInParty,
      partyCode: item.partyCode,
    );

    if (success) {
      _loadHistory();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.only(bottom: 84, left: 16, right: 16),
            backgroundColor: AppColors.surfaceElevated,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.surfaceBorder),
            ),
            content: Text(
              newWatched
                  ? 'Marked "${item.title}" as watched'
                  : 'Marked "${item.title}" as unwatched',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _deleteItem(WatchHistoryItem item) async {
    final success = await _api.deleteWatchHistory(
      mediaId: item.mediaId,
      episodeId: item.episodeId,
    );
    if (success) {
      setState(() {
        _items.removeWhere(
          (i) =>
              i.id == item.id ||
              (i.mediaId == item.mediaId && i.episodeId == item.episodeId),
        );
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.only(bottom: 84, left: 16, right: 16),
            backgroundColor: AppColors.surfaceElevated,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.surfaceBorder),
            ),
            content: Text('Removed "${item.title}" from history'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _clearAll() async {
    final confirm = await showAppGlassDialog<bool>(
      context: context,
      builder: (ctx) => buildAppAlertDialog(
        context: ctx,
        title: const Text('Clear Watch History?'),
        content: const Text(
          'This will permanently remove all watch history records and saved playback positions stored on this device.',
        ),
        actions: [
          buildAppDialogAction(
            context: ctx,
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          buildAppDialogAction(
            context: ctx,
            label: 'Clear All',
            isDestructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final success = await _api.clearAllWatchHistory();
      if (success) {
        setState(() => _items.clear());
      }
    }
  }

  void _openItem(WatchHistoryItem item) {
    // Open media overview modal
    final mediaItem = MediaItem(
      id: item.mediaId,
      title: item.title,
      type: item.episodeId != null ? 'tv' : 'movie',
      poster: item.poster,
      quality: '1080p HD',
      overview: 'Resume from ${item.formattedProgress}',
    );

    MediaOverviewModal.show(context, mediaItem, resumeItem: item);
  }

  @override
  Widget build(BuildContext context) {
    final dlSvc = _tryDownloadService(context);
    final mq = MediaQuery.of(context);
    final palette = AppColors.of(context);
    final topPad = mq.padding.top;
    final isMobile = mq.size.width < 700;
    final dlCount = dlSvc?.tasks.length ?? 0;
    final activeDlCount = dlSvc?.activeCount ?? 0;

    final styleMode = resolveAppSurfaceStyle(context);
    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final headerBar = SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isMobile ? 16 : 24,
          10,
          isMobile ? 16 : 24,
          8,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.accent.withOpacity(0.24),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: palette.accentBright.withOpacity(0.35),
                ),
              ),
              child: Icon(
                _activeSection == 1
                    ? Icons.download_for_offline_rounded
                    : Icons.history_rounded,
                color: palette.accentBright,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _activeSection == 1 ? 'Offline Downloads' : 'History',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.2,
                      shadows: palette.isDark
                          ? AppColors.frostedTextShadows
                          : null,
                    ),
                  ),
                  Text(
                    _activeSection == 1
                        ? '${dlSvc?.completedTasks.length ?? 0} ready offline • ${_formatBytes(dlSvc?.totalDownloadedBytes ?? 0)}'
                        : 'Saved on this device',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _activeSection == 1
                          ? palette.accentBright.withOpacity(0.95)
                          : palette.textSecondary,
                      fontSize: 12,
                      shadows: palette.isDark
                          ? AppColors.frostedTextShadows
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            if (_activeSection == 0 && _items.isNotEmpty)
              IconButton(
                icon: Icon(
                  Icons.delete_sweep_rounded,
                  color: palette.iconMuted,
                  size: 22,
                ),
                tooltip: 'Clear All History',
                onPressed: _clearAll,
              )
            else if (_activeSection == 1 && activeDlCount > 0 && dlSvc != null)
              IconButton(
                icon: Icon(
                  Icons.pause_circle_outline_rounded,
                  color: palette.accentBright,
                  size: 22,
                ),
                tooltip: 'Pause Active Downloads',
                onPressed: dlSvc.pauseAll,
              ),
          ],
        ),
      ),
    );

    final sectionSwitcherInner = Container(
      padding: const EdgeInsets.all(4),
      decoration: isFrosted
          ? buildFrostedSurfaceDecoration(palette, borderRadius: 14)
          : BoxDecoration(
              color: palette.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.surfaceBorder),
            ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _activeSection = 0),
              child: AnimatedContainer(
                duration: AppMotion.fast,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: _activeSection == 0
                      ? AppColors.accent
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Watch History',
                  style: TextStyle(
                    color: _activeSection == 0
                        ? Colors.white
                        : palette.textSecondary,
                    fontWeight: _activeSection == 0
                        ? FontWeight.bold
                        : FontWeight.w500,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _activeSection = 1),
              child: AnimatedContainer(
                duration: AppMotion.fast,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: _activeSection == 1
                      ? AppColors.accent
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  dlCount > 0 ? 'Downloads ($dlCount)' : 'Downloads',
                  style: TextStyle(
                    color: _activeSection == 1
                        ? Colors.white
                        : palette.textSecondary,
                    fontWeight: _activeSection == 1
                        ? FontWeight.bold
                        : FontWeight.w500,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: ProgressiveBlurScrollRegion(
              topExtent: topPad + 82,
              sigma: 24.0,
              edgeIntensity: 0.16,
              child: SafeArea(
                top: false,
                bottom: false,
                child: LiquidGlassBatch(
                  child: RefreshIndicator(
                    onRefresh: _loadHistory,
                    edgeOffset: topPad + 82,
                    color: palette.accentBright,
                    backgroundColor: palette.surfaceElevated,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(
                          child: SizedBox(height: topPad + 88),
                        ),

                        // Top Section Switcher (Watch History | Downloads)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              isMobile ? 16 : 24,
                              4,
                              isMobile ? 16 : 24,
                              6,
                            ),
                            child: isFrosted
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: BackdropFilter(
                                      filter: ui.ImageFilter.blur(
                                        sigmaX: 14,
                                        sigmaY: 14,
                                      ),
                                      child: sectionSwitcherInner,
                                    ),
                                  )
                                : sectionSwitcherInner,
                          ),
                        ),

                        if (_activeSection == 1)
                          ..._buildDownloadsSlivers(dlSvc, isMobile)
                        else ...[
                          // Filter Chips (Horizontally scrollable to guarantee 0 overflow on narrow phones)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: isMobile ? 16 : 24,
                                vertical: 8,
                              ),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
                                child: Row(
                                  children: [
                                    _buildFilterChip(
                                      'All (${_items.length})',
                                      0,
                                    ),
                                    const SizedBox(width: 8),
                                    _buildFilterChip(
                                      'In Progress (${_items.where((i) => !i.isWatched && i.progressPercent > 0).length})',
                                      1,
                                    ),
                                    const SizedBox(width: 8),
                                    _buildFilterChip(
                                      'Watched (${_items.where((i) => i.isWatched || i.progressPercent >= 0.9).length})',
                                      2,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Body content
                          if (_isLoading)
                            SliverToBoxAdapter(
                              child: HistoryListSkeleton(isMobile: isMobile),
                            )
                          else if (_error != null)
                            SliverFillRemaining(
                              child: Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: Colors.redAccent,
                                      size: 48,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _error!,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    ElevatedButton(
                                      onPressed: _loadHistory,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.accent,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (_filteredItems.isEmpty)
                            SliverFillRemaining(
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.video_library_outlined,
                                        size: 64,
                                        color: palette.textMuted,
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        'No Watch History Yet',
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _filterIndex == 0
                                            ? 'Movies and anime episodes you play will automatically appear here with progress bars so you can resume anytime.'
                                            : 'No items match the selected filter.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.accent,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 20,
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.explore_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'Discover Movies & Anime',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        onPressed: widget.onNavigateHome,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                isMobile ? 12 : 24,
                                8,
                                isMobile ? 12 : 24,
                                90, // Leave room for floating navigation bar
                              ),
                              sliver: SliverList(
                                delegate: SliverChildBuilderDelegate((
                                  context,
                                  index,
                                ) {
                                  final item = _filteredItems[index];
                                  return _buildHistoryCard(item, isMobile);
                                }, childCount: _filteredItems.length),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(top: 0, left: 0, right: 0, child: headerBar),
        ],
      ),
    );
  }

  Widget _buildDownloadsLocationCard(DownloadService? dlSvc, bool isMobile) {
    final palette = AppColors.of(context);
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    final pathText =
        (_downloadsDirPath != null && _downloadsDirPath!.isNotEmpty)
        ? _downloadsDirPath!
        : (kIsWeb ? 'Unavailable on web' : 'Resolving download folder...');

    return Container(
      margin: EdgeInsets.fromLTRB(
        isMobile ? 12 : 24,
        10,
        isMobile ? 12 : 24,
        4,
      ),
      child: LiquidGlassCard(
        borderRadius: 14,
        blurBackdrop: true,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.folder_outlined, color: palette.accentBright, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Saved Location',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    pathText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            if (!kIsWeb &&
                _downloadsDirPath != null &&
                _downloadsDirPath!.isNotEmpty) ...[
              const SizedBox(width: 8),
              if (isDesktop && dlSvc != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accentBright,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.folder_open_rounded, size: 16),
                  label: const Text(
                    'Open Folder',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () => dlSvc.openDownloadsFolder(),
                )
              else
                IconButton(
                  tooltip: 'Copy path',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.copy_rounded,
                    color: palette.accentBright,
                    size: 18,
                  ),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _downloadsDirPath!),
                    );
                    if (mounted) {
                      AppToast.show(
                        context,
                        'Download path copied',
                        type: ToastType.success,
                      );
                    }
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildDownloadsSlivers(DownloadService? dlSvc, bool isMobile) {
    final tasks = dlSvc?.tasks ?? const <DownloadTask>[];
    final palette = AppColors.of(context);
    final locationSliver = SliverToBoxAdapter(
      child: _buildDownloadsLocationCard(dlSvc, isMobile),
    );
    if (dlSvc == null || tasks.isEmpty) {
      return [
        locationSliver,
        SliverFillRemaining(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.download_for_offline_outlined,
                    size: 64,
                    color: palette.textMuted,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No Offline Downloads Yet',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Save movies or entire series seasons to device storage from any title preview to watch completely offline.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.explore_rounded, size: 18),
                    label: const Text(
                      'Browse Titles',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: widget.onNavigateHome,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      locationSliver,
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          isMobile ? 12 : 24,
          10,
          isMobile ? 12 : 24,
          100,
        ),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (ctx, idx) => _buildDownloadCard(dlSvc, tasks[idx], isMobile),
            childCount: tasks.length,
          ),
        ),
      ),
    ];
  }

  Widget _buildDownloadCard(
    DownloadService dlSvc,
    DownloadTask task,
    bool isMobile,
  ) {
    final palette = AppColors.of(context);
    final isDone =
        task.status == DownloadStatus.completed && task.localVideoPath != null;
    final isFailed = task.status == DownloadStatus.failed;
    final isPaused = task.status == DownloadStatus.paused;
    final pct = (task.progress * 100).round();

    String statusLabel;
    Color statusColor;
    switch (task.status) {
      case DownloadStatus.completed:
        statusLabel = 'Ready Offline • ${_formatBytes(task.bytesDownloaded)}';
        statusColor = palette.accentBright;
        break;
      case DownloadStatus.resolving:
        statusLabel = 'Resolving stream (${task.preferredQuality})...';
        statusColor = AppColors.accentBright;
        break;
      case DownloadStatus.downloading:
        statusLabel =
            'Downloading $pct% • ${_formatBytes(task.bytesDownloaded)}';
        statusColor = AppColors.accentBright;
        break;
      case DownloadStatus.paused:
        statusLabel = 'Paused • $pct%';
        statusColor = palette.textSecondary;
        break;
      case DownloadStatus.failed:
        statusLabel = task.error?.isNotEmpty == true
            ? 'Failed: ${task.error}'
            : 'Download failed';
        statusColor = palette.accentBright;
        break;
      case DownloadStatus.queued:
        statusLabel = 'Queued (${task.preferredQuality})';
        statusColor = AppColors.textSecondary;
        break;
      case DownloadStatus.cancelled:
        statusLabel = 'Cancelled';
        statusColor = AppColors.textMuted;
        break;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: LiquidGlassCard(
        borderRadius: 16,
        blurBackdrop: true,
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: isMobile ? 76 : 96,
                height: isMobile ? 104 : 122,
                color: palette.surfaceElevated,
                child: task.poster.isNotEmpty
                    ? Image.network(
                        task.poster,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Icon(Icons.movie_rounded, color: palette.textMuted),
                      )
                    : Icon(Icons.movie_rounded, color: palette.textMuted),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(
                            alpha: palette.isDark ? 0.35 : 0.14,
                          ),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: AppColors.accentBright.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),
                        child: Text(
                          task.resolvedQuality.isNotEmpty
                              ? task.resolvedQuality
                              : task.preferredQuality,
                          style: TextStyle(
                            color: palette.isDark
                                ? Colors.white
                                : AppColors.accent,
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (task.subtitle != null && task.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      task.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    statusLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (task.isActive || isPaused) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: task.progress > 0.02 ? task.progress : null,
                        minHeight: 4,
                        backgroundColor: palette.surfaceBorder,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isPaused
                              ? palette.textSecondary
                              : AppColors.accentBright,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (isDone)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 16),
                          label: const Text(
                            'Play Offline',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () => _playOfflineDownload(task),
                        )
                      else if (isPaused || isFailed)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 16),
                          label: Text(
                            isFailed ? 'Retry' : 'Resume',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () => dlSvc.resumeTask(task.id),
                        )
                      else
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.textPrimary,
                            side: BorderSide(color: palette.surfaceBorder),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: const Icon(Icons.pause_rounded, size: 16),
                          label: const Text(
                            'Pause',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () => dlSvc.pauseTask(task.id),
                        ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          color: palette.iconMuted,
                          size: 19,
                        ),
                        tooltip: isDone
                            ? 'Delete Offline Copy'
                            : 'Cancel Download',
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          await dlSvc.deleteDownload(task.id);
                          if (mounted) {
                            AppToast.show(
                              context,
                              'Removed "${task.title}" download',
                              type: ToastType.info,
                            );
                          }
                        },
                      ),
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

  Widget _buildFilterChip(String label, int index) {
    final isSelected = _filterIndex == index;
    final palette = AppColors.of(context);
    final isFrosted = resolveAppSurfaceStyle(context) == UiSurfaceStyle.frosted;
    final chip = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.accent.withValues(alpha: isFrosted ? 0.80 : 1.0)
            : (isFrosted
                  ? (palette.isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.white.withValues(alpha: 0.62))
                  : palette.surfaceElevated),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected
              ? AppColors.accentBright.withValues(alpha: 0.78)
              : (isFrosted ? palette.glassBorder : palette.surfaceBorder),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: isSelected
              ? Colors.white
              : (isFrosted ? palette.textPrimary : palette.textSecondary),
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
        ),
      ),
    );
    return GestureDetector(
      onTap: () => setState(() => _filterIndex = index),
      child: isFrosted
          ? ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: chip,
              ),
            )
          : chip,
    );
  }

  Widget _buildHistoryCard(WatchHistoryItem item, bool isMobile) {
    final palette = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: LiquidGlassCard(
        borderRadius: 16,
        blurBackdrop: true,
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Poster with Progress Bar Overlay
            GestureDetector(
              onTap: () => _openItem(item),
              child: Container(
                width: isMobile ? 86 : 110,
                height: isMobile ? 120 : 140,
                decoration: BoxDecoration(
                  color: palette.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.surfaceBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    item.poster.isNotEmpty
                        ? Image.network(
                            item.poster,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.movie_rounded,
                              color: palette.textMuted,
                            ),
                          )
                        : Icon(Icons.movie_rounded, color: palette.textMuted),
                    // Progress indicator on poster
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        height: 5,
                        color: Colors.black45,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: item.progressPercent,
                          child: Container(
                            decoration: BoxDecoration(
                              color: item.isWatched
                                  ? palette.accentBright
                                  : AppColors.accent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Play button overlay on hover/tap
                    Positioned.fill(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.55),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Information Column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.isWatched)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: palette.accent.withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: palette.accentBright,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                color: palette.accentBright,
                                size: 10,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'WATCHED',
                                style: TextStyle(
                                  color: palette.accentBright,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (item.progressPercent > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accent.withOpacity(0.28),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: AppColors.accentBright,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            '${(item.progressPercent * 100).toInt()}%',
                            style: const TextStyle(
                              color: AppColors.accentBright,
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      if (item.episodeId != null && item.episodeId!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (palette.isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'SERIES',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: item.watchedInParty
                              ? AppColors.accent.withValues(
                                  alpha: palette.isDark ? 0.36 : 0.14,
                                )
                              : (palette.isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(4),
                          border: item.watchedInParty
                              ? Border.all(
                                  color: AppColors.accentBright.withValues(
                                    alpha: 0.55,
                                  ),
                                  width: 0.8,
                                )
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              item.watchedInParty
                                  ? Icons.groups_rounded
                                  : Icons.person_rounded,
                              size: 10.5,
                              color: item.watchedInParty
                                  ? palette.accentBright
                                  : palette.textSecondary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              item.watchedInParty ? 'PARTY' : 'SOLO',
                              style: TextStyle(
                                color: item.watchedInParty
                                    ? palette.accentBright
                                    : palette.textSecondary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.formattedProgress,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Action Buttons Row
                  Row(
                    children: [
                      // Resume Button
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 16),
                        label: Text(
                          item.progressPercent > 0 && !item.isWatched
                              ? 'Resume'
                              : 'Watch',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () => _openItem(item),
                      ),
                      const SizedBox(width: 8),

                      // Mark as Watched Toggle
                      IconButton(
                        icon: Icon(
                          item.isWatched
                              ? Icons.check_circle_rounded
                              : Icons.check_circle_outline_rounded,
                          color: item.isWatched
                              ? palette.accentBright
                              : palette.iconMuted,
                          size: 20,
                        ),
                        tooltip: item.isWatched
                            ? 'Mark as Unwatched'
                            : 'Mark as Watched',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _toggleWatched(item),
                      ),

                      // Delete from History
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          color: palette.iconMuted,
                          size: 19,
                        ),
                        tooltip: 'Remove',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deleteItem(item),
                      ),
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
