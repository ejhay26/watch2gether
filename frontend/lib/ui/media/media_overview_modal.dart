import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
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
import '../../services/room_service.dart';
import '../../services/settings_service.dart';
import '../auth/auth_guard.dart';
import '../components/app_toast.dart';
import '../components/app_skeleton.dart';
import '../components/liquid_glass.dart';
import '../components/glass_dropdown.dart';
import '../components/rubbery_modal_wrapper.dart';
import '../player/player_screen.dart';

class MediaOverviewModal extends StatefulWidget {
  final MediaItem item;
  final WatchHistoryItem? resumeItem;

  const MediaOverviewModal({super.key, required this.item, this.resumeItem});

  static void show(
    BuildContext context,
    MediaItem item, {
    WatchHistoryItem? resumeItem,
  }) {
    final styleMode = resolveAppSurfaceStyle(context);
    if (styleMode == UiSurfaceStyle.liquidGlass) {
      showLiquidGlassDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Media Overview',
        barrierColor: Colors.black.withValues(alpha: 0.72),
        useSafeArea: false,
        transitionDuration: AppMotion.modal,
        transitionCurve: AppMotion.easeOut,
        builder: (ctx) =>
            MediaOverviewModal(item: item, resumeItem: resumeItem),
      );
      return;
    }

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Media Overview',
      barrierColor: Colors.black.withValues(alpha: 0.8),
      transitionDuration: AppMotion.modal,
      pageBuilder: (ctx, anim1, anim2) =>
          MediaOverviewModal(item: item, resumeItem: resumeItem),
      transitionBuilder: (ctx, anim, secondaryAnim, child) {
        final curve = CurvedAnimation(parent: anim, curve: AppMotion.easeOut);
        final screenWidth = MediaQuery.of(ctx).size.width;
        final isMobile = screenWidth < 550;
        if (isMobile) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.09),
              end: Offset.zero,
            ).animate(curve),
            child: FadeTransition(opacity: curve, child: child),
          );
        }
        return ScaleTransition(
          scale: Tween<double>(begin: 0.93, end: 1.0).animate(curve),
          child: FadeTransition(opacity: curve, child: child),
        );
      },
    );
  }

  @override
  State<MediaOverviewModal> createState() => _MediaOverviewModalState();
}

class _MediaOverviewModalState extends State<MediaOverviewModal> {
  static final Server _autoServer = Server(
    id: '__auto__',
    name: 'Auto',
    flag: 'AUTO',
    badge: 'Best',
  );

  final _api = ApiService();
  final TextEditingController _episodeSearchController =
      TextEditingController();
  String _episodeSearchQuery = '';
  MediaItem? _details;
  int _selectedSeason = 1;
  List<Episode> _episodes = [];
  List<Server> _servers = [];
  Server? _selectedServer = _autoServer;
  WatchHistoryItem? _resumeHistory;
  bool _userPickedServer = false;
  bool _isLoadingEpisodes = false;
  bool _isLoadingServers = false;
  bool _isLaunchingPlayer = false;
  String? _launchStatusText;

  @override
  void initState() {
    super.initState();
    _resumeHistory =
        widget.resumeItem ??
        LocalStoreService().findLatestForMedia(widget.item.id);
    final savedEp = _resumeHistory?.episodeId ?? '';
    final mSeason = RegExp(r'-s(\d+)-e\d+').firstMatch(savedEp);
    if (mSeason != null) {
      final parsed = int.tryParse(mSeason.group(1)!);
      if (parsed != null && parsed >= 1) {
        _selectedSeason = parsed;
      }
    }
    _loadDetails();
    _loadServers(savedEp.isNotEmpty ? savedEp : widget.item.id);
  }

  @override
  void dispose() {
    _episodeSearchController.dispose();
    super.dispose();
  }

  Server? _matchSavedServer(List<Server> srvs) {
    final hist = _resumeHistory;
    if (hist == null || srvs.isEmpty) return null;
    final savedId = (hist.serverId ?? '').trim();
    if (savedId.isNotEmpty) {
      for (final s in srvs) {
        if (s.id == savedId) return s;
      }
      final idx = savedId.indexOf('-srv-');
      if (idx != -1) {
        final suffix = savedId.substring(idx);
        for (final s in srvs) {
          if (s.id.endsWith(suffix)) return s;
        }
      }
    }
    final savedName = (hist.serverName ?? '').trim().toLowerCase();
    if (savedName.isNotEmpty) {
      for (final s in srvs) {
        if (s.name.trim().toLowerCase() == savedName) return s;
      }
    }
    return null;
  }

  Future<void> _loadServers(String episodeId) async {
    setState(() => _isLoadingServers = true);
    final srvs = await _api.getServers(episodeId, title: widget.item.title);
    if (mounted) {
      setState(() {
        _servers = srvs;
        _isLoadingServers = false;
        if (_selectedServer != null &&
            _selectedServer!.id != _autoServer.id &&
            srvs.isNotEmpty) {
          final currentId = _selectedServer!.id;
          _selectedServer = srvs.firstWhere(
            (s) => s.id == currentId,
            orElse: () => _matchSavedServer(srvs) ?? _autoServer,
          );
        } else if (!_userPickedServer && srvs.isNotEmpty) {
          _selectedServer = _matchSavedServer(srvs) ?? _autoServer;
        } else {
          _selectedServer = _autoServer;
        }
      });
    }
  }

  Future<void> _loadDetails() async {
    final res = await _api.getDetails(widget.item.id);
    if (mounted) {
      setState(() {
        _details = res;
        if (res != null && res.seasons != null && res.seasons!.isNotEmpty) {
          if (!res.seasons!.contains(_selectedSeason)) {
            _selectedSeason = res.seasons![0];
          }
        }
      });
      if (_isSeries) {
        _loadEpisodes(_selectedSeason);
      }
    }
  }

  Future<void> _loadEpisodes(int season) async {
    setState(() {
      _selectedSeason = season;
      _isLoadingEpisodes = true;
    });

    final eps = await _api.getEpisodes(widget.item.id, season: season);
    if (mounted) {
      setState(() {
        _episodes = eps;
        _isLoadingEpisodes = false;
      });
      if (eps.isNotEmpty) {
        _loadServers(eps.first.id);
      }
    }
  }

  bool get _isSeries {
    final id = widget.item.id;
    final type = (_details?.type ?? widget.item.type).toLowerCase();
    if (type == 'movie') return false;
    if (id.startsWith('dm-') || id.contains('movie')) return false;
    if (type == 'tv') return true;
    if (id.startsWith('anime-')) {
      if (_details != null &&
          (_details!.seasons == null || _details!.seasons!.isEmpty)) {
        return false;
      }
      return true;
    }
    return false;
  }

  bool get _isAnime {
    final id = widget.item.id;
    if (id.startsWith('anime-')) return true;
    final genres = _details?.genres ?? widget.item.genres ?? [];
    if (genres.any((g) => g.toLowerCase().contains('anim'))) return true;
    final year = widget.item.year ?? '';
    return year.toLowerCase().contains('anime');
  }

  DownloadService? _tryDownloadService(BuildContext ctx, {bool listen = true}) {
    try {
      return Provider.of<DownloadService>(ctx, listen: listen);
    } catch (_) {
      return null;
    }
  }

  SettingsService? _trySettingsService(
    BuildContext ctx, {
    bool listen = false,
  }) {
    try {
      return Provider.of<SettingsService>(ctx, listen: listen);
    } catch (_) {
      return null;
    }
  }

  void _playOfflineTask(DownloadTask task) {
    final path = task.localVideoPath;
    if (path == null || path.isEmpty) return;
    final playback = Provider.of<PlaybackService>(context, listen: false);
    if (playback.isFloating) {
      playback.stopFloating();
    }
    Navigator.of(context).pop();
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

  Future<void> _showDownloadQualitySheet({Episode? episode}) async {
    final dlSvc = _tryDownloadService(context, listen: false);
    if (dlSvc == null || kIsWeb) return;
    final defaultPref = _trySettingsService(context)?.defaultQuality ?? 'Best';
    String selectedQuality = (defaultPref == 'Auto' || defaultPref.isEmpty)
        ? 'Best'
        : defaultPref;
    final downloadServers = <Server>[
      _autoServer,
      ..._servers.where((s) => !s.id.contains('-srv-dub-')).take(5),
    ];
    Server selectedDlServer =
        (_selectedServer != null && _selectedServer!.id != _autoServer.id)
        ? downloadServers.firstWhere(
            (s) => s.id == _selectedServer!.id,
            orElse: () => _autoServer,
          )
        : _autoServer;

    final chosen =
        await showAppGlassSheet<
          ({String quality, String? serverId, String serverName})
        >(
          context: context,
          isScrollControlled: true,
          grabber: true,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheetState) {
              final palette = AppColors.of(ctx);
              const options = [
                (key: 'Best', desc: 'Highest available bitrate'),
                (key: '1080p', desc: 'Full HD (1080p)'),
                (key: '720p', desc: 'HD balanced size (720p)'),
                (key: '480p', desc: 'Data saver (480p SD)'),
                (key: '360p', desc: 'Smallest & fastest (360p)'),
              ];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    episode != null
                        ? 'Download E${episode.number} Quality'
                        : 'Download "${widget.item.title}"',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Source: ${selectedDlServer.id == _autoServer.id ? 'Auto (Best match)' : selectedDlServer.name}',
                    style: TextStyle(
                      color: palette.accentBright,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: downloadServers.map((srv) {
                        final sel = srv.id == selectedDlServer.id;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            onTap: () =>
                                setSheetState(() => selectedDlServer = srv),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: sel
                                    ? AppColors.accent.withValues(
                                        alpha: palette.isDark ? 0.52 : 0.85,
                                      )
                                    : (palette.isDark
                                              ? Colors.white
                                              : Colors.black)
                                          .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(
                                  color: sel
                                      ? AppColors.accentBright
                                      : palette.surfaceBorder,
                                ),
                              ),
                              child: Text(
                                srv.id == _autoServer.id
                                    ? 'Auto (Best)'
                                    : srv.name,
                                style: TextStyle(
                                  color: sel
                                      ? Colors.white
                                      : palette.textSecondary,
                                  fontSize: 11.5,
                                  fontWeight: sel
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...options.map((opt) {
                    final sel =
                        selectedQuality.toLowerCase() == opt.key.toLowerCase();
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: sel
                            ? AppColors.accent.withValues(alpha: 0.28)
                            : (palette.isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel
                              ? AppColors.accentBright
                              : palette.glassBorder,
                        ),
                      ),
                      child: ListTile(
                        dense: true,
                        title: Text(
                          opt.key,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: Text(
                          opt.desc,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                        trailing: sel
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.accentBright,
                                size: 19,
                              )
                            : null,
                        onTap: () =>
                            setSheetState(() => selectedQuality = opt.key),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 19),
                    label: Text(
                      'Start Download ($selectedQuality)',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop((
                      quality: selectedQuality,
                      serverId: selectedDlServer.id == _autoServer.id
                          ? null
                          : selectedDlServer.id,
                      serverName: selectedDlServer.name,
                    )),
                  ),
                ],
              );
            },
          ),
        );

    if (chosen == null || !mounted) return;
    final srvId = chosen.serverId;

    if (episode != null) {
      await dlSvc.enqueueEpisodeDownload(
        item: widget.item,
        episode: episode,
        quality: chosen.quality,
        serverId: srvId,
        serverName: srvId == null ? null : chosen.serverName,
      );
      if (mounted) {
        AppToast.show(
          context,
          'Downloading E${episode.number} (${chosen.quality} • ${chosen.serverName})',
          type: ToastType.success,
        );
      }
    } else {
      await dlSvc.enqueueMovieDownload(
        item: widget.item,
        quality: chosen.quality,
        serverId: srvId,
        serverName: srvId == null ? null : chosen.serverName,
      );
      if (mounted) {
        AppToast.show(
          context,
          'Downloading "${widget.item.title}" (${chosen.quality} • ${chosen.serverName})',
          type: ToastType.success,
        );
      }
    }
  }

  Future<void> _showBatchSeasonDownloadSheet() async {
    final dlSvc = _tryDownloadService(context, listen: false);
    if (dlSvc == null || kIsWeb || _episodes.isEmpty) return;

    final defaultPref = _trySettingsService(context)?.defaultQuality ?? 'Best';
    String selectedQuality = (defaultPref == 'Auto' || defaultPref.isEmpty)
        ? '720p'
        : defaultPref;
    final downloadServers = <Server>[
      _autoServer,
      ..._servers.where((s) => !s.id.contains('-srv-dub-')).take(5),
    ];
    Server selectedDlServer =
        (_selectedServer != null && _selectedServer!.id != _autoServer.id)
        ? downloadServers.firstWhere(
            (s) => s.id == _selectedServer!.id,
            orElse: () => _autoServer,
          )
        : _autoServer;
    final selectedIds = <String>{
      for (final ep in _episodes)
        if (dlSvc.findCompleted(widget.item.id, episodeId: ep.id) == null)
          ep.id,
    };

    await showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final palette = AppColors.of(ctx);
          final allCount = _episodes.length;
          final allSelected = selectedIds.length == allCount;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Batch Download • Season $_selectedSeason',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${selectedIds.length} of $allCount episodes • Source: ${selectedDlServer.id == _autoServer.id ? 'Auto' : selectedDlServer.name}',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setSheetState(() {
                          if (allSelected) {
                            selectedIds.clear();
                          } else {
                            selectedIds.addAll(_episodes.map((e) => e.id));
                          }
                        });
                      },
                      child: Text(
                        allSelected ? 'Clear' : 'Select All',
                        style: const TextStyle(
                          color: AppColors.accentBright,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: downloadServers.map((srv) {
                      final sel = srv.id == selectedDlServer.id;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () =>
                              setSheetState(() => selectedDlServer = srv),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: sel
                                  ? AppColors.accent.withValues(
                                      alpha: palette.isDark ? 0.52 : 0.85,
                                    )
                                  : (palette.isDark
                                            ? Colors.white
                                            : Colors.black)
                                        .withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: sel
                                    ? AppColors.accentBright
                                    : palette.glassBorder,
                              ),
                            ),
                            child: Text(
                              srv.id == _autoServer.id
                                  ? 'Auto (Best)'
                                  : srv.name,
                              style: TextStyle(
                                color: sel
                                    ? Colors.white
                                    : palette.textSecondary,
                                fontSize: 11.5,
                                fontWeight: sel
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final q in const [
                        'Best',
                        '1080p',
                        '720p',
                        '480p',
                        '360p',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () =>
                                setSheetState(() => selectedQuality = q),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: selectedQuality == q
                                    ? AppColors.accent
                                    : (palette.isDark
                                              ? Colors.white
                                              : Colors.black)
                                          .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: selectedQuality == q
                                      ? AppColors.accentBright
                                      : palette.glassBorder,
                                ),
                              ),
                              child: Text(
                                q,
                                style: TextStyle(
                                  color: selectedQuality == q
                                      ? Colors.white
                                      : palette.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    itemCount: _episodes.length,
                    separatorBuilder: (_, __) =>
                        Divider(color: palette.divider, height: 1),
                    itemBuilder: (c, idx) {
                      final ep = _episodes[idx];
                      final done =
                          dlSvc.findCompleted(
                            widget.item.id,
                            episodeId: ep.id,
                          ) !=
                          null;
                      final checked = selectedIds.contains(ep.id);
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        activeColor: AppColors.accentBright,
                        checkColor: Colors.black,
                        value: checked,
                        onChanged: done
                            ? null
                            : (val) {
                                setSheetState(() {
                                  if (val == true) {
                                    selectedIds.add(ep.id);
                                  } else {
                                    selectedIds.remove(ep.id);
                                  }
                                });
                              },
                        title: Text(
                          'E${ep.number} • ${ep.title.isNotEmpty ? ep.title : "Episode ${ep.number}"}',
                          style: TextStyle(
                            color: done
                                ? palette.textMuted
                                : palette.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: done
                            ? const Text(
                                'Already downloaded offline',
                                style: TextStyle(
                                  color: Colors.greenAccent,
                                  fontSize: 11,
                                ),
                              )
                            : null,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(
                    Icons.download_for_offline_rounded,
                    size: 19,
                  ),
                  label: Text(
                    selectedIds.isEmpty
                        ? 'Select Episodes to Download'
                        : 'Download ${selectedIds.length} Episode${selectedIds.length == 1 ? "" : "s"} ($selectedQuality)',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                  onPressed: selectedIds.isEmpty
                      ? null
                      : () async {
                          final picks = _episodes
                              .where((e) => selectedIds.contains(e.id))
                              .toList();
                          final srvId = selectedDlServer.id == _autoServer.id
                              ? null
                              : selectedDlServer.id;
                          final queued = await dlSvc.enqueueBatchSeasonDownload(
                            item: widget.item,
                            episodes: picks,
                            quality: selectedQuality,
                            serverId: srvId,
                            serverName: srvId == null
                                ? null
                                : selectedDlServer.name,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            AppToast.show(
                              context,
                              queued > 0
                                  ? 'Queued $queued episode(s) in History -> Downloads ($selectedQuality)'
                                  : 'Selected episodes are already queued or downloaded',
                              type: ToastType.success,
                            );
                          }
                        },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  int _scoreStreamResult(StreamResult res, int serverIndex) {
    int score = (28 - serverIndex * 5).clamp(0, 28);
    final top = res.sources.first;
    final q = top.quality.toLowerCase();
    if (q.contains('2160') || q.contains('4k')) {
      score += 55;
    } else if (q.contains('1080')) {
      score += 38;
    } else if (q.contains('720')) {
      score += 22;
    } else {
      score += 12;
    }
    final urlLower = top.url.toLowerCase();
    if (top.isM3U8 || urlLower.contains('.mp4') || urlLower.contains('.m3u8')) {
      score += 16;
    }
    if (res.subtitles.isNotEmpty) {
      score += 8;
    }
    return score;
  }

  Future<({Server? server, StreamResult? result, String? error})>
  _resolveBestServerParallel(List<Server> allServers, String title) async {
    final primaryPool = allServers
        .where(
          (s) =>
              !s.id.contains('-srv-dub-') &&
              (_isAnime || !s.id.contains('-srv-hianime')),
        )
        .toList();
    final candidates = (primaryPool.isNotEmpty ? primaryPool : allServers)
        .take(6)
        .toList();
    if (candidates.isEmpty) {
      return (
        server: null,
        result: null,
        error: 'No streaming sources available.',
      );
    }

    final completer =
        Completer<({Server? server, StreamResult? result, String? error})>();
    Timer? graceTimer;
    Timer? primaryWaitTimer;
    int pending = candidates.length;
    bool primarySettled = false;
    Server? bestServer;
    StreamResult? bestResult;
    int bestScore = -1;
    final errors = <String>[];

    void finish() {
      graceTimer?.cancel();
      primaryWaitTimer?.cancel();
      if (!completer.isCompleted) {
        completer.complete((
          server: bestServer,
          result: bestResult,
          error: bestResult == null
              ? (errors.isNotEmpty
                    ? errors.join(' | ')
                    : 'No playable stream found for "$title".')
              : null,
        ));
      }
    }

    // Hold secondary mirrors up to 2.2s so domain-preferred server #0 (HiAnime / MovieBox / Castle) settles first.
    primaryWaitTimer = Timer(const Duration(milliseconds: 2200), () {
      primarySettled = true;
      if (bestResult != null && bestScore >= 58) {
        finish();
      }
    });

    for (int i = 0; i < candidates.length; i++) {
      final srv = candidates[i];
      final idx = i;
      _api
          .getSourcesDetailed(srv.id, title: title)
          .then((detailed) {
            pending--;
            if (idx == 0) {
              primarySettled = true;
            }
            final res = detailed.result;
            if (res != null && res.sources.isNotEmpty) {
              final sc = _scoreStreamResult(res, idx);
              if (sc > bestScore) {
                bestScore = sc;
                bestServer = srv;
                bestResult = res;
              }
              if (sc >= 58 && (idx == 0 || primarySettled)) {
                finish();
                return;
              }
              graceTimer ??= Timer(
                Duration(milliseconds: primarySettled ? 650 : 2250),
                finish,
              );
            } else if (detailed.error != null && detailed.error!.isNotEmpty) {
              errors.add('${srv.name}: ${detailed.error}');
            }

            if (pending <= 0 ||
                (primarySettled && bestResult != null && bestScore >= 58)) {
              finish();
            }
          })
          .catchError((e) {
            pending--;
            if (idx == 0) {
              primarySettled = true;
            }
            errors.add('${srv.name}: $e');
            if (pending <= 0 ||
                (primarySettled && bestResult != null && bestScore >= 58)) {
              finish();
            }
          });
    }

    return completer.future;
  }

  Future<void> _playMedia({Episode? episode, bool createRoom = false}) async {
    final existingPlayback = Provider.of<PlaybackService>(
      context,
      listen: false,
    );
    if (existingPlayback.isFloating &&
        existingPlayback.mediaId != null &&
        existingPlayback.mediaId!.isNotEmpty &&
        existingPlayback.mediaId != widget.item.id) {
      final confirmSwitch = await showAppGlassDialog<bool>(
        context: context,
        builder: (ctx) => buildAppAlertDialog(
          context: ctx,
          title: const Text('Switch video?'),
          content: Text(
            'You are currently playing "${existingPlayback.title ?? 'another video'}". Stop it and switch to "${widget.item.title}"?',
          ),
          actions: [
            buildAppDialogAction(
              context: ctx,
              label: 'Keep Playing',
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            buildAppDialogAction(
              context: ctx,
              label: 'Switch Video',
              isPrimary: true,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );
      if (confirmSwitch != true || !mounted) return;
    }

    final isAutoMode =
        _selectedServer == null || _selectedServer!.id == _autoServer.id;
    setState(() {
      _isLaunchingPlayer = true;
      _launchStatusText = isAutoMode ? 'Finding best source...' : null;
    });

    try {
      if (episode == null && _episodes.isEmpty && _isSeries) {
        final loaded = await _api.getEpisodes(
          widget.item.id,
          season: _selectedSeason,
        );
        if (loaded.isNotEmpty) {
          _episodes = loaded;
        }
      }
      Episode? targetEpisode = episode;
      if (targetEpisode == null &&
          _isSeries &&
          (_resumeHistory?.episodeId ?? '').isNotEmpty) {
        final wantEpId = _resumeHistory!.episodeId!;
        final matched = _episodes.where((e) => e.id == wantEpId).toList();
        if (matched.isNotEmpty) {
          targetEpisode = matched.first;
        }
      }
      final epId =
          targetEpisode?.id ??
          ((_isSeries && (_resumeHistory?.episodeId ?? '').isNotEmpty)
              ? _resumeHistory!.episodeId!
              : (_episodes.isNotEmpty ? _episodes[0].id : widget.item.id));
      final WatchHistoryItem? resumeForEp = !createRoom
          ? (LocalStoreService().findHistory(
                  widget.item.id,
                  episodeId: _isSeries ? epId : '',
                ) ??
                (episode == null ? _resumeHistory : null))
          : null;
      final int resumePositionSeconds =
          (resumeForEp != null && resumeForEp.hasResumePoint)
          ? resumeForEp.timestampSeconds
          : 0;
      final String? resumeSubtitleTrack = resumeForEp?.subtitleTrack;
      final String? resumeSubtitleUrl = resumeForEp?.subtitleUrl;
      final String? resumeAudioTrack = resumeForEp?.audioTrack;

      final preRoomService = Provider.of<RoomService>(context, listen: false);
      final preferOffline =
          _trySettingsService(context)?.preferOfflineDownloads ?? true;
      if (!createRoom && !preRoomService.isInParty && preferOffline) {
        final dlSvc = _tryDownloadService(context, listen: false);
        final offlineTask = dlSvc?.findCompletedForServer(
          widget.item.id,
          episodeId: _isSeries ? epId : null,
          server: _selectedServer,
        );
        if (offlineTask != null && offlineTask.localVideoPath != null) {
          if (!mounted) return;
          final playback = Provider.of<PlaybackService>(context, listen: false);
          if (playback.isFloating) {
            playback.stopFloating();
          }
          final nav = Navigator.of(context);
          final rootCtx = nav.context;
          nav.pop();
          nav.push(
            PlayerScreen.createRoute(
              title: widget.item.title,
              subtitle: targetEpisode != null
                  ? 'S${targetEpisode.season}:E${targetEpisode.number} - ${targetEpisode.title}'
                  : offlineTask.subtitle,
              poster: widget.item.poster,
              streamUrl: offlineTask.localVideoPath!,
              localSubtitlePath: offlineTask.localSubtitlePath,
              mediaId: widget.item.id,
              episodeId: _isSeries ? epId : null,
              mediaType: _isSeries ? 'tv' : 'movie',
              initialPositionSeconds: resumePositionSeconds,
              initialSubtitleTrack: resumeSubtitleTrack,
              initialSubtitleUrl: resumeSubtitleUrl,
            ),
          );
          if (rootCtx.mounted) {
            AppToast.show(
              rootCtx,
              'Playing offline download',
              type: ToastType.success,
            );
          }
          return;
        }
      }

      List<Server> srvs = _servers;
      if (srvs.isEmpty ||
          (episode != null &&
              !isAutoMode &&
              !_selectedServer!.id.startsWith(epId))) {
        srvs = await _api.getServers(epId, title: widget.item.title);
        if (mounted && srvs.isNotEmpty) {
          setState(() => _servers = srvs);
        }
      }

      Server? activeServer = _selectedServer;
      StreamResult? streamRes;
      String? resolveError;

      if (isAutoMode && srvs.isNotEmpty) {
        final best = await _resolveBestServerParallel(srvs, widget.item.title);
        activeServer = best.server ?? srvs.first;
        streamRes = best.result;
        resolveError = best.error;
      } else {
        if (activeServer != null &&
            episode != null &&
            !activeServer.id.startsWith(epId)) {
          final idx = activeServer.id.indexOf('-srv-');
          if (idx != -1) {
            final suffix = activeServer.id.substring(idx);
            activeServer = srvs.firstWhere(
              (s) => s.id.endsWith(suffix),
              orElse: () => srvs.isNotEmpty
                  ? srvs.first
                  : Server(id: '$epId$suffix', name: activeServer!.name),
            );
          }
        } else if (activeServer == null && srvs.isNotEmpty) {
          activeServer = srvs.first;
        }

        final srvId = activeServer?.id ?? epId;
        final detailed = await _api.getSourcesDetailed(
          srvId,
          title: widget.item.title,
        );
        streamRes = detailed.result;
        resolveError = detailed.error;
      }

      final srvId = activeServer?.id ?? epId;
      if (streamRes == null || streamRes.sources.isEmpty) {
        if (mounted) {
          setState(() {
            _isLaunchingPlayer = false;
            _launchStatusText = null;
          });
          Server? nextSrv;
          if (!isAutoMode && srvs.isNotEmpty) {
            final curIdx = srvs.indexWhere((s) => s.id == srvId);
            if (curIdx != -1 && curIdx + 1 < srvs.length) {
              nextSrv = srvs[curIdx + 1];
            } else if (srvs.length > 1) {
              nextSrv = srvs.firstWhere(
                (s) => s.id != srvId,
                orElse: () => srvs.first,
              );
            }
          }
          final reason =
              resolveError ??
              'No playable stream found for "${widget.item.title}".';
          AppToast.show(
            context,
            reason,
            type: ToastType.error,
            duration: const Duration(seconds: 6),
            actionLabel: nextSrv != null ? 'Try ${nextSrv.name}' : null,
            onAction: nextSrv != null
                ? () {
                    setState(() => _selectedServer = nextSrv);
                    _playMedia(episode: episode, createRoom: createRoom);
                  }
                : null,
          );
        }
        return;
      }
      final prefQ = _trySettingsService(context)?.defaultQuality ?? 'Auto';
      final streamUrl = pickPreferredQualitySource(
        streamRes.sources,
        prefQ,
      ).url;

      if (!mounted) return;
      // Stop previous floating player immediately to prevent audio overlap
      final playback = Provider.of<PlaybackService>(context, listen: false);
      if (playback.isFloating) {
        playback.stopFloating();
      }

      final roomService = Provider.of<RoomService>(context, listen: false);
      String? roomCode;
      bool isPartySynced = true;

      if (roomService.isInParty) {
        final partyState = roomService.state;
        final isPartyWatchingThis =
            partyState != null && partyState.mediaId == widget.item.id;
        final isPartyWatchingOther =
            partyState != null &&
            partyState.mediaId.isNotEmpty &&
            partyState.mediaId != widget.item.id;

        if (isPartyWatchingThis) {
          final posSeconds = partyState.currentPosition.toInt();
          final mins = posSeconds ~/ 60;
          final secs = posSeconds % 60;
          final timeStr = "$mins:${secs.toString().padLeft(2, '0')}";

          final shouldSync = await showAppGlassDialog<bool>(
            context: context,
            builder: (ctx) => buildAppAlertDialog(
              context: ctx,
              title: const Text("Party Watching Live"),
              content: Text(
                'Your party is currently watching "${widget.item.title}" at $timeStr. Would you like to synchronize with them, or watch from the beginning independently?',
              ),
              actions: [
                buildAppDialogAction(
                  context: ctx,
                  label: "Watch Independently",
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
                buildAppDialogAction(
                  context: ctx,
                  label: "Sync with Party",
                  isPrimary: true,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          );
          if (shouldSync == null) {
            setState(() => _isLaunchingPlayer = false);
            return;
          }
          if (shouldSync) {
            roomCode = roomService.currentRoomId;
            isPartySynced = true;
            roomService.confirmPartyInviteJoin();
          } else {
            // Keep roomCode connected so chat & Watch-Along presence stay active while watching solo!
            roomCode = roomService.currentRoomId;
            isPartySynced = false;
          }
        } else if (!roomService.canBroadcastNewRoomMedia) {
          // Member doesn't have permission to overwrite the room's main movie -> launch freely as their own Solo Watch-Along!
          roomCode = roomService.currentRoomId;
          isPartySynced = false;
        } else if (isPartyWatchingOther) {
          final shouldSwitch = await showAppGlassDialog<bool>(
            context: context,
            builder: (ctx) => buildAppAlertDialog(
              context: ctx,
              title: const Text("Party Active"),
              content: Text(
                'Your party is currently watching "${partyState.title}". Would you like to switch the party to "${widget.item.title}", or watch independently?',
              ),
              actions: [
                buildAppDialogAction(
                  context: ctx,
                  label: "Watch Alone",
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
                buildAppDialogAction(
                  context: ctx,
                  label: "Switch for Party",
                  isPrimary: true,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          );
          if (shouldSwitch == null) {
            setState(() => _isLaunchingPlayer = false);
            return;
          }
          if (shouldSwitch) {
            roomCode = roomService.currentRoomId;
            isPartySynced = true;
            roomService.sendChangeMedia(
              widget.item.id,
              widget.item.title,
              streamUrl,
              epId,
              headers: streamRes.headers,
              serverId: srvId,
              serverName: streamRes.provider ?? activeServer?.name,
            );
          } else {
            roomCode = roomService.currentRoomId;
            isPartySynced = false;
          }
        } else {
          roomCode = roomService.currentRoomId;
          isPartySynced = true;
          roomService.sendChangeMedia(
            widget.item.id,
            widget.item.title,
            streamUrl,
            epId,
            headers: streamRes.headers,
            serverId: srvId,
            serverName: streamRes.provider ?? activeServer?.name,
          );
        }
      } else if (createRoom) {
        roomCode = await _api.createRoom(
          mediaId: widget.item.id,
          title: widget.item.title,
          streamUrl: streamUrl,
          episodeId: epId,
          headers: streamRes.headers,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(); // Close overview modal

      Navigator.of(context).push(
        PlayerScreen.createRoute(
          title: widget.item.title,
          subtitle: targetEpisode != null
              ? 'S${targetEpisode.season}:E${targetEpisode.number} - ${targetEpisode.title}'
              : null,
          poster: widget.item.poster,
          streamUrl: streamUrl,
          mediaId: widget.item.id,
          episodeId: epId,
          initialRoomCode: roomCode,
          streamResult: streamRes,
          isPartySynced: isPartySynced,
          initialServerId: srvId,
          selectedServer: activeServer,
          launchedViaAuto: isAutoMode,
          initialAudioTrack:
              (_selectedServer != null && _selectedServer!.id.contains('-dub-'))
              ? _selectedServer!.name
              : ((resumeAudioTrack != null &&
                        resumeAudioTrack.isNotEmpty &&
                        resumeAudioTrack != 'Default')
                    ? resumeAudioTrack
                    : (_isAnime
                          ? '[SUB] Japanese Audio'
                          : 'Original Audio (English)')),
          originalLanguage: widget.item.originalLanguage,
          mediaType: _isSeries ? 'tv' : 'movie',
          initialPositionSeconds: resumePositionSeconds,
          initialSubtitleTrack: resumeSubtitleTrack,
          initialSubtitleUrl: resumeSubtitleUrl,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLaunchingPlayer = false;
          _launchStatusText = null;
        });
        AppToast.show(
          context,
          'Failed to load video stream: $e',
          type: ToastType.error,
        );
      }
    }
  }

  static const List<Shadow> _heroTextShadows = [
    Shadow(color: Color(0xD9000000), blurRadius: 8, offset: Offset(0, 1.5)),
  ];

  Widget _heroPill(Widget child, {Color? borderColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.24),
          width: 0.9,
        ),
      ),
      child: child,
    );
  }

  List<Widget> _buildMinimalMetaSegments(
    MediaItem media,
    String ratingSrc,
    String rating,
  ) {
    final segments = <Widget>[
      _heroPill(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.star_rounded,
              color: AppColors.ratingAmber,
              size: 14,
            ),
            const SizedBox(width: 4),
            Text(
              '$rating $ratingSrc',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                shadows: _heroTextShadows,
              ),
            ),
          ],
        ),
        borderColor: AppColors.ratingAmber.withValues(alpha: 0.45),
      ),
    ];

    String? yearText = media.year?.trim();
    if (yearText == null || yearText.isEmpty) {
      final rel = media.releaseDate?.trim() ?? '';
      if (rel.length >= 4) {
        yearText = rel.substring(0, 4);
      } else {
        yearText = widget.item.year?.trim();
      }
    }
    if (yearText == null || yearText.isEmpty) {
      yearText = 'TBA';
    }
    segments.add(
      _heroPill(
        Text(
          yearText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            shadows: _heroTextShadows,
          ),
        ),
      ),
    );
    if (!_isSeries && media.duration != null && media.duration!.isNotEmpty) {
      segments.add(
        _heroPill(
          Text(
            media.duration!,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              shadows: _heroTextShadows,
            ),
          ),
        ),
      );
    } else if (_isSeries && _isAnime) {
      segments.add(
        _heroPill(
          Text(
            '${media.seasons?.length ?? 1} Seasons',
            style: const TextStyle(
              color: Color(0xFFFFA8C8),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              shadows: _heroTextShadows,
            ),
          ),
          borderColor: AppColors.accentBright.withValues(alpha: 0.55),
        ),
      );
    }
    if (media.ageRating != null && media.ageRating!.isNotEmpty) {
      segments.add(buildAgeRatingBadge(media.ageRating)!);
    }
    segments.add(
      _heroPill(
        Text(
          media.quality ?? '1080p',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            shadows: _heroTextShadows,
          ),
        ),
      ),
    );
    return segments;
  }

  @override
  Widget build(BuildContext context) {
    final media = _details ?? widget.item;
    final bannerUrl = media.banner ?? media.poster;
    final ratingSrc = media.ratingSource ?? 'TMDB';
    final rating = media.rating ?? '8.0';
    final palette = AppColors.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 550;
    final contentPadding = isMobile ? 16.0 : 28.0;

    final styleMode = resolveAppSurfaceStyle(context);
    final isLiquidGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final useGlass = isLiquidGlass || isFrosted;

    final cardRadius = isMobile ? 26.0 : 22.0;

    final innerContent = SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Seamless Edge-to-Edge Backdrop + Editorial Dissolve + Close Action
          Stack(
            children: [
              AspectRatio(
                aspectRatio: isMobile ? 16 / 9.5 : 16 / 7,
                child: bannerUrl.isNotEmpty
                    ? Image.network(
                        bannerUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Container(color: palette.surface),
                      )
                    : Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.accent.withValues(alpha: 0.25),
                              palette.surface,
                            ],
                          ),
                        ),
                      ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: (isLiquidGlass || isFrosted)
                          ? [
                              Colors.black.withValues(alpha: 0.34),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.56),
                              Colors.black.withValues(alpha: 0.84),
                            ]
                          : [
                              Colors.black.withValues(alpha: 0.30),
                              Colors.transparent,
                              palette.surface.withValues(alpha: 0.88),
                              palette.surface,
                            ],
                      stops: (isLiquidGlass || isFrosted)
                          ? const [0.0, 0.32, 0.70, 1.0]
                          : const [0.0, 0.34, 0.80, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: AnimatedPressable(
                  pressedScale: 0.9,
                  onTap: () => Navigator.of(context).pop(),
                  child: isLiquidGlass
                      ? LiquidGlassCard(
                          width: 36,
                          height: 36,
                          borderRadius: 18,
                          blurBackdrop: false,
                          includeShadow: false,
                          child: const Center(
                            child: Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        )
                      : Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                ),
              ),
              Positioned(
                left: contentPadding,
                right: contentPadding,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.title,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isMobile ? 21 : 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        height: 1.15,
                        shadows: _heroTextShadows,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: _buildMinimalMetaSegments(
                        media,
                        ratingSrc,
                        rating,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Action Buttons (Minimalist Solid Pill + Translucent Glass Action)
          Padding(
            padding: EdgeInsets.fromLTRB(
              contentPadding,
              14,
              contentPadding,
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Builder(
                        builder: (btnCtx) {
                          final dlSvc = _tryDownloadService(btnCtx);
                          final preferOff =
                              _trySettingsService(
                                btnCtx,
                                listen: true,
                              )?.preferOfflineDownloads ??
                              true;
                          final anyOffline =
                              !_isSeries &&
                              dlSvc?.findCompleted(widget.item.id) != null;
                          final hasOfflineReady =
                              !_isSeries &&
                              preferOff &&
                              dlSvc?.findCompletedForServer(
                                    widget.item.id,
                                    server: _selectedServer,
                                  ) !=
                                  null;
                          final explicitOnline =
                              anyOffline &&
                              !hasOfflineReady &&
                              _selectedServer != null &&
                              _selectedServer!.id != _autoServer.id;
                          return ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: palette.isDark
                                  ? Colors.white
                                  : AppColors.accent,
                              foregroundColor: palette.isDark
                                  ? Colors.black
                                  : Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 13,
                              ),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: _isLaunchingPlayer
                                ? SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: palette.isDark
                                          ? AppColors.accent
                                          : Colors.white,
                                    ),
                                  )
                                : Icon(
                                    hasOfflineReady
                                        ? Icons.offline_pin_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 22,
                                  ),
                            label: Text(
                              _launchStatusText ??
                                  ((_resumeHistory != null &&
                                          _resumeHistory!.hasResumePoint)
                                      ? (hasOfflineReady
                                            ? 'Resume Offline • ${_resumeHistory!.formattedTimestamp}'
                                            : 'Resume • ${_resumeHistory!.formattedTimestamp}')
                                      : (hasOfflineReady
                                            ? 'Play Offline'
                                            : (explicitOnline
                                                  ? 'Play Online'
                                                  : 'Play Solo'))),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: _isLaunchingPlayer
                                ? null
                                : () => _playMedia(createRoom: false),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: isLiquidGlass
                          ? LiquidGlassCard(
                              borderRadius: 14,
                              includeShadow: false,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.textPrimary,
                                  backgroundColor: Colors.transparent,
                                  side: BorderSide.none,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: Icon(
                                  Icons.group_add_rounded,
                                  color: palette.accentBright,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Watch Together',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onPressed: _isLaunchingPlayer
                                    ? null
                                    : () {
                                        AuthGuard.runGuarded(
                                          context,
                                          message:
                                              'Sign in to host a synchronized Watch Party with friends.',
                                          onAuthorized: () =>
                                              _playMedia(createRoom: true),
                                        );
                                      },
                              ),
                            )
                          : OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: palette.textPrimary,
                                backgroundColor:
                                    (palette.isDark
                                            ? Colors.white
                                            : Colors.black)
                                        .withValues(alpha: 0.06),
                                side: BorderSide(
                                  color: palette.surfaceBorder,
                                  width: 1.0,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(
                                Icons.group_add_rounded,
                                color: AppColors.accentBright,
                                size: 18,
                              ),
                              label: const Text(
                                'Watch Together',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: _isLaunchingPlayer
                                  ? null
                                  : () {
                                      AuthGuard.runGuarded(
                                        context,
                                        message:
                                            'Sign in to host a synchronized Watch Party with friends.',
                                        onAuthorized: () =>
                                            _playMedia(createRoom: true),
                                      );
                                    },
                            ),
                    ),
                    if (!_isSeries && !kIsWeb)
                      Builder(
                        builder: (ctx) {
                          final dlSvc = _tryDownloadService(ctx);
                          if (dlSvc == null) return const SizedBox.shrink();
                          final task = dlSvc.findTask(widget.item.id);
                          final isDone =
                              task?.status == DownloadStatus.completed &&
                              task?.localVideoPath != null;
                          final isActive = task?.isActive ?? false;
                          return Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: SizedBox(
                              width: 46,
                              height: 46,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: isDone
                                      ? Colors.greenAccent
                                      : palette.textPrimary,
                                  backgroundColor: isDone
                                      ? Colors.greenAccent.withValues(
                                          alpha: 0.14,
                                        )
                                      : (palette.isDark
                                                ? Colors.white
                                                : Colors.black)
                                            .withValues(alpha: 0.06),
                                  side: BorderSide(
                                    color: isDone
                                        ? Colors.greenAccent.withValues(
                                            alpha: 0.5,
                                          )
                                        : palette.surfaceBorder,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () {
                                  if (isDone) {
                                    _playOfflineTask(task!);
                                  } else if (isActive) {
                                    AppToast.show(
                                      context,
                                      'Downloading ${(task!.progress * 100).round()}% • See History -> Downloads',
                                      type: ToastType.info,
                                    );
                                  } else {
                                    _showDownloadQualitySheet();
                                  }
                                },
                                child: isActive
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          value: task!.progress > 0.02
                                              ? task.progress
                                              : null,
                                          strokeWidth: 2.2,
                                          color: AppColors.accentBright,
                                        ),
                                      )
                                    : Icon(
                                        isDone
                                            ? Icons.offline_pin_rounded
                                            : Icons.download_rounded,
                                        size: 20,
                                      ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),

                const SizedBox(height: 12),
                SizedBox(
                  height: 34,
                  child: _isLoadingServers && _servers.isEmpty
                      ? Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: AppColors.accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Checking available sources...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _servers.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (ctx, idx) {
                            final srv = idx == 0
                                ? _autoServer
                                : _servers[idx - 1];
                            final selected =
                                _selectedServer?.id == srv.id ||
                                (_selectedServer == null &&
                                    srv.id == _autoServer.id);
                            final dlSvc = _tryDownloadService(ctx);
                            final targetEpId = _isSeries && _episodes.isNotEmpty
                                ? _episodes.first.id
                                : null;
                            final completedDl = dlSvc?.findCompleted(
                              widget.item.id,
                              episodeId: targetEpId,
                            );
                            final anySpecificMatches =
                                completedDl != null &&
                                _servers.any(
                                  (s) => completedDl.matchesServerIdOrName(
                                    s.id,
                                    s.name,
                                  ),
                                );
                            final hasOfflineOnPill =
                                completedDl != null &&
                                (srv.id == _autoServer.id
                                    ? !anySpecificMatches
                                    : completedDl.matchesServerIdOrName(
                                        srv.id,
                                        srv.name,
                                      ));
                            final rawFlag = (srv.flag ?? '').trim();
                            final asciiCode = rawFlag
                                .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
                                .trim();
                            return AnimatedPressable(
                              onTap: () => setState(() {
                                _userPickedServer = true;
                                _selectedServer = srv;
                              }),
                              child: AnimatedContainer(
                                duration: AppMotion.fast,
                                curve: AppMotion.easeOut,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.accent.withValues(
                                          alpha: palette.isDark ? 0.55 : 0.88,
                                        )
                                      : palette.surfaceElevated,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.pill,
                                  ),
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.accentBright
                                        : palette.surfaceBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (srv.id == _autoServer.id) ...[
                                      Icon(
                                        Icons.bolt_rounded,
                                        size: 14,
                                        color: selected
                                            ? Colors.white
                                            : palette.textSecondary,
                                      ),
                                      const SizedBox(width: 5),
                                    ] else if (asciiCode.isNotEmpty) ...[
                                      Text(
                                        asciiCode,
                                        style: TextStyle(
                                          color: selected
                                              ? Colors.white70
                                              : palette.textMuted,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    Text(
                                      srv.name,
                                      style: TextStyle(
                                        color: selected
                                            ? Colors.white
                                            : palette.textSecondary,
                                        fontSize: 11.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    if (hasOfflineOnPill) ...[
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.greenAccent.withValues(
                                            alpha: selected ? 0.25 : 0.14,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.pill,
                                          ),
                                          border: Border.all(
                                            color: Colors.greenAccent
                                                .withValues(alpha: 0.45),
                                            width: 0.8,
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.offline_pin_rounded,
                                              size: 11,
                                              color: Colors.greenAccent,
                                            ),
                                            SizedBox(width: 3),
                                            Text(
                                              'Offline',
                                              style: TextStyle(
                                                color: Colors.greenAccent,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ] else if (srv.badge != null &&
                                        srv.badge!.isNotEmpty) ...[
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent.withValues(
                                            alpha: 0.20,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.pill,
                                          ),
                                        ),
                                        child: Text(
                                          srv.badge!,
                                          style: const TextStyle(
                                            color: AppColors.accentBright,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),

          // Overview & Subtle Tags (separated glass card in Liquid Glass mode)
          Padding(
            padding: EdgeInsets.fromLTRB(contentPadding, 2, contentPadding, 10),
            child: Builder(
              builder: (ctx) {
                final synopsisBody = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (media.tagline != null &&
                        media.tagline!.trim().isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '"${media.tagline!.trim()}"',
                          style: TextStyle(
                            color: palette.accentBright,
                            fontSize: 12.5,
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    Text(
                      media.overview ??
                          'No description available for this title.',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    if (media.genres != null && media.genres!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: media.genres!.map((genre) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (palette.isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              border: Border.all(
                                color: isLiquidGlass
                                    ? palette.glassBorder
                                    : palette.surfaceBorder,
                              ),
                            ),
                            child: Text(
                              genre,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    Builder(
                      builder: (_) {
                        final metaEntries = <({String label, String value})>[
                          if (media.director != null &&
                              media.director!.trim().isNotEmpty)
                            (
                              label: _isSeries ? 'Creator' : 'Director',
                              value: media.director!.trim(),
                            ),
                          if (media.releaseDate != null &&
                              media.releaseDate!.trim().isNotEmpty)
                            (
                              label: 'Release Date',
                              value: media.releaseDate!.trim(),
                            ),
                          if (media.status != null &&
                              media.status!.trim().isNotEmpty)
                            (label: 'Status', value: media.status!.trim()),
                          if (media.studio != null &&
                              media.studio!.trim().isNotEmpty)
                            (
                              label: _isSeries ? 'Network' : 'Studio',
                              value: media.studio!.trim(),
                            ),
                          if (media.countries != null &&
                              media.countries!.isNotEmpty)
                            (
                              label: 'Country',
                              value: media.countries!.take(2).join(', '),
                            ),
                          if (media.spokenLanguages != null &&
                              media.spokenLanguages!.isNotEmpty)
                            (
                              label: 'Audio Languages',
                              value: media.spokenLanguages!.take(3).join(', '),
                            ),
                          if (_isSeries &&
                              media.totalEpisodes != null &&
                              media.totalEpisodes! > 0)
                            (
                              label: 'Total Episodes',
                              value: '${media.totalEpisodes} eps',
                            ),
                          if (media.voteCount != null && media.voteCount! > 0)
                            (
                              label: 'Votes',
                              value: '${media.voteCount} ratings',
                            ),
                        ];
                        if (metaEntries.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color:
                                  (palette.isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.045),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isLiquidGlass
                                    ? palette.glassBorder
                                    : palette.surfaceBorder,
                              ),
                            ),
                            child: Wrap(
                              spacing: 18,
                              runSpacing: 10,
                              children: metaEntries.map((entry) {
                                return ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minWidth: isMobile ? 125 : 165,
                                    maxWidth: 240,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        entry.label.toUpperCase(),
                                        style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        entry.value,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        );
                      },
                    ),
                    Builder(
                      builder: (_) {
                        final castList =
                            (media.castMembers != null &&
                                media.castMembers!.isNotEmpty)
                            ? media.castMembers!
                            : (media.cast ?? const <String>[])
                                  .map((n) => CastMember(name: n))
                                  .toList();
                        if (castList.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Cast',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 106,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: castList.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 12),
                                  itemBuilder: (ctx, idx) {
                                    final member = castList[idx];
                                    final initials =
                                        member.name.trim().isNotEmpty
                                        ? member.name
                                              .trim()
                                              .split(RegExp(r'\s+'))
                                              .where((p) => p.isNotEmpty)
                                              .take(2)
                                              .map((p) => p[0].toUpperCase())
                                              .join()
                                        : '?';
                                    return SizedBox(
                                      width: 72,
                                      child: Column(
                                        children: [
                                          Container(
                                            width: 54,
                                            height: 54,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: AppColors.accent
                                                  .withValues(alpha: 0.22),
                                              border: Border.all(
                                                color: isLiquidGlass
                                                    ? palette.glassBorder
                                                    : palette.surfaceBorder,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: member.profile.isNotEmpty
                                                ? Image.network(
                                                    member.profile,
                                                    fit: BoxFit.cover,
                                                    errorBuilder:
                                                        (_, __, ___) => Center(
                                                          child: Text(
                                                            initials,
                                                            style: TextStyle(
                                                              color: palette
                                                                  .textPrimary,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 14,
                                                            ),
                                                          ),
                                                        ),
                                                  )
                                                : Center(
                                                    child: Text(
                                                      initials,
                                                      style: TextStyle(
                                                        color:
                                                            palette.textPrimary,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 14,
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            member.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (member.character.isNotEmpty)
                                            Text(
                                              member.character,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: palette.textMuted,
                                                fontSize: 10,
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                );
                if (!isLiquidGlass) return synopsisBody;
                return LiquidGlassCard(
                  borderRadius: 18,
                  includeShadow: false,
                  padding: const EdgeInsets.all(14),
                  child: synopsisBody,
                );
              },
            ),
          ),

          // TV Series: Season Dropdown + Episode Grid
          if (_isSeries) ...[
            Divider(color: palette.surfaceBorder),
            Padding(
              padding: EdgeInsets.fromLTRB(
                contentPadding,
                10,
                contentPadding,
                10,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Episodes',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  Flexible(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!kIsWeb && _episodes.isNotEmpty)
                          Builder(
                            builder: (ctx) {
                              final dlSvc = _tryDownloadService(
                                ctx,
                                listen: false,
                              );
                              if (dlSvc == null) return const SizedBox.shrink();
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: _showBatchSeasonDownloadSheet,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent.withValues(
                                      alpha: palette.isDark ? 0.35 : 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: AppColors.accentBright.withValues(
                                        alpha: 0.5,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.download_for_offline_rounded,
                                        color: palette.isDark
                                            ? Colors.white
                                            : AppColors.accent,
                                        size: 15,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Season',
                                        style: TextStyle(
                                          color: palette.isDark
                                              ? Colors.white
                                              : AppColors.accent,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        // Season selector (liquid glass popover)
                        GlassDropdown<int>(
                          value: _selectedSeason,
                          items: media.seasons ?? const [1],
                          labelOf: (s) => 'Season $s',
                          frostedTrigger: false,
                          onChanged: (val) {
                            if (val != _selectedSeason) {
                              _loadEpisodes(val);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Episode search bar (number or title)
            if (_episodes.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  contentPadding,
                  0,
                  contentPadding,
                  10,
                ),
                child: TextField(
                  controller: _episodeSearchController,
                  onChanged: (v) => setState(() => _episodeSearchQuery = v),
                  style: TextStyle(color: palette.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search episode number or title...',
                    hintStyle: TextStyle(
                      color: palette.textMuted,
                      fontSize: 12.5,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: palette.textMuted,
                      size: 18,
                    ),
                    suffixIcon: _episodeSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              color: palette.textMuted,
                              size: 17,
                            ),
                            onPressed: () {
                              _episodeSearchController.clear();
                              setState(() => _episodeSearchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: (palette.isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.06),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: palette.surfaceBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: palette.surfaceBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppColors.accentBright,
                      ),
                    ),
                  ),
                ),
              ),

            // Episodes Grid / List
            Padding(
              padding: EdgeInsets.fromLTRB(
                contentPadding,
                0,
                contentPadding,
                20,
              ),
              child: _isLoadingEpisodes
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: EpisodeListSkeleton(count: 4),
                    )
                  : _episodes.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No episodes found for this season.',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    )
                  : Builder(
                      builder: (_) {
                        final qRaw = _episodeSearchQuery.trim().toLowerCase();
                        final qNum = qRaw.replaceAll(RegExp(r'[^0-9]'), '');
                        final visibleEpisodes = qRaw.isEmpty
                            ? _episodes
                            : _episodes.where((ep) {
                                final numStr = ep.number.toString();
                                if (qNum.isNotEmpty && numStr == qNum)
                                  return true;
                                if (qNum.isNotEmpty &&
                                    numStr.contains(qNum) &&
                                    (qRaw == numStr ||
                                        qRaw.startsWith('ep') ||
                                        qRaw.startsWith('e$qNum'))) {
                                  return true;
                                }
                                return ep.title.toLowerCase().contains(qRaw) ||
                                    (ep.overview?.toLowerCase().contains(
                                          qRaw,
                                        ) ??
                                        false) ||
                                    'ep $numStr'.contains(qRaw);
                              }).toList();
                        if (visibleEpisodes.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'No episodes match "$_episodeSearchQuery".',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          );
                        }
                        return ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: visibleEpisodes.length,
                          separatorBuilder: (_, __) => isLiquidGlass
                              ? const SizedBox(height: 8)
                              : Divider(
                                  color: palette.surfaceBorder,
                                  height: 12,
                                ),
                          itemBuilder: (ctx, idx) {
                            final ep = visibleEpisodes[idx];
                            final epRow = InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () =>
                                  _playMedia(episode: ep, createRoom: false),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: isLiquidGlass ? 10 : 6,
                                  horizontal: isLiquidGlass ? 10 : 4,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color:
                                            (palette.isDark
                                                    ? Colors.white
                                                    : Colors.black)
                                                .withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '${ep.number}',
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),

                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            ep.title,
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                            ),
                                          ),
                                          if (ep.overview != null &&
                                              ep.overview!.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              ep.overview!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.textSecondary,
                                                fontSize: 11,
                                                height: 1.3,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),

                                    if (!kIsWeb)
                                      Builder(
                                        builder: (ctx) {
                                          final dlSvc = _tryDownloadService(
                                            ctx,
                                          );
                                          if (dlSvc == null)
                                            return const SizedBox.shrink();
                                          final epTask = dlSvc.findTask(
                                            media.id,
                                            episodeId: ep.id,
                                          );
                                          final epDone =
                                              epTask?.status ==
                                                  DownloadStatus.completed &&
                                              epTask?.localVideoPath != null;
                                          final epActive =
                                              epTask?.isActive ?? false;
                                          return IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            tooltip: epDone
                                                ? 'Play Offline'
                                                : 'Download Episode',
                                            icon: epActive
                                                ? SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                          value:
                                                              epTask!.progress >
                                                                  0.02
                                                              ? epTask.progress
                                                              : null,
                                                          strokeWidth: 2,
                                                          color: AppColors
                                                              .accentBright,
                                                        ),
                                                  )
                                                : Icon(
                                                    epDone
                                                        ? Icons
                                                              .offline_pin_rounded
                                                        : Icons
                                                              .download_rounded,
                                                    color: epDone
                                                        ? Colors.greenAccent
                                                        : palette.iconMuted,
                                                    size: 20,
                                                  ),
                                            onPressed: () {
                                              if (epDone) {
                                                _playOfflineTask(epTask!);
                                              } else if (!epActive) {
                                                _showDownloadQualitySheet(
                                                  episode: ep,
                                                );
                                              }
                                            },
                                          );
                                        },
                                      ),

                                    IconButton(
                                      icon: const Icon(
                                        Icons.play_circle_outline,
                                        color: AppColors.accentBright,
                                        size: 24,
                                      ),
                                      onPressed: () => _playMedia(
                                        episode: ep,
                                        createRoom: false,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                            if (!isLiquidGlass) return epRow;
                            return LiquidGlassCard(
                              borderRadius: 16,
                              includeShadow: false,
                              child: epRow,
                            );
                          },
                        );
                      },
                    ),
            ),
          ],

          SizedBox(
            height: isMobile ? MediaQuery.of(context).padding.bottom + 16 : 16,
          ),
        ],
      ),
    );

    final Widget modalShell = useGlass
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(cardRadius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: palette.isDark ? 0.55 : 0.18,
                  ),
                  blurRadius: 32,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: LiquidGlassCard(
              width: 820,
              borderRadius: cardRadius,
              blurSigma: 14.0,
              blurBackdrop: true,
              includeShadow: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: isMobile
                      ? MediaQuery.of(context).size.height * 0.92
                      : MediaQuery.of(context).size.height * 0.9,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(cardRadius),
                  child: innerContent,
                ),
              ),
            ),
          )
        : Container(
            width: 820,
            constraints: BoxConstraints(
              maxHeight: isMobile
                  ? MediaQuery.of(context).size.height * 0.92
                  : MediaQuery.of(context).size.height * 0.9,
            ),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: isMobile
                  ? BorderRadius.vertical(top: Radius.circular(cardRadius))
                  : BorderRadius.circular(cardRadius),
              border: Border.all(color: palette.surfaceBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: palette.isDark ? 0.85 : 0.22,
                  ),
                  blurRadius: 40,
                  offset: const Offset(0, 15),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: isMobile
                  ? BorderRadius.vertical(top: Radius.circular(cardRadius))
                  : BorderRadius.circular(cardRadius),
              child: innerContent,
            ),
          );

    final insets = isMobile
        ? EdgeInsets.only(top: MediaQuery.of(context).padding.top + 20)
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24);
    // Align lets taps outside modalShell hit the ModalBarrier directly without a fullscreen box clip.
    return Align(
      alignment: isMobile ? Alignment.bottomCenter : Alignment.center,
      child: Padding(
        padding: insets,
        child: Material(
          type: MaterialType.transparency,
          child: RubberyPullModal(
            onPullDismiss: () => Navigator.of(context).pop(),
            child: modalShell,
          ),
        ),
      ),
    );
  }
}
