import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';
import '../../../core/localization/app_localization.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/routes/app_routes.dart';
import '../../../core/services/session_service.dart';
import '../../../core/services/app_auth_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/widgets/double_back_to_exit.dart';
import '../../authentication/widgets/auth_background.dart';
import '../../chat/student_chat_list_page.dart';
import '../../parent_link/pages/student_link_parent_page.dart';
import '../../chat/widgets/chat_unread_badge.dart';
import '../../schools/services/school_service.dart';
import '../../teachers/pages/teacher_settings_page.dart';
import 'package:is_lock_screen2/is_lock_screen2.dart';
import 'student_qr_identity_page.dart';
import '../data/student_service.dart';
import 'student_schedule_page.dart';
import 'student_attendance_page.dart';
import 'student_attendance_history_page.dart';
import 'student_grades_page.dart';
import 'student_tasks_page.dart';
import '../../exams/pages/student_exams_page.dart';
import '../../exams/pages/student_exam_participation_page.dart';
import '../../exams/models/exam_event_model.dart';
import '../../exams/services/exam_service.dart';

import '../../../core/widgets/flip_card.dart';
import '../../../core/widgets/motif_card.dart';
import '../../parent/pages/parent_violation_page.dart';
import 'student_payment_page.dart';

class StudentDashboard extends StatefulWidget {
  const StudentDashboard({super.key});

  @override
  State<StudentDashboard> createState() => _StudentDashboardState();
}

class _StudentDashboardState extends State<StudentDashboard>
    with WidgetsBindingObserver {
  final _studentService = StudentService();

  String? _studentDocId;
  Map<String, dynamic>? _studentData;
  bool _isLoadingStudent = true;

  String? _schoolName;
  String? _className;
  bool _isLoadingSchool = true;
  String? _tahunAjaran;
  String? _activeSemester;
  String? _schoolLogoBase64;

  // Behavior check cache to prevent background async calls from being suspended
  List<Map<String, dynamic>> _todaySchedules = [];
  bool _hasCheckedInToday = false;
  List<DocumentSnapshot<Map<String, dynamic>>> _todayAttendanceDocs = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _attendanceSubscription;
  Timer? _selfHealTimer;
  AppLifecycleState? _lastState;

  @override
  void initState() {
    super.initState();
    // Reset static trackers on initialization (e.g. after login)
    _lastReportedScheduleId = null;
    _lastReportedTime = null;
    _lastReportedState = null;
    _lastReportedIsLocked = null;

    _lastState = WidgetsBinding.instance.lifecycleState;

    WidgetsBinding.instance.addObserver(this);
    _resolveStudentDocId();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 500), () {
        PushNotificationService().checkPendingNotification();
      });
    });

    _selfHealTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _checkAndReportBehaviorReturn();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attendanceSubscription?.cancel();
    _selfHealTimer?.cancel();
    super.dispose();
  }

  // Track last reported violations to avoid spamming Firestore
  static String? _lastReportedScheduleId;
  static DateTime? _lastReportedTime;
  static String? _lastReportedState; // 'paused' or 'resumed'
  static bool? _lastReportedIsLocked;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    debugPrint('=== AppLifecycleState changed to: $state ===');

    final wasResumed = _lastState == AppLifecycleState.resumed;
    _lastState = state;

    if (state == AppLifecycleState.inactive && wasResumed) {
      debugPrint(
        'App inactive from resumed - checking lock screen status with delay for iOS brightness animation...',
      );
      // Memberi jeda 500ms agar animasi layar mati di iOS (brightness turun ke 0.0) selesai
      await Future.delayed(const Duration(milliseconds: 500));

      bool isLocked = false;
      try {
        final locked = await isLockScreen();
        if (locked == true) {
          isLocked = true;
        }
      } catch (e) {
        debugPrint('Error checking lock screen status: $e');
      }

      // HANYA laporkan jika layar benar-benar terkunci (isLocked = true).
      // Jika isLocked false, abaikan karena bisa jadi hanya perpindahan fokus ke kamera/dialog izin.
      if (isLocked) {
        _checkAndReportBehaviorViolation(isLocked: true);
      }
    } else if (state == AppLifecycleState.paused) {
      // Aplikasi di-minimize atau pindah ke background (Home Button / Recent Apps)
      _checkAndReportBehaviorViolation(isLocked: false);
    } else if (state == AppLifecycleState.resumed) {
      debugPrint('App resumed - refreshing behavior cache and checking return');
      final user = SessionService.currentUser;
      if (user != null) {
        _loadTodaySchedulesAndStartAttendanceListener(user.schoolId);
        _checkAndReportBehaviorReturn();
      }
    }
  }

  int _timeToMinutes(String time) {
    final parts = time.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  String _getTodayDateStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String _getTodayHariIndonesian() {
    final now = DateTime.now();
    final days = [
      'Minggu',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
    ];
    return days[now.weekday % 7];
  }

  Future<void> _checkAndReportBehaviorViolation({bool isLocked = false}) async {
    if (SessionService.isTakingExam) return;
    if (_studentData?['lulus'] == true) return;
    final user = SessionService.currentUser;
    debugPrint(
      'Behavior violation check initiated: User: ${user?.uid}, DocId: $_studentDocId, Class: $_className',
    );
    if (user == null || _studentDocId == null) {
      debugPrint('Behavior check aborted: missing user or docId.');
      return;
    }

    final nowTime = DateTime.now();
    final nowMinutes = nowTime.hour * 60 + nowTime.minute;

    // Synchronously check active schedule from cached today schedules
    Map<String, dynamic>? activeSchedule;
    for (final s in _todaySchedules) {
      final jamMulai = s['jamMulai'] ?? '00:00';
      final jamSelesai = s['jamSelesai'] ?? '00:00';
      final startMinutes = _timeToMinutes(jamMulai);
      final endMinutes = _timeToMinutes(jamSelesai);
      if (nowMinutes >= startMinutes && nowMinutes <= endMinutes) {
        activeSchedule = s;
        debugPrint('Found active schedule synchronously: ${s["subjectName"]}');
        break;
      }
    }

    // Resolve scheduleId and subjectName
    String scheduleId = 'general';
    String subjectName = 'Absensi Hari Ini';

    if (activeSchedule != null) {
      scheduleId = activeSchedule['scheduleId'] ?? 'general';
      subjectName = activeSchedule['subjectName'] ?? 'Pelajaran';
    } else if (_todayAttendanceDocs.isNotEmpty) {
      final firstAtt = _todayAttendanceDocs.first.data();
      scheduleId = firstAtt?['scheduleId'] ?? 'general';
      subjectName = firstAtt?['subjectName'] ?? 'Absensi Hari Ini';
    }

    // PENTING: Murid harus sudah melakukan absen/scan untuk pelajaran/hari ini agar data behavior dicatat.
    if (activeSchedule != null) {
      final hasCheckedInForActive = _todayAttendanceDocs.any((doc) => doc.data()?['scheduleId'] == scheduleId);
      if (!hasCheckedInForActive) {
        debugPrint('Behavior check: Murid belum absen untuk pelajaran aktif ($scheduleId). Melewati pencatatan behavior.');
        return;
      }
    } else {
      if (!_hasCheckedInToday) {
        debugPrint('Behavior check: Murid belum absen hari ini. Melewati pencatatan behavior.');
        return;
      }
    }

    // Avoid double reporting within 5 minutes unless state or lock status has changed
    if (_lastReportedState == 'paused' &&
        _lastReportedIsLocked == isLocked &&
        _lastReportedScheduleId == scheduleId &&
        _lastReportedTime != null &&
        nowTime.difference(_lastReportedTime!).inMinutes < 5) {
      debugPrint(
        'Behavior check: Already reported violation for $scheduleId within 5 minutes with lock state $isLocked. Skipping.',
      );
      return;
    }

    final name = _studentData?['nama'] ?? 'Murid';
    final className = _className ?? '-';
    debugPrint(
      'Reporting violation to Firestore for student $name (Class $className)...',
    );
    try {
      await _studentService.reportBehaviorViolation(
        schoolId: user.schoolId,
        studentId: _studentDocId!,
        studentName: name,
        className: className,
        scheduleId: scheduleId,
        subjectName: subjectName,
        type: isLocked
            ? 'Layar Mati / Device Terkunci'
            : 'Meninggalkan Layar Absensi',
        description: isLocked
            ? (activeSchedule != null
                  ? 'Device murid mati atau layar terkunci saat jam pelajaran $subjectName sedang berlangsung.'
                  : 'Device murid mati atau layar terkunci.')
            : (activeSchedule != null
                  ? 'Murid terdeteksi meninggalkan aplikasi absensi saat jam pelajaran $subjectName sedang berlangsung.'
                  : 'Murid terdeteksi meninggalkan aplikasi absensi.'),
        tahunAjaran: _tahunAjaran ?? '-',
        semester: _activeSemester ?? '-',
      );

      _lastReportedScheduleId = scheduleId;
      _lastReportedTime = nowTime;
      _lastReportedState = 'paused';
      _lastReportedIsLocked = isLocked;

      debugPrint('Successfully reported behavior violation to Firestore.');
    } catch (e) {
      debugPrint('Exception in behavior violation check: $e');
    }
  }

  Future<void> _checkAndReportBehaviorReturn() async {
    if (SessionService.isTakingExam) return;
    if (_studentData?['lulus'] == true) return;
    final user = SessionService.currentUser;
    debugPrint(
      'Behavior return check initiated: User: ${user?.uid}, DocId: $_studentDocId, Class: $_className',
    );
    if (user == null || _studentDocId == null) {
      debugPrint(
        'Behavior return check aborted: missing user or docId.',
      );
      return;
    }

    final nowTime = DateTime.now();
    final nowMinutes = nowTime.hour * 60 + nowTime.minute;
    debugPrint(
      'Behavior return: cached hasCheckedIn: $_hasCheckedInToday, cached schedules: ${_todaySchedules.length}',
    );

    // Synchronously check active schedule from cached today schedules
    Map<String, dynamic>? activeSchedule;
    for (final s in _todaySchedules) {
      final jamMulai = s['jamMulai'] ?? '00:00';
      final jamSelesai = s['jamSelesai'] ?? '00:00';
      final startMinutes = _timeToMinutes(jamMulai);
      final endMinutes = _timeToMinutes(jamSelesai);
      if (nowMinutes >= startMinutes && nowMinutes <= endMinutes) {
        activeSchedule = s;
        debugPrint('Found active schedule: ${s["subjectName"]}');
        break;
      }
    }

    // Resolve scheduleId and subjectName
    String scheduleId = 'general';
    String subjectName = 'Absensi Hari Ini';

    if (activeSchedule != null) {
      scheduleId = activeSchedule['scheduleId'] ?? 'general';
      subjectName = activeSchedule['subjectName'] ?? 'Pelajaran';
    } else if (_todayAttendanceDocs.isNotEmpty) {
      final firstAtt = _todayAttendanceDocs.first.data();
      scheduleId = firstAtt?['scheduleId'] ?? 'general';
      subjectName = firstAtt?['subjectName'] ?? 'Absensi Hari Ini';
    }

    // PENTING: Murid harus sudah melakukan absen/scan untuk pelajaran/hari ini agar data behavior dicatat.
    if (activeSchedule != null) {
      final hasCheckedInForActive = _todayAttendanceDocs.any((doc) => doc.data()?['scheduleId'] == scheduleId);
      if (!hasCheckedInForActive) {
        debugPrint('Behavior check: Murid belum absen untuk pelajaran aktif ($scheduleId). Melewati standby.');
        return;
      }
    } else {
      if (!_hasCheckedInToday) {
        debugPrint('Behavior check: Murid belum absen hari ini. Melewati standby.');
        return;
      }
    }

    // Hanya laporkan standby/return jika status sebelumnya adalah 'paused' (pernah ada pelanggaran)
    // atau jika status sebelumnya null (baru restart/buka aplikasi) untuk sinkronisasi awal dengan Firestore
    if (_lastReportedState != 'paused' && _lastReportedState != null) {
      debugPrint(
        'Behavior return check: Status sebelumnya bukan paused atau null ($_lastReportedState). Melewati penulisan standby.',
      );
      return;
    }

    final name = _studentData?['nama'] ?? 'Murid';
    final className = _className ?? '-';
    debugPrint(
      'Reporting return/standby to Firestore for student $name (Class $className)...',
    );
    try {
      await _studentService.reportBehaviorViolation(
        schoolId: user.schoolId,
        studentId: _studentDocId!,
        studentName: name,
        className: className,
        scheduleId: scheduleId,
        subjectName: subjectName,
        type: 'Kembali ke Aplikasi (Standby)',
        description: activeSchedule != null
            ? 'Murid terdeteksi kembali membuka aplikasi absensi (standby) saat jam pelajaran $subjectName sedang berlangsung.'
            : 'Murid terdeteksi kembali membuka aplikasi absensi (standby).',
        tahunAjaran: _tahunAjaran ?? '-',
        semester: _activeSemester ?? '-',
      );

      _lastReportedScheduleId = scheduleId;
      _lastReportedTime = nowTime;
      _lastReportedState = 'resumed';
      _lastReportedIsLocked = null;

      debugPrint('Successfully reported behavior return/standby to Firestore.');
    } catch (e) {
      debugPrint('Exception in behavior return check: $e');
    }
  }

  Future<void> _reportLogoutBehavior() async {
    if (SessionService.isTakingExam) return;
    if (_studentData?['lulus'] == true) return;
    final user = SessionService.currentUser;
    if (user == null || _studentDocId == null) {
      return;
    }

    // Synchronously check active schedule from cached today schedules
    Map<String, dynamic>? activeSchedule;
    final nowTime = DateTime.now();
    final nowMinutes = nowTime.hour * 60 + nowTime.minute;

    for (final s in _todaySchedules) {
      final jamMulai = s['jamMulai'] ?? '00:00';
      final jamSelesai = s['jamSelesai'] ?? '00:00';
      final startMinutes = _timeToMinutes(jamMulai);
      final endMinutes = _timeToMinutes(jamSelesai);
      if (nowMinutes >= startMinutes && nowMinutes <= endMinutes) {
        activeSchedule = s;
        break;
      }
    }

    if (activeSchedule == null && !_hasCheckedInToday) {
      // Still report logout even without active schedule or check-in
      // so that the record can be created in Firestore
    }

    String scheduleId = 'general';
    String subjectName = 'Absensi Hari Ini';

    if (activeSchedule != null) {
      scheduleId = activeSchedule['scheduleId'] ?? 'general';
      subjectName = activeSchedule['subjectName'] ?? 'Pelajaran';
    } else if (_todayAttendanceDocs.isNotEmpty) {
      final firstAtt = _todayAttendanceDocs.first.data();
      scheduleId = firstAtt?['scheduleId'] ?? 'general';
      subjectName = firstAtt?['subjectName'] ?? 'Absensi Hari Ini';
    }

    final name = _studentData?['nama'] ?? 'Murid';
    final className = _className ?? '-';
    try {
      await _studentService
          .reportBehaviorViolation(
            schoolId: user.schoolId,
            studentId: _studentDocId!,
            studentName: name,
            className: className,
            scheduleId: scheduleId,
            subjectName: subjectName,
            type: 'Meninggalkan Layar Absensi (Logout)',
            description: activeSchedule != null
                ? 'Murid terdeteksi melakukan logout saat jam pelajaran $subjectName sedang berlangsung.'
                : 'Murid terdeteksi melakukan logout.',
            tahunAjaran: _tahunAjaran ?? '-',
            semester: _activeSemester ?? '-',
          )
          .timeout(const Duration(seconds: 2));
      debugPrint('Successfully reported logout behavior to Firestore.');
    } catch (e) {
      debugPrint('Error reporting logout behavior: $e');
    }
  }

  Future<void> _loadTodaySchedulesAndStartAttendanceListener(
    String schoolId,
  ) async {
    if (_studentDocId == null || _className == null) return;

    final todayHari = _getTodayHariIndonesian();
    final dateStr = _getTodayDateStr();

    // 1. Fetch schedules once
    try {
      final schedSnapshot = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolId)
          .collection('class_schedules')
          .where('className', isEqualTo: _className)
          .get();

      final schedules = schedSnapshot.docs.map((e) => e.data()).toList();
      if (mounted) {
        setState(() {
          _todaySchedules = schedules
              .where(
                (s) =>
                    s['hari'] == todayHari && s['jenisJadwal'] != 'istirahat',
              )
              .toList();
        });
        debugPrint(
          'Behavior Cache: Loaded ${_todaySchedules.length} schedules today for class $_className',
        );

        // Cleanup behavior records dilakukan oleh timer guru (teacher_behavior_records_page),
        // bukan di sisi murid, untuk menghindari race condition.
      }
    } catch (e) {
      debugPrint('Behavior Cache error loading schedules: $e');
    }

    // 2. Set up real-time attendance stream listener
    _attendanceSubscription?.cancel();
    _attendanceSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(schoolId)
        .collection('attendance')
        .where('studentId', isEqualTo: _studentDocId)
        .where('date', isEqualTo: dateStr)
        .snapshots()
        .listen(
          (snapshot) {
            if (mounted) {
              setState(() {
                _hasCheckedInToday = snapshot.docs.isNotEmpty;
                _todayAttendanceDocs = snapshot.docs;
              });
              debugPrint(
                'Behavior Cache: Updated hasCheckedInToday = $_hasCheckedInToday (${snapshot.docs.length} attendance records)',
              );
              _checkAndReportBehaviorReturn();
            }
          },
          onError: (e) {
            debugPrint('Behavior Cache attendance stream error: $e');
          },
        );
  }

  Future<void> _resolveStudentDocId() async {
    final user = SessionService.currentUser!;
    final results = await Future.wait([
      SchoolService().getSchoolByDomain(user.schoolId),
      _studentService.getStudentDocByUid(user.schoolId, user.uid),
    ]);
    final schoolData = results[0] as Map<String, dynamic>?;
    final doc = results[1] as DocumentSnapshot<Map<String, dynamic>>?;

    if (mounted) {
      setState(() {
        if (schoolData != null) {
          _schoolName = schoolData['namaSekolah'];
          _tahunAjaran = schoolData['tahunAjaran'];
          _activeSemester = schoolData['semester'];
          _schoolLogoBase64 = schoolData['logoBase64'] as String?;
        }
        _studentDocId = doc?.id;
        _studentData = doc?.data();
        _className = doc?.data()?['className'] as String?;
        _isLoadingStudent = false;
        _isLoadingSchool = false;
      });

      if (_studentDocId != null && _className != null && _studentData?['lulus'] != true) {
        _loadTodaySchedulesAndStartAttendanceListener(user.schoolId);
        
        final classId = (_studentData?['classId'] as String?) ?? '';
        if (classId.isNotEmpty) {
          ExamService().checkAndAutoSubmitAllExpiredExamsForStudent(
            schoolId: user.schoolId,
            studentId: _studentDocId!,
            studentName: _studentData?['nama'] ?? 'Murid',
            classId: classId,
          );
        }
      }
    }
  }


  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 0 && hour <= 10) return AppLocalization.greetingMorning;
    if (hour <= 14) return AppLocalization.greetingAfternoon;
    if (hour <= 18) return AppLocalization.greetingEvening;
    return AppLocalization.greetingNight;
  }

  void _showFullScreenQr(BuildContext context, String qrData) {
    final isDark = AuthBackground.isDarkMode.value;
    final textColor = isDark ? Colors.white : const Color(0xFF1E1B4B);

    String? studentId;
    String? schoolId;
    try {
      final decoded = jsonDecode(qrData);
      studentId = decoded['studentId'];
      schoolId = decoded['schoolId'];
    } catch (_) {}

    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? listener;

    if (schoolId != null && studentId != null) {
      final dateStr = _getTodayDateStr();
      final docRef = FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolId)
          .collection('daily_attendance')
          .doc('${dateStr}_$studentId');

      bool isFirstEmit = true;
      Timestamp? initialTimestamp;

      listener = docRef.snapshots().listen((snapshot) {
        if (isFirstEmit) {
          isFirstEmit = false;
          if (snapshot.exists && snapshot.data() != null) {
            final data = snapshot.data()!;
            initialTimestamp = data['timestamp'] as Timestamp?;
          }
          return;
        }

        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          final currentTimestamp = data['timestamp'] as Timestamp?;
          final status = data['status'] ?? 'hadir';

          if (currentTimestamp != null && currentTimestamp != initialTimestamp) {
            if (Get.isDialogOpen ?? false) {
              Get.back();
            }
            Get.snackbar(
              'Absensi Berhasil',
              'Anda berhasil melakukan absensi (Status: ${status.toString().toUpperCase()}).',
              backgroundColor: const Color(0xFF10B981),
              colorText: Colors.white,
              snackPosition: SnackPosition.TOP,
              margin: const EdgeInsets.all(16),
              borderRadius: 12,
            );
            listener?.cancel();
          }
        }
      });
    }

    Get.dialog(
      Dialog(
        backgroundColor: isDark ? const Color(0xFF0F0C20) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'QR Saya',
                style: TextStyle(
                  color: textColor,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 15,
                    ),
                  ],
                ),
                child: QrImageView(
                  data: qrData,
                  version: QrVersions.auto,
                  size: 240,
                  backgroundColor: Colors.white,
                  gapless: false,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Color(0xFF0F0C20),
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Color(0xFF0F0C20),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Get.back(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    'Tutup',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((_) {
      listener?.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (SessionService.currentUser == null) {
      Future.microtask(() => Get.offAllNamed(AppRoutes.splash));
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return DoubleBackToExit(
      child: ValueListenableBuilder<String>(
        valueListenable: AppLocalization.currentLocale,
      builder: (context, locale, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: AuthBackground.isDarkMode,
          builder: (context, isDark, _) {
        if (_isLoadingStudent || _isLoadingSchool) {
          return Scaffold(
            body: AuthBackground(
              child: Center(
                child: CircularProgressIndicator(
                  color: isDark ? Colors.white : const Color(0xFF8B5CF6),
                ),
              ),
            ),
          );
        }
        if (_studentDocId == null) {
          final infoTextColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
          final infoSubtitleColor = isDark
              ? Colors.white.withValues(alpha: 0.7)
              : const Color(0xFF1E1B4B).withValues(alpha: 0.8);
          final infoBorderColor = isDark
              ? Colors.white.withValues(alpha: 0.3)
              : const Color(0xFF1E1B4B).withValues(alpha: 0.3);

          return Scaffold(
            body: AuthBackground(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.amber,
                        size: 64,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Akun Anda belum terhubung',
                        style: TextStyle(
                          color: infoTextColor,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Data murid Anda tidak ditemukan di sekolah ini. Hubungi Admin Sekolah untuk menghubungkan akun Anda.',
                        style: TextStyle(
                          color: infoSubtitleColor,
                          fontSize: 14,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      OutlinedButton.icon(
                        onPressed: () async => await _logout(),
                        icon: Icon(Icons.logout_rounded, color: infoTextColor),
                        label: Text(
                          'Keluar',
                          style: TextStyle(color: infoTextColor),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: infoBorderColor),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final student = _studentData ?? {};
        final name = student['nama'] ?? 'Murid';
        final email = student['email'] ?? '';
        final nis = student['nis'] ?? '-';

        final titleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final iconBgColor = isDark
            ? Colors.white.withValues(alpha: 0.1)
            : Colors.black.withValues(alpha: 0.05);

        return Scaffold(
          body: AuthBackground(
            child: RefreshIndicator(
              onRefresh: _resolveStudentDocId,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                slivers: [
                  SliverAppBar(
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    pinned: true,
                    toolbarHeight: 56,
                    title: Row(
                      children: [
                        if (_schoolLogoBase64 != null &&
                            _schoolLogoBase64!.isNotEmpty) ...[
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFF8B5CF6,
                                  ).withValues(alpha: 0.15),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(9),
                              child: Image.memory(
                                base64Decode(_schoolLogoBase64!),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(
                                  Icons.school_rounded,
                                  size: 22,
                                  color: titleColor,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Text(
                            _getGreeting(),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: titleColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      Container(
                        decoration: BoxDecoration(
                          color: iconBgColor,
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: Image.asset(
                            'assets/icon/Notifikasi.png',
                            width: 22,
                            height: 22,
                            fit: BoxFit.contain,
                          ),
                          tooltip: 'Notifikasi',
                          onPressed: () => Get.toNamed(AppRoutes.notifications),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: iconBgColor,
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: Image.asset(
                            'assets/icon/Pengaturan.png',
                            width: 22,
                            height: 22,
                            fit: BoxFit.contain,
                          ),
                          tooltip: 'Pengaturan',
                          onPressed: () async {
                            await Get.to(() => const TeacherSettingsPage());
                            _resolveStudentDocId();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        margin: const EdgeInsets.only(right: 16),
                        decoration: BoxDecoration(
                          color: iconBgColor,
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: Image.asset(
                            'assets/icon/Logout.png',
                            width: 22,
                            height: 22,
                            fit: BoxFit.contain,
                          ),
                          tooltip: 'Keluar',
                          onPressed: () async => await _logout(),
                        ),
                      ),
                    ],
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildProfileHeader(name, email, nis, isDark),
                          const SizedBox(height: 28),
                          if (_studentData?['classId'] != null)
                            _buildExamSemesterCard(
                              isDark: isDark,
                              schoolId: SessionService.currentUser!.schoolId,
                              classId: _studentData!['classId'] as String,
                              studentId: _studentDocId!,
                              studentName: name,
                              studentNis: nis,
                            ),
                          _buildSectionTitle(
                            AppLocalization.menuStudentMain,
                            Icons.dashboard_rounded,
                            isDark,
                          ),
                          const SizedBox(height: 16),
                          _buildMenuGrid(isDark),
                          const SizedBox(height: 40),
                        ],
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
      },
    ),
    );
  }

  Widget _buildProfileHeader(
    String name,
    String email,
    String nis,
    bool isDark,
  ) {
    final user = SessionService.currentUser!;
    final qrPayload = jsonEncode({
      'studentId': _studentDocId ?? '',
      'schoolId': user.schoolId,
      'nis': nis,
      'nama': name,
      'classId': _studentData?['classId'] ?? '',
      'className': _className ?? '',
    });

    final cardColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white;
    final cardBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final cardShadow = isDark
        ? Colors.black.withValues(alpha: 0.2)
        : Colors.black.withValues(alpha: 0.05);
    final titleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
    final emailColor = isDark
        ? Colors.white.withValues(alpha: 0.5)
        : const Color(0xFF1E1B4B).withValues(alpha: 0.5);

    return MotifCard(
      isDark: isDark,
      cardColor: cardColor,
      cardBorderColor: cardBorder,
      cardShadowColor: cardShadow,
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (_studentData?['lulus'] == true)
                Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.school_rounded,
                      color: Colors.white,
                      size: 50,
                    ),
                  ),
                )
              else
              FlipCard(
                isDark: isDark,
                front: Container(
                  padding: const EdgeInsets.all(4), // gradient frame thickness
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF8B5CF6), Color(0xFF3B82F6)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                        blurRadius: 15,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: GestureDetector(
                        onTap: () => _showFullScreenQr(context, qrPayload),
                        child: QrImageView(
                          data: qrPayload,
                          version: QrVersions.auto,
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.all(8.0),
                          eyeStyle: const QrEyeStyle(
                            eyeShape: QrEyeShape.square,
                            color: Color(0xFF1E1B4B),
                          ),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.square,
                            color: Color(0xFF1E1B4B),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                back: Container(
                  padding: const EdgeInsets.all(4), // gradient frame thickness
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF8B5CF6), Color(0xFF3B82F6)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                        blurRadius: 15,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: _studentData?['fotoBase64'] != null && _studentData!['fotoBase64'].toString().isNotEmpty
                          ? Image.memory(
                              base64Decode(_studentData!['fotoBase64']),
                              fit: BoxFit.cover,
                            )
                          : const Center(
                              child: Icon(
                                Icons.person_rounded,
                                color: Color(0xFF8B5CF6),
                                size: 44,
                              ),
                            ),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'NIS: $nis',
                      style: TextStyle(fontSize: 12, color: emailColor),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.school_rounded, color: emailColor, size: 14),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _schoolName ?? 'Sekolah',
                            style: TextStyle(
                              fontSize: 12,
                              color: emailColor,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.class_rounded, color: emailColor, size: 14),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _className != null
                                ? (_studentData?['lulus'] == true
                                    ? '${AppLocalization.classLabel}: $_className (Alumni)'
                                    : '${AppLocalization.classLabel}: $_className')
                                : (AppLocalization.isIndonesian ? 'Belum masuk kelas' : 'Not assigned to class'),
                            style: TextStyle(
                              fontSize: 12,
                              color: emailColor,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_tahunAjaran != null || _activeSemester != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF6366F1).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_rounded,
                    color: Color(0xFF6366F1),
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${AppLocalization.academicYearLabel}: ${_tahunAjaran ?? "-"}  |  ${_activeSemester != null ? (AppLocalization.isIndonesian ? _activeSemester : (_activeSemester!.replaceAll('Ganjil', 'Odd').replaceAll('Genap', 'Even'))) : "-"}',
                      style: const TextStyle(
                        color: Color(0xFF6366F1),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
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

  Future<bool> _shouldShowExamSemesterCard({
    required String schoolId,
    required String classId,
    required String studentId,
  }) async {
    try {
      // 1. Ambil semua sessions untuk kelas murid
      final sessionsSnap = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolId)
          .collection('exam_sessions')
          .get();

      final List<ExamSession> sessions = sessionsSnap.docs
          .map((d) => ExamSession.fromFirestore(d))
          .where((s) => s.classId.split(',').map((e) => e.trim()).contains(classId))
          .toList();

      if (sessions.isEmpty) return false;

      // Filter: pastikan examStatus session tidak Finished atau Archived
      final filteredSessions = sessions.where((s) {
        final status = s.examStatus.toLowerCase().trim();
        return status != 'finished' && status != 'selesai' && status != 'archived';
      }).toList();

      if (filteredSessions.isEmpty) return false;

      // 2. Cek apakah murid terdaftar di participations
      final futures = filteredSessions.map((s) => FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolId)
          .collection('exam_sessions')
          .doc(s.id)
          .collection('participations')
          .doc(studentId)
          .get());
      
      final results = await Future.wait(futures);
      final hasRegisteredParticipation = results.any((doc) => doc.exists);
      if (!hasRegisteredParticipation) return false;

      // 3. Cek status Event dari session tersebut
      final registeredSessions = <ExamSession>[];
      for (int i = 0; i < filteredSessions.length; i++) {
        if (results[i].exists) {
          registeredSessions.add(filteredSessions[i]);
        }
      }

      final uniqueEventIds = registeredSessions.map((s) => s.eventId).toSet();
      bool hasActiveEvent = false;

      for (final eventId in uniqueEventIds) {
        final eventDoc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolId)
            .collection('exam_events')
            .doc(eventId)
            .get();

        if (eventDoc.exists && eventDoc.data() != null) {
          final eventStatus = (eventDoc.data()?['examStatus'] ?? '').toString().toLowerCase().trim();
          if (eventStatus != 'finished' && eventStatus != 'selesai' && eventStatus != 'archived') {
            hasActiveEvent = true;
            break;
          }
        }
      }

      return hasActiveEvent;
    } catch (e) {
      debugPrint('Error checking _shouldShowExamSemesterCard: $e');
      return false;
    }
  }

  Widget _buildExamSemesterCard({
    required bool isDark,
    required String schoolId,
    required String classId,
    required String studentId,
    required String studentName,
    required String studentNis,
  }) {
    return FutureBuilder<bool>(
      future: _shouldShowExamSemesterCard(
        schoolId: schoolId,
        classId: classId,
        studentId: studentId,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox.shrink();
        }
        final hasSchedule = snapshot.data == true;
        if (!hasSchedule) return const SizedBox.shrink();

        final cardColor = isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white;
        final cardBorder = isDark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.08);
        final titleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final subtitleColor = isDark ? Colors.white.withValues(alpha: 0.55) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle(
              'Ujian Semester',
              Icons.fact_check_rounded,
              isDark,
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () {
                Get.to(() => StudentExamParticipationPage(
                      classId: classId,
                      studentDocId: studentId,
                      studentName: studentName,
                      studentNis: studentNis,
                    ));
              },
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: cardBorder),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.15)
                          : Colors.black.withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Image.asset(
                        'assets/icon/Ujian-Semester.png',
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalization.menuSemesterExamSchedule,
                            style: TextStyle(
                              color: titleColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            AppLocalization.isIndonesian
                                ? 'Ketuk untuk melihat jadwal dan mulai ujian UTS/UAS Anda.'
                                : 'Tap to view schedule and start your Midterm/Final exams.',
                            style: TextStyle(color: subtitleColor, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios_rounded,
                        size: 14, color: subtitleColor),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
          ],
        );
      },
    );
  }

  Widget _buildSectionTitle(String title, IconData icon, bool isDark) {
    final iconColor = isDark
        ? Colors.white.withValues(alpha: 0.8)
        : const Color(0xFF1E1B4B).withValues(alpha: 0.8);
    final textColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
    return Row(
      children: [
        Icon(icon, color: iconColor, size: 20),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: textColor,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildMenuGrid(bool isDark) {
    final parentLinked = _studentData?['parentLinked'] == true;
    final isLulus = _studentData?['lulus'] == true;

    final baseMenus = isLulus
        ? [
            {
              'id': 'Absensi',
              'title': AppLocalization.menuAttendance,
              'iconAsset': 'assets/icon/Absensi.png',
              'color': const Color(0xFF8B5CF6),
            },
            {
              'id': 'Nilai',
              'title': AppLocalization.menuGrades,
              'iconAsset': 'assets/icon/Nilai.png',
              'color': const Color(0xFF10B981),
            },
          ]
        : [
            {
              'id': 'Absensi',
              'title': AppLocalization.menuAttendance,
              'iconAsset': 'assets/icon/Absensi.png',
              'color': const Color(0xFF8B5CF6),
            },
            {
              'id': 'Jadwal Saya',
              'title': AppLocalization.menuMySchedule,
              'iconAsset': 'assets/icon/Jadwal.png',
              'color': const Color(0xFFF59E0B),
            },
            {
              'id': 'Nilai',
              'title': AppLocalization.menuGrades,
              'iconAsset': 'assets/icon/Nilai.png',
              'color': const Color(0xFF10B981),
            },
            {
              'id': 'Chat Guru',
              'title': AppLocalization.menuTeacherChat,
              'iconAsset': 'assets/icon/Chat-Guru.png',
              'color': const Color(0xFFF97316),
            },
            {
              'id': 'Tugas Saya',
              'title': AppLocalization.menuMyTasks,
              'iconAsset': 'assets/icon/Tugas-Saya.png',
              'color': const Color(0xFF6366F1),
            },
            {
              'id': 'Ujian Online',
              'title': AppLocalization.menuOnlineExam,
              'iconAsset': 'assets/icon/Ujian-Semester.png',
              'color': const Color(0xFF8B5CF6),
            },
            {
              'id': 'Pelanggaran',
              'title': AppLocalization.menuViolations,
              'iconAsset': 'assets/icon/Pelanggaran-Murid.png',
              'color': const Color(0xFFEF4444),
            },
            {
              'id': parentLinked ? 'Sudah Terhubung' : 'Sambungkan ke Orang Tua',
              'title': parentLinked
                  ? (AppLocalization.isIndonesian ? 'Sudah Terhubung' : 'Already Connected')
                  : (AppLocalization.isIndonesian ? 'Sambungkan ke Orang Tua' : 'Connect to Parent'),
              'iconAsset': 'assets/icon/Sambungkan-ke-orang-tua.png',
              'color': parentLinked
                  ? const Color(0xFF10B981)
                  : const Color(0xFF6366F1),
            },
            {
              'id': 'Keuangan & SPP',
              'title': AppLocalization.menuFinanceAndSPP,
              'iconAsset': 'assets/icon/Keuangan&SPP.png',
              'color': const Color(0xFF10B981),
            },
          ];

    Widget buildGrid(List<Map<String, dynamic>> menuList) {
      final cardBg = isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white;
      final cardBorder = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.06);
      final textColor = isDark ? Colors.white : const Color(0xFF1E1B4B);

      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          childAspectRatio: 1.1,
        ),
        itemCount: menuList.length,
        itemBuilder: (context, index) {
          final menu = menuList[index];
          final color = menu['color'] as Color;
          final badge = menu['badge'] as String?;
          return Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: cardBorder),
              boxShadow: isDark
                  ? []
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _handleMenuTap(menu['id'] as String),
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Builder(
                            builder: (context) {
                              final container = Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: Image.asset(
                                  menu['iconAsset'] as String,
                                  width: 38,
                                  height: 38,
                                  fit: BoxFit.contain,
                                ),
                              );

                              if (menu['id'] == 'Chat Guru' && _studentDocId != null) {
                                return ChatUnreadBadge(
                                  schoolId: SessionService.currentUser!.schoolId,
                                  userId: _studentDocId!,
                                  role: 'student',
                                  top: -2,
                                  right: -2,
                                  child: container,
                                );
                              }

                              if (menu['id'] == 'Keuangan & SPP' && _studentDocId != null) {
                                return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                                  stream: FirebaseFirestore.instance
                                      .collection('schools')
                                      .doc(SessionService.currentUser!.schoolId)
                                      .collection('student_bills')
                                      .where('studentId', isEqualTo: _studentDocId)
                                      .where('status', isEqualTo: 'unpaid')
                                      .snapshots(),
                                  builder: (context, billsSnapshot) {
                                    final unpaidCount = billsSnapshot.data?.docs.length ?? 0;
                                    if (unpaidCount == 0) return container;

                                    return Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        container,
                                        Positioned(
                                          top: -4,
                                          right: -4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.redAccent,
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(
                                                color: isDark ? const Color(0xFF0F0C20) : Colors.white,
                                                width: 1.5,
                                              ),
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth: 18,
                                              minHeight: 18,
                                            ),
                                            child: Center(
                                              child: Text(
                                                '$unpaidCount',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                );
                              }

                              if (menu['id'] == 'Tugas Saya' &&
                                  _studentDocId != null &&
                                  _studentData?['classId'] != null) {
                                final studentClassId = _studentData!['classId'] as String;
                                return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                                  stream: FirebaseFirestore.instance
                                      .collection('schools')
                                      .doc(SessionService.currentUser!.schoolId)
                                      .collection('tasks')
                                      .where('classId', isEqualTo: studentClassId)
                                      .snapshots(),
                                  builder: (context, tasksSnapshot) {
                                    final tasks = tasksSnapshot.data?.docs ?? [];
                                    if (tasks.isEmpty) return container;

                                    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                                      stream: FirebaseFirestore.instance
                                          .collection('schools')
                                          .doc(SessionService.currentUser!.schoolId)
                                          .collection('task_submissions')
                                          .where('studentId', isEqualTo: _studentDocId)
                                          .snapshots(),
                                      builder: (context, submissionsSnapshot) {
                                        final submissions = submissionsSnapshot.data?.docs ?? [];
                                        final submittedTaskIds = submissions
                                            .map((doc) => doc.data()['taskId']?.toString())
                                            .toSet();

                                        final pendingCount = tasks.where((taskDoc) {
                                          final taskId = taskDoc.id;
                                          final taskData = taskDoc.data();
                                          final status = taskData['status']?.toString() ?? 'active';
                                          final taskTahunAjaran = taskData['tahunAjaran']?.toString();
                                          final taskSemester = taskData['semester']?.toString();

                                          if (status != 'active') return false;
                                          if (taskTahunAjaran != _tahunAjaran ||
                                              taskSemester != _activeSemester) {
                                            return false;
                                          }

                                          // Jika tugas belum dikerjakan, tapi sudah melewati tenggat waktu (dueDate), jangan dihitung
                                          final dueDateObj = taskData['dueDate'];
                                          if (dueDateObj != null && dueDateObj is Timestamp) {
                                            final dueDate = dueDateObj.toDate();
                                            if (dueDate.isBefore(DateTime.now())) {
                                              return false;
                                            }
                                          }

                                          return !submittedTaskIds.contains(taskId);
                                        }).length;

                                        if (pendingCount > 0) {
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              container,
                                              Positioned(
                                                top: -4,
                                                right: -4,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: Colors.redAccent,
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(
                                                      color: isDark ? const Color(0xFF0F0C20) : Colors.white,
                                                      width: 1.5,
                                                    ),
                                                  ),
                                                  constraints: const BoxConstraints(
                                                    minWidth: 18,
                                                    minHeight: 18,
                                                  ),
                                                  child: Center(
                                                    child: Text(
                                                      '$pendingCount',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9,
                                                        fontWeight: FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        }
                                        return container;
                                      },
                                    );
                                  },
                                );
                              }

                              return container;
                            },
                          ),
                          const SizedBox(height: 12),
                          Text(
                            menu['title'] as String,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (badge != null)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: _buildPackageBadge(badge),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    return buildGrid(baseMenus);
  }


  Widget _buildPackageBadge(String badge) {
    final isBasic = badge == 'BASIC';
    final gradient = isBasic
        ? const LinearGradient(
            colors: [Color(0xFF3B82F6), Color(0xFF2563EB)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        : const LinearGradient(
            colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: (isBasic ? const Color(0xFF3B82F6) : const Color(0xFFF59E0B))
                .withValues(alpha: 0.4),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        badge,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 8,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Future<void> _handleMenuTap(String title) async {
    final user = SessionService.currentUser!;
    switch (title) {
      case 'Absensi':
        if (_studentDocId == null || _studentData == null) {
          Get.snackbar(
            'Informasi',
            'Data murid belum lengkap. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else if (_studentData?['lulus'] == true) {
          Get.to(
            () => StudentAttendanceHistoryPage(
              studentDocId: _studentDocId!,
              className: _className ?? '-',
              studentName: _studentData?['nama'] ?? 'Murid',
            ),
          );
        } else if (_className == null || _className!.trim().isEmpty) {
          Get.snackbar(
            'Informasi',
            'Anda belum terhubung ke kelas manapun. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          Get.to(
            () => StudentAttendancePage(
              studentDocId: _studentDocId!,
              studentData: _studentData!,
              className: _className!,
              tahunAjaran: _tahunAjaran ?? '-',
              semester: _activeSemester ?? '-',
            ),
          );
        }
        break;
        case 'Kartu QR Saya':
  if (_studentDocId == null || _studentData == null) {
    Get.snackbar(
      'Informasi',
      'Data murid belum lengkap. Hubungi admin sekolah.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.amber,
      colorText: Colors.black,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
    );
  } else {
    Get.to(() => StudentQrIdentityPage(
      studentDocId: _studentDocId!,
      studentData: _studentData!,
      schoolId: user.schoolId,
      schoolName: _schoolName,
    ));
  }
  break;
      case 'Jadwal Saya':
        if (_className == null || _className!.trim().isEmpty) {
          Get.snackbar(
            'Informasi',
            'Anda belum masuk ke kelas manapun. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          Get.to(() => StudentSchedulePage(className: _className!));
        }
        break;
      case 'Tugas Saya':
        if (_studentDocId == null ||
            _studentData == null ||
            _className == null ||
            _className!.trim().isEmpty) {
          Get.snackbar(
            'Informasi',
            'Anda belum terhubung ke kelas manapun. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          Get.to(
            () => StudentTasksPage(
              studentDocId: _studentDocId!,
              studentData: _studentData!,
              className: _className!,
              tahunAjaran: _tahunAjaran ?? '-',
              semester: _activeSemester ?? '-',
            ),
          );
        }
        break;
      case 'Ujian Online':
        if (_studentDocId == null ||
            _studentData == null ||
            _studentData?['classId'] == null) {
          Get.snackbar(
            'Informasi',
            'Anda belum terhubung ke kelas manapun. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          final classId = _studentData!['classId'] as String;
          Get.to(() => StudentExamsPage(classId: classId));
        }
        break;
      case 'Jadwal UTS/UAS':
        if (_studentDocId == null ||
            _studentData == null ||
            _studentData?['classId'] == null) {
          Get.snackbar(
            'Informasi',
            'Anda belum terhubung ke kelas manapun. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          final classId = _studentData!['classId'] as String;
          final studentName = _studentData!['nama'] ?? '';
          final studentNis = _studentData!['nis'] ?? '';
          Get.to(() => StudentExamParticipationPage(
                classId: classId,
                studentDocId: _studentDocId!,
                studentName: studentName,
                studentNis: studentNis,
              ));
        }
        break;


      case 'Pelanggaran':
        if (_studentDocId == null) {
          Get.snackbar(
            'Informasi',
            'Data murid belum lengkap. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          Get.to(
            () => const ParentViolationPage(),
            arguments: {
              'schoolId': user.schoolId,
              'studentId': _studentDocId!,
            },
          );
        }
        break;
      case 'Nilai':
        if (_studentDocId == null || _className == null) {
          Get.snackbar(
            'Informasi',
            'Data murid belum lengkap. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          // Ambil classId dari studentData
          final classId = (_studentData?['classId'] as String?) ?? '';
          if (classId.isEmpty) {
            Get.snackbar(
              'Informasi',
              'Anda belum masuk ke kelas manapun. Hubungi admin sekolah.',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: Colors.amber,
              colorText: Colors.black,
              margin: const EdgeInsets.all(16),
              borderRadius: 12,
              icon: const Icon(Icons.info_outline, color: Colors.black),
            );
          } else {
            Get.to(
              () => StudentGradesPage(
                studentDocId: _studentDocId!,
                className: _className!,
                classId: classId,
                tahunAjaran: _tahunAjaran ?? '-',
                semester: _activeSemester ?? '-',
              ),
            );
          }
        }
        break;
      case 'Chat Guru':
        if (_studentDocId == null || _className == null) {
          Get.snackbar(
            'Informasi',
            'Data murid belum lengkap. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          Get.to(
            () => StudentChatListPage(
              schoolId: user.schoolId,
              studentDocId: _studentDocId!,
              studentName: _studentData?['nama'] ?? 'Murid',
              className: _className!,
            ),
          );
        }
        break;
      case 'Sambungkan ke Orang Tua':
        if (_studentDocId == null) {
          Get.snackbar(
            AppLocalization.isIndonesian ? 'Informasi' : 'Information',
            AppLocalization.isIndonesian
                ? 'Data murid belum lengkap. Hubungi admin sekolah.'
                : 'Student data is incomplete. Contact school admin.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          final linked = await Get.to<bool>(
            () => StudentLinkParentPage(
              schoolId: user.schoolId,
              studentId: _studentDocId!,
              studentName: _studentData?['nama'] ?? 'Murid',
            ),
          );
          if (linked == true && mounted) {
            await _resolveStudentDocId();
            Get.snackbar(
              AppLocalization.isIndonesian ? 'Berhasil' : 'Success',
              AppLocalization.isIndonesian
                  ? 'Akun orang tua berhasil terhubung.'
                  : 'Parent account successfully connected.',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: const Color(0xFF10B981),
              colorText: Colors.white,
              margin: const EdgeInsets.all(16),
              borderRadius: 12,
              icon: const Icon(Icons.verified_rounded, color: Colors.white),
            );
          }
        }
        break;
      case 'Sudah Terhubung':
        Get.snackbar(
          AppLocalization.isIndonesian ? 'Terhubung' : 'Connected',
          AppLocalization.isIndonesian
              ? 'Akun Anda sudah terhubung dengan orang tua.'
              : 'Your account is already connected with parents.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
          margin: const EdgeInsets.all(16),
          borderRadius: 12,
          icon: const Icon(Icons.verified_rounded, color: Colors.white),
        );
        break;
      case 'Surat Izin Digital':
        Get.toNamed(AppRoutes.comingSoonSuratIzinMurid);
        break;
      case 'Keuangan & SPP':
        if (_studentDocId == null) {
          Get.snackbar(
            'Informasi',
            'Data murid belum lengkap. Hubungi admin sekolah.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.amber,
            colorText: Colors.black,
            margin: const EdgeInsets.all(16),
            borderRadius: 12,
            icon: const Icon(Icons.info_outline, color: Colors.black),
          );
        } else {
          Get.to(
            () => StudentPaymentPage(
              schoolId: user.schoolId,
              studentId: _studentDocId!,
              studentName: _studentData?['nama'] ?? 'Murid',
            ),
          );
        }
        break;
      default:
        break;
    }
  }

  Future<void> _logout() async {
    final isDark = AuthBackground.isDarkMode.value;
    final bool? confirm = await Get.dialog<bool>(
      AlertDialog(
        backgroundColor: isDark ? const Color(0xFF0F0C20) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
        title: Row(
          children: [
            const Icon(Icons.logout_rounded, color: Color(0xFFEF4444)),
            const SizedBox(width: 10),
            Text(
              'Keluar Akun',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF1E1B4B),
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: Text(
          'Apakah Anda yakin ingin keluar dari aplikasi?',
          style: TextStyle(
            color: isDark
                ? Colors.white.withValues(alpha: 0.7)
                : const Color(0xFF1E1B4B).withValues(alpha: 0.6),
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text(
              'Batal',
              style: TextStyle(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.5)
                    : const Color(0xFF1E1B4B).withValues(alpha: 0.5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              elevation: 0,
            ),
            child: const Text(
              'Keluar',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await _reportLogoutBehavior();
      await AppAuthService.logout();
    } catch (e) {
      // ignore errors
    }
  }
}
