import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../core/config/app_version.dart';
import '../../../core/services/app_update_service.dart';
import '../../authentication/widgets/auth_background.dart';

/// Card pengaturan pembaruan aplikasi pada panel Super Admin.
class AppUpdateSettingsCard extends StatefulWidget {
  const AppUpdateSettingsCard({super.key});

  @override
  State<AppUpdateSettingsCard> createState() => _AppUpdateSettingsCardState();
}

class _AppUpdateSettingsCardState extends State<AppUpdateSettingsCard> {
  final _versionController = TextEditingController();
  final _buildNumberController = TextEditingController();
  final _releaseNotesController = TextEditingController();
  final _downloadUrlController = TextEditingController();

  bool _isActive = true;
  bool _isForceUpdate = false;
  bool _isSaving = false;
  bool _isUploading = false;
  double _uploadProgress = 0;
  bool _hasInitializedFromRemote = false;

  bool get _isDark => AuthBackground.isDarkMode.value;
  Color get _textColor => _isDark ? Colors.white : Colors.black;
  Color get _subTextColor =>
      _isDark ? Colors.white.withValues(alpha: 0.6) : Colors.black.withValues(alpha: 0.6);
  Color get _cardBgColor =>
      _isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white;
  Color get _borderColor =>
      _isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
  Color get _inputFillColor =>
      _isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.03);

  @override
  void dispose() {
    _versionController.dispose();
    _buildNumberController.dispose();
    _releaseNotesController.dispose();
    _downloadUrlController.dispose();
    super.dispose();
  }

  void _populateFields(AppUpdateConfig config) {
    _versionController.text = config.version;
    _buildNumberController.text = config.buildNumber.toString();
    _releaseNotesController.text = config.releaseNotes;
    _downloadUrlController.text = config.downloadUrl;
    _isActive = config.isActive;
    _isForceUpdate = config.isForceUpdate;
  }

  void _showSnackbar({
    required String title,
    required String message,
    required bool isSuccess,
  }) {
    Get.rawSnackbar(
      titleText: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
      ),
      messageText: Text(
        message,
        style: const TextStyle(color: Colors.white70, fontSize: 14),
      ),
      icon: Icon(
        isSuccess
            ? Icons.check_circle_outline_rounded
            : Icons.warning_amber_rounded,
        color: Colors.white,
        size: 28,
      ),
      margin: const EdgeInsets.all(16),
      borderRadius: 16,
      backgroundColor:
          isSuccess ? const Color(0xFF10B981) : const Color(0xFFEF4444),
      duration: const Duration(seconds: 3),
      snackPosition: SnackPosition.TOP,
    );
  }

  Future<void> _pickAndUploadFile() async {
    try {
      final result = await fp.FilePicker.pickFiles(
        type: fp.FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.bytes == null) {
        _showSnackbar(
          title: 'Gagal Membaca File',
          message: 'Tidak dapat membaca data file yang dipilih.',
          isSuccess: false,
        );
        return;
      }

      setState(() {
        _isUploading = true;
        _uploadProgress = 0;
      });

      final url = await AppUpdateService.instance.uploadUpdateFile(
        fileName: file.name,
        bytes: file.bytes!,
        onProgress: (progress) {
          if (mounted) {
            setState(() => _uploadProgress = progress);
          }
        },
      );

      if (!mounted) return;
      _downloadUrlController.text = url;
      setState(() => _isUploading = false);
      _showSnackbar(
        title: 'Upload Berhasil',
        message: 'Link Firebase Storage berhasil diisi otomatis.',
        isSuccess: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isUploading = false);
      }
      _showSnackbar(
        title: 'Upload Gagal',
        message: 'Terjadi kesalahan saat upload: $e',
        isSuccess: false,
      );
    }
  }

  Future<void> _saveSettings() async {
    final version = _versionController.text.trim();
    final buildText = _buildNumberController.text.trim();
    final notes = _releaseNotesController.text.trim();
    final url = _downloadUrlController.text.trim();

    if (version.isEmpty) {
      _showSnackbar(
        title: 'Versi Kosong',
        message: 'Masukkan nomor versi aplikasi (contoh: 1.20.24).',
        isSuccess: false,
      );
      return;
    }

    final buildNumber = int.tryParse(buildText);
    if (buildNumber == null || buildNumber < 1) {
      _showSnackbar(
        title: 'Build Number Tidak Valid',
        message: 'Masukkan nilai build berupa angka bulat minimal 1.',
        isSuccess: false,
      );
      return;
    }

    if (url.isEmpty ||
        (!url.startsWith('http://') && !url.startsWith('https://'))) {
      _showSnackbar(
        title: 'Link Tidak Valid',
        message: 'Masukkan link Firebase Storage yang valid (https://...).',
        isSuccess: false,
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await AppUpdateService.instance.saveConfig(
        AppUpdateConfig(
          version: version,
          buildNumber: buildNumber,
          releaseNotes: notes,
          downloadUrl: url,
          isForceUpdate: _isForceUpdate,
          isActive: _isActive,
        ),
      );

      if (!mounted) return;
      _showSnackbar(
        title: 'Pengaturan Disimpan',
        message:
            'Konfigurasi update v$version+$buildNumber telah dipublikasikan ke seluruh user.',
        isSuccess: true,
      );
    } catch (e) {
      if (mounted) {
        _showSnackbar(
          title: 'Gagal Menyimpan',
          message: 'Terjadi kesalahan: $e',
          isSuccess: false,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    String? hint,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      hintStyle: TextStyle(color: _subTextColor.withValues(alpha: 0.5)),
      labelStyle: TextStyle(color: _subTextColor),
      prefixIcon: Icon(icon, color: _subTextColor),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: _borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.5),
      ),
      filled: true,
      fillColor: _inputFillColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppUpdateConfig?>(
      stream: AppUpdateService.instance.watchConfig(),
      builder: (context, snapshot) {
        final remoteConfig = snapshot.data;
        if (remoteConfig != null && !_hasInitializedFromRemote) {
          _hasInitializedFromRemote = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _populateFields(remoteConfig));
            }
          });
        }

        final isPublishedActive = remoteConfig?.isActive == true &&
            (remoteConfig?.version.isNotEmpty ?? false);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          decoration: BoxDecoration(
            color: _cardBgColor,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: _borderColor),
            boxShadow: [
              BoxShadow(
                color: _isDark
                    ? Colors.black.withValues(alpha: 0.3)
                    : Colors.black.withValues(alpha: 0.05),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Status & Versi Saat Ini
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _borderColor),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.info_outline_rounded,
                        color: Color(0xFF6366F1),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Versi Build Aplikasi Ini: ${AppVersion.fullVersion}',
                            style: TextStyle(
                              color: _textColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            remoteConfig != null
                                ? 'Rilis Server: ${remoteConfig.displayVersion}${remoteConfig.updatedAt != null ? ' • ${DateFormat('dd MMM yyyy HH:mm').format(remoteConfig.updatedAt!)}' : ''}'
                                : 'Belum ada konfigurasi update tersimpan.',
                            style: TextStyle(color: _subTextColor, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (isPublishedActive
                                ? const Color(0xFF10B981)
                                : const Color(0xFF64748B))
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        isPublishedActive ? 'AKTIF' : 'NONAKTIF',
                        style: TextStyle(
                          color: isPublishedActive
                              ? const Color(0xFF10B981)
                              : const Color(0xFF64748B),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Versi & Build Number
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _versionController,
                      style: TextStyle(color: _textColor),
                      decoration: _inputDecoration(
                        label: 'Nilai Versi',
                        hint: 'ex: 1.20.24',
                        icon: Icons.tag_rounded,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _buildNumberController,
                      style: TextStyle(color: _textColor),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _inputDecoration(
                        label: 'Nilai Build',
                        hint: 'ex: 2',
                        icon: Icons.build_circle_outlined,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Link Firebase Storage + Tombol Upload Opsional
              TextField(
                controller: _downloadUrlController,
                style: TextStyle(color: _textColor),
                keyboardType: TextInputType.url,
                decoration: _inputDecoration(
                  label: 'Link Firebase Storage',
                  hint: 'https://firebasestorage.googleapis.com/...',
                  icon: Icons.cloud_download_outlined,
                ),
              ),

              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUploading ? null : _pickAndUploadFile,
                      icon: _isUploading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: Text(
                        _isUploading
                            ? 'Mengunggah ${(_uploadProgress * 100).toStringAsFixed(0)}%...'
                            : 'Upload File ke Firebase Storage',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF8B5CF6),
                        side: BorderSide(
                          color: const Color(0xFF8B5CF6).withValues(alpha: 0.4),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              if (_isUploading) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _uploadProgress > 0 ? _uploadProgress : null,
                    backgroundColor: _borderColor,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Color(0xFF8B5CF6)),
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Catatan Pembaruan
              TextField(
                controller: _releaseNotesController,
                style: TextStyle(color: _textColor),
                maxLines: 4,
                minLines: 3,
                decoration: _inputDecoration(
                  label: 'Catatan Pembaruan',
                  hint:
                      'Contoh:\n- Perbaikan bug absensi\n- Peningkatan performa aplikasi',
                  icon: Icons.notes_rounded,
                ),
              ),

              const SizedBox(height: 16),

              // Toggle Aktif & Wajib Update
              Container(
                decoration: BoxDecoration(
                  color: _inputFillColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _borderColor),
                ),
                child: Column(
                  children: [
                    SwitchListTile(
                      value: _isActive,
                      onChanged: (val) => setState(() => _isActive = val),
                      activeThumbColor: const Color(0xFF10B981),
                      title: Text(
                        'Aktifkan Notifikasi Update',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Jika aktif, semua user dengan versi lebih lama akan menerima dialog update.',
                        style: TextStyle(color: _subTextColor, fontSize: 12),
                      ),
                    ),
                    Divider(height: 1, color: _borderColor),
                    SwitchListTile(
                      value: _isForceUpdate,
                      onChanged: (val) => setState(() => _isForceUpdate = val),
                      activeThumbColor: const Color(0xFFF59E0B),
                      title: Text(
                        'Wajib Update (Force Update)',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Jika aktif, user tidak dapat menutup dialog sebelum melakukan update.',
                        style: TextStyle(color: _subTextColor, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Tombol Simpan
              Container(
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF8B5CF6), Color(0xFFD946EF)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ElevatedButton.icon(
                  onPressed: (_isSaving || _isUploading) ? null : _saveSettings,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded, color: Colors.white),
                  label: Text(
                    _isSaving ? 'MENYIMPAN...' : 'SIMPAN PENGATURAN UPDATE',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 1.0,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
