import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../../core/services/app_auth_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/widgets/double_back_to_exit.dart';
import '../../schools/services/school_service.dart';
import '../../authentication/widgets/auth_background.dart';
import '../widgets/app_update_settings_card.dart';
import 'school_users_detail_page.dart';

class RegisterSchoolPage extends StatefulWidget {
  const RegisterSchoolPage({super.key});

  @override
  State<RegisterSchoolPage> createState() => _RegisterSchoolPageState();
}

class _RegisterSchoolPageState extends State<RegisterSchoolPage> {
  final namaSekolahController = TextEditingController();
  final schoolIdController = TextEditingController();
  final _searchController = TextEditingController();

  final schoolService = SchoolService();
  final authService = AuthService();
  late final Stream<List<Map<String, dynamic>>> _schoolsStream;
  late final Stream<Map<String, List<String>>> _adminEmailsStream;

  // Selected plan defaults to free, but no longer customizable in UI
  String selectedPlan = 'free';
  String? generatedAdminCode;
  bool _isLoading = false;
  int _currentTab = 0; // 0 for Registration, 1 for Management
  String _searchQuery = '';
  int _currentPage = 1;
  int _perPage = 10;

  bool get _isDark => AuthBackground.isDarkMode.value;
  Color get _textColor => _isDark ? Colors.white : Colors.black;
  Color get _subTextColor => _isDark ? Colors.white.withValues(alpha: 0.5) : Colors.black.withValues(alpha: 0.6);
  Color get _cardBgColor => _isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white;
  Color get _borderColor => _isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
  Color get _inputFillColor => _isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.03);

  @override
  void initState() {
    super.initState();
    _schoolsStream = schoolService.getSchoolsStream();
    _adminEmailsStream = schoolService.getSchoolAdminEmailsStream();
  }

  @override
  void dispose() {
    namaSekolahController.dispose();
    schoolIdController.dispose();
    _searchController.dispose();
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

  String generateAdminCode() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return 'ADM-${timestamp.toString().substring(7)}';
  }

  Future<void> simpanSekolah() async {
    final namaSekolah = namaSekolahController.text.trim();
    final schoolId = schoolIdController.text.trim().toLowerCase();
    final domain = schoolId;

    if (namaSekolah.isEmpty || schoolId.isEmpty) {
      _showNotification(
        title: 'Gagal',
        message: 'Semua field wajib diisi',
        isSuccess: false,
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final adminCode = generateAdminCode();

      await schoolService.createSchool(
        schoolId: schoolId,
        namaSekolah: namaSekolah,
        domain: domain,
        kodeAdmin: adminCode,
        plan: 'free',
      );

      setState(() {
        generatedAdminCode = adminCode;
      });

      if (mounted) {
        _showNotification(
          title: 'Berhasil',
          message: 'Sekolah berhasil didaftarkan!',
          isSuccess: true,
        );
        namaSekolahController.clear();
        schoolIdController.clear();
      }
    } catch (e) {
      if (mounted) {
        _showNotification(
          title: 'Gagal Menyimpan',
          message: e.toString().replaceAll('Exception: ', ''),
          isSuccess: false,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }



  void _showQuotaDialog(Map<String, dynamic> school) {
    int? tempTeacherQuota = school['teacherQuota'] as int?;
    int? tempStudentQuota = school['studentQuota'] as int?;

    final teacherController = TextEditingController(
        text: tempTeacherQuota != null ? tempTeacherQuota.toString() : '');
    final studentController = TextEditingController(
        text: tempStudentQuota != null ? tempStudentQuota.toString() : '');

    bool isTeacherUnlimited = tempTeacherQuota == null;
    bool isStudentUnlimited = tempStudentQuota == null;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF151026),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 28,
                bottom: MediaQuery.of(context).viewInsets.bottom + 28,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'PENGATURAN KUOTA USER',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Atur batas kuota guru dan murid aktif untuk ${school['namaSekolah']}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 24),
                  
                  // Kuota Guru
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Kuota Guru',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Row(
                        children: [
                          const Text(
                            'Tidak Terbatas',
                            style: TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                          Checkbox(
                            value: isTeacherUnlimited,
                            activeColor: const Color(0xFF8B5CF6),
                            checkColor: Colors.white,
                            onChanged: (val) {
                              setModalState(() {
                                isTeacherUnlimited = val ?? false;
                                if (isTeacherUnlimited) {
                                  teacherController.clear();
                                }
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (!isTeacherUnlimited) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: teacherController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Masukkan batas kuota guru...',
                        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0xFF8B5CF6), width: 1.5),
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.02),
                      ),
                    ),
                  ],
                  
                  const SizedBox(height: 24),
                  
                  // Kuota Murid
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Kuota Murid Aktif',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Row(
                        children: [
                          const Text(
                            'Tidak Terbatas',
                            style: TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                          Checkbox(
                            value: isStudentUnlimited,
                            activeColor: const Color(0xFF8B5CF6),
                            checkColor: Colors.white,
                            onChanged: (val) {
                              setModalState(() {
                                isStudentUnlimited = val ?? false;
                                if (isStudentUnlimited) {
                                  studentController.clear();
                                }
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (!isStudentUnlimited) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: studentController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Masukkan batas kuota murid...',
                        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0xFF8B5CF6), width: 1.5),
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.02),
                      ),
                    ),
                  ],
                  
                  const SizedBox(height: 32),
                  Container(
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFFD946EF)],
                      ),
                    ),
                    child: ElevatedButton(
                      onPressed: () async {
                        final teacherText = teacherController.text.trim();
                        final studentText = studentController.text.trim();
                        
                        final int? tQuota = isTeacherUnlimited ? null : int.tryParse(teacherText);
                        final int? sQuota = isStudentUnlimited ? null : int.tryParse(studentText);
                        
                        if (!isTeacherUnlimited && (tQuota == null || tQuota <= 0)) {
                          _showNotification(
                            title: 'Gagal',
                            message: 'Kuota guru harus berupa angka positif',
                            isSuccess: false,
                          );
                          return;
                        }
                        
                        if (!isStudentUnlimited && (sQuota == null || sQuota <= 0)) {
                          _showNotification(
                            title: 'Gagal',
                            message: 'Kuota murid harus berupa angka positif',
                            isSuccess: false,
                          );
                          return;
                        }
                        
                        Navigator.pop(context);
                        setState(() => _isLoading = true);
                        try {
                          await schoolService.updateSchoolQuotas(
                            domain: school['domain'],
                            teacherQuota: tQuota,
                            studentQuota: sQuota,
                          );
                          _showNotification(
                            title: 'Berhasil',
                            message: 'Kuota user untuk ${school['namaSekolah']} berhasil disimpan!',
                            isSuccess: true,
                          );
                        } catch (e) {
                          final cleanMsg = e.toString()
                              .replaceAll('Exception: ', '')
                              .replaceAll('Exception ', '');
                          _showNotification(
                            title: 'Gagal',
                            message: cleanMsg,
                            isSuccess: false,
                          );
                        } finally {
                          setState(() => _isLoading = false);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'SIMPAN PERUBAHAN',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          letterSpacing: 1.0,
                        ),
                      ),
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

  Future<void> _toggleBypassScheduleLock(Map<String, dynamic> school) async {
    final bool currentBypass = school['allowBypassScheduleLock'] ?? false;
    final bool nextBypass = !currentBypass;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateBypassScheduleLock(
        domain: school['domain'],
        allowBypass: nextBypass,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextBypass 
            ? 'Bypass kunci jadwal ${school['namaSekolah']} diaktifkan!' 
            : 'Kunci jadwal ${school['namaSekolah']} diaktifkan kembali!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleImportExcelTeacher(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableImportExcelTeacher'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateImportExcelTeacherToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Import Excel Guru ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Import Excel Guru ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleImportExcelStudent(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableImportExcelStudent'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateImportExcelStudentToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Import Excel Murid ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Import Excel Murid ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleScheduleFeatures(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableScheduleFeatures'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateScheduleFeaturesToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Jadwal ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Jadwal ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleStudentAttendanceRecap(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableStudentAttendanceRecap'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateStudentAttendanceRecapToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Rekap Absensi Siswa ${school['namaSekolah']} diaktifkan!' 
            : 'Rekap Absensi Siswa ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleTeacherAttendanceRecap(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableTeacherAttendanceRecap'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateTeacherAttendanceRecapToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Rekap Absensi Guru ${school['namaSekolah']} diaktifkan!' 
            : 'Rekap Absensi Guru ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleERapor(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableERapor'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateERaporToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur E-Rapor ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur E-Rapor ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleRealtimeControl(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableRealtimeControl'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateRealtimeControlToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Realtime Control (Ujian Online) ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Realtime Control (Ujian Online) ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleSemesterRealtimeControl(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableSemesterRealtimeControl'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateSemesterRealtimeControlToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Realtime Control (Ujian Semester) ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Realtime Control (Ujian Semester) ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleOnlineExam(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableOnlineExam'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateOnlineExamToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Ujian Online ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Ujian Online ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleChat(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableChat'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateChatToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Chat ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Chat ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleStudentLeaveRequest(Map<String, dynamic> school) async {
    final bool currentEnabled = school['enableStudentLeaveRequest'] ?? false;
    final bool nextEnabled = !currentEnabled;
    
    setState(() => _isLoading = true);
    try {
      await schoolService.updateStudentLeaveRequestToggle(
        domain: school['domain'],
        enabled: nextEnabled,
      );
      _showNotification(
        title: 'Berhasil',
        message: nextEnabled 
            ? 'Fitur Surat Izin Siswa ${school['namaSekolah']} diaktifkan!' 
            : 'Fitur Surat Izin Siswa ${school['namaSekolah']} dinonaktifkan!',
        isSuccess: true,
      );
    } catch (e) {
      _showNotification(
        title: 'Gagal',
        message: e.toString(),
        isSuccess: false,
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _handleResetPassword(Map<String, dynamic> school) async {
    setState(() => _isLoading = true);
    try {
      final admin = await schoolService.getSchoolAdmin(school['domain']);
      setState(() => _isLoading = false);

      if (!mounted) return;

      if (admin == null) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: const Color(0xFF151026),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Admin Belum Terdaftar', style: TextStyle(color: Colors.white)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Admin untuk sekolah ${school['namaSekolah']} belum mendaftar di sistem.',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kode Registrasi Admin:',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              school['kodeAdmin'] ?? '-',
                              style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, color: Colors.white70),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: school['kodeAdmin'] ?? ''));
                          _showNotification(
                            title: 'Disalin',
                            message: 'Kode admin disalin ke clipboard',
                            isSuccess: true,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Tutup', style: TextStyle(color: Colors.white70)),
              ),
            ],
          ),
        );
      } else {
        final email = admin['email'] ?? '';
        final nama = admin['nama'] ?? '';

        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: const Color(0xFF151026),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Reset Password Admin', style: TextStyle(color: Colors.white)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kirim email instruksi reset password kepada admin sekolah:',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
                ),
                const SizedBox(height: 16),
                Text('Nama: $nama', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                Text('Email: $email', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal', style: TextStyle(color: Colors.white70)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () async {
                  Navigator.pop(context);
                  setState(() => _isLoading = true);
                  try {
                    await authService.sendPasswordResetEmail(email);
                    _showNotification(
                      title: 'Berhasil',
                      message: 'Email reset password telah dikirim ke $email',
                      isSuccess: true,
                    );
                  } catch (e) {
                    _showNotification(
                      title: 'Gagal',
                      message: e.toString(),
                      isSuccess: false,
                    );
                  } finally {
                    setState(() => _isLoading = false);
                  }
                },
                child: const Text('Kirim Email Reset', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      _showNotification(
        title: 'Error',
        message: e.toString(),
        isSuccess: false,
      );
    }
  }

  void _confirmDeleteSchool(Map<String, dynamic> school) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: const Color(0xFF151026),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Warning icon
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.delete_forever_rounded,
                    color: Color(0xFFEF4444),
                    size: 44,
                  ),
                ),
                const SizedBox(height: 20),

                // Title
                const Text(
                  'Hapus Sekolah?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),

                // School name badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withOpacity(0.08),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withOpacity(0.3),
                    ),
                  ),
                  child: Text(
                    school['namaSekolah'] ?? 'Sekolah',
                    style: const TextStyle(
                      color: Color(0xFFEF4444),
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 16),

                // Warning description
                const Text(
                  'Tindakan ini akan menghapus semua data sekolah, murid, guru, dan riwayat terkait secara PERMANEN dan tidak dapat dikembalikan.',
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 13,
                    height: 1.6,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),

                // Action buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: BorderSide(color: Colors.white.withOpacity(0.15)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          foregroundColor: Colors.white,
                          shadowColor: Colors.transparent,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _showSecretCodeVerification(school);
                        },
                        child: const Text(
                          'Lanjutkan',
                          style: TextStyle(fontWeight: FontWeight.bold),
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
  }

  void _showSecretCodeVerification(Map<String, dynamic> school) {
    final codeController = TextEditingController();
    bool obscureCode = true;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              backgroundColor: const Color(0xFF151026),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Shield icon
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        color: Color(0xFFF59E0B),
                        size: 44,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Title
                    const Text(
                      'Verifikasi Keamanan',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),

                    const Text(
                      'Masukkan kode rahasia Super Admin untuk mengkonfirmasi penghapusan permanen ini.',
                      style: TextStyle(
                        color: Colors.white60,
                        fontSize: 13,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),

                    // Secret code input
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: errorText != null
                              ? const Color(0xFFEF4444)
                              : Colors.white.withOpacity(0.12),
                        ),
                      ),
                      child: TextField(
                        controller: codeController,
                        obscureText: obscureCode,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 6,
                        ),
                        textAlign: TextAlign.center,
                        decoration: InputDecoration(
                          hintText: '••••••',
                          hintStyle: TextStyle(
                            color: Colors.white.withOpacity(0.25),
                            letterSpacing: 6,
                            fontSize: 18,
                          ),
                          prefixIcon: Icon(
                            Icons.lock_outline_rounded,
                            color: errorText != null
                                ? const Color(0xFFEF4444)
                                : const Color(0xFFF59E0B),
                            size: 20,
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureCode
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: Colors.white38,
                              size: 20,
                            ),
                            onPressed: () {
                              setModalState(() => obscureCode = !obscureCode);
                            },
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                        ),
                        onChanged: (_) {
                          if (errorText != null) {
                            setModalState(() => errorText = null);
                          }
                        },
                      ),
                    ),

                    // Error message
                    if (errorText != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: Color(0xFFEF4444),
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            errorText!,
                            style: const TextStyle(
                              color: Color(0xFFEF4444),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 24),

                    // Buttons
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: BorderSide(color: Colors.white.withOpacity(0.15)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            onPressed: () {
                              codeController.dispose();
                              Navigator.pop(dialogContext);
                            },
                            child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFEF4444),
                              foregroundColor: Colors.white,
                              shadowColor: Colors.transparent,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            onPressed: () async {
                              const secretCode = '081987';
                              if (codeController.text.trim() != secretCode) {
                                setModalState(() {
                                  errorText = 'Kode rahasia tidak valid!';
                                });
                                return;
                              }

                              // Code correct — proceed
                              codeController.dispose();
                              Navigator.pop(dialogContext);
                              setState(() => _isLoading = true);
                              try {
                                await schoolService.deleteSchool(school['domain']);
                                _showNotification(
                                  title: 'Berhasil',
                                  message: 'Sekolah "${school['namaSekolah']}" berhasil dihapus!',
                                  isSuccess: true,
                                );
                              } catch (e) {
                                _showNotification(
                                  title: 'Gagal',
                                  message: e.toString(),
                                  isSuccess: false,
                                );
                              } finally {
                                setState(() => _isLoading = false);
                              }
                            },
                            child: const Text(
                              'Hapus',
                              style: TextStyle(fontWeight: FontWeight.bold),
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

  Widget _buildTabButton(int index, String label, IconData icon) {
    final isSelected = _currentTab == index;
    final activeTabBg = _isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06);
    final activeTabBorder = _isDark ? Colors.white.withValues(alpha: 0.15) : Colors.black.withValues(alpha: 0.1);
    final tabTextColor = isSelected ? _textColor : _textColor.withValues(alpha: 0.5);

    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _currentTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: isSelected ? activeTabBg : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? activeTabBorder : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: tabTextColor,
                size: 20,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tabTextColor,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    return DoubleBackToExit(
      child: ValueListenableBuilder<bool>(
        valueListenable: AuthBackground.isDarkMode,
      builder: (context, isDark, _) {
        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF1E1B4B),
            elevation: 0,
            title: const Text(
              'SUPER ADMIN PANEL',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.logout_rounded, color: Colors.white),
                onPressed: () async {
                  await AppAuthService.logout();
                },
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Stack(
            children: [
              AuthBackground(
                child: Center(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Header Icon
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: _isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _borderColor,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
                                blurRadius: 20,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Icon(
                            _currentTab == 0
                                ? Icons.domain_add_rounded
                                : _currentTab == 1
                                    ? Icons.list_alt_rounded
                                    : Icons.system_update_rounded,
                            size: 44,
                            color: _textColor,
                          ),
                        ),

                        const SizedBox(height: 16),

                        Text(
                          _currentTab == 0
                              ? 'REGISTER SEKOLAH'
                              : _currentTab == 1
                                  ? 'KELOLA SEKOLAH'
                                  : 'UPDATE APLIKASI',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: _textColor,
                            letterSpacing: 2.0,
                          ),
                        ),

                        const SizedBox(height: 6),

                        Text(
                          _currentTab == 0
                              ? 'Daftarkan institusi sekolah baru ke dalam sistem'
                              : _currentTab == 1
                                  ? 'Kelola langganan, reset password admin, atau hapus sekolah terdaftar'
                                  : 'Atur versi, build, catatan rilis, dan link Firebase Storage untuk seluruh pengguna',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: _subTextColor,
                          ),
                        ),

                        const SizedBox(height: 28),

                        // Custom Sliding Tab Selector
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: _isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.03),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: _borderColor,
                            ),
                          ),
                          child: Row(
                            children: [
                              _buildTabButton(0, 'Pendaftaran', Icons.domain_add_rounded),
                              const SizedBox(width: 6),
                              _buildTabButton(1, 'Kelola Sekolah', Icons.list_alt_rounded),
                              const SizedBox(width: 6),
                              _buildTabButton(2, 'Update App', Icons.system_update_rounded),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Content based on tab
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: _currentTab == 0
                              ? _buildRegistrationForm()
                              : _currentTab == 1
                                  ? _buildManagementList()
                                  : const AppUpdateSettingsCard(key: ValueKey(2)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_isLoading)
                Container(
                  color: Colors.black.withValues(alpha: 0.5),
                  child: const Center(
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF8B5CF6)),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
    );
  }

  Widget _buildRegistrationForm() {
    return Container(
      key: const ValueKey(0),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: _cardBgColor,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: _borderColor,
        ),
        boxShadow: [
          BoxShadow(
            color: _isDark ? Colors.black.withValues(alpha: 0.3) : Colors.black.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Nama Sekolah
          TextField(
            controller: namaSekolahController,
            style: TextStyle(color: _textColor),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Nama Sekolah',
              labelStyle: TextStyle(color: _subTextColor),
              prefixIcon: Icon(
                Icons.account_balance_rounded,
                color: _subTextColor,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: _borderColor,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFF6366F1),
                  width: 1.5,
                ),
              ),
              filled: true,
              fillColor: _inputFillColor,
            ),
          ),

          const SizedBox(height: 18),

          // School ID
          TextField(
            controller: schoolIdController,
            style: TextStyle(color: _textColor),
            decoration: InputDecoration(
              labelText: 'School ID (Domain)',
              hintText: 'ex: smpn1jakarta',
              hintStyle: TextStyle(color: _subTextColor.withValues(alpha: 0.5)),
              labelStyle: TextStyle(color: _subTextColor),
              prefixIcon: Icon(
                Icons.link_rounded,
                color: _subTextColor,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: _borderColor,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFF6366F1),
                  width: 1.5,
                ),
              ),
              filled: true,
              fillColor: _inputFillColor,
            ),
          ),

          const SizedBox(height: 24),



          const SizedBox(height: 32),

          // Tombol Simpan
          Container(
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF8B5CF6), // Purple
                  Color(0xFFD946EF), // Pink
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ElevatedButton(
              onPressed: _isLoading ? null : simpanSekolah,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'SIMPAN SEKOLAH',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),

          if (generatedAdminCode != null) ...[
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                children: [
                  const Text(
                    'Kode Registrasi Admin',
                    style: TextStyle(
                      color: Color(0xFF10B981),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SelectableText(
                        generatedAdminCode!,
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                        ),
                      ),
                      if (!kIsWeb) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: Icon(Icons.copy_rounded, color: _subTextColor, size: 20),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: generatedAdminCode!));
                            _showNotification(
                              title: 'Disalin',
                              message: 'Kode berhasil disalin ke clipboard',
                              isSuccess: true,
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Berikan kode ini kepada Admin Sekolah untuk mendaftar',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _subTextColor,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPaginationControls(int totalItems, int currentPage, int totalPages, int startItem, int endItem) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _cardBgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    'Tampilkan:',
                    style: TextStyle(color: _subTextColor, fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: _isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _borderColor),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _perPage,
                        dropdownColor: _isDark ? const Color(0xFF151026) : Colors.white,
                        style: TextStyle(color: _textColor, fontWeight: FontWeight.bold, fontSize: 12),
                        icon: Icon(Icons.arrow_drop_down, color: _textColor, size: 18),
                        isDense: true,
                        items: const [10, 20, 30, 50].map((int val) {
                          return DropdownMenuItem<int>(
                            value: val,
                            child: Text('$val sekolah'),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _perPage = val;
                              _currentPage = 1;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                totalItems == 0
                    ? '0 sekolah'
                    : 'Menampilkan $startItem-$endItem dari $totalItems sekolah',
                style: TextStyle(color: _subTextColor, fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          if (totalPages > 1) ...[
            const SizedBox(height: 8),
            const Divider(height: 1, color: Colors.white10),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.first_page_rounded, size: 20),
                  color: _textColor,
                  disabledColor: _subTextColor.withValues(alpha: 0.3),
                  onPressed: currentPage > 1 ? () => setState(() => _currentPage = 1) : null,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_left_rounded, size: 22),
                  color: _textColor,
                  disabledColor: _subTextColor.withValues(alpha: 0.3),
                  onPressed: currentPage > 1 ? () => setState(() => _currentPage = currentPage - 1) : null,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    'Halaman $currentPage dari $totalPages',
                    style: const TextStyle(
                      color: Color(0xFF8B5CF6),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded, size: 22),
                  color: _textColor,
                  disabledColor: _subTextColor.withValues(alpha: 0.3),
                  onPressed: currentPage < totalPages ? () => setState(() => _currentPage = currentPage + 1) : null,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                ),
                IconButton(
                  icon: const Icon(Icons.last_page_rounded, size: 20),
                  color: _textColor,
                  disabledColor: _subTextColor.withValues(alpha: 0.3),
                  onPressed: currentPage < totalPages ? () => setState(() => _currentPage = totalPages) : null,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildManagementList() {
    return Container(
      key: const ValueKey(1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Search Field
          TextField(
            controller: _searchController,
            style: TextStyle(color: _textColor),
            decoration: InputDecoration(
              hintText: 'Cari nama sekolah, domain, atau email admin...',
              hintStyle: TextStyle(color: _subTextColor),
              prefixIcon: Icon(Icons.search_rounded, color: _subTextColor),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear_rounded, color: _subTextColor),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                          _currentPage = 1;
                        });
                      },
                    )
                  : null,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: _borderColor,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFF6366F1),
                  width: 1.5,
                ),
              ),
              filled: true,
              fillColor: _inputFillColor,
            ),
            onChanged: (val) {
              setState(() {
                _searchQuery = val.trim().toLowerCase();
                _currentPage = 1;
              });
            },
          ),
          const SizedBox(height: 20),

          StreamBuilder<Map<String, List<String>>>(
            stream: _adminEmailsStream,
            builder: (context, adminSnapshot) {
              final adminEmailsMap = adminSnapshot.data ?? {};
              return StreamBuilder<List<Map<String, dynamic>>>(
                stream: _schoolsStream,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF8B5CF6)),
                        ),
                      ),
                    );
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Text(
                          'Error: ${snapshot.error}',
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                    );
                  }

                  final schools = snapshot.data ?? [];

                  // Filter based on search query
                  final filteredSchools = schools.where((school) {
                    final name = (school['namaSekolah'] ?? '').toString().toLowerCase();
                    final domain = (school['domain'] ?? '').toString().toLowerCase();
                    final kode = (school['kodeAdmin'] ?? '').toString().toLowerCase();
                    final emails = (adminEmailsMap[school['domain']] ?? adminEmailsMap[school['schoolId']] ?? [])
                        .join(', ')
                        .toLowerCase();
                    return name.contains(_searchQuery) ||
                        domain.contains(_searchQuery) ||
                        kode.contains(_searchQuery) ||
                        emails.contains(_searchQuery);
                  }).toList();

                  if (filteredSchools.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 48,
                              color: _subTextColor.withValues(alpha: 0.4),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Sekolah tidak ditemukan',
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  // Pagination calculations
                  final totalItems = filteredSchools.length;
                  final totalPages = totalItems == 0 ? 1 : (totalItems / _perPage).ceil();
                  int currentPage = _currentPage;
                  if (currentPage > totalPages) currentPage = totalPages;
                  if (currentPage < 1) currentPage = 1;

                  final startItem = totalItems == 0 ? 0 : ((currentPage - 1) * _perPage) + 1;
                  final endItem = (currentPage * _perPage < totalItems) ? (currentPage * _perPage) : totalItems;

                  final displayedSchools = totalItems == 0
                      ? <Map<String, dynamic>>[]
                      : filteredSchools.sublist(startItem - 1, endItem);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPaginationControls(totalItems, currentPage, totalPages, startItem, endItem),
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: displayedSchools.length,
                        itemBuilder: (context, index) {
                          final school = displayedSchools[index];
                          final schoolName = school['namaSekolah'] ?? '';
                          final domain = school['domain'] ?? '';
                          final schoolId = school['schoolId'] ?? domain;
                          final kodeAdmin = school['kodeAdmin'] ?? '-';
                          final adminEmails = adminEmailsMap[domain] ?? adminEmailsMap[schoolId] ?? [];
                          final hasAdminEmail = adminEmails.isNotEmpty;
                          final adminEmailText = hasAdminEmail ? adminEmails.join(', ') : 'Belum terdaftar';

                      return Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: _cardBgColor,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: _borderColor,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: _isDark ? Colors.black.withValues(alpha: 0.15) : Colors.black.withValues(alpha: 0.04),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => Get.to(() => SchoolUsersDetailPage(school: school)),
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: SelectableText(
                                          schoolName,
                                          style: TextStyle(
                                            color: _textColor,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 18,
                                          ),
                                        ),
                                      ),
                                      if (!kIsWeb)
                                        IconButton(
                                          icon: Icon(Icons.copy_rounded, color: _subTextColor, size: 18),
                                          tooltip: 'Salin Nama Sekolah',
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: schoolName));
                                            _showNotification(
                                              title: 'Disalin',
                                              message: 'Nama sekolah "$schoolName" berhasil disalin!',
                                              isSuccess: true,
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      SelectableText(
                                        'Email Admin: ',
                                        style: TextStyle(
                                          color: _subTextColor,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Expanded(
                                        child: SelectableText(
                                          adminEmailText,
                                          style: TextStyle(
                                            color: hasAdminEmail
                                                ? const Color(0xFF6366F1)
                                                : _subTextColor,
                                            fontWeight: hasAdminEmail ? FontWeight.w600 : FontWeight.normal,
                                            fontStyle: hasAdminEmail ? FontStyle.normal : FontStyle.italic,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      if (!kIsWeb && hasAdminEmail)
                                        IconButton(
                                          icon: Icon(Icons.copy_rounded, color: _subTextColor, size: 16),
                                          tooltip: 'Salin Email Admin',
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: adminEmailText));
                                            _showNotification(
                                              title: 'Disalin',
                                              message: 'Email admin "$adminEmailText" berhasil disalin!',
                                              isSuccess: true,
                                            );
                                          },
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.all(4),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      SelectableText(
                                        'Domain: ',
                                        style: TextStyle(
                                          color: _subTextColor,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Expanded(
                                        child: SelectableText(
                                          domain,
                                          style: TextStyle(
                                            color: _textColor,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      if (!kIsWeb)
                                        IconButton(
                                          icon: Icon(Icons.copy_rounded, color: _subTextColor, size: 16),
                                          tooltip: 'Salin Domain',
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: domain));
                                            _showNotification(
                                              title: 'Disalin',
                                              message: 'Domain "$domain" berhasil disalin!',
                                              isSuccess: true,
                                            );
                                          },
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.all(4),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      SelectableText(
                                        'Kode Admin: ',
                                        style: TextStyle(
                                          color: _subTextColor,
                                          fontSize: 13,
                                        ),
                                      ),
                                      SelectableText(
                                        kodeAdmin,
                                        style: const TextStyle(
                                          color: Color(0xFF10B981),
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                      if (!kIsWeb) ...[
                                        const SizedBox(width: 8),
                                        Material(
                                          color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(8),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(8),
                                            onTap: () {
                                              Clipboard.setData(ClipboardData(text: kodeAdmin));
                                              _showNotification(
                                                title: 'Kode Admin Disalin',
                                                message: 'Kode admin "$kodeAdmin" berhasil disalin!',
                                                isSuccess: true,
                                              );
                                            },
                                            child: const Padding(
                                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(Icons.copy_rounded, size: 14, color: Color(0xFF10B981)),
                                                  SizedBox(width: 4),
                                                  Text(
                                                    'Salin Kode',
                                                    style: TextStyle(
                                                      color: Color(0xFF10B981),
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  const Divider(color: Colors.white10),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Bypass Kunci Jadwal',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['allowBypassScheduleLock'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleBypassScheduleLock(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Import Excel Guru',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableImportExcelTeacher'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleImportExcelTeacher(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Import Excel Murid',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableImportExcelStudent'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleImportExcelStudent(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Jadwal (Alokasi & Auto Gen)',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableScheduleFeatures'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleScheduleFeatures(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Rekap Absensi Siswa',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableStudentAttendanceRecap'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleStudentAttendanceRecap(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Rekap Absensi Guru',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableTeacherAttendanceRecap'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleTeacherAttendanceRecap(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur E-Rapor',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableERapor'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleERapor(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Realtime Control (Ujian Online)',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableRealtimeControl'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleRealtimeControl(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Realtime Control (Ujian Semester)',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableSemesterRealtimeControl'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleSemesterRealtimeControl(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Ujian Online',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableOnlineExam'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleOnlineExam(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Chat',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableChat'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleChat(school),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Fitur Surat Izin Siswa',
                                        style: TextStyle(color: _textColor.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w500),
                                      ),
                                      Switch.adaptive(
                                        value: school['enableStudentLeaveRequest'] ?? false,
                                        activeTrackColor: const Color(0xFF10B981),
                                        onChanged: (val) => _toggleStudentLeaveRequest(school),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                   Row(
                                     mainAxisAlignment: MainAxisAlignment.end,
                                     children: [
                                       // Edit Quota button (Icon Only)
                                       Container(
                                         decoration: BoxDecoration(
                                           color: const Color(0xFF8B5CF6).withValues(alpha: 0.1),
                                           shape: BoxShape.circle,
                                           border: Border.all(
                                             color: const Color(0xFF8B5CF6).withValues(alpha: 0.2),
                                           ),
                                         ),
                                         child: IconButton(
                                           icon: const Icon(Icons.admin_panel_settings_rounded, color: Color(0xFF8B5CF6), size: 20),
                                           tooltip: 'Atur Kuota User',
                                           onPressed: () => _showQuotaDialog(school),
                                           constraints: const BoxConstraints(),
                                           padding: const EdgeInsets.all(8),
                                         ),
                                       ),
                                       const SizedBox(width: 10),
                                      // Reset Password Admin button (Icon Only)
                                      Container(
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF6366F1).withValues(alpha: 0.1),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: const Color(0xFF6366F1).withValues(alpha: 0.2),
                                          ),
                                        ),
                                        child: IconButton(
                                          icon: const Icon(Icons.vpn_key_rounded, color: Color(0xFF6366F1), size: 20),
                                          tooltip: 'Reset Password Admin',
                                          onPressed: () => _handleResetPassword(school),
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.all(8),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      // Delete school button (Icon Only)
                                      Container(
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: const Color(0xFFEF4444).withValues(alpha: 0.2),
                                          ),
                                        ),
                                        child: IconButton(
                                          icon: const Icon(Icons.delete_forever_rounded, color: Color(0xFFEF4444), size: 20),
                                          tooltip: 'Hapus Sekolah',
                                          onPressed: () => _confirmDeleteSchool(school),
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.all(8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (totalPages > 1) ...[
                    const SizedBox(height: 8),
                    _buildPaginationControls(totalItems, currentPage, totalPages, startItem, endItem),
                  ],
                ],
              );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

