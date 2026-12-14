import "dart:io" show Platform;
import "package:flutter/foundation.dart" show kIsWeb;
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:media_kit_video/media_kit_video.dart";
import "package:provider/provider.dart";
import "package:window_manager/window_manager.dart";
import "../constants/theme.dart";
import "../services/playback_service.dart";
import "components/floating_mini_player.dart";
import "components/floating_nav_bar.dart";
import "explore/explore_screen.dart";
import "history/history_screen.dart";
import "home_screen.dart";
import "settings/settings_screen.dart";

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> with WindowListener {
  int _currentIndex = 0;
  final Set<int> _visibleTabs = {0};
  final FocusNode _exploreSearchFocus = FocusNode();
  bool _isExitPromptOpen = false;

  bool get _isDesktop => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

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
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        title: const Row(
          children: [
            Icon(Icons.exit_to_app_rounded, color: AppColors.accent, size: 22),
            SizedBox(width: 10),
            Text('Quit Tomo?', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text(
          'Are you sure you want to close the app?',
          style: TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Stay', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Quit'),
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
            if (mounted && _currentIndex != index && _visibleTabs.contains(index)) {
              setState(() => _visibleTabs.remove(index));
            }
          },
          child: AnimatedScale(
            scale: isActive ? 1.0 : 0.985,
            duration: AppMotion.fast,
            curve: AppMotion.easeOut,
            child: RepaintBoundary(
              child: TickerMode(
                enabled: isActive,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<PlaybackService, ({bool inPip, bool pipExpand})>(
      selector: (_, p) => (
        inPip: p.isInAndroidPip && p.isFloating && p.controller != null,
        pipExpand: p.pipExpandedRequested && p.isFloating,
      ),
      builder: (context, pipState, _) {
        if (!kIsWeb && Platform.isAndroid && pipState.inPip) {
          final playbackService = Provider.of<PlaybackService>(context, listen: false);
          return Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: Video(
                controller: playbackService.controller!,
                controls: NoVideoControls,
              ),
            ),
          );
        }

        if (pipState.pipExpand) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final playbackService = Provider.of<PlaybackService>(context, listen: false);
            if (mounted && playbackService.pipExpandedRequested && playbackService.isFloating) {
              playbackService.clearPipExpandedRequest();
              FloatingMiniPlayer.restoreToPlayer(
                context,
                playbackService,
                startInFullscreen: true,
              );
            }
          });
        }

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
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Primary screen tabs with preserved state and isolated repaint boundaries
                Stack(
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
                    _buildAnimatedTab(
                      index: 3,
                      child: const SettingsScreen(),
                    ),
                  ],
                ),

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

                // Floating Mini-Player (Persistent across all tabs, search, and navigation, floating above nav bar)
                Consumer<PlaybackService>(
                  builder: (context, playbackService, _) {
                    return FloatingMiniPlayer(playbackService: playbackService);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
