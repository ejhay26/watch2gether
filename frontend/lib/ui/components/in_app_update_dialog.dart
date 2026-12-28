import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../constants/theme.dart';
import '../../services/app_update_service.dart';
import 'app_toast.dart';
import 'liquid_glass.dart';

/// Shows an in-app update dialog that downloads and launches the native platform installer
/// with live progress feedback instead of pushing the user out to a browser.
class InAppUpdateDialog extends StatefulWidget {
  final AppReleaseInfo releaseInfo;

  const InAppUpdateDialog({super.key, required this.releaseInfo});

  static Future<void> show(BuildContext context, AppReleaseInfo releaseInfo) {
    return showAppGlassDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InAppUpdateDialog(releaseInfo: releaseInfo),
    );
  }

  @override
  State<InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<InAppUpdateDialog>
    with WidgetsBindingObserver {
  CancelToken? _cancelToken;
  bool _isDownloading = false;
  double _progress = 0.0;
  String _statusText = '';
  String? _errorText;
  bool _needsPermissionRetry = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _needsPermissionRetry &&
        !_isDownloading) {
      AppUpdateService().hasAndroidInstallPermission().then((granted) {
        if (granted && mounted && _needsPermissionRetry && !_isDownloading) {
          _startDownloadAndInstall();
        }
      });
    }
  }

  Future<void> _startDownloadAndInstall() async {
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _isDownloading = true;
      _errorText = null;
      _needsPermissionRetry = false;
      _progress = 0.02;
      _statusText = 'Connecting to GitHub release...';
    });

    final result = await AppUpdateService().downloadAndInstall(
      widget.releaseInfo,
      cancelToken: token,
      onProgress: (p, status) {
        if (!mounted) return;
        setState(() {
          _progress = p;
          _statusText = status;
        });
      },
    );

    if (!mounted) return;
    setState(() => _isDownloading = false);

    if (result.launchedInstaller) {
      Navigator.of(context).pop();
      AppToast.show(context, result.message, type: ToastType.success);
    } else {
      setState(() {
        _errorText = result.message;
        _needsPermissionRetry = result.needsInstallPermission;
      });
    }
  }

  Future<void> _openFallbackInBrowser() async {
    final uri = Uri.tryParse(widget.releaseInfo.downloadUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final tok = _cancelToken;
    if (_isDownloading && tok != null && !tok.isCancelled) {
      tok.cancel('Dialog dismissed');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notes = AppUpdateService.sanitizeReleaseNotes(
      widget.releaseInfo.releaseNotes,
    );
    final installedVersion = widget.releaseInfo.installedVersion.isNotEmpty
        ? widget.releaseInfo.installedVersion
        : AppUpdateService().displayInstalledVersion;
    final palette = AppColors.of(context);
    return buildAppAlertDialog(
      context: context,
      width: 420,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: palette.accentBright.withValues(alpha: 0.4),
              ),
            ),
            child: Icon(
              Icons.system_update_rounded,
              color: palette.accentBright,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Update Available (v${widget.releaseInfo.version})',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                  ),
                ),
                Text(
                  'Installed: v$installedVersion',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notes.isNotEmpty) ...[
            Text(
              "What's New in v${widget.releaseInfo.version}",
              style: TextStyle(
                color: palette.accentBright,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: _isDownloading ? 96 : 200),
              child: SingleChildScrollView(
                child: Text(
                  notes,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ],
          if (_isDownloading) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _progress > 0.02 ? _progress : null,
                minHeight: 7,
                backgroundColor: (palette.isDark ? Colors.white : Colors.black)
                    .withValues(alpha: 0.1),
                valueColor: AlwaysStoppedAnimation<Color>(palette.accentBright),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    _statusText,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${(_progress * 100).round()}%',
                  style: TextStyle(
                    color: palette.accentBright,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _errorText!,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (_errorText != null &&
            !_needsPermissionRetry &&
            widget.releaseInfo.downloadUrl.isNotEmpty)
          buildAppDialogAction(
            context: context,
            label: 'Browser',
            onPressed: _openFallbackInBrowser,
          ),
        buildAppDialogAction(
          context: context,
          label: _isDownloading ? 'Cancel' : 'Later',
          onPressed: () {
            final tok = _cancelToken;
            if (_isDownloading && tok != null && !tok.isCancelled) {
              tok.cancel('User cancelled');
            }
            Navigator.of(context).pop();
          },
        ),
        buildAppDialogAction(
          context: context,
          label: _needsPermissionRetry
              ? 'Retry Install'
              : (_isDownloading
                    ? 'Downloading...'
                    : (_errorText != null ? 'Retry' : 'Install Now')),
          icon: _needsPermissionRetry
              ? Icons.install_mobile_rounded
              : Icons.download_for_offline_rounded,
          isPrimary: true,
          onPressed: _isDownloading ? null : _startDownloadAndInstall,
        ),
      ],
    );
  }
}
