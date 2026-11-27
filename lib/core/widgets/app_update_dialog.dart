import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/authentication/widgets/auth_background.dart';
import '../config/app_version.dart';
import '../localization/app_localization.dart';
import '../services/app_update_downloader.dart';
import '../services/app_update_service.dart';

/// Dialog global untuk memberi tahu seluruh pengguna ketika tersedia versi aplikasi baru.
/// Di Android, proses unduh dan pemicu instalasi berjalan langsung di dalam dialog.
class AppUpdateDialog extends StatefulWidget {
  final AppUpdateConfig config;
  final VoidCallback onDismiss;

  const AppUpdateDialog({
    super.key,
    required this.config,
    required this.onDismiss,
  });

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _isDownloading = false;
  double _progress = 0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedApkPath;
  String? _errorMessage;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _handleUpdatePressed() async {
    if (_isAndroid) {
      await _downloadAndInstallOnAndroid();
    } else {
      await _openDownloadLink();
    }
  }

  Future<void> _downloadAndInstallOnAndroid() async {
    if (_isDownloading) return;

    // Jika APK sudah terunduh (misal setelah user memberi izin "Unknown Apps"), langsung install
    if (_downloadedApkPath != null) {
      await _installDownloadedApk(_downloadedApkPath!);
      return;
    }

    setState(() {
      _isDownloading = true;
      _progress = 0;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorMessage = null;
    });

    try {
      final path = await downloadApkInApp(
        url: widget.config.downloadUrl,
        onProgress: (progress, received, total) {
          if (mounted) {
            setState(() {
              _progress = progress;
              _receivedBytes = received;
              _totalBytes = total;
            });
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _downloadedApkPath = path;
      });

      await _installDownloadedApk(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _errorMessage = AppLocalization.isIndonesian
            ? 'Gagal mengunduh pembaruan: $e'
            : 'Failed to download update: $e';
      });
    }
  }

  Future<void> _installDownloadedApk(String path) async {
    try {
      final status = await triggerAndroidApkInstall(path);
      if (!mounted) return;
      if (status == 'PERMISSION_REQUIRED') {
        _showFeedback(
          isSuccess: false,
          title: AppLocalization.isIndonesian
              ? 'Izin Instalasi Diperlukan'
              : 'Install Permission Required',
          message: AppLocalization.isIndonesian
              ? 'Aktifkan izin "Izinkan dari sumber ini", lalu tekan "Pasang Sekarang".'
              : 'Enable "Allow from this source", then tap "Install Now".',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = AppLocalization.isIndonesian
            ? 'Gagal membuka installer: $e'
            : 'Failed to launch installer: $e';
      });
    }
  }

  Future<void> _openDownloadLink() async {
    final uri = Uri.tryParse(widget.config.downloadUrl);
    if (uri == null) {
      _showFeedback(
        isSuccess: false,
        title: AppLocalization.isIndonesian ? 'Link Tidak Valid' : 'Invalid Link',
        message: AppLocalization.isIndonesian
            ? 'Format link unduhan tidak valid.'
            : 'The download link format is invalid.',
      );
      return;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await _copyLinkFallback();
      }
    } catch (_) {
      await _copyLinkFallback();
    }
  }

  Future<void> _copyLinkFallback() async {
    await Clipboard.setData(ClipboardData(text: widget.config.downloadUrl));
    _showFeedback(
      isSuccess: true,
      title: AppLocalization.isIndonesian ? 'Link Disalin' : 'Link Copied',
      message: AppLocalization.isIndonesian
          ? 'Link unduhan disalin ke clipboard.'
          : 'Download link copied to clipboard.',
    );
  }

  void _showFeedback({
    required bool isSuccess,
    required String title,
    required String message,
  }) {
    Get.rawSnackbar(
      titleText: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 15,
        ),
      ),
      messageText: Text(
        message,
        style: const TextStyle(color: Colors.white70, fontSize: 13),
      ),
      backgroundColor:
          isSuccess ? const Color(0xFF10B981) : const Color(0xFFEF4444),
      borderRadius: 14,
      margin: const EdgeInsets.all(16),
      snackPosition: SnackPosition.TOP,
      duration: const Duration(seconds: 4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AuthBackground.isDarkMode.value;
    final isId = AppLocalization.isIndonesian;

    final bgColor = isDark ? const Color(0xFF1A1633) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1E293B);
    final subTextColor =
        isDark ? Colors.white.withValues(alpha: 0.7) : const Color(0xFF64748B);
    final boxColor = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : const Color(0xFFF8FAFC);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);

    final String primaryButtonLabel;
    if (_isDownloading) {
      final percent = (_progress * 100).toStringAsFixed(0);
      primaryButtonLabel = isId
          ? 'Mengunduh $percent%...'
          : 'Downloading $percent%...';
    } else if (_downloadedApkPath != null) {
      primaryButtonLabel = isId ? 'Pasang Sekarang' : 'Install Now';
    } else {
      primaryButtonLabel = isId ? 'Update Sekarang' : 'Update Now';
    }

    return PopScope(
      canPop: !widget.config.isForceUpdate && !_isDownloading,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF8B5CF6).withValues(alpha: 0.2),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Icon & Badge
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.system_update_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isId ? 'Pembaruan Tersedia' : 'Update Available',
                          style: TextStyle(
                            color: textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(
                              AppVersion.fullVersion,
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 12,
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 14,
                                color: subTextColor,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                widget.config.displayVersion,
                                style: const TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (widget.config.isForceUpdate) ...[
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.priority_high_rounded,
                        color: Color(0xFFF59E0B),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Pembaruan ini bersifat wajib untuk melanjutkan penggunaan aplikasi.'
                              : 'This update is required to continue using the app.',
                          style: const TextStyle(
                            color: Color(0xFFF59E0B),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Catatan Pembaruan
              Text(
                isId ? 'Catatan Pembaruan:' : 'Release Notes:',
                style: TextStyle(
                  color: textColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: boxColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    widget.config.releaseNotes.isNotEmpty
                        ? widget.config.releaseNotes
                        : (isId
                            ? 'Perbaikan performa dan pembaruan fitur terbaru.'
                            : 'Performance improvements and latest feature updates.'),
                    style: TextStyle(
                      color: subTextColor,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
              ),

              if (_isDownloading) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _totalBytes > 0 ? _progress : null,
                    minHeight: 8,
                    backgroundColor: borderColor,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF6366F1),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _totalBytes > 0
                      ? '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}'
                      : (isId ? 'Menghubungkan ke server...' : 'Connecting...'),
                  textAlign: TextAlign.right,
                  style: TextStyle(color: subTextColor, fontSize: 11),
                ),
              ],

              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: Color(0xFFEF4444),
                    fontSize: 12,
                  ),
                ),
              ],

              const SizedBox(height: 20),

              // Action Buttons
              ElevatedButton.icon(
                onPressed: _isDownloading ? null : _handleUpdatePressed,
                icon: _isDownloading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _downloadedApkPath != null
                            ? Icons.install_mobile_rounded
                            : Icons.system_update_alt_rounded,
                        size: 20,
                      ),
                label: Text(
                  primaryButtonLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
              ),

              if (!widget.config.isForceUpdate && !_isDownloading) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    widget.onDismiss();
                    Get.back<void>();
                  },
                  child: Text(
                    isId ? 'Nanti' : 'Later',
                    style: TextStyle(
                      color: subTextColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
