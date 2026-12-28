import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' hide SubtitleTrack;
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/media_item.dart';
import '../../models/settings_model.dart';
import '../../services/api_service.dart';
import '../../services/settings_service.dart';
import '../../utils/audio_dsp.dart';
import '../components/app_skeleton.dart';
import '../components/app_toast.dart';
import '../components/audio_equalizer_controls.dart';
import '../components/liquid_glass.dart';
import '../components/subtitle_adjustment_controls.dart';

enum PlayerSettingsTab { quality, audio, subs, servers, speed }

enum _AudioSubpage { menu, tracks, volumeBoost, tone, surround, equalizer }

enum ServerStateStatus { idle, loading, failed, active }

class PlayerSettingsModal extends StatefulWidget {
  final Player player;
  final String title;
  final List<Server> servers;
  final Server? currentServer;
  final List<StreamSource> sources;
  final String currentQuality;
  final String? actualPlayingQuality;
  final List<String> availableSubtitles;
  final String currentSubtitle;
  final List<String> availableAudioTracks;
  final String currentAudioTrack;
  final Map<String, ServerStateStatus> serverStatuses;
  final Set<String> favoriteServers;
  final ValueChanged<Server> onSelectServer;
  final ValueChanged<StreamSource> onSelectQuality;
  final ValueChanged<String> onSelectSubtitle;
  final ValueChanged<String> onSelectAudioTrack;
  final ValueChanged<String> onToggleFavoriteServer;
  final Future<void> Function(String fileName, String content) onUploadSubtitle;
  final Future<void> Function(SubtitleTrack item)? onSelectOnlineSubtitle;
  final ValueChanged<double>? onSelectSpeed;
  final VoidCallback onClose;
  final PlayerSettingsTab initialTab;
  final bool isBottomSheet;
  final bool isDrawer;
  final bool isDockedSidebar;
  final bool isAutoServerMode;
  final String? activeAutoProvider;
  final bool isPlayingOffline;
  final String? offlineDownloadLabel;
  final String? offlineServerId;
  final String? offlineServerName;
  final VoidCallback? onSelectOffline;

  const PlayerSettingsModal({
    super.key,
    required this.player,
    required this.title,
    required this.servers,
    required this.currentServer,
    required this.sources,
    required this.currentQuality,
    this.actualPlayingQuality,
    required this.availableSubtitles,
    required this.currentSubtitle,
    required this.availableAudioTracks,
    required this.currentAudioTrack,
    required this.serverStatuses,
    required this.favoriteServers,
    required this.onSelectServer,
    required this.onSelectQuality,
    required this.onSelectSubtitle,
    required this.onSelectAudioTrack,
    required this.onToggleFavoriteServer,
    required this.onUploadSubtitle,
    this.onSelectOnlineSubtitle,
    this.onSelectSpeed,
    required this.onClose,
    this.initialTab = PlayerSettingsTab.subs,
    this.isBottomSheet = false,
    this.isDrawer = false,
    this.isDockedSidebar = false,
    this.isAutoServerMode = false,
    this.activeAutoProvider,
    this.isPlayingOffline = false,
    this.offlineDownloadLabel,
    this.offlineServerId,
    this.offlineServerName,
    this.onSelectOffline,
  });

  @override
  State<PlayerSettingsModal> createState() => _PlayerSettingsModalState();
}

class _PlayerSettingsModalState extends State<PlayerSettingsModal> {
  late PlayerSettingsTab _activeTab;
  _AudioSubpage _audioSubpage = _AudioSubpage.menu;
  bool _isSearchingOpenSubtitles = false;
  bool _isCustomizingAppearance = false;
  final TextEditingController _subSearchController = TextEditingController();
  List<SubtitleTrack> _openSubResults = [];
  bool _isSearchingSubs = false;
  String _selectedSubLang = 'All';
  String? _downloadingSubUrl;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _subSearchController.text = widget.title;
  }

  @override
  void didUpdateWidget(covariant PlayerSettingsModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab &&
        widget.initialTab != _activeTab) {
      _activeTab = widget.initialTab;
      _audioSubpage = _AudioSubpage.menu;
      _isSearchingOpenSubtitles = false;
      _isCustomizingAppearance = false;
    }
    if (widget.title != oldWidget.title &&
        _subSearchController.text == oldWidget.title) {
      _subSearchController.text = widget.title;
    }
  }

  @override
  void dispose() {
    _subSearchController.dispose();
    super.dispose();
  }

  Future<void> _handleUploadSubtitles() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt'],
      );

      if (files.isNotEmpty) {
        final file = files.first;
        final content = await file.xFile.readAsString();

        if (content.isNotEmpty) {
          await widget.onUploadSubtitle(file.name, content);
          if (mounted) {
            AppToast.show(
              context,
              'Loaded custom subtitle: ${file.name}',
              type: ToastType.success,
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          'Failed to pick subtitle file',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _performOpenSubtitlesSearch() async {
    final query = _subSearchController.text.trim();
    if (query.isEmpty) return;

    setState(() => _isSearchingSubs = true);
    try {
      final results = await ApiService().searchSubtitles(
        query,
        lang: _selectedSubLang == 'All' ? null : _selectedSubLang.toLowerCase(),
      );
      if (mounted) {
        setState(() {
          _openSubResults = results;
          _isSearchingSubs = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isSearchingSubs = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final styleMode = resolveAppSurfaceStyle(context);
    final useLiquidGlass = styleMode == UiSurfaceStyle.liquidGlass;
    final BorderRadius radius = widget.isDockedSidebar
        ? BorderRadius.zero
        : widget.isBottomSheet
        ? const BorderRadius.vertical(top: Radius.circular(24))
        : widget.isDrawer
        ? const BorderRadius.horizontal(left: Radius.circular(20))
        : BorderRadius.circular(20);

    final Widget modalBody = SafeArea(
      top: widget.isDrawer,
      left: false,
      right: widget.isDrawer,
      bottom: widget.isBottomSheet || widget.isDrawer,
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          mainAxisSize: widget.isDrawer ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header (Player Settings • Customize your viewing experience)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.45),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.tune_rounded,
                      color: AppColors.accentBright,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Player Settings',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.2,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Customize your viewing experience',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: widget.onClose,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Tab Bar [Quality] [Audio] [Subs] [Servers] [Speed]
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  _buildTabItem(
                    PlayerSettingsTab.quality,
                    Icons.tv_rounded,
                    'Quality',
                  ),
                  _buildTabItem(
                    PlayerSettingsTab.audio,
                    Icons.graphic_eq_rounded,
                    'Audio',
                  ),
                  _buildTabItem(
                    PlayerSettingsTab.subs,
                    Icons.chat_bubble_outline_rounded,
                    'Subs',
                  ),
                  _buildTabItem(
                    PlayerSettingsTab.servers,
                    Icons.dns_outlined,
                    'Servers',
                  ),
                  _buildTabItem(
                    PlayerSettingsTab.speed,
                    Icons.speed_rounded,
                    'Speed',
                  ),
                ],
              ),
            ),

            // Tab Content Area
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _buildTabContent(),
              ),
            ),
          ],
        ),
      ),
    );

    if ((useLiquidGlass || styleMode == UiSurfaceStyle.frosted) &&
        widget.isBottomSheet) {
      return SizedBox(width: double.infinity, child: modalBody);
    }

    if (widget.isDockedSidebar) {
      return Container(
        width: double.infinity,
        height: double.infinity,
        color: Colors.transparent,
        child: modalBody,
      );
    }

    if (useLiquidGlass) {
      return Theme(
        data: AppTheme.darkTheme(),
        child: LiquidGlassCard(
          width: widget.isDrawer ? double.infinity : 410,
          height: widget.isDrawer ? double.infinity : 540,
          borderRadius: 20,
          blurBackdrop: true,
          child: modalBody,
        ),
      );
    }

    if (styleMode == UiSurfaceStyle.frosted) {
      return ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 22.0, sigmaY: 22.0),
          child: Container(
            width: widget.isDrawer ? double.infinity : 410,
            height: widget.isDrawer ? double.infinity : null,
            constraints: widget.isDrawer
                ? null
                : const BoxConstraints(maxHeight: 560),
            decoration: BoxDecoration(
              color: const Color(0xB3190810),
              borderRadius: radius,
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.52),
                  blurRadius: 28,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: modalBody,
          ),
        ),
      );
    }

    return Container(
      width: (widget.isBottomSheet || widget.isDrawer) ? double.infinity : 410,
      height: widget.isDrawer ? double.infinity : null,
      constraints: (widget.isBottomSheet || widget.isDrawer)
          ? null
          : const BoxConstraints(maxHeight: 560),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(
          alpha: widget.isDrawer ? 0.94 : 0.98,
        ),
        borderRadius: radius,
        border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.7),
            blurRadius: 32,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: modalBody,
    );
  }

  Widget _buildTabItem(PlayerSettingsTab tab, IconData icon, String label) {
    final isSelected = _activeTab == tab;
    return Expanded(
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            _activeTab = tab;
            _audioSubpage = _AudioSubpage.menu;
            _isSearchingOpenSubtitles = false;
            _isCustomizingAppearance = false;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected ? AppColors.accent : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: isSelected ? AppColors.accentBright : Colors.white60,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white60,
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabContent() {
    switch (_activeTab) {
      case PlayerSettingsTab.quality:
        return _buildQualityTab();
      case PlayerSettingsTab.audio:
        return _buildAudioTab(context);
      case PlayerSettingsTab.subs:
        if (_isSearchingOpenSubtitles) {
          return _buildOpenSubtitlesSearchView();
        }
        if (_isCustomizingAppearance) {
          return _buildSubtitleAppearanceView();
        }
        return _buildSubsTab();
      case PlayerSettingsTab.servers:
        return _buildServersTab();
      case PlayerSettingsTab.speed:
        return _buildSpeedTab();
    }
  }

  String _toneSummary(SettingsService s) {
    final active = <String>[];
    if (s.bassGainDb.abs() >= 0.1)
      active.add(
        'B ${s.bassGainDb >= 0 ? "+" : ""}${s.bassGainDb.toStringAsFixed(0)}',
      );
    if (s.midGainDb.abs() >= 0.1)
      active.add(
        'M ${s.midGainDb >= 0 ? "+" : ""}${s.midGainDb.toStringAsFixed(0)}',
      );
    if (s.trebleGainDb.abs() >= 0.1)
      active.add(
        'T ${s.trebleGainDb >= 0 ? "+" : ""}${s.trebleGainDb.toStringAsFixed(0)}',
      );
    return active.isEmpty ? 'Flat' : active.join(' • ');
  }

  Widget _buildAudioTab(BuildContext context) {
    final settings = Provider.of<SettingsService>(context);
    final bool isMenu = _audioSubpage == _AudioSubpage.menu;

    return Theme(
      data: AppTheme.darkTheme(),
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: AppMotion.easeOut,
          switchOutCurve: AppMotion.easeInOut,
          transitionBuilder: (child, animation) {
            final isMenuChild =
                child.key == const ValueKey<_AudioSubpage>(_AudioSubpage.menu);
            final beginOffset = isMenuChild
                ? const Offset(-0.24, 0.0)
                : const Offset(1.0, 0.0);
            return SlideTransition(
              position: Tween<Offset>(
                begin: beginOffset,
                end: Offset.zero,
              ).animate(animation),
              child: FadeTransition(
                opacity: Tween<double>(
                  begin: 0.45,
                  end: 1.0,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: isMenu
              ? _buildAudioMenuList(settings)
              : _buildAudioSubpageView(_audioSubpage),
        ),
      ),
    );
  }

  Widget _buildAudioMenuList(SettingsService settings) {
    final surroundLabel = AudioDsp.surroundModes
        .firstWhere(
          (m) => m.id == settings.surroundMode,
          orElse: () => AudioDsp.surroundModes.first,
        )
        .label;

    final items =
        <({_AudioSubpage page, IconData icon, String title, String value})>[
          (
            page: _AudioSubpage.tracks,
            icon: Icons.audiotrack_rounded,
            title: 'Audio Track & Language',
            value: widget.currentAudioTrack.isNotEmpty
                ? widget.currentAudioTrack
                : 'Default',
          ),
          (
            page: _AudioSubpage.volumeBoost,
            icon: Icons.volume_up_rounded,
            title: 'Volume Boost',
            value: '${settings.volumeBoostPercent}%',
          ),
          (
            page: _AudioSubpage.tone,
            icon: Icons.tune_rounded,
            title: 'Bass, Mid & Treble',
            value: _toneSummary(settings),
          ),
          (
            page: _AudioSubpage.surround,
            icon: Icons.surround_sound_rounded,
            title: 'Surround Virtualizer',
            value: surroundLabel,
          ),
          (
            page: _AudioSubpage.equalizer,
            icon: Icons.graphic_eq_rounded,
            title: 'Sound Equalizer',
            value: settings.eqEnabled
                ? '${settings.eqBandCount}-Band • ${settings.eqPreset}'
                : 'Off',
          ),
        ];

    return ListView(
      key: const ValueKey<_AudioSubpage>(_AudioSubpage.menu),
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Column(
            children: [
              for (int i = 0; i < items.length; i++) ...[
                InkWell(
                  borderRadius: BorderRadius.vertical(
                    top: i == 0 ? const Radius.circular(14) : Radius.zero,
                    bottom: i == items.length - 1
                        ? const Radius.circular(14)
                        : Radius.zero,
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _audioSubpage = items[i].page);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.accentBright.withValues(
                              alpha: 0.16,
                            ),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            items[i].icon,
                            color: AppColors.accentBright,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            items[i].title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 118),
                          child: Text(
                            items[i].value,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white54,
                          size: 19,
                        ),
                      ],
                    ),
                  ),
                ),
                if (i < items.length - 1)
                  Divider(
                    color: Colors.white.withValues(alpha: 0.08),
                    height: 1,
                    indent: 58,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAudioSubpageView(_AudioSubpage subpage) {
    final String subTitle = switch (subpage) {
      _AudioSubpage.tracks => 'Audio Track & Language',
      _AudioSubpage.volumeBoost => 'Volume Boost',
      _AudioSubpage.tone => 'Bass, Mid & Treble',
      _AudioSubpage.surround => 'Surround Virtualizer',
      _AudioSubpage.equalizer => 'Sound Equalizer',
      _AudioSubpage.menu => 'Audio',
    };

    final Widget content = switch (subpage) {
      _AudioSubpage.tracks => _buildAudioTrackSelectorSection(),
      _AudioSubpage.volumeBoost => const AudioEqualizerControls(
        compact: true,
        section: AudioDspSection.volumeBoost,
      ),
      _AudioSubpage.tone => const AudioEqualizerControls(
        compact: true,
        section: AudioDspSection.tone,
      ),
      _AudioSubpage.surround => const AudioEqualizerControls(
        compact: true,
        section: AudioDspSection.surround,
      ),
      _AudioSubpage.equalizer => const AudioEqualizerControls(
        compact: true,
        section: AudioDspSection.equalizer,
      ),
      _AudioSubpage.menu => const SizedBox.shrink(),
    };

    return Column(
      key: ValueKey<_AudioSubpage>(subpage),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 14, 6),
          child: Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _audioSubpage = _AudioSubpage.menu);
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.accentBright,
                        size: 22,
                      ),
                      Text(
                        'Audio',
                        style: TextStyle(
                          color: AppColors.accentBright,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  subTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ),
        Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: content,
          ),
        ),
      ],
    );
  }

  Widget _buildAudioTrackSelectorSection() {
    final tracks = widget.availableAudioTracks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.accentBright.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.audiotrack_rounded,
                color: AppColors.accentBright,
                size: 19,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Audio Track & Language',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    tracks.isEmpty
                        ? 'Single default stream audio'
                        : '${tracks.length} audio options available',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (tracks.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white10),
            ),
            child: const Text(
              'Default Stream Audio',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          )
        else
          ...tracks.map((track) {
            final isSelected = track == widget.currentAudioTrack;
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accent.withValues(alpha: 0.28)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? AppColors.accentBright : Colors.white10,
                  width: isSelected ? 1.4 : 1.0,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -2),
                  title: Text(
                    track,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                  trailing: isSelected
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppColors.accentBright,
                          size: 18,
                        )
                      : null,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onSelectAudioTrack(track);
                  },
                ),
              ),
            );
          }),
      ],
    );
  }

  // --- Quality Tab ---
  Widget _buildQualityTab() {
    final sources = widget.sources;
    final actualQ = widget.actualPlayingQuality?.trim();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (actualQ != null && actualQ.isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.24),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.accentBright.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.high_quality_rounded,
                  color: AppColors.accentBright,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Active Stream: $actualQ',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (sources.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              actualQ != null && actualQ.isNotEmpty
                  ? 'Auto ($actualQ)'
                  : 'Auto (Adaptive bitrate stream)',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          )
        else
          ...sources.map((src) {
            final isSelected =
                src.quality == widget.currentQuality ||
                (sources.length == 1 && widget.currentQuality.isNotEmpty);
            final lower = src.quality.toLowerCase();
            final String displayLabel =
                (isSelected &&
                    lower.startsWith('auto') &&
                    actualQ != null &&
                    actualQ.isNotEmpty)
                ? 'Auto ($actualQ)'
                : src.quality;
            final String? badge =
                lower.contains('480') ||
                    lower.contains('360') ||
                    lower.contains('low')
                ? 'Data Saver'
                : (lower.startsWith('auto')
                      ? 'Adaptive'
                      : (lower.contains('2160') || lower.contains('4k')
                            ? '4K'
                            : null));
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accent.withValues(alpha: 0.25)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? AppColors.accentBright : Colors.white10,
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  dense: true,
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          displayLabel,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: const TextStyle(
                              color: AppColors.accentBright,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  trailing: isSelected
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppColors.accentBright,
                          size: 18,
                        )
                      : null,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onSelectQuality(src);
                  },
                ),
              ),
            );
          }),
      ],
    );
  }

  // --- Subs Tab (Matching Screenshot 1) ---
  Widget _buildSubsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Active Subtitle Option (e.g. Off [NO SUBTITLES])
        ...widget.availableSubtitles.map((sub) {
          final isSelected = sub == widget.currentSubtitle;
          final isOff = sub.toLowerCase() == 'off';
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.accent.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? AppColors.accent : Colors.white10,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 2,
              ),
              title: Text(
                sub,
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white70,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              trailing: isOff
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'NO SUBTITLES',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                        ),
                      ),
                    )
                  : (isSelected
                        ? const Icon(
                            Icons.check_rounded,
                            color: AppColors.accentBright,
                            size: 18,
                          )
                        : null),
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onSelectSubtitle(sub);
              },
            ),
          );
        }),

        const SizedBox(height: 6),

        // Upload Subtitles Button
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _handleUploadSubtitles,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: const Row(
              children: [
                Icon(
                  Icons.file_upload_outlined,
                  color: Colors.white70,
                  size: 20,
                ),
                SizedBox(width: 12),
                Text(
                  'Upload subtitles',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Search OpenSubtitles >
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white10),
          ),
          child: ListTile(
            dense: true,
            leading: const Icon(
              Icons.search_rounded,
              color: Colors.white70,
              size: 18,
            ),
            title: const Text(
              'Search OpenSubtitles',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: Colors.white54,
              size: 20,
            ),
            onTap: () {
              setState(() {
                _isSearchingOpenSubtitles = true;
                _performOpenSubtitlesSearch();
              });
            },
          ),
        ),

        const SizedBox(height: 8),

        // Customize appearance >
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white10),
          ),
          child: ListTile(
            dense: true,
            leading: const Icon(
              Icons.tune_rounded,
              color: Colors.white70,
              size: 18,
            ),
            title: const Text(
              'Customize appearance',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: Colors.white54,
              size: 20,
            ),
            onTap: () {
              setState(() => _isCustomizingAppearance = true);
            },
          ),
        ),
      ],
    );
  }

  // --- Subtitle Search Online View ---
  Widget _buildOpenSubtitlesSearchView() {
    return Column(
      children: [
        // Sub-header with back button
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white70,
                  size: 20,
                ),
                onPressed: () =>
                    setState(() => _isSearchingOpenSubtitles = false),
              ),
              const Expanded(
                child: Text(
                  'Search OpenSubtitles',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _subSearchController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              hintText: 'Search title...',
              hintStyle: const TextStyle(color: Colors.white38),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                icon: const Icon(
                  Icons.search_rounded,
                  color: AppColors.accent,
                  size: 18,
                ),
                onPressed: _performOpenSubtitlesSearch,
              ),
            ),
            onSubmitted: (_) => _performOpenSubtitlesSearch(),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _isSearchingSubs
              ? const SubtitleListSkeleton(count: 5)
              : _openSubResults.isEmpty
              ? const Center(
                  child: Text(
                    'No subtitles found on OpenSubtitles.',
                    style: TextStyle(color: Colors.white38, fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _openSubResults.length,
                  itemBuilder: (ctx, idx) {
                    final item = _openSubResults[idx];
                    final isDownloading = _downloadingSubUrl == item.url;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.subtitles_rounded,
                          color: AppColors.accent,
                          size: 18,
                        ),
                        title: Text(
                          item.lang,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          item.url.contains('proxy')
                              ? 'Verified OpenSubtitles v3'
                              : item.url,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 11,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: isDownloading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.accent,
                                ),
                              )
                            : const Icon(
                                Icons.download_rounded,
                                color: Colors.white60,
                                size: 18,
                              ),
                        onTap: isDownloading
                            ? null
                            : () async {
                                setState(() => _downloadingSubUrl = item.url);
                                try {
                                  if (widget.onSelectOnlineSubtitle != null) {
                                    await widget.onSelectOnlineSubtitle!(item);
                                  } else {
                                    widget.onSelectSubtitle(item.lang);
                                  }
                                  if (mounted) {
                                    setState(() {
                                      _downloadingSubUrl = null;
                                      _isSearchingOpenSubtitles = false;
                                    });
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => _downloadingSubUrl = null);
                                    AppToast.show(
                                      context,
                                      'Failed to download subtitle: $e',
                                      type: ToastType.error,
                                    );
                                  }
                                }
                              },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // --- Subtitle Appearance Customize View ---
  Widget _buildSubtitleAppearanceView() {
    final settings = Provider.of<SettingsService>(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white70,
                  size: 20,
                ),
                onPressed: () =>
                    setState(() => _isCustomizingAppearance = false),
              ),
              const Expanded(
                child: Text(
                  'Customize Appearance',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SubtitleAdjustmentControls(
                settings: settings,
                accentColor: AppColors.accentBright,
                showPreview: true,
                forceDark: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- Servers Tab (Matching Screenshot 2) ---
  Widget _buildServersTab() {
    final servers = widget.servers;
    final hasOfflineCard = widget.onSelectOffline != null;
    final showAutoBanner = widget.isAutoServerMode && !widget.isPlayingOffline;
    final activeAutoName =
        (widget.activeAutoProvider != null &&
            widget.activeAutoProvider!.trim().isNotEmpty)
        ? widget.activeAutoProvider!.trim()
        : widget.currentServer?.name;

    if (servers.isEmpty && !hasOfflineCard) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No online servers available right now.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ),
      );
    }

    final headerOffset = (hasOfflineCard ? 1 : 0) + (showAutoBanner ? 1 : 0);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: servers.length + headerOffset,
      itemBuilder: (ctx, idx) {
        int cursor = 0;
        if (hasOfflineCard && idx == cursor) {
          final isSelected = widget.isPlayingOffline;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? Colors.greenAccent.withValues(alpha: 0.14)
                  : AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected
                    ? Colors.greenAccent.withValues(alpha: 0.65)
                    : Colors.white.withValues(alpha: 0.08),
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 3,
              ),
              leading: Container(
                width: 36,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.greenAccent.withValues(
                    alpha: isSelected ? 0.24 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: Colors.greenAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: const Icon(
                  Icons.offline_pin_rounded,
                  color: Colors.greenAccent,
                  size: 16,
                ),
              ),
              title: Text(
                'Offline Download',
                style: TextStyle(
                  color: isSelected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.92),
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              subtitle: Text(
                widget.offlineDownloadLabel ?? 'Saved on this device',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 12,
                ),
              ),
              trailing: isSelected
                  ? const Icon(
                      Icons.check_circle_rounded,
                      color: Colors.greenAccent,
                      size: 19,
                    )
                  : const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white54,
                      size: 20,
                    ),
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onSelectOffline?.call();
              },
            ),
          );
        }
        if (hasOfflineCard) cursor++;

        if (showAutoBanner && idx == cursor) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.24),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.accentBright.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.bolt_rounded,
                  color: AppColors.accentBright,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    activeAutoName != null && activeAutoName.isNotEmpty
                        ? 'Auto Source Active: $activeAutoName'
                        : 'Auto Source Selecting Best Mirror...',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        final srv = servers[idx - headerOffset];
        final isSelected =
            !widget.isPlayingOffline && widget.currentServer?.id == srv.id;
        final status =
            widget.serverStatuses[srv.id] ??
            (isSelected ? ServerStateStatus.active : ServerStateStatus.idle);
        final isFav = widget.favoriteServers.contains(srv.id);
        final isDownloadedHere =
            (widget.offlineServerId != null &&
                widget.offlineServerId!.isNotEmpty &&
                widget.offlineServerId == srv.id) ||
            (widget.offlineServerName != null &&
                widget.offlineServerName!.trim().isNotEmpty &&
                srv.name.toLowerCase().contains(
                  widget.offlineServerName!.trim().toLowerCase(),
                ));

        final rawFlag = (srv.flag ?? 'HD').trim();
        final asciiCode = rawFlag
            .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
            .trim();
        final codeBadge = asciiCode.isNotEmpty ? asciiCode : 'HD';
        final audioDesc = srv.audio ?? 'Original audio';

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.accent.withValues(alpha: 0.16)
                : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? AppColors.accent
                  : Colors.white.withValues(alpha: 0.08),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 3,
            ),
            leading: Container(
              width: 36,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accent.withValues(alpha: 0.24)
                    : Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: isSelected
                      ? AppColors.accent.withValues(alpha: 0.5)
                      : Colors.white12,
                ),
              ),
              child: Text(
                codeBadge,
                style: TextStyle(
                  color: isSelected ? Colors.white : AppColors.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    srv.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.9),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (isDownloadedHere) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.greenAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: Colors.greenAccent.withValues(alpha: 0.45),
                        width: 0.8,
                      ),
                    ),
                    child: const Text(
                      'Offline',
                      style: TextStyle(
                        color: Colors.greenAccent,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              audioDesc,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.45),
                fontSize: 12,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (status == ServerStateStatus.loading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  )
                else if (status == ServerStateStatus.failed)
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFF05252),
                    size: 18,
                  ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onToggleFavoriteServer(srv.id);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      isFav
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: isFav ? const Color(0xFFF05252) : Colors.white38,
                      size: 18,
                    ),
                  ),
                ),
              ],
            ),
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onSelectServer(srv);
            },
          ),
        );
      },
    );
  }

  // --- Speed & Audio Output Tab ---
  Widget _buildSpeedTab() {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    final currentRate = widget.player.state.rate;
    final audioDevices = widget.player.state.audioDevices;
    final currentDevice = widget.player.state.audioDevice;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Playback Speed',
          style: TextStyle(
            color: Colors.white54,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        ...speeds.map((speed) {
          final isSelected = (currentRate - speed).abs() < 0.05;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.accent.withValues(alpha: 0.15)
                  : Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected ? AppColors.accent : Colors.white10,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: ListTile(
              dense: true,
              title: Text(
                speed == 1.0 ? '1.0x (Normal)' : '${speed}x',
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white70,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  fontSize: 13.5,
                ),
              ),
              trailing: isSelected
                  ? const Icon(
                      Icons.check_rounded,
                      color: AppColors.accent,
                      size: 18,
                    )
                  : null,
              onTap: () {
                HapticFeedback.selectionClick();
                if (widget.onSelectSpeed != null) {
                  widget.onSelectSpeed!(speed);
                } else {
                  widget.player.setRate(speed);
                }
                setState(() {});
              },
            ),
          );
        }),
        const SizedBox(height: 12),
        Consumer<SettingsService>(
          builder: (_, settingsSvc, __) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.flare_rounded,
                  color: AppColors.accentBright,
                  size: 18,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ambient Mode',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Soft color glow behind non-fullscreen video',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                CupertinoSwitch(
                  value: settingsSvc.ambientMode,
                  activeTrackColor: AppColors.accentBright,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    settingsSvc.setAmbientMode(v);
                  },
                ),
              ],
            ),
          ),
        ),
        if (audioDevices.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Audio Output Device',
            style: TextStyle(
              color: Colors.white54,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          ...audioDevices.map((dev) {
            final isSelected = currentDevice.name == dev.name;
            final label = dev.description.isNotEmpty
                ? dev.description
                : dev.name;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accent.withValues(alpha: 0.15)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? AppColors.accent : Colors.white10,
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: ListTile(
                dense: true,
                leading: Icon(
                  Icons.speaker_rounded,
                  color: isSelected ? AppColors.accent : Colors.white54,
                  size: 18,
                ),
                title: Text(
                  label,
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.white70,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                    fontSize: 13,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: isSelected
                    ? const Icon(
                        Icons.check_rounded,
                        color: AppColors.accentBright,
                        size: 18,
                      )
                    : null,
                onTap: () async {
                  HapticFeedback.selectionClick();
                  await widget.player.setAudioDevice(dev);
                  if (mounted) {
                    setState(() {});
                    AppToast.show(
                      context,
                      'Audio output: $label',
                      type: ToastType.success,
                    );
                  }
                },
              ),
            );
          }),
        ],
      ],
    );
  }
}
