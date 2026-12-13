import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../constants/theme.dart';
import '../../services/app_update_service.dart';
import 'app_toast.dart';

/// Shows an in-app update dialog that downloads and launches the native platform installer
/// with live progress feedback instead of pushing the user out to a browser.
class InAppUpdateDialog extends StatefulWidget {
  final AppReleaseInfo releaseInfo;

  const InAppUpdateDialog({super.key, required this.releaseInfo});

  static Future<void> show(BuildContext context, AppReleaseInfo releaseInfo) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InAppUpdateDialog(releaseInfo: releaseInfo),
    );
  }

  @override
  State<InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<InAppUpdateDialog> with WidgetsBindingObserver {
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
    if (state == AppLifecycleState.resumed && _needsPermissionRetry && !_isDownloading) {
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
    final notes = AppUpdateService.sanitizeReleaseNotes(widget.releaseInfo.releaseNotes);
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: const BorderSide(color: AppColors.surfaceBorder),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.accentBright.withValues(alpha: 0.4)),
            ),
            child: const Icon(Icons.system_update_rounded, color: AppColors.accentBright, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Update Available (v${widget.releaseInfo.version})',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15.5),
                ),
                Text(
                  'Installed: v${AppUpdateService.currentVersion}',
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (notes.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _isDownloading ? 96 : 160),
                child: SingleChildScrollView(
                  child: Text(
                    notes,
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5, height: 1.45),
                  ),
                ),
              ),
            if (_isDownloading) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _progress > 0.02 ? _progress : null,
                  minHeight: 7,
                  backgroundColor: Colors.white10,
                  valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accentBright),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _statusText,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(_progress * 100).round()}%',
                    style: const TextStyle(
                      color: AppColors.accentBright,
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
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
                ),
                child: Text(
                  _errorText!,
                  style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.35),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_errorText != null && !_needsPermissionRetry && widget.releaseInfo.downloadUrl.isNotEmpty)
          TextButton(
            onPressed: _openFallbackInBrowser,
            child: const Text('Browser', style: TextStyle(color: AppColors.accentBright)),
          ),
        TextButton(
          onPressed: () {
            final tok = _cancelToken;
            if (_isDownloading && tok != null && !tok.isCancelled) {
              tok.cancel('User cancelled');
            }
            Navigator.of(context).pop();
          },
          child: Text(_isDownloading ? 'Cancel' : 'Later', style: const TextStyle(color: Colors.white70)),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.45),
            disabledForegroundColor: Colors.white70,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: _isDownloading ? null : _startDownloadAndInstall,
          icon: Icon(
            _needsPermissionRetry ? Icons.install_mobile_rounded : Icons.download_for_offline_rounded,
            size: 18,
          ),
          label: Text(
            _needsPermissionRetry
                ? 'Retry Install'
                : (_isDownloading
                    ? 'Downloading...'
                    : (_errorText != null ? 'Retry' : 'Install Now')),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
