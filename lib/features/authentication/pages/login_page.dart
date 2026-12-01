import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../app/routes/app_routes.dart';
import '../../../core/models/user_model.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/session_service.dart';
import '../../../core/services/user_service.dart';
import '../../../core/services/notification_listener_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/localization/app_localization.dart';
import '../../schools/services/school_service.dart';
import '../widgets/auth_background.dart';
import '../widgets/language_toggle_button.dart';
import '../widgets/theme_toggle_button.dart';
import '../widgets/auth_illustration_panel.dart';
import 'parent_register_page.dart';
import '../../../core/config/app_version.dart';
import '../../../core/utils/url_strategy_helper.dart';

class LoginPage extends StatefulWidget {
  final bool initialIsRegister;
  const LoginPage({super.key, this.initialIsRegister = false});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  // Mode toggle (Login vs Register)
  late bool _isRegistering;

  // Services
  final authService = AuthService();
  final userService = UserService();
  final schoolService = SchoolService();
  final ScrollController _scrollController = ScrollController();

  // ── Login Controllers & State ──
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  bool _rememberMe = true;
  String? _schoolLogoBase64;
  String? _schoolName;

  // ── Register Controllers & State ──
  String selectedRole = 'school_admin';
  final regNamaController = TextEditingController();
  final regKodeController = TextEditingController();
  final regNipNisController = TextEditingController();
  final regEmailController = TextEditingController();
  final regPasswordController = TextEditingController();
  final regConfirmPasswordController = TextEditingController();
  bool _obscureRegPassword = true;
  bool _obscureRegConfirmPassword = true;
  List<Map<String, dynamic>> _sekolahList = [];
  Map<String, dynamic>? _selectedSekolah;
  bool _loadingSekolah = false;

  @override
  void initState() {
    super.initState();
    _isRegistering = widget.initialIsRegister;
    _loadLastEmail();
    _loadCachedSchoolLogo();
    _loadSekolah();
    onBrowserPopState(() {
      if (mounted) {
        final currentUrl = Uri.base.path;
        final shouldRegister = currentUrl.contains('/register');
        if (_isRegistering != shouldRegister) {
          setState(() {
            _isRegistering = shouldRegister;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    emailController.dispose();
    passwordController.dispose();
    regNamaController.dispose();
    regKodeController.dispose();
    regNipNisController.dispose();
    regEmailController.dispose();
    regPasswordController.dispose();
    regConfirmPasswordController.dispose();
    super.dispose();
  }

  void _setAuthMode(bool isRegister) {
    if (_isRegistering == isRegister) return;
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() {
      _isRegistering = isRegister;
    });
    updateBrowserUrl(isRegister ? AppRoutes.register : AppRoutes.login);
  }

  Future<void> _loadSekolah() async {
    setState(() => _loadingSekolah = true);
    try {
      final list = await schoolService.getAllSchools();
      if (mounted) {
        setState(() {
          _sekolahList = list;
          _loadingSekolah = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading sekolah: $e');
      if (mounted) setState(() => _loadingSekolah = false);
    }
  }

  Future<void> _loadSelectedSchoolLogo(String schoolId) async {
    try {
      final doc = await FirebaseFirestore.instance.collection('schools').doc(schoolId).get();
      if (doc.exists && mounted) {
        setState(() {
          _schoolLogoBase64 = doc.data()?['logoBase64'] as String?;
        });
      }
    } catch (e) {
      debugPrint('Error loading school logo: $e');
    }
  }

  String get _nipNisLabel {
    if (selectedRole == 'teacher') {
      return AppLocalization.nipLabel;
    } else if (selectedRole == 'student') {
      return AppLocalization.nisLabel;
    }
    return 'NIP / NIS';
  }

  Future<void> _loadLastEmail() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final remember = prefs.getBool('remember_me') ?? true;
      final lastEmail = prefs.getString('last_logged_in_email');
      if (mounted) {
        setState(() {
          _rememberMe = remember;
          if (remember && lastEmail != null && lastEmail.isNotEmpty) {
            emailController.text = lastEmail;
          }
        });
      }
    } catch (e) {
      debugPrint('Error loading last email: $e');
    }
  }

  Future<void> _loadCachedSchoolLogo() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedSchoolId = prefs.getString('last_school_id');
      final cachedSchoolName = prefs.getString('last_school_name');

      if (cachedSchoolName != null && cachedSchoolName.isNotEmpty && mounted) {
        setState(() {
          _schoolName = cachedSchoolName;
        });
      }

      if (cachedSchoolId != null && cachedSchoolId.isNotEmpty) {
        final schoolDoc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(cachedSchoolId)
            .get();
        if (schoolDoc.exists && mounted) {
          final schoolData = schoolDoc.data();
          setState(() {
            _schoolLogoBase64 = schoolData?['logoBase64'] as String?;
            final schoolName = schoolData?['namaSekolah'] as String?;
            if (schoolName != null && schoolName.isNotEmpty) {
              _schoolName = schoolName;
              prefs.setString('last_school_name', schoolName);
            }
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _schoolName = null;
            _schoolLogoBase64 = null;
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading cached school logo/name: $e');
    }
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
        isSuccess ? Icons.check_circle_outline_rounded : Icons.warning_amber_rounded,
        color: Colors.white,
        size: 28,
      ),
      margin: const EdgeInsets.all(16),
      borderRadius: 16,
      backgroundColor: isSuccess ? const Color(0xFF10B981) : const Color(0xFFEF4444),
      duration: const Duration(seconds: 3),
      snackPosition: SnackPosition.TOP,
      barBlur: 8,
      boxShadows: [
        BoxShadow(
          color: (isSuccess ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.3),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  void _showError(String message) {
    _showNotification(
      title: AppLocalization.isIndonesian ? 'Pemberitahuan' : 'Notification',
      message: message,
      isSuccess: false,
    );
  }

  Future<void> _showWebAccessWarningModal({
    required String title,
    required String badgeText,
    required String message,
    required String tipText,
  }) async {
    if (!mounted) return;
    final isDark = AuthBackground.isDarkMode.value;
    final bgColor = isDark ? const Color(0xFF13102A) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
    final subTextColor = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF475569);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final tipBgColor = isDark
        ? const Color(0xFF6366F1).withValues(alpha: 0.12)
        : const Color(0xFFEEF2FF);
    final tipBorderColor = isDark
        ? const Color(0xFF818CF8).withValues(alpha: 0.25)
        : const Color(0xFFC7D2FE);

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderColor, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.22 : 0.14),
                    blurRadius: 32,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFF59E0B), Color(0xFFEF4444)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.phonelink_lock_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        color: Color(0xFFF59E0B),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      color: textColor,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      color: subTextColor,
                      fontSize: 13.5,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: tipBgColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: tipBorderColor),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.smartphone_rounded,
                          color: Color(0xFF6366F1),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tipText,
                            style: GoogleFonts.poppins(
                              color: textColor.withValues(alpha: 0.88),
                              fontSize: 12.5,
                              height: 1.45,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6366F1),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        AppLocalization.isIndonesian ? 'Mengerti' : 'Got It',
                        style: GoogleFonts.poppins(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ─── LOGIN HANDLER ──────────────────────────────────────────────────────────
  Future<void> _handleLogin() async {
    final email = emailController.text.trim();
    final password = passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showNotification(
        title: AppLocalization.loginIncomplete,
        message: AppLocalization.loginIncompleteMsg,
        isSuccess: false,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      QuerySnapshot<Map<String, dynamic>>? userQuery;
      try {
        userQuery = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: email)
            .limit(1)
            .get();
      } catch (e) {
        debugPrint('Pre-login user query bypassed: $e');
      }

      UserCredential credential;

      if (userQuery != null && userQuery.docs.isNotEmpty) {
        final doc = userQuery.docs.first;
        final userData = doc.data();
        final firestorePassword = userData['password'] as String?;
        final tempPassword = userData['tempPassword'] as String?;
        final bool isActive = userData['isActive'] ?? true;

        if (!isActive) {
          if (mounted) setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalization.accountDisabled),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 6),
            ),
          );
          return;
        }

        if (tempPassword != null && tempPassword == password) {
          credential = await authService.login(
            email: email,
            password: firestorePassword ?? '',
          );
          await credential.user!.updatePassword(password);
          await doc.reference.update({
            'password': password,
            'tempPassword': FieldValue.delete(),
          });
        } else if (tempPassword != null && tempPassword != password) {
          if (mounted) setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalization.passwordResetByAdmin),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 5),
            ),
          );
          return;
        } else {
          credential = await authService.login(
            email: email,
            password: password,
          );
          await doc.reference.update({'password': password});
        }
      } else {
        credential = await authService.login(
          email: email,
          password: password,
        );
      }

      final uid = credential.user!.uid;
      final userData = await userService.getUserById(uid);

      if (userData == null) {
        throw ('User data not found');
      }

      SessionService.currentUser = UserModel.fromMap(uid, userData);
      NotificationListenerService().startListening();
      PushNotificationService().registerUserDevice();

      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('remember_me', _rememberMe);
        if (_rememberMe) {
          await prefs.setString('last_logged_in_email', email);
        } else {
          await prefs.remove('last_logged_in_email');
        }

        final schoolId = SessionService.currentUser?.schoolId;
        if (schoolId != null && schoolId.isNotEmpty) {
          await prefs.setString('last_school_id', schoolId);
          final schoolDoc = await FirebaseFirestore.instance.collection('schools').doc(schoolId).get();
          if (schoolDoc.exists) {
            final schoolData = schoolDoc.data();
            final sName = schoolData?['namaSekolah'] as String?;
            if (sName != null && sName.isNotEmpty) {
              await prefs.setString('last_school_name', sName);
            }
          }
        } else {
          await prefs.remove('last_school_id');
          await prefs.remove('last_school_name');
        }
      } catch (e) {
        debugPrint('Error saving last email/school: $e');
      }

      String role = (userData['role'] ?? '').toString().trim().toLowerCase();
      if (role == 'superadmin' || role == 'super-admin' || role == 'super_admin') {
        role = 'super_admin';
      } else if (role == 'schooladmin' || role == 'school-admin' || role == 'school_admin') {
        role = 'school_admin';
      }

      final isMobileWeb =
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS;

      if (kIsWeb && role == 'student' && !isMobileWeb) {
        await FirebaseAuth.instance.signOut();
        if (mounted) setState(() => _isLoading = false);
        await _showWebAccessWarningModal(
          badgeText: AppLocalization.isIndonesian
              ? 'Akses Laptop / Desktop Dibatasi'
              : 'Desktop Access Restricted',
          title: AppLocalization.isIndonesian
              ? 'Login Murid Khusus Melalui HP'
              : 'Student Login Is Mobile-Only',
          message: AppLocalization.isIndonesian
              ? 'Akun murid tidak dapat digunakan untuk login melalui browser laptop atau komputer.'
              : 'Student accounts cannot be used to log in from a laptop or desktop browser.',
          tipText: AppLocalization.isIndonesian
              ? 'Silakan buka halaman ini menggunakan browser di HP Anda atau login melalui aplikasi mobile.'
              : 'Please open this page in your phone browser or log in using the mobile app.',
        );
        return;
      }

      if (kIsWeb &&
          role != 'super_admin' &&
          role != 'school_admin' &&
          role != 'teacher' &&
          role != 'officer' &&
          role != 'tu' &&
          role != 'librarian' &&
          role != 'student') {
        await FirebaseAuth.instance.signOut();
        if (mounted) setState(() => _isLoading = false);
        await _showWebAccessWarningModal(
          badgeText: AppLocalization.isIndonesian
              ? 'Akses Website Terbatas'
              : 'Restricted Web Access',
          title: AppLocalization.isIndonesian
              ? 'Akun Tidak Diizinkan di Website'
              : 'Account Not Permitted on Website',
          message: AppLocalization.isIndonesian
              ? 'Akses website hanya diperuntukkan bagi Admin, Guru, Officer, TU, Pustakawan, dan Murid (via HP).'
              : 'Website access is only permitted for Admins, Teachers, Officers, TU, Librarians, and Students (on mobile).',
          tipText: AppLocalization.isIndonesian
              ? 'Silakan gunakan aplikasi mobile untuk masuk menggunakan akun Anda.'
              : 'Please use the mobile app to sign in with your account.',
        );
        return;
      }

      if (!mounted) return;

      _showNotification(
        title: AppLocalization.loginSuccess,
        message: AppLocalization.loginSuccessMsg,
        isSuccess: true,
      );

      await Future.delayed(const Duration(milliseconds: 1000));
      if (!mounted) return;

      String targetRoute = '';
      dynamic targetArgs;

      switch (role) {
        case 'super_admin':
          targetRoute = AppRoutes.superAdmin;
          break;
        case 'school_admin':
          targetRoute = AppRoutes.schoolAdmin;
          break;
        case 'teacher':
          targetRoute = AppRoutes.teacher;
          break;
        case 'student':
          targetRoute = AppRoutes.student;
          break;
        case 'parent':
          if (userData['schoolId'] == null || (userData['schoolId'] as String).isEmpty) {
            targetRoute = AppRoutes.parentRegister;
            targetArgs = {'showScanner': true};
          } else {
            targetRoute = AppRoutes.parent;
          }
          break;
        case 'officer':
          targetRoute = AppRoutes.officerDashboard;
          break;
        case 'tu':
          targetRoute = AppRoutes.tuDashboard;
          break;
        case 'librarian':
          targetRoute = AppRoutes.librarianDashboard;
          break;
        default:
          throw ('Unknown role');
      }

      Get.offAllNamed(targetRoute, arguments: targetArgs);
    } catch (e) {
      debugPrint('LOGIN ERROR: $e');
      String errorMessage = AppLocalization.loginDefaultError;
      if (e.toString().contains('user-not-found')) {
        errorMessage = AppLocalization.accountNotFound;
      } else if (e.toString().contains('wrong-password')) {
        errorMessage = AppLocalization.wrongPassword;
      } else if (e.toString().contains('invalid-email')) {
        errorMessage = AppLocalization.invalidEmail;
      } else if (e.toString().contains('Exception:')) {
        errorMessage = e.toString().replaceFirst('Exception: ', '');
      }

      _showNotification(
        title: AppLocalization.loginFailed,
        message: errorMessage,
        isSuccess: false,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ─── REGISTER HANDLERS ──────────────────────────────────────────────────────
  Future<void> _onRegister() async {
    if (selectedRole == 'parent') {
      Get.to(() => const ParentRegisterPage());
      return;
    }

    if (regEmailController.text.trim().isEmpty || regPasswordController.text.trim().isEmpty) {
      _showError('Email dan password wajib diisi.');
      return;
    }

    if (regPasswordController.text != regConfirmPasswordController.text) {
      _showError('Password tidak cocok.');
      return;
    }

    // Kode Rahasia Super Admin
    if (selectedRole == 'school_admin' && regKodeController.text.trim() == '081987') {
      if (regNamaController.text.trim().isEmpty) {
        _showError('Nama lengkap wajib diisi.');
        return;
      }
      setState(() => _isLoading = true);
      try {
        await _registerSuperAdmin();
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
      return;
    }

    if (_selectedSekolah == null) {
      _showError('Silakan pilih sekolah Anda.');
      return;
    }

    if (selectedRole == 'school_admin') {
      if (regNamaController.text.trim().isEmpty) {
        _showError('Nama lengkap wajib diisi.');
        return;
      }
      if (regKodeController.text.trim().isEmpty) {
        _showError('Kode registrasi wajib diisi.');
        return;
      }
    } else {
      if (regNipNisController.text.trim().isEmpty) {
        _showError('$_nipNisLabel wajib diisi.');
        return;
      }
    }

    setState(() => _isLoading = true);
    try {
      if (selectedRole == 'school_admin') {
        await _registerAdmin();
      } else if (selectedRole == 'teacher') {
        await _registerGuru();
      } else if (selectedRole == 'student') {
        await _registerMurid();
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _registerSuperAdmin() async {
    try {
      final credential = await authService.register(
        email: regEmailController.text.trim(),
        password: regPasswordController.text.trim(),
      );

      await userService.createUser(
        uid: credential.user!.uid,
        email: regEmailController.text.trim(),
        nama: regNamaController.text.trim(),
        role: 'super_admin',
        schoolId: 'SYS_ADMIN',
        password: regPasswordController.text.trim(),
      );

      if (mounted) {
        _showNotification(
          title: 'Akses Rahasia Berhasil',
          message: 'Akun Super Admin berhasil dibuat!',
          isSuccess: true,
        );
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) _setAuthMode(false);
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _registerAdmin() async {
    try {
      final school = _selectedSekolah!;
      if (school['kodeAdmin'] != regKodeController.text.trim()) {
        throw ('Kode administrator tidak valid');
      }

      final credential = await authService.register(
        email: regEmailController.text.trim(),
        password: regPasswordController.text.trim(),
      );

      await userService.createUser(
        uid: credential.user!.uid,
        email: regEmailController.text.trim(),
        nama: regNamaController.text.trim(),
        role: 'school_admin',
        schoolId: school['schoolId'],
        password: regPasswordController.text.trim(),
      );

      if (mounted) {
        _showNotification(
          title: 'Registrasi Berhasil',
          message: 'Pendaftaran admin sekolah berhasil! Silakan masuk.',
          isSuccess: true,
        );
        emailController.text = regEmailController.text.trim();
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) _setAuthMode(false);
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _registerGuru() async {
    try {
      final nip = regNipNisController.text.trim();
      final schoolId = _selectedSekolah!['schoolId'] as String;

      final teacher = await schoolService.getTeacherByNip(schoolId: schoolId, nip: nip);
      if (teacher == null) throw ('NIP tidak ditemukan di sekolah yang dipilih');
      if (teacher['aktif'] != true) throw ('Akun guru dinonaktifkan oleh sekolah');
      if (teacher['sudahRegister'] == true) throw ('NIP Guru sudah terdaftar');

      final credential = await authService.register(
        email: regEmailController.text.trim(),
        password: regPasswordController.text.trim(),
      );
      final uid = credential.user!.uid;

      await userService.createUser(
        uid: uid,
        email: regEmailController.text.trim(),
        nama: teacher['nama'],
        role: 'teacher',
        schoolId: schoolId,
        password: regPasswordController.text.trim(),
      );

      await schoolService.updateTeacherRegistration(
        schoolId: schoolId,
        teacherId: teacher['teacherId'],
        nama: teacher['nama'],
        uid: uid,
        email: regEmailController.text.trim(),
      );

      if (mounted) {
        _showNotification(
          title: 'Registrasi Berhasil',
          message: 'Registrasi guru atas nama ${teacher['nama']} berhasil!',
          isSuccess: true,
        );
        emailController.text = regEmailController.text.trim();
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) _setAuthMode(false);
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _registerMurid() async {
    try {
      final nis = regNipNisController.text.trim();
      final schoolId = _selectedSekolah!['schoolId'] as String;

      final student = await schoolService.getStudentByNis(schoolId: schoolId, nis: nis);
      if (student == null) throw ('NIS tidak ditemukan di sekolah yang dipilih');
      if (student['aktif'] != true) throw ('Akun murid dinonaktifkan oleh sekolah');
      if (student['sudahRegister'] == true) throw ('NIS Murid sudah terdaftar');

      final credential = await authService.register(
        email: regEmailController.text.trim(),
        password: regPasswordController.text.trim(),
      );
      final uid = credential.user!.uid;

      await userService.createUser(
        uid: uid,
        email: regEmailController.text.trim(),
        nama: student['nama'],
        role: 'student',
        schoolId: schoolId,
        password: regPasswordController.text.trim(),
      );

      await schoolService.updateStudentRegistration(
        schoolId: schoolId,
        studentId: student['studentId'],
        nama: student['nama'],
        uid: uid,
        email: regEmailController.text.trim(),
      );

      if (mounted) {
        _showNotification(
          title: 'Registrasi Berhasil',
          message: 'Registrasi murid atas nama ${student['nama']} berhasil!',
          isSuccess: true,
        );
        emailController.text = regEmailController.text.trim();
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) _setAuthMode(false);
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    }
  }

  void _showForgotPasswordDialog() {
    final resetEmailController = TextEditingController(text: emailController.text);
    bool isResetting = false;

    showDialog(
      context: context,
      builder: (dialogContext) {
        final isDark = AuthBackground.isDarkMode.value;
        final dialogBg = isDark ? const Color(0xFF1E1B4B) : Colors.white;
        final dialogBorder = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
        final titleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final subtitleColor = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
        final inputBg = isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.02);
        final inputBorder = isDark ? Colors.white.withValues(alpha: 0.15) : Colors.black.withValues(alpha: 0.15);
        final cancelBtnText = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
        final iconBg = isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03);

        return StatefulBuilder(
          builder: (context, setState) {
            return Dialog(
              backgroundColor: dialogBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: dialogBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: iconBg,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.lock_reset_rounded,
                        color: Color(0xFF6366F1),
                        size: 40,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      AppLocalization.resetPassword,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      AppLocalization.resetPasswordSubtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: subtitleColor,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: resetEmailController,
                      style: TextStyle(color: titleColor),
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: 'Email',
                        labelStyle: TextStyle(color: subtitleColor),
                        prefixIcon: Icon(Icons.email_outlined, color: subtitleColor),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: inputBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.5),
                        ),
                        filled: true,
                        fillColor: inputBg,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: isResetting ? null : () => Navigator.pop(dialogContext),
                            child: Text(
                              AppLocalization.cancelButton,
                              style: TextStyle(color: cancelBtnText, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              gradient: const LinearGradient(
                                colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                              ),
                            ),
                            child: ElevatedButton(
                              onPressed: isResetting
                                  ? null
                                  : () async {
                                      final email = resetEmailController.text.trim();
                                      if (email.isEmpty) {
                                        _showNotification(
                                          title: AppLocalization.loginIncomplete,
                                          message: AppLocalization.loginIncompleteMsg,
                                          isSuccess: false,
                                        );
                                        return;
                                      }
                                      setState(() => isResetting = true);
                                      try {
                                        await authService.sendPasswordResetEmail(email);
                                        if (dialogContext.mounted) {
                                          Navigator.pop(dialogContext);
                                          _showNotification(
                                            title: AppLocalization.emailSent,
                                            message: AppLocalization.emailSentMsg(email),
                                            isSuccess: true,
                                          );
                                        }
                                      } catch (e) {
                                        if (dialogContext.mounted) {
                                          String err = AppLocalization.loginDefaultError;
                                          if (e.toString().contains('user-not-found')) {
                                            err = AppLocalization.accountNotFound;
                                          } else if (e.toString().contains('invalid-email')) {
                                            err = AppLocalization.invalidEmail;
                                          } else if (e.toString().contains('Exception:')) {
                                            err = e.toString().replaceFirst('Exception: ', '');
                                          }
                                          _showNotification(
                                            title: AppLocalization.sendFailed,
                                            message: err,
                                            isSuccess: false,
                                          );
                                        }
                                      } finally {
                                        if (dialogContext.mounted) {
                                          setState(() => isResetting = false);
                                        }
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              ),
                              child: isResetting
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                      ),
                                    )
                                  : Text(
                                      AppLocalization.sendButton,
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showSchoolSearchBottomSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final isDark = AuthBackground.isDarkMode.value;
        final sheetBg = isDark ? const Color(0xFF1E1B4B) : Colors.white;
        final sheetBorder = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
        final titleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final inputStyleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final fieldFillColor = isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.02);
        final enabledBorderColor = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.12);
        final hintTextColor = isDark ? Colors.white.withValues(alpha: 0.4) : const Color(0xFF1E1B4B).withValues(alpha: 0.4);
        final searchIconColor = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
        final closeIconColor = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
        final notFoundIconColor = isDark ? Colors.white24 : Colors.black26;
        final notFoundTextColor = isDark ? Colors.white54 : Colors.black45;

        List<Map<String, dynamic>> filteredSekolah = List.from(_sekolahList);
        String searchQuery = '';

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.75,
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: sheetBorder)),
              ),
              padding: EdgeInsets.only(
                top: 16,
                left: 20,
                right: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 16,
              ),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.2) : Colors.black.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        AppLocalization.selectSchool,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: titleColor,
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: closeIconColor),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    style: TextStyle(color: inputStyleColor),
                    decoration: InputDecoration(
                      hintText: AppLocalization.searchSchool,
                      hintStyle: TextStyle(color: hintTextColor),
                      prefixIcon: Icon(Icons.search_rounded, color: searchIconColor),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: enabledBorderColor),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.5),
                      ),
                      filled: true,
                      fillColor: fieldFillColor,
                    ),
                    onChanged: (val) {
                      setModalState(() {
                        searchQuery = val.trim().toLowerCase();
                        filteredSekolah = _sekolahList.where((school) {
                          final name = (school['namaSekolah'] ?? '').toString().toLowerCase();
                          return name.contains(searchQuery);
                        }).toList();
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: filteredSekolah.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.search_off_rounded, size: 48, color: notFoundIconColor),
                                const SizedBox(height: 12),
                                Text(
                                  AppLocalization.schoolNotFound,
                                  style: TextStyle(color: notFoundTextColor),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            itemCount: filteredSekolah.length,
                            itemBuilder: (context, index) {
                              final school = filteredSekolah[index];
                              final isSelected = _selectedSekolah != null &&
                                  _selectedSekolah!['schoolId'] == school['schoolId'];

                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? const Color(0xFF6366F1).withValues(alpha: 0.15)
                                      : (isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.01)),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isSelected
                                        ? const Color(0xFF6366F1)
                                        : (isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.08)),
                                  ),
                                ),
                                child: ListTile(
                                  title: Text(
                                    school['namaSekolah'] ?? '',
                                    style: TextStyle(
                                      color: titleColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: school['domain'] != null
                                      ? Text(
                                          'ID: ${school['domain']}',
                                          style: TextStyle(color: hintTextColor, fontSize: 12),
                                        )
                                      : null,
                                  trailing: isSelected
                                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981))
                                      : Icon(Icons.chevron_right_rounded, color: isDark ? Colors.white38 : Colors.black26),
                                  onTap: () {
                                    setState(() {
                                      _selectedSekolah = school;
                                    });
                                    final sId = school['schoolId'] as String?;
                                    if (sId != null) {
                                      _loadSelectedSchoolLogo(sId);
                                    }
                                    Navigator.pop(context);
                                  },
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ─── BUILD ROOT ─────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppLocalization.currentLocale,
      builder: (context, _, __) {
        return ValueListenableBuilder<bool>(
          valueListenable: AuthBackground.isDarkMode,
          builder: (context, isDark, _) {
            return _buildContent(context, isDark);
          },
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, bool isDark) {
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
    final labelColor = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
    final iconMutedColor = isDark
        ? Colors.white.withValues(alpha: 0.5)
        : const Color(0xFF64748B);

    return PopScope(
      canPop: !_isRegistering,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isRegistering) {
          _setAuthMode(false);
        }
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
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
                                    // Left Column: Form with Smooth Slide Transition ONLY
                                    Expanded(
                                      flex: 12,
                                      child: ClipRect(
                                        child: SingleChildScrollView(
                                          controller: _scrollController,
                                          physics: const BouncingScrollPhysics(),
                                          padding: const EdgeInsets.fromLTRB(36, 28, 36, 28),
                                          child: _buildSlidingFormSwitcher(
                                            context: context,
                                            isDark: isDark,
                                            textColor: textColor,
                                            subtitleColor: subtitleColor,
                                            fieldFillColor: fieldFillColor,
                                            fieldBorderColor: fieldBorderColor,
                                            labelColor: labelColor,
                                            iconMutedColor: iconMutedColor,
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
                                    child: _buildSlidingFormSwitcher(
                                      context: context,
                                      isDark: isDark,
                                      textColor: textColor,
                                      subtitleColor: subtitleColor,
                                      fieldFillColor: fieldFillColor,
                                      fieldBorderColor: fieldBorderColor,
                                      labelColor: labelColor,
                                      iconMutedColor: iconMutedColor,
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
    ),
  );
}

  // ─── VERTICAL ELEGANT FORM SWITCHER (NAIK & TURUN) ─────────────────────────
  Widget _buildSlidingFormSwitcher({
    required BuildContext context,
    required bool isDark,
    required Color textColor,
    required Color subtitleColor,
    required Color fieldFillColor,
    required Color fieldBorderColor,
    required Color labelColor,
    required Color iconMutedColor,
  }) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 440),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (Widget? currentChild, List<Widget> previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: <Widget>[
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (Widget child, Animation<double> animation) {
        final isRegister = child.key == const ValueKey('register_form_key');
        final isEntering = (isRegister == _isRegistering);

        // Vertical movement: naik saat ke register, turun saat kembali ke login
        final double enterY = _isRegistering ? 0.12 : -0.12;
        final double exitY = _isRegistering ? -0.12 : 0.12;

        final verticalAnim = Tween<Offset>(
          begin: Offset(0.0, isEntering ? enterY : exitY),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ));

        final scaleAnim = Tween<double>(
          begin: 0.97,
          end: 1.0,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ));

        final fadeAnim = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.05, 1.0, curve: Curves.easeOut),
          reverseCurve: const Interval(0.0, 0.9, curve: Curves.easeIn),
        );

        return SlideTransition(
          position: verticalAnim,
          child: ScaleTransition(
            scale: scaleAnim,
            child: FadeTransition(
              opacity: fadeAnim,
              child: child,
            ),
          ),
        );
      },
      child: _isRegistering
          ? KeyedSubtree(
              key: const ValueKey('register_form_key'),
              child: _buildRegisterForm(
                context: context,
                isDark: isDark,
                textColor: textColor,
                subtitleColor: subtitleColor,
                fieldFillColor: fieldFillColor,
                fieldBorderColor: fieldBorderColor,
                labelColor: labelColor,
                iconMutedColor: iconMutedColor,
              ),
            )
          : KeyedSubtree(
              key: const ValueKey('login_form_key'),
              child: _buildLoginForm(
                context: context,
                isDark: isDark,
                textColor: textColor,
                subtitleColor: subtitleColor,
                fieldFillColor: fieldFillColor,
                fieldBorderColor: fieldBorderColor,
                iconMutedColor: iconMutedColor,
              ),
            ),
    );
  }

  // ─── LOGIN FORM CONTENT ─────────────────────────────────────────────────────
  Widget _buildLoginForm({
    required BuildContext context,
    required bool isDark,
    required Color textColor,
    required Color subtitleColor,
    required Color fieldFillColor,
    required Color fieldBorderColor,
    required Color iconMutedColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Brand Header (Logo + System Title)
        Row(
          children: [
            _schoolLogoBase64 != null && _schoolLogoBase64!.isNotEmpty
                ? Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                    child: ClipOval(
                      child: Image.memory(
                        base64Decode(_schoolLogoBase64!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _buildDefaultLogo(),
                      ),
                    ),
                  )
                : _buildDefaultLogo(),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _schoolName ?? 'SesiCermat School',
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

        const SizedBox(height: 24),

        // Hero Welcome Heading
        Text(
          AppLocalization.welcomeHeroTitle,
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
          AppLocalization.welcomeHeroSubtitle,
          style: GoogleFonts.plusJakartaSans(
            color: subtitleColor,
            fontSize: 13.5,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.1,
            height: 1.45,
          ),
        ),

        const SizedBox(height: 24),

        // Email Field (Smooth Pill)
        TextField(
          controller: emailController,
          style: GoogleFonts.plusJakartaSans(color: textColor, fontSize: 14, fontWeight: FontWeight.w500),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
          decoration: InputDecoration(
            hintText: AppLocalization.emailLabel,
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

        // Password Field (Smooth Pill)
        TextField(
          controller: passwordController,
          obscureText: _obscurePassword,
          style: GoogleFonts.plusJakartaSans(color: textColor, fontSize: 14, fontWeight: FontWeight.w500),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (!_isLoading) _handleLogin();
          },
          decoration: InputDecoration(
            hintText: AppLocalization.passwordLabel,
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

        const SizedBox(height: 10),

        // Remember Me & Forgot Password Row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: Checkbox(
                    value: _rememberMe,
                    activeColor: const Color(0xFF6366F1),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    side: BorderSide(color: iconMutedColor, width: 1.4),
                    onChanged: (val) {
                      setState(() => _rememberMe = val ?? false);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => setState(() => _rememberMe = !_rememberMe),
                  child: Text(
                    AppLocalization.rememberMe,
                    style: GoogleFonts.plusJakartaSans(
                      color: subtitleColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: _showForgotPasswordDialog,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                AppLocalization.forgotPassword,
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF6366F1),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 22),

        // Action Buttons Row (Login Pill + Slide to Register)
        Row(
          children: [
            // Vibrant Purple/Indigo Gradient Pill Button
            Container(
              height: 48,
              constraints: const BoxConstraints(minWidth: 140),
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
                onPressed: _isLoading ? null : _handleLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 32),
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
                        AppLocalization.loginButton,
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
            // Slide to Register Button
            TextButton(
              onPressed: () => _setAuthMode(true),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: Text(
                AppLocalization.registerNow,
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

        const SizedBox(height: 18),

        // Parent Registration Link
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => Get.toNamed(AppRoutes.parentRegister),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: RichText(
              text: TextSpan(
                text: AppLocalization.isParent,
                style: GoogleFonts.plusJakartaSans(
                  color: subtitleColor,
                  fontSize: 13,
                ),
                children: [
                  TextSpan(
                    text: AppLocalization.registerAsParent,
                    style: GoogleFonts.plusJakartaSans(
                      color: const Color(0xFF6366F1),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        const SizedBox(height: 14),

        // App Version Footer
        Align(
          alignment: Alignment.centerLeft,
          child: AppVersionText(
            color: isDark ? Colors.white30 : const Color(0xFF1E1B4B).withValues(alpha: 0.35),
            fontSize: 11.5,
          ),
        ),
      ],
    );
  }

  // ─── REGISTER FORM CONTENT ──────────────────────────────────────────────────
  Widget _buildRegisterForm({
    required BuildContext context,
    required bool isDark,
    required Color textColor,
    required Color subtitleColor,
    required Color fieldFillColor,
    required Color fieldBorderColor,
    required Color labelColor,
    required Color iconMutedColor,
  }) {
    final isParent = selectedRole == 'parent';
    final hasUppercase = RegExp(r'[A-Z]').hasMatch(regPasswordController.text);
    final hasLowercase = RegExp(r'[a-z]').hasMatch(regPasswordController.text);
    final hasNumber = RegExp(r'[0-9]').hasMatch(regPasswordController.text);
    final hasSpecialChar = RegExp(r'[!@#\$%^&*(),.?":{}|<>]').hasMatch(regPasswordController.text);
    final isPasswordValid = isParent || (hasUppercase && hasLowercase && hasNumber && hasSpecialChar);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Brand Header (Logo + System Title)
        Row(
          children: [
            _schoolLogoBase64 != null && _schoolLogoBase64!.isNotEmpty
                ? Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                    child: ClipOval(
                      child: Image.memory(
                        base64Decode(_schoolLogoBase64!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _buildDefaultLogo(),
                      ),
                    ),
                  )
                : _buildDefaultLogo(),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _selectedSekolah != null
                    ? (_selectedSekolah!['namaSekolah'] ?? 'SesiCermat School')
                    : (_schoolName ?? 'SesiCermat School'),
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

        // Hero Welcome Heading
        Text(
          AppLocalization.isIndonesian ? 'Buat Akun Baru' : 'Create New Account',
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
          AppLocalization.registerSubtitle,
          style: GoogleFonts.plusJakartaSans(
            color: subtitleColor,
            fontSize: 13.5,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.1,
            height: 1.45,
          ),
        ),

        const SizedBox(height: 18),

        // Role Selector
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            AppLocalization.selectRole,
            style: TextStyle(
              color: labelColor,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Row(
          children: [
            _buildRoleCard(
              title: AppLocalization.schoolAdmin,
              icon: Icons.admin_panel_settings_rounded,
              value: 'school_admin',
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            _buildRoleCard(
              title: AppLocalization.teacher,
              icon: Icons.school_rounded,
              value: 'teacher',
              isDark: isDark,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _buildRoleCard(
              title: AppLocalization.student,
              icon: Icons.face_rounded,
              value: 'student',
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            _buildRoleCard(
              title: AppLocalization.isParent.trim(),
              icon: Icons.family_restroom_rounded,
              value: 'parent',
              isDark: isDark,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // School Selector
        if (selectedRole != 'parent')
          _loadingSekolah
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12.0),
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                )
              : InkWell(
                  onTap: _showSchoolSearchBottomSheet,
                  borderRadius: BorderRadius.circular(22),
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: AppLocalization.selectSchool,
                      labelStyle: TextStyle(color: labelColor, fontSize: 13),
                      prefixIcon: Icon(Icons.account_balance_rounded, color: iconMutedColor, size: 20),
                      suffixIcon: Icon(Icons.arrow_drop_down_rounded, color: iconMutedColor, size: 26),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide(color: fieldBorderColor),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
                      ),
                      filled: true,
                      fillColor: fieldFillColor,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    child: Text(
                      _selectedSekolah != null
                          ? (_selectedSekolah!['namaSekolah'] ?? '')
                          : AppLocalization.chooseSchool,
                      style: TextStyle(
                        color: _selectedSekolah != null ? textColor : labelColor,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),

        if (selectedRole != 'parent') const SizedBox(height: 12),

        // Fields School Admin
        if (selectedRole == 'school_admin') ...[
          TextField(
            controller: regNamaController,
            style: TextStyle(color: textColor, fontSize: 14),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: AppLocalization.fullName,
              labelStyle: TextStyle(color: labelColor, fontSize: 13),
              prefixIcon: Icon(Icons.person_pin_rounded, color: iconMutedColor, size: 20),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: fieldBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: regKodeController,
            style: TextStyle(color: textColor, fontSize: 14),
            decoration: InputDecoration(
              labelText: AppLocalization.schoolCode,
              labelStyle: TextStyle(color: labelColor, fontSize: 13),
              prefixIcon: Icon(Icons.key_rounded, color: iconMutedColor, size: 20),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: fieldBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Fields Guru & Murid
        if (selectedRole == 'teacher' || selectedRole == 'student') ...[
          TextField(
            controller: regNipNisController,
            style: TextStyle(color: textColor, fontSize: 14),
            decoration: InputDecoration(
              labelText: _nipNisLabel,
              hintText: selectedRole == 'teacher' ? 'Masukkan NIP Anda' : 'Masukkan NIS Anda',
              hintStyle: TextStyle(color: iconMutedColor, fontSize: 13),
              labelStyle: TextStyle(color: labelColor, fontSize: 13),
              prefixIcon: Icon(Icons.badge_outlined, color: iconMutedColor, size: 20),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: fieldBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
        ],

        // Email & Password Fields
        if (selectedRole != 'parent') ...[
          TextField(
            controller: regEmailController,
            style: TextStyle(color: textColor, fontSize: 14),
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: AppLocalization.emailLabel,
              labelStyle: TextStyle(color: labelColor, fontSize: 13),
              prefixIcon: Icon(Icons.email_outlined, color: iconMutedColor, size: 20),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: fieldBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: regPasswordController,
            obscureText: _obscureRegPassword,
            style: TextStyle(color: textColor, fontSize: 14),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: AppLocalization.passwordLabel,
              labelStyle: TextStyle(color: labelColor, fontSize: 13),
              prefixIcon: Icon(Icons.lock_outline, color: iconMutedColor, size: 20),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureRegPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  color: iconMutedColor,
                  size: 20,
                ),
                onPressed: () => setState(() => _obscureRegPassword = !_obscureRegPassword),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: fieldBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          _buildPasswordRequirements(regPasswordController.text, isDark),
          const SizedBox(height: 12),
          TextField(
            controller: regConfirmPasswordController,
            obscureText: _obscureRegConfirmPassword,
            style: TextStyle(color: textColor, fontSize: 14),
            decoration: InputDecoration(
              labelText: AppLocalization.confirmPassword,
              labelStyle: TextStyle(color: labelColor, fontSize: 13),
              prefixIcon: Icon(Icons.lock_outline, color: iconMutedColor, size: 20),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureRegConfirmPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  color: iconMutedColor,
                  size: 20,
                ),
                onPressed: () => setState(() => _obscureRegConfirmPassword = !_obscureRegConfirmPassword),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: fieldBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.8),
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          const SizedBox(height: 20),
        ],

        // Action Buttons Row (Register Pill + Slide to Login)
        Row(
          children: [
            // Vibrant Purple/Indigo Gradient Pill Button
            Container(
              height: 48,
              constraints: const BoxConstraints(minWidth: 140),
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
                onPressed: (_isLoading || !isPasswordValid) ? null : _onRegister,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 32),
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
                        selectedRole == 'parent'
                            ? (AppLocalization.isIndonesian ? 'LANJUT' : 'CONTINUE')
                            : AppLocalization.registerButton,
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
            // Slide to Login Button
            TextButton(
              onPressed: () => _setAuthMode(false),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: Text(
                AppLocalization.isIndonesian ? 'Masuk' : 'Sign In',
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

  Widget _buildRoleCard({
    required String title,
    required IconData icon,
    required String value,
    required bool isDark,
  }) {
    final isSelected = selectedRole == value;
    final unselectedBg = isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.02);
    final unselectedBorder = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
    final unselectedTextColor = isDark ? Colors.white.withValues(alpha: 0.5) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
    final selectedTextColor = isDark ? Colors.white : const Color(0xFF1E1B4B);

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            selectedRole = value;
            _selectedSekolah = null;
            regNipNisController.clear();
            regNamaController.clear();
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF6366F1).withValues(alpha: 0.15) : unselectedBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? const Color(0xFF6366F1) : unselectedBorder,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: isSelected ? const Color(0xFF6366F1) : unselectedTextColor,
                size: 24,
              ),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isSelected ? selectedTextColor : unselectedTextColor,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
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

  Widget _buildDefaultLogo() {
    return Image.asset(
      'assets/icon/SCS.png',
      width: 44,
      height: 44,
      fit: BoxFit.contain,
    );
  }
}
