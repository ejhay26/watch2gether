import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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

class _InAppUpdateDialogState extends State<InAppUpdateDialog> {
  final CancelToken _cancelToken = CancelToken();
  bool _isDownloading = false;
  double _progress = 0.0;
  String _statusText = '';
  String? _errorText;
  bool _needsPermissionRetry = false;

  Future<void> _startDownloadAndInstall() async {
    setState(() {
      _isDownloading = true;
      _errorText = null;
      _needsPermissionRetry = false;
      _progress = 0.02;
      _statusText = 'Preparing native update...';
    });

    final result = await AppUpdateService().downloadAndInstall(
      widget.releaseInfo,
      cancelToken: _cancelToken,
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

  @override
  void dispose() {
    if (_isDownloading && !_cancelToken.isCancelled) {
      _cancelToken.cancel('Dialog dismissed');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notes = widget.releaseInfo.releaseNotes.trim();
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: const BorderSide(color: Colors.white12),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.system_update_rounded, color: AppColors.accent, size: 22),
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
        constraints: const BoxConstraints(maxHeight: 280, maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notes.isNotEmpty)
                Text(
                  notes,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5, height: 1.45),
                ),
              if (_isDownloading) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    minHeight: 7,
                    backgroundColor: Colors.white10,
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$_statusText (${(_progress * 100).round()}%)',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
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
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (_isDownloading && !_cancelToken.isCancelled) {
              _cancelToken.cancel('User cancelled');
            }
            Navigator.of(context).pop();
          },
          child: Text(_isDownloading ? 'Cancel' : 'Later', style: const TextStyle(color: Colors.white70)),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: _isDownloading ? null : _startDownloadAndInstall,
          icon: Icon(
            _needsPermissionRetry ? Icons.install_mobile_rounded : Icons.download_for_offline_rounded,
            size: 18,
          ),
          label: Text(
            _needsPermissionRetry ? 'Retry Install' : (_isDownloading ? 'Downloading...' : 'Install Now'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
