import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../localization/app_localization.dart';

/// Pembungkus untuk halaman paling luar (dashboard) pada aplikasi mobile.
/// Jika [canExit] bernilai false (misalnya masih di sub-menu internal),
/// tombol kembali akan memanggil [onBlockedPop] untuk kembali ke halaman sebelumnya.
/// Jika sudah berada di paling luar, menekan kembali akan menampilkan konfirmasi
/// dan menekan kembali sekali lagi dalam 2 detik akan menutup aplikasi.
class DoubleBackToExit extends StatefulWidget {
  final Widget child;
  final bool canExit;
  final VoidCallback? onBlockedPop;

  const DoubleBackToExit({
    super.key,
    required this.child,
    this.canExit = true,
    this.onBlockedPop,
  });

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit> {
  DateTime? _lastBackPressedAt;

  void _handlePopInvoked(bool didPop, dynamic result) {
    if (didPop) return;

    if (!widget.canExit) {
      widget.onBlockedPop?.call();
      return;
    }

    final now = DateTime.now();
    final isSecondPress = _lastBackPressedAt != null &&
        now.difference(_lastBackPressedAt!) <= const Duration(seconds: 2);

    if (isSecondPress) {
      SystemNavigator.pop();
      return;
    }

    _lastBackPressedAt = now;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          AppLocalization.isIndonesian
              ? 'Tekan kembali sekali lagi untuk keluar aplikasi'
              : 'Press back again to exit the app',
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || Navigator.of(context).canPop()) {
      return widget.child;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _handlePopInvoked,
      child: widget.child,
    );
  }
}
