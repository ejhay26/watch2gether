import "dart:io" show Platform;
import "package:flutter/foundation.dart" show kIsWeb;
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:media_kit_video/media_kit_video.dart";
import "package:provider/provider.dart";
import "package:window_manager/window_manager.dart";
import "../constants/theme.dart";
import "../models/settings_model.dart";
import "../services/playback_service.dart";
import "components/floating_mini_player.dart";
import "components/floating_nav_bar.dart";
import "components/liquid_glass.dart";
import "explore/explore_screen.dart";
import "history/history_screen.dart";
import "home_screen.dart";
import "settings/settings_screen.dart";

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell>
    with WindowListener {
  int _currentIndex = 0;
  final Set<int> _visibleTabs = {0};
  final FocusNode _exploreSearchFocus = FocusNode();
  final GlobalKey _tabsHostKey = GlobalKey();
  bool _isExitPromptOpen = false;

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  @override
  void initState() {
    super.initState();
    if (_isDesktop) {
      windowManager.addListener(this);
      windowManager.setPreventClose(true);
    }
  }

  @override
  void dispose() {
    if (_isDesktop) {
      windowManager.removeListener(this);
    }
    _exploreSearchFocus.dispose();
    super.dispose();
  }

  @override
  void onWindowClose() async {
    final shouldQuit = await _confirmExit();
    if (shouldQuit) {
      await windowManager.destroy();
    }
  }

  Future<bool> _confirmExit() async {
    if (_isExitPromptOpen || !mounted) return false;
    _isExitPromptOpen = true;
    final palette = AppColors.of(context);
    final res = await showAppGlassDialog<bool>(
      context: context,
      builder: (ctx) => buildAppAlertDialog(
        context: ctx,
        title: Row(
          children: [
            Icon(
              Icons.exit_to_app_rounded,
              color: palette.accentBright,
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Quit JakiFlix?',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to close the app?',
          style: TextStyle(color: palette.textSecondary, fontSize: 13.5),
        ),
        actions: [
          buildAppDialogAction(
            context: ctx,
            label: 'Stay',
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          buildAppDialogAction(
            context: ctx,
            label: 'Quit',
            isPrimary: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    _isExitPromptOpen = false;
    return res ?? false;
  }

  void _selectTab(int nextIndex) {
    if (_currentIndex == nextIndex) return;
    setState(() {
      _visibleTabs.add(_currentIndex);
      _visibleTabs.add(nextIndex);
      _currentIndex = nextIndex;
    });
  }

  Widget _buildAnimatedTab({required int index, required Widget child}) {
    final isActive = _currentIndex == index;
    final offstage = !isActive && !_visibleTabs.contains(index);
    return Offstage(
      offstage: offstage,
      child: IgnorePointer(
        ignoring: !isActive,
        child: AnimatedOpacity(
          opacity: isActive ? 1.0 : 0.0,
          duration: AppMotion.fast,
          curve: AppMotion.easeOut,
          onEnd: () {
            if (mounted &&
                _currentIndex != index &&
                _visibleTabs.contains(index)) {
              setState(() => _visibleTabs.remove(index));
            }
          },
          child: AnimatedScale(
            scale: isActive ? 1.0 : 0.985,
            duration: AppMotion.fast,
            curve: AppMotion.easeOut,
            child: RepaintBoundary(
              child: TickerMode(enabled: isActive, child: child),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<PlaybackService, bool>(
      selector: (_, p) =>
          p.isInAndroidPip && p.isFloating && p.controller != null,
      builder: (context, inPip, _) {
        if (!kIsWeb && Platform.isAndroid && inPip) {
          final playbackService = Provider.of<PlaybackService>(
            context,
            listen: false,
          );
          final pipPlayer = playbackService.controller!.player;
          return Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: Video(
                    controller: playbackService.controller!,
                    controls: NoVideoControls,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: StreamBuilder<Duration>(
                    stream: pipPlayer.stream.position,
                    initialData: pipPlayer.state.position,
                    builder: (context, posSnap) {
                      final durMs = pipPlayer.state.duration.inMilliseconds;
                      if (durMs <= 0) return const SizedBox.shrink();
                      final posMs = (posSnap.data ?? pipPlayer.state.position)
                          .inMilliseconds;
                      final bufMs = pipPlayer.state.buffer.inMilliseconds;
                      final played = (posMs / durMs).clamp(0.0, 1.0);
                      final buffered = (bufMs / durMs).clamp(0.0, 1.0);
                      return SizedBox(
                        height: 2.5,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.maxWidth;
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                const ColoredBox(color: Color(0x33FFFFFF)),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: SizedBox(
                                    width: w * buffered,
                                    height: 2.5,
                                    child: const ColoredBox(
                                      color: Color(0x55FFFFFF),
                                    ),
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: SizedBox(
                                    width: w * played,
                                    height: 2.5,
                                    child: const ColoredBox(
                                      color: AppColors.accentBright,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }

        final surfaceStyle = resolveAppSurfaceStyle(context);

        final Widget tabsStack = KeyedSubtree(
          key: _tabsHostKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildAnimatedTab(
                index: 0,
                child: HomeScreen(onNavigateHistory: () => _selectTab(2)),
              ),
              _buildAnimatedTab(
                index: 1,
                child: ExploreScreen(searchFocusNode: _exploreSearchFocus),
              ),
              _buildAnimatedTab(
                index: 2,
                child: HistoryScreen(onNavigateHome: () => _selectTab(0)),
              ),
              _buildAnimatedTab(index: 3, child: const SettingsScreen()),
            ],
          ),
        );

        final Widget miniPlayerOverlay = Consumer<PlaybackService>(
          builder: (context, playbackService, _) {
            return FloatingMiniPlayer(playbackService: playbackService);
          },
        );

        final Widget shellBody = surfaceStyle == UiSurfaceStyle.liquidGlass
            ? FloatingNavBar.buildLiquidGlassHost(
                context: context,
                currentIndex: _currentIndex,
                onChanged: _selectTab,
                onReselected: (idx) {
                  if (idx == 1) {
                    _exploreSearchFocus.requestFocus();
                  }
                },
                body: tabsStack,
                chromeChild: Stack(
                  fit: StackFit.expand,
                  children: [miniPlayerOverlay],
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  tabsStack,
                  // Floating Navigation Bottom Bar with optimal bottom offset
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: SafeArea(
                      top: false,
                      child: FloatingNavBar(
                        currentIndex: _currentIndex,
                        onTap: (idx) {
                          if (idx == 1 && _currentIndex == 1) {
                            _exploreSearchFocus.requestFocus();
                          } else {
                            _selectTab(idx);
                          }
                        },
                      ),
                    ),
                  ),
                  // Floating Mini-Player (Persistent across all tabs, floating above nav bar)
                  miniPlayerOverlay,
                ],
              );

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (_currentIndex != 0) {
              _selectTab(0);
              return;
            }
            final quit = await _confirmExit();
            if (quit) {
              await SystemNavigator.pop();
            }
          },
          child: Scaffold(backgroundColor: Colors.transparent, body: shellBody),
        );
      },
    );
  }
}
