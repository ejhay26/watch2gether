import 'dart:io' show Platform;
import 'package:animated_theme_switcher/animated_theme_switcher.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import '../../services/api_service.dart';
import '../../utils/audio_dsp.dart';
import '../../services/app_update_service.dart';
import '../../services/auth_service.dart';
import '../../services/local_store_service.dart';
import '../../services/p2p_mesh_service.dart';
import '../../services/playback_service.dart';
import '../../services/settings_service.dart';
import '../components/app_toast.dart';
import '../components/apple_controls.dart';
import '../components/in_app_update_dialog.dart';
import '../components/liquid_glass.dart';
import 'playback_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ScrollController _scrollController = ScrollController();
  String _appVersion = AppUpdateService.currentVersion;
  String _buildNumber = '${AppUpdateService.currentBuildNumber}';
  String? _pingResult;
  bool _isTestingPing = false;
  bool _isUpdatingSources = false;
  bool _isCheckingAppUpdate = false;
  String _sourceVersion = AppUpdateService.currentVersion;
  String _sourceStatusLabel = 'Auto-patches mirrors without restarting';

  String _getPlatformLabel() {
    if (kIsWeb) return 'Web Client';
    if (Platform.isWindows) return 'Windows Desktop';
    if (Platform.isMacOS) return 'macOS Desktop';
    if (Platform.isLinux) return 'Linux Desktop';
    if (Platform.isAndroid) return 'Android Mobile';
    if (Platform.isIOS) return 'iOS Mobile';
    return 'Desktop Client';
  }

  @override
  void initState() {
    super.initState();
    _loadAppInfo();
    _initCompanionStatus();
    P2PMeshService().detectLocalIp();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initCompanionStatus() async {
    await ApiService().autoDetectBaseUrl();
    if (!mounted) return;
    final effectiveBackendUrl = ApiService().baseUrl.isNotEmpty
        ? ApiService().baseUrl
        : LocalStoreService().companionBackendUrl;
    await _testCompanionPing(effectiveBackendUrl);
  }

  Future<void> _loadAppInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() {
          _appVersion = info.version;
          _buildNumber = info.buildNumber;
        });
      }
    } catch (_) {}
    try {
      final cfg = await ApiService().getSourceConfig();
      if (mounted && cfg != null && cfg['version'] != null) {
        setState(() {
          _sourceVersion = cfg['version'].toString();
        });
      }
    } catch (_) {}
  }

  Future<void> _testCompanionPing(String url) async {
    setState(() {
      _isTestingPing = true;
      _pingResult = null;
    });

    final stopwatch = Stopwatch()..start();
    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4),
      ));
      final cleanUrl = url.replaceAll(RegExp(r'/+$'), '');
      final res = await dio.get('$cleanUrl/api/v1/health');
      stopwatch.stop();
      if (res.statusCode == 200) {
        setState(() {
          _pingResult = 'Online (${stopwatch.elapsedMilliseconds}ms)';
          _isTestingPing = false;
        });
      } else {
        setState(() {
          _pingResult = 'HTTP ${res.statusCode}';
          _isTestingPing = false;
        });
      }
    } catch (e) {
      stopwatch.stop();
      setState(() {
        _pingResult = 'Offline (Check IP/Server)';
        _isTestingPing = false;
      });
    }
  }

  void _showEditUsernameDialog(String currentName) {
    final controller = TextEditingController(text: currentName);
    final palette = AppColors.of(context);
    showAppGlassDialog(
      context: context,
      builder: (ctx) => buildAppAlertDialog(
        context: ctx,
        title: Text('Edit Group Display Name', style: TextStyle(color: palette.textPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This name is visible to members in Watch Parties and Groups.',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              autofocus: true,
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(
                hintText: 'Enter display name',
                hintStyle: TextStyle(color: palette.textMuted),
              ),
            ),
          ],
        ),
        actions: [
          buildAppDialogAction(
            context: ctx,
            label: 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          buildAppDialogAction(
            context: ctx,
            label: 'Save',
            isPrimary: true,
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                await Provider.of<AuthService>(context, listen: false).updateUsername(newName);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (!mounted) return;
                AppToast.show(context, 'Display name updated to "$newName"');
              }
            },
          ),
        ],
      ),
    );
  }

  void _showEditBackendDialog(String currentUrl) {
    final controller = TextEditingController(text: currentUrl);
    final palette = AppColors.of(context);
    showAppGlassDialog(
      context: context,
      builder: (ctx) => buildAppAlertDialog(
        context: ctx,
        title: Text('Companion Backend URL', style: TextStyle(color: palette.textPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your Go companion server runs locally or on your home PC on port 8080.',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Text(
              'Windows Desktop: http://127.0.0.1:8080\nAndroid on Wi-Fi: http://<PC-LAN-IP>:8080\nAndroid Emulator: http://10.0.2.2:8080',
              style: TextStyle(color: palette.textMuted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              style: TextStyle(color: palette.textPrimary, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: 'http://127.0.0.1:8080',
                hintStyle: TextStyle(color: palette.textMuted),
              ),
            ),
          ],
        ),
        actions: [
          buildAppDialogAction(
            context: ctx,
            label: 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          buildAppDialogAction(
            context: ctx,
            label: 'Apply',
            isPrimary: true,
            onPressed: () async {
              final newUrl = controller.text.trim();
              if (newUrl.isNotEmpty) {
                await LocalStoreService().updateCompanionBackendUrl(newUrl);
                ApiService().updateBaseUrl(newUrl);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (!mounted) return;
                AppToast.show(context, 'Backend URL set to $newUrl');
                _testCompanionPing(newUrl);
              }
            },
          ),
        ],
      ),
    );
  }

  void _showCreateCircleDialog() {
    final controller = TextEditingController(text: 'My Watch Circle');
    final palette = AppColors.of(context);
    showAppGlassDialog(
      context: context,
      builder: (ctx) => buildAppAlertDialog(
        context: ctx,
        title: Text('Create Persistent Circle', style: TextStyle(color: palette.textPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A Circle groups your devices or close friends so you can connect anytime without server accounts.',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              style: TextStyle(color: palette.textPrimary),
              decoration: const InputDecoration(
                hintText: 'Circle Name (e.g. Living Room & Mobile)',
              ),
            ),
          ],
        ),
        actions: [
          buildAppDialogAction(
            context: ctx,
            label: 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          buildAppDialogAction(
            context: ctx,
            label: 'Create',
            isPrimary: true,
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                final group = await LocalStoreService().createPersistentGroup(name);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (!mounted) return;
                AppToast.show(context, 'Circle created: ${group.groupId}', type: ToastType.success);
                Clipboard.setData(ClipboardData(text: group.groupId));
              }
            },
          ),
        ],
      ),
    );
  }

  void _showJoinCircleDialog() {
    final controller = TextEditingController();
    final palette = AppColors.of(context);
    showAppGlassDialog(
      context: context,
      builder: (ctx) => buildAppAlertDialog(
        context: ctx,
        title: Text('Join Circle with Code', style: TextStyle(color: palette.textPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the Circle Code shared from your other device or friend.',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              textCapitalization: TextCapitalization.characters,
              style: TextStyle(color: palette.accentBright, fontWeight: FontWeight.bold, letterSpacing: 2),
              decoration: const InputDecoration(
                hintText: 'GRP-XXXXXX',
              ),
            ),
          ],
        ),
        actions: [
          buildAppDialogAction(
            context: ctx,
            label: 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          buildAppDialogAction(
            context: ctx,
            label: 'Join',
            isPrimary: true,
            onPressed: () async {
              final code = controller.text.trim().toUpperCase();
              if (code.isNotEmpty) {
                await LocalStoreService().joinPersistentGroup(code);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (!mounted) return;
                AppToast.show(context, 'Joined Circle $code', type: ToastType.success);
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsService>(context);
    final auth = Provider.of<AuthService>(context);
    final localStore = Provider.of<LocalStoreService>(context);
    final mesh = Provider.of<P2PMeshService>(context);
    final isDesktop = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final mq = MediaQuery.of(context);
    final palette = AppColors.of(context);
    final screenWidth = mq.size.width;
    final topPad = mq.padding.top;
    final isMobile = screenWidth < 650 || (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

    final peerId = localStore.peerId.isNotEmpty ? localStore.peerId : (auth.userId ?? 'GRP-LOCAL');
    final username = localStore.username.isNotEmpty ? localStore.username : (auth.username ?? 'Viewer');

    final headerRow = SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Padding(
            padding: EdgeInsets.fromLTRB(isMobile ? 16 : 24, 10, isMobile ? 16 : 24, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.accentBright.withValues(alpha: 0.35)),
                  ),
                  child: Icon(Icons.tune_rounded, color: palette.accentBright, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Settings',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.2,
                          shadows: palette.isDark ? AppColors.frostedTextShadows : null,
                        ),
                      ),
                      Text(
                        'Watch Groups & Local Preferences',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                          shadows: palette.isDark ? AppColors.frostedTextShadows : null,
                        ),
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
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 740),
                    child: ListView(
                      key: const PageStorageKey('settings_list_scroll'),
                      controller: _scrollController,
                      padding: EdgeInsets.fromLTRB(
                        isMobile ? 16 : 24,
                        topPad + 92,
                        isMobile ? 16 : 24,
                        isDesktop ? 88 : 96,
                      ),
              children: [

                // 1. Peer Identity & Local Sovereignty Card
                AppleGroupedContainer(
                  borderRadius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              username.isNotEmpty ? username.substring(0, 1).toUpperCase() : 'P',
                              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        username,
                                        style: TextStyle(color: palette.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => _showEditUsernameDialog(username),
                                      child: Padding(
                                        padding: const EdgeInsets.all(3),
                                        child: Icon(Icons.edit_rounded, color: palette.accentBright, size: 16),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: palette.surfaceBorder),
                                        ),
                                        child: Text(
                                          peerId,
                                          style: TextStyle(color: palette.textSecondary, fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w600),
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 1,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: peerId));
                                        AppToast.show(context, 'Group ID copied to clipboard');
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(3),
                                        child: Icon(Icons.copy_rounded, color: palette.iconMuted, size: 14),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: palette.accentBright.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: palette.accentBright.withValues(alpha: 0.35)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.shield_rounded, color: palette.accentBright, size: 14),
                                const SizedBox(width: 4),
                                Text(
                                  'Local-First',
                                  style: TextStyle(color: palette.accentBright, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Divider(color: palette.divider, height: 1),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, color: palette.textSecondary, size: 14),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Identity, watch progress, and favorites are 100% private and stored locally on this ${localStore.deviceType}.',
                              style: TextStyle(color: palette.textSecondary, fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 2. Section: Watch Groups & Local Sync
                _buildSectionHeader('Watch Groups & Local Sync'),
                const SizedBox(height: 10),
                AppleGroupedContainer(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      // Companion Go Backend URL
                      Builder(
                        builder: (context) {
                          final effectiveBackendUrl = ApiService().baseUrl.isNotEmpty
                              ? ApiService().baseUrl
                              : localStore.companionBackendUrl;
                          return ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: palette.accentBright.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(Icons.dns_rounded, color: palette.accentBright, size: 20),
                            ),
                            title: Text('Companion Scraper Backend', style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              '$effectiveBackendUrl ${(_pingResult != null ? "• $_pingResult" : "")}',
                              style: TextStyle(
                                color: _pingResult != null && _pingResult!.startsWith('Online') ? palette.accentBright : palette.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: _isTestingPing
                                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent))
                                      : Icon(Icons.network_ping_rounded, color: palette.iconMuted, size: 20),
                                  tooltip: 'Ping Backend',
                                  onPressed: _isTestingPing ? null : () => _testCompanionPing(effectiveBackendUrl),
                                ),
                                IconButton(
                                  icon: Icon(Icons.settings_suggest_rounded, color: palette.accentBright, size: 20),
                                  tooltip: 'Edit Server URL',
                                  onPressed: () => _showEditBackendDialog(effectiveBackendUrl),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),

                      // Direct LAN P2P Host Address
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: palette.accentBright.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.hub_rounded, color: palette.accentBright, size: 20),
                        ),
                        title: Text('Direct LAN Host IP', style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          mesh.localIpAddress != null
                              ? '${mesh.localIpAddress}:${localStore.meshDirectPort} (Group Code: ${P2PMeshService.encodeIpToCode(mesh.localIpAddress!)})'
                              : 'Detecting local Wi-Fi interface...',
                          style: TextStyle(color: palette.textSecondary, fontSize: 12),
                        ),
                        trailing: IconButton(
                          icon: Icon(Icons.refresh_rounded, color: palette.iconMuted, size: 20),
                          tooltip: 'Detect IP',
                          onPressed: () async {
                            final ip = await mesh.detectLocalIp();
                            if (!mounted) return;
                            if (ip != null) {
                              AppToast.show(context, 'Local IP: $ip (Group Code: ${P2PMeshService.encodeIpToCode(ip)})');
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 3. Section: Persistent Circles (Linked Devices & Friends)
                _buildSectionHeader('Persistent Circles (Device Groupings)'),
                const SizedBox(height: 10),
                AppleGroupedContainer(
                  borderRadius: 18,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Connected Circles',
                            style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
                          ),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: palette.surfaceBorder),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: Icon(Icons.login_rounded, size: 14, color: palette.textSecondary),
                                label: Text('Join', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                                onPressed: () => _showJoinCircleDialog(),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.accent,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('New', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                onPressed: () => _showCreateCircleDialog(),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (localStore.groups.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, color: palette.textMuted, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'No persistent circles yet. Create one to pair your Windows PC and Android mobile without typing room codes.',
                                  style: TextStyle(color: palette.textSecondary, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ...localStore.groups.map(
                          (g) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: palette.divider),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.group_rounded, color: palette.accentBright, size: 20),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(g.groupName, style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 13.5)),
                                      Text('Code: ${g.groupId} • ${g.peers.length} member(s)', style: TextStyle(color: palette.textSecondary, fontSize: 11)),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(Icons.copy_rounded, color: palette.iconMuted, size: 16),
                                  tooltip: 'Copy Code',
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: g.groupId));
                                    AppToast.show(context, 'Circle Code ${g.groupId} copied');
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 16),
                                  tooltip: 'Leave Circle',
                                  onPressed: () => localStore.removePersistentGroup(g.groupId),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 4. Section: Platform Specific Controls
                if (isDesktop) ...[
                  _buildSectionHeader('Desktop & Display Options'),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        _buildToggleTile(
                          icon: Icons.speed_rounded,
                          iconColor: palette.accentBright,
                          title: platformHardwareAccelTitle(),
                          subtitle: platformHardwareAccelSubtitle(),
                          value: settings.hardwareAccel,
                          onChanged: (val) => settings.setHardwareAccel(val),
                        ),
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleTile(
                          icon: Icons.picture_in_picture_alt_rounded,
                          iconColor: palette.accentBright,
                          title: 'Always on Top during Mini-Player',
                          subtitle: 'Keep detached mini-player window floating above other desktop apps.',
                          value: settings.alwaysOnTopMiniPlayer,
                          onChanged: (val) => settings.setAlwaysOnTopMiniPlayer(val),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                ],

                if (isMobile) ...[
                  _buildSectionHeader('Mobile & Picture-in-Picture'),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        _buildToggleTile(
                          icon: Icons.picture_in_picture_alt_rounded,
                          iconColor: AppColors.accentBright,
                          title: 'Auto Picture-in-Picture',
                          subtitle: 'Float into PiP automatically when swiping home during playback or while minimized.',
                          value: settings.autoPipEnabled,
                          onChanged: (val) {
                            settings.setAutoPipEnabled(val);
                            Provider.of<PlaybackService>(context, listen: false).syncAndroidAutoPip(val);
                          },
                        ),
                        if (!kIsWeb && Platform.isAndroid) ...[
                          Divider(color: palette.divider, height: 1, indent: 56),
                          ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: palette.accentBright.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(Icons.admin_panel_settings_rounded, color: palette.accentBright, size: 20),
                            ),
                            title: Text(
                              'Android PiP System Permission',
                              style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'Grant system PiP permission if home swipe does not float automatically',
                              style: TextStyle(color: palette.textSecondary, fontSize: 12),
                            ),
                            trailing: Icon(Icons.open_in_new_rounded, color: palette.iconMuted, size: 19),
                            onTap: () async {
                              try {
                                const channel = MethodChannel('watch2gether/pip');
                                await channel.invokeMethod('openPipSettings');
                              } catch (_) {}
                            },
                          ),
                        ],
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleTile(
                          icon: Icons.touch_app_rounded,
                          iconColor: palette.accentBright,
                          title: 'Double-Tap Gesture Seek',
                          subtitle: 'Double tap left or right halves of the screen to jump backwards or forwards.',
                          value: true,
                          onChanged: (_) {},
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                ],

                // 4.5 Section: Appearance & Visual Style
                _buildSectionHeader('Appearance'),
                const SizedBox(height: 10),
                AppleGroupedContainer(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      Builder(
                        builder: (ctx) {
                          final hasThemeProvider = ctx.dependOnInheritedWidgetOfExactType<ThemeModelInheritedNotifier>() != null;
                          if (!hasThemeProvider) {
                            return _buildToggleTile(
                              icon: Icons.dark_mode_rounded,
                              iconColor: palette.accentBright,
                              title: 'Dark Mode',
                              subtitle: 'Obsidian cinema palette engulfed across all UI surfaces.',
                              value: settings.darkMode,
                              onChanged: (val) => settings.setDarkMode(val),
                            );
                          }
                          return ThemeSwitcher.withTheme(
                            clipper: const TopRightThemeCircleClipper(),
                            builder: (switchCtx, switcher, _) => _buildToggleTile(
                              icon: Icons.dark_mode_rounded,
                              iconColor: palette.accentBright,
                              title: 'Dark Mode',
                              subtitle: 'Obsidian cinema palette engulfed across all UI surfaces.',
                              value: settings.darkMode,
                              onChanged: (val) {
                                settings.setDarkMode(val);
                                switcher.changeTheme(
                                  theme: val ? AppTheme.darkTheme() : AppTheme.lightTheme(),
                                  isReversed: !val,
                                );
                              },
                            ),
                          );
                        },
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      _buildSurfaceStyleSelector(settings, palette),
                      AnimatedSize(
                        duration: AppMotion.fast,
                        curve: AppMotion.easeOut,
                        child: settings.surfaceStyle == UiSurfaceStyle.liquidGlass
                            ? _buildLiquidGlassTuningSection(settings, palette)
                            : const SizedBox.shrink(),
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      _buildToggleTile(
                        icon: Icons.blur_on_rounded,
                        iconColor: palette.accentBright,
                        title: 'Ambient Mode',
                        subtitle: 'Dynamic cinema glow matched to playing video in dark mode.',
                        value: settings.ambientMode,
                        onChanged: (val) => settings.setAmbientMode(val),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 5. Section: Playback Preferences
                _buildSectionHeader('Playback'),
                const SizedBox(height: 10),
                AppleGroupedContainer(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.accent.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.tune_rounded, color: palette.accentBright, size: 20),
                        ),
                        title: Text(
                          'Playback Settings',
                          style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          'Seek duration (${settings.seekDurationSeconds}s), auto-hide (${settings.autoHideControlsSeconds > 0 ? "${settings.autoHideControlsSeconds}s" : "Never"}), subtitles & styling',
                          style: TextStyle(color: palette.textSecondary, fontSize: 12),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded, color: palette.iconMuted, size: 22),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const PlaybackSettingsScreen()),
                          );
                        },
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: palette.accentBright.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.subtitles_outlined, color: palette.accentBright, size: 20),
                        ),
                        title: Text(
                          'Subtitle Appearance & Timing',
                          style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${settings.subtitleFontSize.round()}px • Bottom ${settings.subtitleBottomPadding.round()}px • Sync ${settings.subtitleDelaySeconds >= 0 ? "+" : ""}${settings.subtitleDelaySeconds.toStringAsFixed(1)}s',
                          style: TextStyle(color: palette.textSecondary, fontSize: 12),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded, color: palette.iconMuted, size: 22),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const PlaybackSettingsScreen()),
                          );
                        },
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      _buildToggleTile(
                        icon: Icons.sync_rounded,
                        iconColor: palette.accentBright,
                        title: 'Auto-Sync Watch Party',
                        subtitle: 'Automatically micro-adjust video drift within 150ms when watching with friends.',
                        value: settings.autoSyncParty,
                        onChanged: (val) => settings.setAutoSyncParty(val),
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      _buildToggleTile(
                        icon: Icons.subtitles_rounded,
                        iconColor: palette.accentBright,
                        title: 'Subtitles by Default',
                        subtitle: 'Automatically load multi-language subtitle tracks when starting anime and movies.',
                        value: settings.subtitlesEnabled,
                        onChanged: (val) => settings.setSubtitlesEnabled(val),
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      _buildToggleTile(
                        icon: Icons.offline_pin_rounded,
                        iconColor: palette.accentBright,
                        title: 'Auto-Play Offline Downloads',
                        subtitle: 'Play downloaded copy automatically instead of streaming online.',
                        value: settings.preferOfflineDownloads,
                        onChanged: (val) => settings.setPreferOfflineDownloads(val),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Content & Safety Filtering
                _buildSectionHeader('Content & Safety'),
                const SizedBox(height: 10),
                AppleGroupedContainer(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      _buildToggleTile(
                        icon: Icons.visibility_off_rounded,
                        iconColor: palette.accentBright,
                        title: 'Show Mature / Intimate Films',
                        subtitle:
                            'Off by default. Hides erotic and Vivamax titles while keeping standard 18+ horror and action.',
                        value: settings.showIntimateContent,
                        onChanged: (val) {
                          settings.setShowIntimateContent(val);
                          AppToast.show(
                            context,
                            val
                                ? 'Mature/intimate titles enabled in catalog'
                                : 'Mature/intimate titles hidden by default',
                            type: ToastType.info,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // App Updates & Live Source Patches
                _buildSectionHeader('App Updates & Live Sources'),
                const SizedBox(height: 10),
                AppleGroupedContainer(
                  borderRadius: AppRadii.lg,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: palette.accentBright.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                          ),
                          child: Icon(Icons.system_update_rounded, color: palette.accentBright, size: 20),
                        ),
                        title: Text(
                          'Check for App Update',
                          style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                        subtitle: Text(
                          'Installed: v$_appVersion (Build $_buildNumber) • In-app installer',
                          style: TextStyle(color: palette.textSecondary, fontSize: 12),
                        ),
                        trailing: _isCheckingAppUpdate
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: palette.accentBright),
                              )
                            : Icon(Icons.download_for_offline_rounded, color: palette.accentBright, size: 20),
                        onTap: _isCheckingAppUpdate
                            ? null
                            : () async {
                                setState(() => _isCheckingAppUpdate = true);
                                final release = await AppUpdateService().checkForUpdate(
                                  baselineVersion: _appVersion,
                                );
                                if (!mounted) return;
                                setState(() => _isCheckingAppUpdate = false);
                                if (release == null) {
                                  AppToast.show(
                                    context,
                                    'Could not reach release server. Check your internet connection.',
                                    type: ToastType.error,
                                  );
                                } else if (release.hasUpdate) {
                                  await InAppUpdateDialog.show(context, release);
                                } else {
                                  AppToast.show(
                                    context,
                                    'JakiFlix is up to date (v$_appVersion).',
                                    type: ToastType.success,
                                  );
                                }
                              },
                      ),
                      Divider(color: palette.divider, height: 1, indent: 56),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.accent.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                          ),
                          child: Icon(Icons.cloud_sync_rounded, color: palette.accentBright, size: 20),
                        ),
                        title: Text(
                          'Update Sources Now',
                          style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                        subtitle: Text(
                          'Active config: v$_sourceVersion • $_sourceStatusLabel',
                          style: TextStyle(color: palette.textSecondary, fontSize: 12),
                        ),
                        trailing: _isUpdatingSources
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                              )
                            : Icon(Icons.refresh_rounded, color: palette.accentBright, size: 20),
                        onTap: _isUpdatingSources
                            ? null
                            : () async {
                                setState(() => _isUpdatingSources = true);
                                final res = await ApiService().updateSourceConfig();
                                if (!mounted) return;
                                final cfg = res?['config'];
                                final newVersion = (cfg is Map && cfg['version'] != null)
                                    ? cfg['version'].toString()
                                    : _sourceVersion;
                                final hasError = res == null || res['error'] != null;
                                final isUpToDate = !hasError &&
                                    (res['status'] == 'up_to_date' || res['changed'] == false);

                                setState(() {
                                  _isUpdatingSources = false;
                                  _sourceVersion = newVersion;
                                  if (hasError) {
                                    _sourceStatusLabel = 'Update check failed';
                                  } else if (isUpToDate) {
                                    _sourceStatusLabel = 'Up to date';
                                  } else {
                                    _sourceStatusLabel = 'Patched live';
                                  }
                                });

                                if (hasError) {
                                  AppToast.show(
                                    context,
                                    res?['error']?.toString() ?? 'Failed to reach backend source updater',
                                    type: ToastType.error,
                                    duration: const Duration(seconds: 5),
                                  );
                                } else if (isUpToDate) {
                                  AppToast.show(
                                    context,
                                    res['message']?.toString() ?? 'Sources are already up to date (v$_sourceVersion).',
                                    type: ToastType.info,
                                    duration: const Duration(seconds: 4),
                                  );
                                } else {
                                  AppToast.show(
                                    context,
                                    res['message']?.toString() ?? 'Sources updated live to v$_sourceVersion!',
                                    type: ToastType.success,
                                    duration: const Duration(seconds: 4),
                                  );
                                }
                              },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // App Info & Build Footer
                Center(
                  child: Column(
                    children: [
                      Text(
                        'JakiFlix v$_appVersion (Build $_buildNumber)',
                        style: TextStyle(color: palette.textMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Running on ${_getPlatformLabel()} • Powered by media_kit & Go',
                        style: TextStyle(color: palette.textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: headerRow,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Builder(
      builder: (context) {
        final palette = AppColors.of(context);
        return Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            title,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        );
      },
    );
  }

  Widget _buildSurfaceStyleSelector(SettingsService settings, AppPalette palette) {
    final style = settings.surfaceStyle;
    final subtitleText = switch (style) {
      UiSurfaceStyle.solid => 'Classic solid opaque panels with sharp elevation borders.',
      UiSurfaceStyle.frosted => 'Translucent frosted chrome engineered for steady 120fps.',
      UiSurfaceStyle.liquidGlass =>
        'Experimental refractive Liquid Glass lenses, switches, tab pill & modals.',
    };
    const labels = ['Solid', 'Frosted', 'Liquid Glass'];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: palette.accentBright.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.layers_rounded, color: palette.accentBright, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'UI Surface Style',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (style == UiSurfaceStyle.liquidGlass) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: palette.accentBright.withValues(alpha: 0.45),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              'Experimental',
                              style: TextStyle(
                                color: palette.accentBright,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      subtitleText,
                      style: TextStyle(color: palette.textSecondary, fontSize: 12, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final barWidth = constraints.maxWidth;
              final alignX = -1.0 + (2.0 * style.index / (labels.length - 1));
              final trackContent = Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedAlign(
                    duration: AppMotion.fast,
                    curve: AppMotion.easeOut,
                    alignment: Alignment(alignX, 0.0),
                    child: FractionallySizedBox(
                      widthFactor: 1.0 / labels.length,
                      heightFactor: 1.0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color: AppColors.accentBright.withValues(alpha: 0.55),
                            width: 0.8,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (int i = 0; i < labels.length; i++)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              settings.setSurfaceStyle(UiSurfaceStyle.values[i]);
                            },
                            child: Center(
                              child: i == 2
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          labels[i],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: style.index == i ? Colors.white : palette.textSecondary,
                                            fontSize: 11.5,
                                            fontWeight: style.index == i ? FontWeight.w700 : FontWeight.w500,
                                          ),
                                        ),
                                        Text(
                                          'Experimental',
                                          maxLines: 1,
                                          style: TextStyle(
                                            color: style.index == i
                                                ? Colors.white.withValues(alpha: 0.85)
                                                : palette.accentBright,
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      labels[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: style.index == i ? Colors.white : palette.textSecondary,
                                        fontSize: 12.5,
                                        fontWeight: style.index == i ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );

              return Container(
                width: barWidth,
                height: 44,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(22),
                  border: style == UiSurfaceStyle.solid ? Border.all(color: palette.surfaceBorder) : null,
                ),
                child: trackContent,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLiquidGlassTuningSection(SettingsService settings, AppPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: palette.divider, height: 1, indent: 56),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: palette.accentBright.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.blur_on_rounded, color: palette.accentBright, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Liquid Glass Optics',
                          style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Tune blur, depth refraction, fringe, and lens zoom live.',
                          style: TextStyle(color: palette.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      settings.resetLiquidGlassDefaults();
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: palette.accentBright,
                    ),
                    child: const Text('Reset', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildGlassTuningSliderRow(
                palette: palette,
                label: 'Glass Blur',
                valueText: settings.liquidGlassBlur.toStringAsFixed(1),
                value: settings.liquidGlassBlur,
                min: 0.0,
                max: 10.0,
                divisions: 20,
                onChanged: settings.setLiquidGlassBlur,
              ),
              _buildGlassTuningSliderRow(
                palette: palette,
                label: 'Refraction Depth',
                valueText: '${settings.liquidGlassDepth.toStringAsFixed(2)}x',
                value: settings.liquidGlassDepth,
                min: 1.0,
                max: 1.5,
                divisions: 25,
                onChanged: settings.setLiquidGlassDepth,
              ),
              _buildGlassTuningSliderRow(
                palette: palette,
                label: 'Chromatic Dispersion',
                valueText: settings.liquidGlassDispersion.toStringAsFixed(1),
                value: settings.liquidGlassDispersion,
                min: 0.0,
                max: 8.0,
                divisions: 16,
                onChanged: settings.setLiquidGlassDispersion,
              ),
              _buildGlassTuningSliderRow(
                palette: palette,
                label: 'Lens Magnification',
                valueText: '${settings.liquidGlassMagnification.toStringAsFixed(2)}x',
                value: settings.liquidGlassMagnification,
                min: 1.0,
                max: 1.15,
                divisions: 15,
                onChanged: settings.setLiquidGlassMagnification,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGlassTuningSliderRow({
    required AppPalette palette,
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(color: palette.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              Text(
                valueText,
                style: TextStyle(color: palette.accentBright, fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          AppleSlider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildToggleTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Builder(
      builder: (context) {
        final palette = AppColors.of(context);
        return ListTile(
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          title: Text(title, style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold)),
          subtitle: Text(subtitle, style: TextStyle(color: palette.textSecondary, fontSize: 12, height: 1.3)),
          trailing: AppleToggleSwitch(
            value: value,
            onChanged: onChanged,
          ),
        );
      },
    );
  }
}
