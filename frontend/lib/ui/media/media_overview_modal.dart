import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/download_model.dart';
import '../../models/media_item.dart';
import '../../models/settings_model.dart';
import '../../services/api_service.dart';
import '../../services/download_service.dart';
import '../../services/playback_service.dart';
import '../../services/room_service.dart';
import '../../services/settings_service.dart';
import '../auth/auth_guard.dart';
import '../components/app_toast.dart';
import '../components/app_skeleton.dart';
import '../components/liquid_glass.dart';
import '../player/player_screen.dart';

class MediaOverviewModal extends StatefulWidget {
  final MediaItem item;

  const MediaOverviewModal({
    super.key,
    required this.item,
  });

  static void show(BuildContext context, MediaItem item) {
    final styleMode = resolveAppSurfaceStyle(context);
    if (styleMode == UiSurfaceStyle.liquidGlass) {
      showLiquidGlassDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Media Overview',
        barrierColor: Colors.black.withValues(alpha: 0.78),
        transitionDuration: AppMotion.modal,
        transitionCurve: AppMotion.easeOut,
        builder: (ctx) => MediaOverviewModal(item: item),
      );
      return;
    }

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Media Overview',
      barrierColor: Colors.black.withValues(alpha: 0.8),
      transitionDuration: AppMotion.modal,
      pageBuilder: (ctx, anim1, anim2) => MediaOverviewModal(item: item),
      transitionBuilder: (ctx, anim, secondaryAnim, child) {
        final curve = CurvedAnimation(parent: anim, curve: AppMotion.easeOut);
        final screenWidth = MediaQuery.of(ctx).size.width;
        final isMobile = screenWidth < 550;
        if (isMobile) {
          return SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.09), end: Offset.zero).animate(curve),
            child: FadeTransition(
              opacity: curve,
              child: child,
            ),
          );
        }
        return ScaleTransition(
          scale: Tween<double>(begin: 0.93, end: 1.0).animate(curve),
          child: FadeTransition(
            opacity: curve,
            child: child,
          ),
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
  MediaItem? _details;
  int _selectedSeason = 1;
  List<Episode> _episodes = [];
  List<Server> _servers = [];
  Server? _selectedServer = _autoServer;
  bool _isLoadingEpisodes = false;
  bool _isLoadingServers = false;
  bool _isLaunchingPlayer = false;
  String? _launchStatusText;

  @override
  void initState() {
    super.initState();
    _loadDetails();
    _loadServers(widget.item.id);
  }

  Future<void> _loadServers(String episodeId) async {
    setState(() => _isLoadingServers = true);
    final srvs = await _api.getServers(episodeId, title: widget.item.title);
    if (mounted) {
      setState(() {
        _servers = srvs;
        _isLoadingServers = false;
        if (_selectedServer != null && _selectedServer!.id != _autoServer.id && srvs.isNotEmpty) {
          final currentId = _selectedServer!.id;
          _selectedServer = srvs.firstWhere((s) => s.id == currentId, orElse: () => _autoServer);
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
          _selectedSeason = res.seasons![0];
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
    if (id.contains('movie')) return false;
    final type = _details?.type ?? widget.item.type;
    return type == 'tv' || id.startsWith('anime-');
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

  SettingsService? _trySettingsService(BuildContext ctx, {bool listen = false}) {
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
    String selectedQuality = (defaultPref == 'Auto' || defaultPref.isEmpty) ? 'Best' : defaultPref;

    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          const options = [
            (key: 'Best', desc: 'Highest available bitrate'),
            (key: '1080p', desc: 'Full HD (1080p)'),
            (key: '720p', desc: 'HD balanced size (720p)'),
            (key: '480p', desc: 'Data saver (480p SD)'),
            (key: '360p', desc: 'Smallest & fastest (360p)'),
          ];
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    episode != null
                        ? 'Download E${episode.number} Quality'
                        : 'Download "${widget.item.title}"',
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  ...options.map((opt) {
                    final sel = selectedQuality.toLowerCase() == opt.key.toLowerCase();
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: sel ? AppColors.accent.withValues(alpha: 0.30) : Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: sel ? AppColors.accentBright : Colors.white12),
                      ),
                      child: ListTile(
                        dense: true,
                        title: Text(
                          opt.key,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        subtitle: Text(
                          opt.desc,
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 11.5),
                        ),
                        trailing: sel ? const Icon(Icons.check_circle_rounded, color: AppColors.accentBright, size: 19) : null,
                        onTap: () => setSheetState(() => selectedQuality = opt.key),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 19),
                    label: Text(
                      'Start Download ($selectedQuality)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(selectedQuality),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (chosen == null || !mounted) return;
    final srvId = (_selectedServer != null && _selectedServer!.id != _autoServer.id)
        ? _selectedServer!.id
        : null;

    if (episode != null) {
      await dlSvc.enqueueEpisodeDownload(
        item: widget.item,
        episode: episode,
        quality: chosen,
        serverId: srvId,
      );
      if (mounted) {
        AppToast.show(context, 'Downloading E${episode.number} ($chosen)', type: ToastType.success);
      }
    } else {
      await dlSvc.enqueueMovieDownload(
        item: widget.item,
        quality: chosen,
        serverId: srvId,
      );
      if (mounted) {
        AppToast.show(context, 'Downloading "${widget.item.title}" ($chosen)', type: ToastType.success);
      }
    }
  }

  Future<void> _showBatchSeasonDownloadSheet() async {
    final dlSvc = _tryDownloadService(context, listen: false);
    if (dlSvc == null || kIsWeb || _episodes.isEmpty) return;

    final defaultPref = _trySettingsService(context)?.defaultQuality ?? 'Best';
    String selectedQuality = (defaultPref == 'Auto' || defaultPref.isEmpty) ? '720p' : defaultPref;
    final selectedIds = <String>{
      for (final ep in _episodes)
        if (dlSvc.findCompleted(widget.item.id, episodeId: ep.id) == null) ep.id,
    };

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final allCount = _episodes.length;
          final allSelected = selectedIds.length == allCount;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Batch Download • Season $_selectedSeason',
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                '${selectedIds.length} of $allCount episodes selected',
                                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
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
                            style: const TextStyle(color: AppColors.accentBright, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final q in const ['Best', '1080p', '720p', '480p', '360p'])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => setSheetState(() => selectedQuality = q),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: selectedQuality == q ? AppColors.accent : Colors.white.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: selectedQuality == q ? AppColors.accentBright : Colors.white12,
                                    ),
                                  ),
                                  child: Text(
                                    q,
                                    style: TextStyle(
                                      color: selectedQuality == q ? Colors.white : Colors.white70,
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
                        separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                        itemBuilder: (c, idx) {
                          final ep = _episodes[idx];
                          final done = dlSvc.findCompleted(widget.item.id, episodeId: ep.id) != null;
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
                                color: done ? Colors.white54 : Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: done
                                ? const Text('Already downloaded offline', style: TextStyle(color: Colors.greenAccent, fontSize: 11))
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
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.download_for_offline_rounded, size: 19),
                      label: Text(
                        selectedIds.isEmpty
                            ? 'Select Episodes to Download'
                            : 'Download ${selectedIds.length} Episode${selectedIds.length == 1 ? "" : "s"} ($selectedQuality)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                      onPressed: selectedIds.isEmpty
                          ? null
                          : () async {
                              final picks = _episodes.where((e) => selectedIds.contains(e.id)).toList();
                              final srvId = (_selectedServer != null && _selectedServer!.id != _autoServer.id)
                                  ? _selectedServer!.id
                                  : null;
                              final queued = await dlSvc.enqueueBatchSeasonDownload(
                                item: widget.item,
                                episodes: picks,
                                quality: selectedQuality,
                                serverId: srvId,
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
              ),
            ),
          );
        },
      ),
    );
  }

  int _scoreStreamResult(StreamResult res, int serverIndex) {
    int score = (16 - serverIndex * 2).clamp(0, 16);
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

  Future<({Server? server, StreamResult? result, String? error})> _resolveBestServerParallel(
    List<Server> allServers,
    String title,
  ) async {
    final primaryPool = allServers
        .where((s) => !s.id.contains('-srv-dub-') && (_isAnime || !s.id.contains('-srv-hianime')))
        .toList();
    final candidates = (primaryPool.isNotEmpty ? primaryPool : allServers).take(6).toList();
    if (candidates.isEmpty) {
      return (server: null, result: null, error: 'No streaming sources available.');
    }

    final completer = Completer<({Server? server, StreamResult? result, String? error})>();
    Timer? graceTimer;
    int pending = candidates.length;
    Server? bestServer;
    StreamResult? bestResult;
    int bestScore = -1;
    final errors = <String>[];

    void finish() {
      graceTimer?.cancel();
      if (!completer.isCompleted) {
        completer.complete((
          server: bestServer,
          result: bestResult,
          error: bestResult == null
              ? (errors.isNotEmpty ? errors.join(' | ') : 'No playable stream found for "$title".')
              : null,
        ));
      }
    }

    for (int i = 0; i < candidates.length; i++) {
      final srv = candidates[i];
      final idx = i;
      _api.getSourcesDetailed(srv.id, title: title).then((detailed) {
        pending--;
        final res = detailed.result;
        if (res != null && res.sources.isNotEmpty) {
          final sc = _scoreStreamResult(res, idx);
          if (sc > bestScore) {
            bestScore = sc;
            bestServer = srv;
            bestResult = res;
          }
          if (sc >= 58) {
            finish();
            return;
          }
          graceTimer ??= Timer(const Duration(milliseconds: 700), finish);
        } else if (detailed.error != null && detailed.error!.isNotEmpty) {
          errors.add('${srv.name}: ${detailed.error}');
        }

        if (pending <= 0) {
          finish();
        }
      }).catchError((e) {
        pending--;
        errors.add('${srv.name}: $e');
        if (pending <= 0) finish();
      });
    }

    return completer.future;
  }

  Future<void> _playMedia({Episode? episode, bool createRoom = false}) async {
    final existingPlayback = Provider.of<PlaybackService>(context, listen: false);
    if (existingPlayback.isFloating &&
        existingPlayback.mediaId != null &&
        existingPlayback.mediaId!.isNotEmpty &&
        existingPlayback.mediaId != widget.item.id) {
      final confirmSwitch = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.surfaceBorder),
          ),
          title: const Text('Switch video?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          content: Text(
            'You are currently playing "${existingPlayback.title ?? 'another video'}". Stop it and switch to "${widget.item.title}"?',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep Playing', style: TextStyle(color: Colors.white70)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Switch Video', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (confirmSwitch != true || !mounted) return;
    }

    final isAutoMode = _selectedServer == null || _selectedServer!.id == _autoServer.id;
    setState(() {
      _isLaunchingPlayer = true;
      _launchStatusText = isAutoMode ? 'Finding best source...' : null;
    });

    try {
      if (episode == null && _episodes.isEmpty && (widget.item.type == 'tv' || _isAnime)) {
        final loaded = await _api.getEpisodes(widget.item.id, season: _selectedSeason);
        if (loaded.isNotEmpty) {
          _episodes = loaded;
        }
      }
      final epId = episode?.id ?? (_episodes.isNotEmpty ? _episodes[0].id : widget.item.id);

      List<Server> srvs = _servers;
      if (srvs.isEmpty || (episode != null && !isAutoMode && !_selectedServer!.id.startsWith(epId))) {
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
        if (activeServer != null && episode != null && !activeServer.id.startsWith(epId)) {
          final idx = activeServer.id.indexOf('-srv-');
          if (idx != -1) {
            final suffix = activeServer.id.substring(idx);
            activeServer = srvs.firstWhere(
              (s) => s.id.endsWith(suffix),
              orElse: () => srvs.isNotEmpty ? srvs.first : Server(id: '$epId$suffix', name: activeServer!.name),
            );
          }
        } else if (activeServer == null && srvs.isNotEmpty) {
          activeServer = srvs.first;
        }

        final srvId = activeServer?.id ?? epId;
        final detailed = await _api.getSourcesDetailed(srvId, title: widget.item.title);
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
              nextSrv = srvs.firstWhere((s) => s.id != srvId, orElse: () => srvs.first);
            }
          }
          final reason = resolveError ?? 'No playable stream found for "${widget.item.title}".';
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
      final streamUrl = pickPreferredQualitySource(streamRes.sources, prefQ).url;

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
        final isPartyWatchingThis = partyState != null && partyState.mediaId == widget.item.id;
        final isPartyWatchingOther = partyState != null && partyState.mediaId.isNotEmpty && partyState.mediaId != widget.item.id;

        if (isPartyWatchingThis) {
          final posSeconds = partyState.currentPosition.toInt();
          final mins = posSeconds ~/ 60;
          final secs = posSeconds % 60;
          final timeStr = "$mins:${secs.toString().padLeft(2, '0')}";

          final shouldSync = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: AppColors.surfaceElevated,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.surfaceBorder)),
              title: const Text("Party Watching Live", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              content: Text(
                'Your party is currently watching "${widget.item.title}" at $timeStr. Would you like to synchronize with them, or watch from the beginning independently?',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text("Watch Independently", style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text("Sync with Party", style: TextStyle(fontWeight: FontWeight.bold)),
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
          } else {
            roomCode = null;
            isPartySynced = false;
          }
        } else if (isPartyWatchingOther) {
          final shouldSwitch = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: AppColors.surfaceElevated,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.surfaceBorder)),
              title: const Text("Party Active", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              content: Text(
                'Your party is currently watching "${partyState.title}". Would you like to switch the party to "${widget.item.title}", or watch independently?',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text("Watch Alone", style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text("Switch for Party", style: TextStyle(fontWeight: FontWeight.bold)),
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
            );
          } else {
            roomCode = null;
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
          subtitle: episode != null ? 'S${episode.season}:E${episode.number} - ${episode.title}' : null,
          poster: widget.item.poster,
          streamUrl: streamUrl,
          mediaId: widget.item.id,
          episodeId: epId,
          initialRoomCode: roomCode,
          streamResult: streamRes,
          isPartySynced: isPartySynced,
          initialServerId: srvId,
          initialAudioTrack: _selectedServer != null && _selectedServer!.id.contains('-dub-')
              ? _selectedServer!.name
              : (_isAnime ? '[SUB] Japanese Audio' : 'Original Audio (English)'),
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

  List<Widget> _buildMinimalMetaSegments(MediaItem media, String ratingSrc, String rating) {
    final segments = <Widget>[
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, color: AppColors.ratingAmber, size: 15),
          const SizedBox(width: 4),
          Text(
            '$rating $ratingSrc',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ];

    void addDotText(String value, {Color color = AppColors.textSecondary, FontWeight weight = FontWeight.w500}) {
      segments.add(const Text('·', style: TextStyle(color: Colors.white38, fontSize: 13, fontWeight: FontWeight.bold)));
      segments.add(Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: weight)));
    }

    if (media.year != null && media.year!.isNotEmpty) {
      addDotText(media.year!);
    }
    if (!_isSeries && media.duration != null && media.duration!.isNotEmpty) {
      addDotText(media.duration!);
    } else if (_isSeries && _isAnime) {
      addDotText('${media.seasons?.length ?? 1} Seasons', color: AppColors.accentBright, weight: FontWeight.w600);
    }
    if (media.ageRating != null && media.ageRating!.isNotEmpty) {
      addDotText(media.ageRating!, color: Colors.white70, weight: FontWeight.w700);
    }
    addDotText(media.quality ?? '1080p', color: AppColors.textSecondary, weight: FontWeight.w600);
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

    bool useGlass = false;
    try {
      useGlass = Provider.of<SettingsService>(context).liquidGlass;
    } catch (_) {}

    final cardRadius = isMobile ? 26.0 : 22.0;

    final innerContent = SingleChildScrollView(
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
                        errorBuilder: (_, __, ___) => Container(color: palette.surface),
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
                      colors: [
                        Colors.black.withValues(alpha: 0.28),
                        Colors.transparent,
                        palette.surface.withValues(alpha: 0.88),
                        palette.surface,
                      ],
                      stops: const [0.0, 0.34, 0.80, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                      ),
                      child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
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
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: _buildMinimalMetaSegments(media, ratingSrc, rating),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Action Buttons (Minimalist Solid Pill + Translucent Glass Action)
          Padding(
            padding: EdgeInsets.fromLTRB(contentPadding, 14, contentPadding, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: palette.isDark ? Colors.white : AppColors.accent,
                          foregroundColor: palette.isDark ? Colors.black : Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: _isLaunchingPlayer
                            ? SizedBox(
                                width: 17,
                                height: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: palette.isDark ? AppColors.accent : Colors.white,
                                ),
                              )
                            : const Icon(Icons.play_arrow_rounded, size: 22),
                        label: Text(
                          _launchStatusText ?? 'Play Solo',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: _isLaunchingPlayer ? null : () => _playMedia(createRoom: false),
                      ),
                    ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.textPrimary,
                            backgroundColor: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                            side: BorderSide(color: palette.surfaceBorder, width: 1.0),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.group_add_rounded, color: AppColors.accentBright, size: 18),
                          label: const Text(
                            'Watch Together',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: _isLaunchingPlayer
                              ? null
                              : () {
                                  AuthGuard.runGuarded(
                                    context,
                                    message: 'Sign in to host a synchronized Watch Party with friends.',
                                    onAuthorized: () => _playMedia(createRoom: true),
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
                            final isDone = task?.status == DownloadStatus.completed &&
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
                                    foregroundColor: isDone ? Colors.greenAccent : palette.textPrimary,
                                    backgroundColor: isDone
                                        ? Colors.greenAccent.withValues(alpha: 0.14)
                                        : (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                                    side: BorderSide(
                                      color: isDone
                                          ? Colors.greenAccent.withValues(alpha: 0.5)
                                          : palette.surfaceBorder,
                                    ),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
                                            value: task!.progress > 0.02 ? task.progress : null,
                                            strokeWidth: 2.2,
                                            color: AppColors.accentBright,
                                          ),
                                        )
                                      : Icon(
                                          isDone ? Icons.offline_pin_rounded : Icons.download_rounded,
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
                              child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.accent),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Checking available sources...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: palette.textSecondary, fontSize: 12),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _servers.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (ctx, idx) {
                            final srv = idx == 0 ? _autoServer : _servers[idx - 1];
                            final selected = _selectedServer?.id == srv.id ||
                                (_selectedServer == null && srv.id == _autoServer.id);
                            final rawFlag = (srv.flag ?? '').trim();
                            final asciiCode = rawFlag.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
                            return AnimatedPressable(
                              onTap: () => setState(() => _selectedServer = srv),
                              child: AnimatedContainer(
                                duration: AppMotion.fast,
                                curve: AppMotion.easeOut,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.accent.withValues(alpha: palette.isDark ? 0.55 : 0.88)
                                      : palette.surfaceElevated,
                                  borderRadius: BorderRadius.circular(AppRadii.pill),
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
                                        color: selected ? Colors.white : palette.textSecondary,
                                      ),
                                      const SizedBox(width: 5),
                                    ] else if (asciiCode.isNotEmpty) ...[
                                      Text(
                                        asciiCode,
                                        style: TextStyle(
                                          color: selected ? Colors.white70 : palette.textMuted,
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
                                        color: selected ? Colors.white : palette.textSecondary,
                                        fontSize: 11.5,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                    if (srv.badge != null && srv.badge!.isNotEmpty) ...[
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent.withValues(alpha: 0.20),
                                          borderRadius: BorderRadius.circular(AppRadii.pill),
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

          // Overview & Subtle Tags
          Padding(
            padding: EdgeInsets.symmetric(horizontal: contentPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  media.overview ?? 'No description available for this title.',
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
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(color: palette.surfaceBorder),
                        ),
                        child: Text(
                          genre,
                          style: TextStyle(color: palette.textSecondary, fontSize: 11, fontWeight: FontWeight.w500),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),

                  // TV Series: Season Dropdown + Episode Grid
                  if (_isSeries) ...[
                    Divider(color: palette.surfaceBorder),
                    Padding(
                      padding: EdgeInsets.fromLTRB(contentPadding, 10, contentPadding, 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Episodes',
                            style: TextStyle(color: palette.textPrimary, fontSize: 17, fontWeight: FontWeight.bold),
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
                                      final dlSvc = _tryDownloadService(ctx, listen: false);
                                      if (dlSvc == null) return const SizedBox.shrink();
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: _showBatchSeasonDownloadSheet,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                          decoration: BoxDecoration(
                                            color: AppColors.accent.withValues(alpha: palette.isDark ? 0.35 : 0.14),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: AppColors.accentBright.withValues(alpha: 0.5)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.download_for_offline_rounded,
                                                color: palette.isDark ? Colors.white : AppColors.accent,
                                                size: 15,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                'Season',
                                                style: TextStyle(
                                                  color: palette.isDark ? Colors.white : AppColors.accent,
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
                                // Season Dropdown
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: palette.surfaceElevated,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: palette.surfaceBorder),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<int>(
                                      value: _selectedSeason,
                                      dropdownColor: palette.surfaceElevated,
                                      icon: const Icon(Icons.arrow_drop_down, color: AppColors.accentBright),
                                      style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                                      items: (media.seasons ?? [1]).map((s) {
                                        return DropdownMenuItem<int>(
                                          value: s,
                                          child: Text('Season $s'),
                                        );
                                      }).toList(),
                                      onChanged: (val) {
                                        if (val != null && val != _selectedSeason) {
                                          _loadEpisodes(val);
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Episodes Grid / List
                    Padding(
                      padding: EdgeInsets.fromLTRB(contentPadding, 0, contentPadding, 20),
                      child: _isLoadingEpisodes
                          ? const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: EpisodeListSkeleton(count: 4),
                            )
                          : _episodes.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text('No episodes found for this season.', style: TextStyle(color: palette.textSecondary)),
                                )
                              : ListView.separated(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _episodes.length,
                                  separatorBuilder: (_, __) => Divider(color: palette.surfaceBorder, height: 12),
                                  itemBuilder: (ctx, idx) {
                                    final ep = _episodes[idx];
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => _playMedia(episode: ep, createRoom: false),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              width: 34,
                                              height: 34,
                                              decoration: BoxDecoration(
                                                color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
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
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    ep.title,
                                                    style: TextStyle(
                                                      color: palette.textPrimary,
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  if (ep.overview != null && ep.overview!.isNotEmpty) ...[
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
                                                  final dlSvc = _tryDownloadService(ctx);
                                                  if (dlSvc == null) return const SizedBox.shrink();
                                                  final epTask = dlSvc.findTask(media.id, episodeId: ep.id);
                                                  final epDone = epTask?.status == DownloadStatus.completed &&
                                                      epTask?.localVideoPath != null;
                                                  final epActive = epTask?.isActive ?? false;
                                                  return IconButton(
                                                    visualDensity: VisualDensity.compact,
                                                    tooltip: epDone ? 'Play Offline' : 'Download Episode',
                                                    icon: epActive
                                                        ? SizedBox(
                                                            width: 18,
                                                            height: 18,
                                                            child: CircularProgressIndicator(
                                                              value: epTask!.progress > 0.02 ? epTask.progress : null,
                                                              strokeWidth: 2,
                                                              color: AppColors.accentBright,
                                                            ),
                                                          )
                                                        : Icon(
                                                            epDone ? Icons.offline_pin_rounded : Icons.download_rounded,
                                                            color: epDone ? Colors.greenAccent : palette.iconMuted,
                                                            size: 20,
                                                          ),
                                                    onPressed: () {
                                                      if (epDone) {
                                                        _playOfflineTask(epTask!);
                                                      } else if (!epActive) {
                                                        _showDownloadQualitySheet(episode: ep);
                                                      }
                                                    },
                                                  );
                                                },
                                              ),

                                            IconButton(
                                              icon: const Icon(Icons.play_circle_outline, color: AppColors.accentBright, size: 24),
                                              onPressed: () => _playMedia(episode: ep, createRoom: false),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ],

                  SizedBox(height: isMobile ? MediaQuery.of(context).padding.bottom + 16 : 16),
                ],
              ),
    );

    final Widget modalShell = useGlass
        ? LiquidGlassCard(
            width: 820,
            borderRadius: cardRadius,
            blurSigma: 14.0,
            blurBackdrop: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: isMobile
                    ? MediaQuery.of(context).size.height * 0.92
                    : MediaQuery.of(context).size.height * 0.9,
              ),
              child: innerContent,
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
                  color: Colors.black.withValues(alpha: palette.isDark ? 0.85 : 0.22),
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

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      alignment: isMobile ? Alignment.bottomCenter : Alignment.center,
      insetPadding: isMobile
          ? EdgeInsets.only(top: MediaQuery.of(context).padding.top + 20)
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Center(child: modalShell),
    );
  }
}
