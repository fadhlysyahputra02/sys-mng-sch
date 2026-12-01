import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../app/routes/app_routes.dart';
import '../../../core/models/user_model.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/notification_listener_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/session_service.dart';
import '../../../core/services/user_service.dart';
import '../../parent_link/services/link_service.dart';
import '../widgets/auth_background.dart';
import '../widgets/theme_toggle_button.dart';
import '../widgets/language_toggle_button.dart';
import '../widgets/auth_illustration_panel.dart';

class ParentRegisterPage extends StatefulWidget {
  const ParentRegisterPage({super.key});

  @override
  State<ParentRegisterPage> createState() => _ParentRegisterPageState();
}

class _ParentRegisterPageState extends State<ParentRegisterPage> {
  final _namaController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  final _authService = AuthService();
  final _userService = UserService();
  final _linkService = LinkService();

  final _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;
  bool _showScanner = false;
  bool _hasScanned = false;
  String? _parentUid;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>?;
    if (args != null && args['showScanner'] == true) {
      _showScanner = true;
      _parentUid = SessionService.currentUser?.uid;
      _namaController.text = SessionService.currentUser?.nama ?? '';
      _emailController.text = SessionService.currentUser?.email ?? '';
    }
  }

  @override
  void dispose() {
    _namaController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  void _showNotification({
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

  Future<void> _registerAccount() async {
    final nama = _namaController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    if (nama.isEmpty || email.isEmpty || password.isEmpty) {
      _showNotification(
        title: 'Form Belum Lengkap',
        message: 'Nama, email, dan password wajib diisi.',
        isSuccess: false,
      );
      return;
    }

    if (password != confirm) {
      _showNotification(
        title: 'Password Tidak Cocok',
        message: 'Konfirmasi password harus sama.',
        isSuccess: false,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final credential = await _authService.register(
        email: email,
        password: password,
      );

      final uid = credential.user!.uid;
      await _userService.createUser(
        uid: uid,
        email: email,
        nama: nama,
        role: 'parent',
        schoolId: '',
        password: password,
      );

      if (!mounted) return;

      setState(() {
        _parentUid = uid;
        _showScanner = true;
        _isLoading = false;
      });

      _showNotification(
        title: 'Akun Dibuat',
        message: 'Sekarang scan QR Code dari anak Anda.',
        isSuccess: true,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showNotification(
        title: 'Registrasi Gagal',
        message: e.toString().replaceAll('Exception: ', ''),
        isSuccess: false,
      );
    }
  }

  Future<void> _onQrDetected(String raw) async {
    if (_hasScanned || _parentUid == null) return;
    _hasScanned = true;
    await _scannerController.stop();

    setState(() => _isLoading = true);

    try {
      await _linkService.linkParentToStudent(
        parentUid: _parentUid!,
        parentName: _namaController.text.trim(),
        parentEmail: _emailController.text.trim(),
        qrRaw: raw,
      );

      final userData = await _userService.getUserById(_parentUid!);
      if (userData == null) throw ('Data user tidak ditemukan.');

      SessionService.currentUser = UserModel.fromMap(_parentUid!, userData);
      NotificationListenerService().startListening();
      PushNotificationService().registerUserDevice();

      if (!mounted) return;

      _showNotification(
        title: 'Berhasil Terhubung',
        message: 'Akun orang tua berhasil dihubungkan ke anak.',
        isSuccess: true,
      );

      await Future.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;

      Get.offAllNamed(AppRoutes.parent);
    } catch (e) {
      _hasScanned = false;
      await _scannerController.start();
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showNotification(
        title: 'Gagal Menghubungkan',
        message: e.toString().replaceAll('Exception: ', ''),
        isSuccess: false,
      );
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasScanned) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null && raw.isNotEmpty) {
        _onQrDetected(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AuthBackground.isDarkMode,
      builder: (context, isDark, _) {
        final textColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final subtitleColor = isDark
            ? Colors.white.withValues(alpha: 0.6)
            : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
        final cardColor = isDark ? const Color(0xFF13102B) : Colors.white;
        final cardBorderColor = isDark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.black.withValues(alpha: 0.07);
        final fieldFillColor = isDark
            ? const Color(0xFF1C1838)
            : const Color(0xFFF4F5F9);
        final fieldBorderColor = isDark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFE2E8F0);
        final iconMutedColor = isDark
            ? Colors.white.withValues(alpha: 0.5)
            : const Color(0xFF64748B);

        final hasUppercase = RegExp(r'[A-Z]').hasMatch(_passwordController.text);
        final hasLowercase = RegExp(r'[a-z]').hasMatch(_passwordController.text);
        final hasNumber = RegExp(r'[0-9]').hasMatch(_passwordController.text);
        final hasSpecialChar = RegExp(r'[!@#\$%^&*(),.?":{}|<>]').hasMatch(_passwordController.text);
        final isPasswordValid = hasUppercase && hasLowercase && hasNumber && hasSpecialChar;

        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back_ios_new_rounded, color: textColor, size: 18),
              onPressed: () async {
                final args = Get.arguments as Map<String, dynamic>?;
                if (args != null && args['showScanner'] == true) {
                  await FirebaseAuth.instance.signOut();
                  SessionService.currentUser = null;
                  Get.offAllNamed(AppRoutes.login);
                } else if (_showScanner) {
                  setState(() => _showScanner = false);
                } else {
                  Get.offNamed(AppRoutes.login);
                }
              },
            ),
            actions: const [
              LanguageToggleButton(),
              ThemeToggleButton(),
            ],
          ),
          body: AuthBackground(
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 880;

                      final cardDecoration = BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(color: cardBorderColor, width: 1.2),
                        boxShadow: [
                          BoxShadow(
                            color: isDark
                                ? Colors.black.withValues(alpha: 0.5)
                                : const Color(0xFF6366F1).withValues(alpha: 0.12),
                            blurRadius: 40,
                            offset: const Offset(0, 16),
                            spreadRadius: 2,
                          ),
                        ],
                      );

                      return ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isWide ? 940 : 440,
                        ),
                        child: isWide
                            ? Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    height: 600,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: cardDecoration,
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        // Left Column: Form / Scanner
                                        Expanded(
                                          flex: 12,
                                          child: ClipRect(
                                            child: SingleChildScrollView(
                                              physics: const BouncingScrollPhysics(),
                                              padding: const EdgeInsets.fromLTRB(36, 28, 36, 28),
                                              child: _showScanner
                                                  ? _buildScannerPanel(textColor, subtitleColor, isDark)
                                                  : _buildParentForm(
                                                      context: context,
                                                      isDark: isDark,
                                                      textColor: textColor,
                                                      subtitleColor: subtitleColor,
                                                      fieldFillColor: fieldFillColor,
                                                      fieldBorderColor: fieldBorderColor,
                                                      iconMutedColor: iconMutedColor,
                                                      isPasswordValid: isPasswordValid,
                                                    ),
                                            ),
                                          ),
                                        ),
                                        // Right spacer for the protruding 3D book
                                        const Expanded(flex: 10, child: SizedBox()),
                                      ],
                                    ),
                                  ),
                                  // Protruding 3D Isometric Book extending outside the right edge of the card
                                  Positioned(
                                    right: -64,
                                    top: 0,
                                    bottom: 0,
                                    width: 480,
                                    child: AuthIllustrationPanel(
                                      isDarkMode: isDark,
                                      isHorizontal: true,
                                    ),
                                  ),
                                ],
                              )
                            : Padding(
                                padding: const EdgeInsets.only(top: 64),
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      clipBehavior: Clip.antiAlias,
                                      decoration: cardDecoration,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(24, 148, 24, 28),
                                        child: _showScanner
                                            ? _buildScannerPanel(textColor, subtitleColor, isDark)
                                            : _buildParentForm(
                                                context: context,
                                                isDark: isDark,
                                                textColor: textColor,
                                                subtitleColor: subtitleColor,
                                                fieldFillColor: fieldFillColor,
                                                fieldBorderColor: fieldBorderColor,
                                                iconMutedColor: iconMutedColor,
                                                isPasswordValid: isPasswordValid,
                                              ),
                                      ),
                                    ),
                                    // Protruding 3D Isometric Book extending above the top edge of the card
                                    Positioned(
                                      top: -72,
                                      left: 0,
                                      right: 0,
                                      child: AuthIllustrationPanel(
                                        isDarkMode: isDark,
                                        isHorizontal: false,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildParentForm({
    required BuildContext context,
    required bool isDark,
    required Color textColor,
    required Color subtitleColor,
    required Color fieldFillColor,
    required Color fieldBorderColor,
    required Color iconMutedColor,
    required bool isPasswordValid,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Brand Header (Logo + System Title)
        Row(
          children: [
            Image.asset(
              'assets/icon/SCS.png',
              width: 44,
              height: 44,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'SesiCermat School',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  color: textColor,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 20),

        // Hero Title
        Text(
          'Daftar Orang Tua',
          style: GoogleFonts.plusJakartaSans(
            color: textColor,
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Buat akun lalu scan QR dari anak Anda',
          style: GoogleFonts.plusJakartaSans(
            color: subtitleColor,
            fontSize: 13.5,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.1,
            height: 1.45,
          ),
        ),

        const SizedBox(height: 20),

        // Field: Nama Lengkap
        TextField(
          controller: _namaController,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          style: GoogleFonts.plusJakartaSans(color: textColor, fontSize: 14, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'Nama Lengkap',
            hintStyle: GoogleFonts.plusJakartaSans(color: iconMutedColor, fontSize: 13.5),
            prefixIcon: Icon(Icons.person_outline_rounded, color: iconMutedColor, size: 20),
            filled: true,
            fillColor: fieldFillColor,
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide(color: fieldBorderColor, width: 1.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Field: Email
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          style: GoogleFonts.plusJakartaSans(color: textColor, fontSize: 14, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'Email',
            hintStyle: GoogleFonts.plusJakartaSans(color: iconMutedColor, fontSize: 13.5),
            prefixIcon: Icon(Icons.email_outlined, color: iconMutedColor, size: 20),
            filled: true,
            fillColor: fieldFillColor,
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide(color: fieldBorderColor, width: 1.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Field: Password
        TextField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          style: GoogleFonts.plusJakartaSans(color: textColor, fontSize: 14, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'Password',
            hintStyle: GoogleFonts.plusJakartaSans(color: iconMutedColor, fontSize: 13.5),
            prefixIcon: Icon(Icons.lock_outline_rounded, color: iconMutedColor, size: 20),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                color: iconMutedColor,
                size: 20,
              ),
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
            ),
            filled: true,
            fillColor: fieldFillColor,
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide(color: fieldBorderColor, width: 1.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
            ),
          ),
        ),

        _buildPasswordRequirements(_passwordController.text, isDark),

        const SizedBox(height: 14),

        // Field: Konfirmasi Password
        TextField(
          controller: _confirmController,
          obscureText: _obscureConfirm,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (!_isLoading && isPasswordValid) _registerAccount();
          },
          style: GoogleFonts.plusJakartaSans(color: textColor, fontSize: 14, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'Konfirmasi Password',
            hintStyle: GoogleFonts.plusJakartaSans(color: iconMutedColor, fontSize: 13.5),
            prefixIcon: Icon(Icons.lock_outline_rounded, color: iconMutedColor, size: 20),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                color: iconMutedColor,
                size: 20,
              ),
              onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
            ),
            filled: true,
            fillColor: fieldFillColor,
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide(color: fieldBorderColor, width: 1.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
            ),
          ),
        ),

        const SizedBox(height: 22),

        // Action Buttons Row (Matching Login & Register Row!)
        Row(
          children: [
            // Vibrant Purple/Indigo Gradient Pill Button
            Container(
              height: 48,
              constraints: const BoxConstraints(minWidth: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF6366F1),
                    Color(0xFF7C3AED),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.45 : 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: (_isLoading || !isPasswordValid) ? null : _registerAccount,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : Text(
                        'LANJUT SCAN',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 1.2,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            // Back to Login Button
            TextButton(
              onPressed: () => Get.offNamed(AppRoutes.login),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: Text(
                'Masuk',
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF8B5CF6),
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildScannerPanel(Color textColor, Color subtitleColor, bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              icon: Icon(Icons.arrow_back_ios_new_rounded, color: textColor, size: 18),
              onPressed: () => setState(() => _showScanner = false),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                'Scan QR Anak',
                style: GoogleFonts.plusJakartaSans(
                  color: textColor,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Buka menu "Sambungkan ke Orang Tua" di akun anak, lalu arahkan kamera ke QR.',
          style: GoogleFonts.plusJakartaSans(color: subtitleColor, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 16),
        Container(
          height: 380,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFF6366F1).withValues(alpha: 0.4),
              width: 1.5,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _scannerController,
                onDetect: _onDetect,
              ),
              if (_isLoading)
                Container(
                  color: Colors.black54,
                  child: const Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFF8B5CF6),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.qr_code_scanner_rounded,
              color: Color(0xFF6366F1),
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'QR terdeteksi otomatis',
              style: TextStyle(color: subtitleColor, fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPasswordRequirements(String password, bool isDark) {
    final hasUppercase = RegExp(r'[A-Z]').hasMatch(password);
    final hasLowercase = RegExp(r'[a-z]').hasMatch(password);
    final hasNumber = RegExp(r'[0-9]').hasMatch(password);
    final hasSpecialChar = RegExp(r'[!@#\$%^&*(),.?":{}|<>]').hasMatch(password);

    final activeColor = const Color(0xFF10B981);
    final inactiveColor = isDark ? Colors.white38 : Colors.black38;
    final txtColor = isDark ? Colors.white70 : Colors.black87;

    Widget buildItem(String label, bool isMet) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Icon(
              isMet ? Icons.check_circle_rounded : Icons.radio_button_off_rounded,
              color: isMet ? activeColor : inactiveColor,
              size: 15,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isMet ? activeColor : txtColor,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildItem('Huruf besar (A-Z)', hasUppercase),
          buildItem('Huruf kecil (a-z)', hasLowercase),
          buildItem('Angka (0-9)', hasNumber),
          buildItem('Karakter khusus (!@#\$%^&* dll)', hasSpecialChar),
        ],
      ),
    );
  }
}
