import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'dart:math' as math;


import '../../../../../core/services/session_service.dart';
import '../../../../authentication/widgets/auth_background.dart';
import '../../classes/data/class_service.dart';
import '../../subjects/data/subject_service.dart';
import '../../teachers/data/teacher_service.dart';
import '../Service/class_schedule_service.dart';

class AutoScheduleGeneratorPage extends StatefulWidget {
  const AutoScheduleGeneratorPage({super.key});

  @override
  State<AutoScheduleGeneratorPage> createState() => _AutoScheduleGeneratorPageState();
}

class _AutoScheduleGeneratorPageState extends State<AutoScheduleGeneratorPage> {
  final _classService = ClassService();
  final _subjectService = SubjectService();
  final _teacherService = TeacherService();
  final _scheduleService = ClassScheduleService();

  bool _isLoading = false;
  String _statusMessage = '';

  // Generator Config
  List<String> _days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat'];
  int _slotsPerDay = 8;
  TimeOfDay _startTime = const TimeOfDay(hour: 7, minute: 0);
  int _minutesPerSlot = 45;
  
  // Breaks Config
  int _break1AfterSlot = 4;
  int _break1DurationMin = 30;
  
  int _break2AfterSlot = 6;
  int _break2DurationMin = 15;

  Future<void> _runGenerator() async {
    setState(() {
      _isLoading = true;
      _statusMessage = 'Memuat data kelas, guru, dan mata pelajaran...';
    });

    try {
      final schoolId = SessionService.currentUser!.schoolId;

      // 1. Fetch all data
      final classesSnap = await _classService.getClasses(schoolId).first;
      final subjectsSnap = await _subjectService.getSubjects(schoolId).first;
      final teachersSnap = await _teacherService.getTeachers(schoolId).first;

      final classes = classesSnap.docs;
      final subjects = subjectsSnap.docs;
      final teachers = teachersSnap.docs;

      if (classes.isEmpty || subjects.isEmpty || teachers.isEmpty) {
        throw ('Data kelas, mata pelajaran, atau guru masih kosong. Silakan isi terlebih dahulu.');
      }

      // 1.5 Fetch teacher subject mappings
      final tsSnap = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolId)
          .collection('teacher_subjects')
          .get();
      
      final Map<String, List<String>> eligibleTeachersBySubject = {};
      for (final doc in tsSnap.docs) {
        final data = doc.data();
        final sId = data['subjectId'] as String?;
        final tId = data['teacherId'] as String?;
        if (sId != null && tId != null) {
          eligibleTeachersBySubject.putIfAbsent(sId, () => []).add(tId);
        }
      }

      setState(() {
        _statusMessage = 'Menghitung kombinasi jadwal...';
      });

      // Map subjectId -> namaMapel for reporting
      final Map<String, String> subjectNamesById = {};
      for (final s in subjects) {
        final sData = s.data() as Map<String, dynamic>? ?? {};
        subjectNamesById[s.id] = (sData['namaMapel'] ?? 'Mata Pelajaran').toString();
      }

      // Compute total school-wide JP demand per subject
      final Map<String, int> totalSchoolJpBySubject = {};
      for (final c in classes) {
        final cData = c.data() as Map<String, dynamic>? ?? {};
        if (cData['subjectQuotas'] != null) {
          final qMap = Map<String, int>.from(cData['subjectQuotas']);
          qMap.forEach((sId, jp) {
            if (jp > 0) {
              totalSchoolJpBySubject[sId] = (totalSchoolJpBySubject[sId] ?? 0) + jp;
            }
          });
        }
      }

      // Report collectors
      final Set<String> subjectsUsedWithoutTeacher = {};
      final Map<String, Map<String, dynamic>> subjectShortfallSummary = {};
      final List<Map<String, dynamic>> classReports = [];

      // We need a list to store generated schedules
      final List<Map<String, dynamic>> generatedSchedules = [];

      // A helper to track which teacher is busy at which Day-Slot index
      // Key: "Hari_SlotIndex", Value: Set of teacherIds
      final Map<String, Set<String>> busyTeachers = {};

      // Helper to calculate time
      String formatTime(TimeOfDay t) {
        return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      }

      TimeOfDay addMinutes(TimeOfDay t, int min) {
        int totalMin = t.hour * 60 + t.minute + min;
        return TimeOfDay(hour: (totalMin ~/ 60) % 24, minute: totalMin % 60);
      }

      // Generate times for a day
      final List<Map<String, dynamic>> daySlots = [];
      TimeOfDay currentTime = _startTime;
      int subjectSlotIndex = 1;

      while (subjectSlotIndex <= _slotsPerDay) {
        final start = currentTime;
        final end = addMinutes(start, _minutesPerSlot);
        daySlots.add({
          'type': 'pelajaran',
          'slotIndex': subjectSlotIndex,
          'start': formatTime(start),
          'end': formatTime(end),
        });
        currentTime = end;

        if (subjectSlotIndex == _break1AfterSlot) {
          final breakEnd = addMinutes(currentTime, _break1DurationMin);
          daySlots.add({
            'type': 'istirahat',
            'slotIndex': -1,
            'start': formatTime(currentTime),
            'end': formatTime(breakEnd),
          });
          currentTime = breakEnd;
        } else if (subjectSlotIndex == _break2AfterSlot) {
          final breakEnd = addMinutes(currentTime, _break2DurationMin);
          daySlots.add({
            'type': 'istirahat',
            'slotIndex': -1,
            'start': formatTime(currentTime),
            'end': formatTime(breakEnd),
          });
          currentTime = breakEnd;
        }

        subjectSlotIndex++;
      }

      final lessonSlots = daySlots.where((s) => s['type'] == 'pelajaran').toList();

  bool _isAgamaSubject(String namaMapel, String kodeMapel) {
    final name = namaMapel.toLowerCase().trim();
    final code = kodeMapel.toLowerCase().trim();

    const religionKeywords = [
      'agama',
      'keagamaan',
      'islam',
      'kristen',
      'katolik',
      'katholik',
      'buddha',
      'budha',
      'hindu',
      'konghucu',
      'khonghucu',
    ];

    const religionCodes = [
      'pai',
      'pak',
      'pab',
      'pakk',
      'pabp',
      'pah',
      'pakh',
    ];

    if (religionCodes.contains(code)) return true;

    for (final keyword in religionKeywords) {
      if (name.contains(keyword) || code.contains(keyword)) {
        return true;
      }
    }

    return false;
  }

      // 2. Generate for each class
      for (final c in classes) {
        final classId = c.id;
        final className = c.data()['namaKelas'] ?? '';

        final classData = c.data() as Map<String, dynamic>? ?? {};
        Map<String, int> quotas = {};
        if (classData['subjectQuotas'] != null) {
          quotas = Map<String, int>.from(classData['subjectQuotas']);
        }

        // Skip classes that have no lesson hours (quotas) configured or all are 0
        quotas.removeWhere((key, value) => value <= 0);
        final totalSubjectSlots = _days.length * _slotsPerDay;
        if (quotas.isEmpty) {
          classReports.add({
            'className': className.toString().isEmpty ? classId : className.toString(),
            'hasQuotas': false,
            'totalAvailableSlots': totalSubjectSlots,
            'targetEffectiveSlots': 0,
            'filledClassSlots': 0,
            'emptySlotCount': 0,
            'guruKosongSlots': 0,
            'subjectsWithoutTeacher': <String>[],
            'shortfallSubjects': <Map<String, dynamic>>[],
          });
          continue;
        }

        if (totalSubjectSlots == 0) continue;

        final List<String> classSubjectsWithoutTeacher = [];
        for (final sId in quotas.keys) {
          if ((eligibleTeachersBySubject[sId] ?? []).isEmpty) {
            final sName = subjectNamesById[sId] ?? sId;
            classSubjectsWithoutTeacher.add(sName);
            subjectsUsedWithoutTeacher.add(sName);
          }
        }

        // Separate subjects into religion and non-religion
        final List<QueryDocumentSnapshot<Map<String, dynamic>>> religionSubjectDocs = [];
        final List<QueryDocumentSnapshot<Map<String, dynamic>>> nonReligionSubjectDocs = [];

        for (final subject in subjects) {
          final data = subject.data() as Map<String, dynamic>? ?? {};
          final subjectId = subject.id;
          final quota = quotas[subjectId] ?? 0;
          if (quota <= 0) continue;

          final namaMapel = (data['namaMapel'] ?? '').toString();
          final kodeMapel = (data['kodeMapel'] ?? '').toString();

          if (_isAgamaSubject(namaMapel, kodeMapel)) {
            religionSubjectDocs.add(subject as QueryDocumentSnapshot<Map<String, dynamic>>);
          } else {
            nonReligionSubjectDocs.add(subject as QueryDocumentSnapshot<Map<String, dynamic>>);
          }
        }

        final List<Map<String, dynamic>> blocks = [];

        // Partition non-religion subjects into blocks of sizes 1, 2, or 3
        for (final subject in nonReligionSubjectDocs) {
          int quota = quotas[subject.id] ?? 0;
          while (quota > 0) {
            if (quota == 4) {
              final isTwoTwo = math.Random().nextInt(100) < 98;
              if (isTwoTwo) {
                blocks.add({'subjectId': subject.id, 'size': 2, 'doc': subject, 'isReligionGroup': false});
                blocks.add({'subjectId': subject.id, 'size': 2, 'doc': subject, 'isReligionGroup': false});
              } else {
                blocks.add({'subjectId': subject.id, 'size': 3, 'doc': subject, 'isReligionGroup': false});
                blocks.add({'subjectId': subject.id, 'size': 1, 'doc': subject, 'isReligionGroup': false});
              }
              quota -= 4;
            } else if (quota == 3) {
              final isGrouped = math.Random().nextInt(100) < 80;
              if (isGrouped) {
                blocks.add({'subjectId': subject.id, 'size': 3, 'doc': subject, 'isReligionGroup': false});
                quota -= 3;
              } else {
                blocks.add({'subjectId': subject.id, 'size': 2, 'doc': subject, 'isReligionGroup': false});
                blocks.add({'subjectId': subject.id, 'size': 1, 'doc': subject, 'isReligionGroup': false});
                quota -= 3;
              }
            } else if (quota >= 5) {
              blocks.add({'subjectId': subject.id, 'size': 2, 'doc': subject, 'isReligionGroup': false});
              quota -= 2;
            } else if (quota == 2) {
              blocks.add({'subjectId': subject.id, 'size': 2, 'doc': subject, 'isReligionGroup': false});
              quota -= 2;
            } else {
              blocks.add({'subjectId': subject.id, 'size': 1, 'doc': subject, 'isReligionGroup': false});
              quota -= 1;
            }
          }
        }

        // Partition religion subjects into grouped blocks (supports 3, 2+1, or 1+1+1)
        if (religionSubjectDocs.isNotEmpty) {
          int maxReligionQuota = 0;
          for (final s in religionSubjectDocs) {
            final q = quotas[s.id] ?? 0;
            if (q > maxReligionQuota) maxReligionQuota = q;
          }

          while (maxReligionQuota > 0) {
            if (maxReligionQuota == 3) {
              final mode = math.Random().nextInt(3); // 0: [3], 1: [2, 1], 2: [1, 1, 1]
              if (mode == 0) {
                blocks.add({'isReligionGroup': true, 'size': 3, 'docs': religionSubjectDocs});
              } else if (mode == 1) {
                blocks.add({'isReligionGroup': true, 'size': 2, 'docs': religionSubjectDocs});
                blocks.add({'isReligionGroup': true, 'size': 1, 'docs': religionSubjectDocs});
              } else {
                blocks.add({'isReligionGroup': true, 'size': 1, 'docs': religionSubjectDocs});
                blocks.add({'isReligionGroup': true, 'size': 1, 'docs': religionSubjectDocs});
                blocks.add({'isReligionGroup': true, 'size': 1, 'docs': religionSubjectDocs});
              }
              maxReligionQuota -= 3;
            } else if (maxReligionQuota == 4) {
              final isTwoTwo = math.Random().nextInt(100) < 80;
              if (isTwoTwo) {
                blocks.add({'isReligionGroup': true, 'size': 2, 'docs': religionSubjectDocs});
                blocks.add({'isReligionGroup': true, 'size': 2, 'docs': religionSubjectDocs});
              } else {
                blocks.add({'isReligionGroup': true, 'size': 3, 'docs': religionSubjectDocs});
                blocks.add({'isReligionGroup': true, 'size': 1, 'docs': religionSubjectDocs});
              }
              maxReligionQuota -= 4;
            } else {
              final size = maxReligionQuota >= 2 ? 2 : 1;
              blocks.add({
                'isReligionGroup': true,
                'size': size,
                'docs': religionSubjectDocs,
              });
              maxReligionQuota -= size;
            }
          }
        }

        // Sort blocks by size descending (size 3 blocks first, then 2, then 1)
        blocks.sort((a, b) => (b['size'] as int).compareTo(a['size'] as int));

        // Key: "hari", Value: Map of slotIndex to schedule entry map
        final Map<String, Map<int, Map<String, dynamic>>> classGrid = {};
        for (final day in _days) {
          classGrid[day] = {};
        }

        final Map<String, String> assignedTeacherForSubject = {};
        final Set<String> teachersTeachingInThisClass = {};
        final Map<String, Set<String>> subjectFailureReasons = {};

        void recordSubjectFailure(String sId, String reason) {
          subjectFailureReasons.putIfAbsent(sId, () => <String>{}).add(reason);
        }

        for (final block in blocks) {
          if (block['isReligionGroup'] == true) {
            final docs = block['docs'] as List<QueryDocumentSnapshot<Map<String, dynamic>>>;
            final blockSize = block['size'] as int;

            final List<Map<String, dynamic>> options = [];

            for (final day in _days) {
              bool alreadyScheduledToday = false;
              for (final slot in lessonSlots) {
                final sIdx = slot['slotIndex'] as int;
                if (classGrid[day]!.containsKey(sIdx) && classGrid[day]![sIdx]?['isReligionGroup'] == true) {
                  alreadyScheduledToday = true;
                  break;
                }
              }
              if (alreadyScheduledToday) continue;

              for (int i = 0; i <= lessonSlots.length - blockSize; i++) {
                bool fits = true;
                for (int j = 0; j < blockSize; j++) {
                  final slotIdx = lessonSlots[i + j]['slotIndex'] as int;
                  if (classGrid[day]!.containsKey(slotIdx)) {
                    fits = false;
                    break;
                  }
                }
                if (!fits) continue;

                // Check if for every religion doc in docs, a free teacher can be found
                final Map<String, String> chosenTeachers = {};
                bool allTeachersAvailable = true;

                for (final sDoc in docs) {
                  final sId = sDoc.id;
                  List<String> eligibleTeacherIds = eligibleTeachersBySubject[sId] ?? [];
                  if (assignedTeacherForSubject.containsKey(sId)) {
                    eligibleTeacherIds = [assignedTeacherForSubject[sId]!];
                  } else {
                    eligibleTeacherIds = eligibleTeacherIds
                        .where((tId) => !teachersTeachingInThisClass.contains(tId))
                        .toList();
                  }

                  String? freeTeacherId;
                  for (final tId in eligibleTeacherIds) {
                    bool teacherFree = true;
                    for (int j = 0; j < blockSize; j++) {
                      final slotIdx = lessonSlots[i + j]['slotIndex'] as int;
                      final slotKey = '${day}_$slotIdx';
                      if (busyTeachers[slotKey]?.contains(tId) == true) {
                        teacherFree = false;
                        break;
                      }
                    }
                    if (teacherFree) {
                      freeTeacherId = tId;
                      break;
                    }
                  }

                  if (freeTeacherId != null) {
                    chosenTeachers[sId] = freeTeacherId;
                  } else {
                    if (eligibleTeacherIds.isNotEmpty) {
                      chosenTeachers[sId] = eligibleTeacherIds.first;
                    } else if (teachers.isNotEmpty) {
                      chosenTeachers[sId] = teachers.first.id;
                    } else {
                      allTeachersAvailable = false;
                      break;
                    }
                  }
                }

                if (allTeachersAvailable) {
                  options.add({
                    'day': day,
                    'startIndex': i,
                    'teachersMap': chosenTeachers,
                  });
                }
              }
            }

            if (options.isNotEmpty) {
              final opt = options[math.Random().nextInt(options.length)];
              final day = opt['day'] as String;
              final startIndex = opt['startIndex'] as int;
              final teachersMap = opt['teachersMap'] as Map<String, String>;

              for (int j = 0; j < blockSize; j++) {
                final slot = lessonSlots[startIndex + j];
                final slotIdx = slot['slotIndex'] as int;
                final slotKey = '${day}_$slotIdx';

                classGrid[day]![slotIdx] = {
                  'jenisJadwal': 'pelajaran',
                  'isReligionGroup': true,
                  'hari': day,
                  'jamMulai': slot['start'],
                  'jamSelesai': slot['end'],
                };

                for (final sDoc in docs) {
                  final sId = sDoc.id;
                  final tId = teachersMap[sId] ?? '';
                  final sData = sDoc.data();

                  if (tId.isNotEmpty) {
                    busyTeachers.putIfAbsent(slotKey, () => <String>{}).add(tId);
                    assignedTeacherForSubject[sId] = tId;
                    teachersTeachingInThisClass.add(tId);
                  }

                  final teacherDoc = tId.isNotEmpty ? teachers.firstWhereOrNull((t) => t.id == tId) : null;

                  generatedSchedules.add({
                    'classId': classId,
                    'className': className,
                    'jenisJadwal': 'pelajaran',
                    'subjectId': sId,
                    'subjectName': sData['namaMapel'] ?? 'Pendidikan Agama',
                    'teacherId': tId,
                    'teacherName': teacherDoc?.data()['nama'] ?? 'Guru Kosong',
                    'hari': day,
                    'jamMulai': slot['start'],
                    'jamSelesai': slot['end'],
                  });
                }
              }
            } else {
              // Fallback 1 & 2 for religion group: split into 1-JP slots if consecutive block didn't fit
              for (int k = 0; k < blockSize; k++) {
                final List<Map<String, dynamic>> singleOptions = [];
                final List<Map<String, dynamic>> relaxedSingleOptions = [];

                for (final day in _days) {
                  bool alreadyToday = false;
                  for (final slot in lessonSlots) {
                    final sIdx = slot['slotIndex'] as int;
                    if (classGrid[day]!.containsKey(sIdx) &&
                        classGrid[day]![sIdx]?['isReligionGroup'] == true) {
                      alreadyToday = true;
                      break;
                    }
                  }

                  for (final slot in lessonSlots) {
                    final sIdx = slot['slotIndex'] as int;
                    if (classGrid[day]!.containsKey(sIdx)) continue;

                    final Map<String, String> chosenTeachers = {};
                    bool allAvailable = true;
                    for (final sDoc in docs) {
                      final sId = sDoc.id;
                      List<String> eligibleTeacherIds = eligibleTeachersBySubject[sId] ?? [];
                      if (assignedTeacherForSubject.containsKey(sId)) {
                        eligibleTeacherIds = [assignedTeacherForSubject[sId]!];
                      } else {
                        eligibleTeacherIds = eligibleTeacherIds
                            .where((tId) => !teachersTeachingInThisClass.contains(tId))
                            .toList();
                      }

                      String? freeTeacherId;
                      final slotKey = '${day}_$sIdx';
                      for (final tId in eligibleTeacherIds) {
                        if (busyTeachers[slotKey]?.contains(tId) != true) {
                          freeTeacherId = tId;
                          break;
                        }
                      }

                      if (freeTeacherId != null) {
                        chosenTeachers[sId] = freeTeacherId;
                      } else if (eligibleTeacherIds.isNotEmpty) {
                        chosenTeachers[sId] = eligibleTeacherIds.first;
                      } else if (teachers.isNotEmpty) {
                        chosenTeachers[sId] = teachers.first.id;
                      } else {
                        allAvailable = false;
                        break;
                      }
                    }

                    if (allAvailable) {
                      final opt = {
                        'day': day,
                        'slot': slot,
                        'teachersMap': chosenTeachers,
                      };
                      if (!alreadyToday) {
                        singleOptions.add(opt);
                      } else {
                        relaxedSingleOptions.add(opt);
                      }
                    }
                  }
                }

                final pool = singleOptions.isNotEmpty ? singleOptions : relaxedSingleOptions;
                if (pool.isNotEmpty) {
                  final opt = pool[math.Random().nextInt(pool.length)];
                  final day = opt['day'] as String;
                  final slot = opt['slot'] as Map<String, dynamic>;
                  final sIdx = slot['slotIndex'] as int;
                  final slotKey = '${day}_$sIdx';
                  final teachersMap = opt['teachersMap'] as Map<String, String>;

                  classGrid[day]![sIdx] = {
                    'jenisJadwal': 'pelajaran',
                    'isReligionGroup': true,
                    'hari': day,
                    'jamMulai': slot['start'],
                    'jamSelesai': slot['end'],
                  };

                  for (final sDoc in docs) {
                    final sId = sDoc.id;
                    final tId = teachersMap[sId] ?? '';
                    final sData = sDoc.data();

                    if (tId.isNotEmpty) {
                      busyTeachers.putIfAbsent(slotKey, () => <String>{}).add(tId);
                      assignedTeacherForSubject[sId] = tId;
                      teachersTeachingInThisClass.add(tId);
                    }

                    final teacherDoc = tId.isNotEmpty ? teachers.firstWhereOrNull((t) => t.id == tId) : null;

                    generatedSchedules.add({
                      'classId': classId,
                      'className': className,
                      'jenisJadwal': 'pelajaran',
                      'subjectId': sId,
                      'subjectName': sData['namaMapel'] ?? 'Pendidikan Agama',
                      'teacherId': tId,
                      'teacherName': teacherDoc?.data()['nama'] ?? 'Guru Kosong',
                      'hari': day,
                      'jamMulai': slot['start'],
                      'jamSelesai': slot['end'],
                    });
                  }
                } else {
                  for (final sDoc in docs) {
                    final sId = sDoc.id;
                    final tCount = (eligibleTeachersBySubject[sId] ?? []).length;
                    final totalDemand = totalSchoolJpBySubject[sId] ?? 0;
                    if (tCount == 0) {
                      recordSubjectFailure(sId, 'no_teacher');
                    } else if (totalDemand > tCount * totalSubjectSlots) {
                      recordSubjectFailure(sId, 'insufficient_teachers');
                    } else {
                      recordSubjectFailure(sId, 'class_full');
                    }
                  }
                }
              }
            }
            continue;
          }

          final subjectId = block['subjectId'] as String;
          final subjectDoc = block['doc'] as QueryDocumentSnapshot<Map<String, dynamic>>;
          final blockSize = block['size'] as int;

          List<String> eligibleTeacherIds = eligibleTeachersBySubject[subjectId] ?? [];
          if (assignedTeacherForSubject.containsKey(subjectId)) {
            eligibleTeacherIds = [assignedTeacherForSubject[subjectId]!];
          } else {
            // Only select teachers who are not already teaching any other subject in this class
            eligibleTeacherIds = eligibleTeacherIds
                .where((tId) => !teachersTeachingInThisClass.contains(tId))
                .toList();
          }

          // Options search
          final List<Map<String, dynamic>> options = [];

          for (final day in _days) {
            // "asal bukan di hari yang sama" rule:
            bool alreadyScheduledToday = false;
            for (final slot in lessonSlots) {
              final sIdx = slot['slotIndex'] as int;
              if (classGrid[day]!.containsKey(sIdx) && classGrid[day]![sIdx]?['subjectId'] == subjectId) {
                alreadyScheduledToday = true;
                break;
              }
            }
            if (alreadyScheduledToday) continue;

            // Find consecutive slots that are free
            for (int i = 0; i <= lessonSlots.length - blockSize; i++) {
              bool fits = true;
              for (int j = 0; j < blockSize; j++) {
                final slotIdx = lessonSlots[i + j]['slotIndex'] as int;
                if (classGrid[day]!.containsKey(slotIdx)) {
                  fits = false;
                  break;
                }
              }
              if (!fits) continue;

              // Check if any eligible teacher is free
              for (final tId in eligibleTeacherIds) {
                bool teacherFree = true;
                for (int j = 0; j < blockSize; j++) {
                  final slotIdx = lessonSlots[i + j]['slotIndex'] as int;
                  final slotKey = '${day}_$slotIdx';
                  if (busyTeachers[slotKey]?.contains(tId) == true) {
                    teacherFree = false;
                    break;
                  }
                }

                if (teacherFree) {
                  options.add({
                    'day': day,
                    'startIndex': i,
                    'teacherId': tId,
                  });
                }
              }
            }
          }

          // Assign block
          if (options.isNotEmpty) {
            final opt = options[math.Random().nextInt(options.length)];
            final day = opt['day'] as String;
            final startIndex = opt['startIndex'] as int;
            final tId = opt['teacherId'] as String;

            final teacherDoc = teachers.firstWhere((t) => t.id == tId);

            for (int j = 0; j < blockSize; j++) {
              final slot = lessonSlots[startIndex + j];
              final slotIdx = slot['slotIndex'] as int;
              final slotKey = '${day}_$slotIdx';

              busyTeachers.putIfAbsent(slotKey, () => <String>{}).add(tId);
              assignedTeacherForSubject[subjectId] = tId;
              teachersTeachingInThisClass.add(tId);

              classGrid[day]![slotIdx] = {
                'classId': classId,
                'className': className,
                'jenisJadwal': 'pelajaran',
                'subjectId': subjectId,
                'subjectName': subjectDoc.data()['namaMapel'] ?? 'Pelajaran',
                'teacherId': tId,
                'teacherName': teacherDoc.data()['nama'] ?? 'Guru',
                'hari': day,
                'jamMulai': slot['start'],
                'jamSelesai': slot['end'],
              };
            }
          } else {
            // Fallback 1: relax the "same day" restriction but STILL respect teacher conflicts.
            // Try each day & slot for a free teacher.
            final List<Map<String, dynamic>> fallbackOptions = [];
            for (final day in _days) {
              for (int i = 0; i <= lessonSlots.length - blockSize; i++) {
                bool fits = true;
                for (int j = 0; j < blockSize; j++) {
                  final slotIdx = lessonSlots[i + j]['slotIndex'] as int;
                  if (classGrid[day]!.containsKey(slotIdx)) {
                    fits = false;
                    break;
                  }
                }
                if (!fits) continue;

                // Check each eligible teacher for conflict-free placement
                for (final tId in eligibleTeacherIds) {
                  bool teacherFree = true;
                  for (int j = 0; j < blockSize; j++) {
                    final slotIdx = lessonSlots[i + j]['slotIndex'] as int;
                    final slotKey = '${day}_$slotIdx';
                    if (busyTeachers[slotKey]?.contains(tId) == true) {
                      teacherFree = false;
                      break;
                    }
                  }
                  if (teacherFree) {
                    fallbackOptions.add({
                      'day': day,
                      'startIndex': i,
                      'teacherId': tId,
                    });
                  }
                }
              }
            }

            if (fallbackOptions.isNotEmpty) {
              final opt = fallbackOptions[math.Random().nextInt(fallbackOptions.length)];
              final day = opt['day'] as String;
              final startIndex = opt['startIndex'] as int;
              final tId = opt['teacherId'] as String;
              final teacherDoc = teachers.firstWhereOrNull((t) => t.id == tId);

              for (int j = 0; j < blockSize; j++) {
                final slot = lessonSlots[startIndex + j];
                final slotIdx = slot['slotIndex'] as int;
                final slotKey = '${day}_$slotIdx';

                busyTeachers.putIfAbsent(slotKey, () => <String>{}).add(tId);
                assignedTeacherForSubject[subjectId] = tId;
                teachersTeachingInThisClass.add(tId);

                classGrid[day]![slotIdx] = {
                  'classId': classId,
                  'className': className,
                  'jenisJadwal': 'pelajaran',
                  'subjectId': subjectId,
                  'subjectName': subjectDoc.data()['namaMapel'] ?? 'Pelajaran',
                  'teacherId': tId,
                  'teacherName': teacherDoc?.data()['nama'] ?? 'Guru',
                  'hari': day,
                  'jamMulai': slot['start'],
                  'jamSelesai': slot['end'],
                };
              }
            } else {
              // Fallback 2: split block into size-1 pieces and find free-teacher slots.
              for (int k = 0; k < blockSize; k++) {
                final List<Map<String, dynamic>> singleSlotOptions = [];

                // Re-evaluate current eligible teachers based on assignedTeacherForSubject and teachersTeachingInThisClass
                List<String> currentEligibleTeacherIds = eligibleTeachersBySubject[subjectId] ?? [];
                if (assignedTeacherForSubject.containsKey(subjectId)) {
                  currentEligibleTeacherIds = [assignedTeacherForSubject[subjectId]!];
                } else {
                  currentEligibleTeacherIds = currentEligibleTeacherIds
                      .where((tId) => !teachersTeachingInThisClass.contains(tId))
                      .toList();
                }

                for (final day in _days) {
                  for (final slot in lessonSlots) {
                    final sIdx = slot['slotIndex'] as int;
                    if (classGrid[day]!.containsKey(sIdx)) continue;

                    final slotKey = '${day}_$sIdx';
                    for (final tId in currentEligibleTeacherIds) {
                      if (busyTeachers[slotKey]?.contains(tId) != true) {
                        singleSlotOptions.add({'day': day, 'slot': slot, 'teacherId': tId});
                      }
                    }
                  }
                }

                Map<String, dynamic>? chosenOption;
                if (singleSlotOptions.isNotEmpty) {
                  chosenOption = singleSlotOptions[math.Random().nextInt(singleSlotOptions.length)];
                } else {
                  // Absolute last resort: find ANY empty class slot (may leave teacher blank)
                  for (final day in _days) {
                    for (final slot in lessonSlots) {
                      final sIdx = slot['slotIndex'] as int;
                      if (!classGrid[day]!.containsKey(sIdx)) {
                        chosenOption = {
                          'day': day,
                          'slot': slot,
                          'teacherId': currentEligibleTeacherIds.isNotEmpty ? currentEligibleTeacherIds.first : '',
                          'forceConflict': true,
                        };
                        break;
                      }
                    }
                    if (chosenOption != null) break;
                  }
                }

                if (chosenOption != null) {
                  if (chosenOption['forceConflict'] == true) {
                    final allEligible = eligibleTeachersBySubject[subjectId] ?? [];
                    final totalDemand = totalSchoolJpBySubject[subjectId] ?? 0;
                    if (allEligible.isEmpty) {
                      recordSubjectFailure(subjectId, 'no_teacher');
                    } else if (totalDemand > allEligible.length * totalSubjectSlots) {
                      recordSubjectFailure(subjectId, 'insufficient_teachers');
                    } else {
                      recordSubjectFailure(subjectId, 'teacher_conflict');
                    }
                  }
                  final day = chosenOption['day'] as String;
                  final slot = chosenOption['slot'] as Map<String, dynamic>;
                  final sIdx = slot['slotIndex'] as int;
                  final slotKey = '${day}_$sIdx';
                  final tId = (chosenOption['teacherId'] as String?) ?? '';
                  final teacherDoc = tId.isNotEmpty ? teachers.firstWhereOrNull((t) => t.id == tId) : null;

                  if (tId.isNotEmpty) {
                    busyTeachers.putIfAbsent(slotKey, () => <String>{}).add(tId);
                    assignedTeacherForSubject[subjectId] = tId;
                    teachersTeachingInThisClass.add(tId);
                  }

                  classGrid[day]![sIdx] = {
                    'classId': classId,
                    'className': className,
                    'jenisJadwal': 'pelajaran',
                    'subjectId': subjectId,
                    'subjectName': subjectDoc.data()['namaMapel'] ?? 'Pelajaran',
                    'teacherId': tId,
                    'teacherName': teacherDoc?.data()['nama'] ?? 'Guru Kosong',
                    'hari': day,
                    'jamMulai': slot['start'],
                    'jamSelesai': slot['end'],
                  };
                } else {
                  final allEligible = eligibleTeachersBySubject[subjectId] ?? [];
                  final totalDemand = totalSchoolJpBySubject[subjectId] ?? 0;
                  if (allEligible.isEmpty) {
                    recordSubjectFailure(subjectId, 'no_teacher');
                  } else if (totalDemand > allEligible.length * totalSubjectSlots) {
                    recordSubjectFailure(subjectId, 'insufficient_teachers');
                  } else {
                    recordSubjectFailure(subjectId, 'class_full');
                  }
                }
              }
            }
          }

        }

        // Track per-class report metrics
        int filledClassSlots = 0;
        int emptySlotCount = 0;
        int guruKosongSlots = 0;
        final Map<String, int> placedSubjectJp = {};

        // Assemble schedule for this class
        for (final day in _days) {
          for (final slot in daySlots) {
            if (slot['type'] == 'istirahat') {
              generatedSchedules.add({
                'classId': classId,
                'className': className,
                'jenisJadwal': 'istirahat',
                'subjectId': '',
                'subjectName': 'Istirahat',
                'teacherId': '',
                'teacherName': '-',
                'hari': day,
                'jamMulai': slot['start'],
                'jamSelesai': slot['end'],
              });
            } else {
              final sIdx = slot['slotIndex'] as int;
              if (classGrid[day]!.containsKey(sIdx)) {
                filledClassSlots++;
                if (classGrid[day]![sIdx]?['isReligionGroup'] == true) {
                  // Religion parallel schedules already added directly to generatedSchedules
                  continue;
                }
                final entry = classGrid[day]![sIdx]!;
                final sId = (entry['subjectId'] ?? '').toString();
                if (sId.isNotEmpty) {
                  placedSubjectJp[sId] = (placedSubjectJp[sId] ?? 0) + 1;
                }
                if ((entry['teacherId'] ?? '').toString().isEmpty) {
                  guruKosongSlots++;
                }
                generatedSchedules.add(entry);
              } else {
                emptySlotCount++;
                generatedSchedules.add({
                  'classId': classId,
                  'className': className,
                  'jenisJadwal': 'kosong',
                  'subjectId': '',
                  'subjectName': 'Jam Kosong',
                  'teacherId': '',
                  'teacherName': '-',
                  'hari': day,
                  'jamMulai': slot['start'],
                  'jamSelesai': slot['end'],
                });
              }
            }
          }
        }

        // Count placed JP & Guru Kosong for religion group entries of this class
        int maxReligionTarget = 0;
        for (final sDoc in religionSubjectDocs) {
          final q = quotas[sDoc.id] ?? 0;
          if (q > maxReligionTarget) maxReligionTarget = q;
        }
        int nonReligionTargetSum = 0;
        for (final sDoc in nonReligionSubjectDocs) {
          nonReligionTargetSum += quotas[sDoc.id] ?? 0;
        }
        final int targetEffectiveSlots = maxReligionTarget + nonReligionTargetSum;

        for (final entry in generatedSchedules) {
          if (entry['classId'] == classId &&
              entry['jenisJadwal'] == 'pelajaran' &&
              religionSubjectDocs.any((d) => d.id == entry['subjectId'])) {
            final sId = (entry['subjectId'] ?? '').toString();
            placedSubjectJp[sId] = (placedSubjectJp[sId] ?? 0) + 1;
            if ((entry['teacherId'] ?? '').toString().isEmpty) {
              guruKosongSlots++;
            }
          }
        }

        final List<Map<String, dynamic>> shortfallSubjects = [];
        final List<Map<String, dynamic>> religionShortfalls = [];

        for (final entry in quotas.entries) {
          final sId = entry.key;
          final targetJp = entry.value;
          final placedJp = placedSubjectJp[sId] ?? 0;
          if (placedJp < targetJp) {
            final sName = subjectNamesById[sId] ?? sId;
            final tCount = (eligibleTeachersBySubject[sId] ?? []).length;
            final totalDemand = totalSchoolJpBySubject[sId] ?? targetJp;
            final reasons = subjectFailureReasons[sId] ?? <String>{};

            String reasonCode;
            if (tCount == 0 || reasons.contains('no_teacher')) {
              reasonCode = 'no_teacher';
            } else if (totalDemand > tCount * totalSubjectSlots ||
                reasons.contains('insufficient_teachers')) {
              reasonCode = 'insufficient_teachers';
            } else if (reasons.contains('teacher_conflict')) {
              reasonCode = 'teacher_conflict';
            } else if (reasons.contains('no_consecutive_slot')) {
              reasonCode = 'no_consecutive_slot';
            } else {
              reasonCode = 'class_full';
            }

            final item = {
              'subjectId': sId,
              'name': sName,
              'placed': placedJp,
              'target': targetJp,
              'reasonCode': reasonCode,
              'teacherCount': tCount,
              'totalDemand': totalDemand,
            };

            final isReligion = religionSubjectDocs.any((d) => d.id == sId);
            if (isReligion) {
              religionShortfalls.add(item);
            } else {
              shortfallSubjects.add(item);
              final summary = subjectShortfallSummary.putIfAbsent(sId, () => {
                'name': sName,
                'teacherCount': tCount,
                'totalDemand': totalDemand,
                'maxCapacity': tCount * totalSubjectSlots,
                'reasonCode': reasonCode,
                'affectedClasses': 0,
              });
              summary['affectedClasses'] = (summary['affectedClasses'] as int) + 1;
            }
          }
        }

        if (religionShortfalls.isNotEmpty) {
          final first = religionShortfalls.first;
          final allNames = religionShortfalls
              .map((e) => (e['name'] as String)
                  .replaceAll(RegExp(r'Pendidikan Agama\s*', caseSensitive: false), '')
                  .replaceAll(RegExp(r'\s*dan Budi Pekerti', caseSensitive: false), '')
                  .trim())
              .where((n) => n.isNotEmpty)
              .toList();
          final groupName = allNames.length > 1
              ? 'Pendidikan Agama (Paralel: ${allNames.join(', ')})'
              : (first['name'] as String);

          shortfallSubjects.add({
            'subjectId': '__religion_group__',
            'name': groupName,
            'placed': first['placed'],
            'target': first['target'],
            'reasonCode': first['reasonCode'],
            'teacherCount': first['teacherCount'],
            'totalDemand': first['totalDemand'],
          });

          final summary = subjectShortfallSummary.putIfAbsent(
            '__religion_group__',
            () => {
              'name': groupName,
              'teacherCount': first['teacherCount'],
              'totalDemand': first['totalDemand'],
              'maxCapacity': (first['teacherCount'] as int) * totalSubjectSlots,
              'reasonCode': first['reasonCode'],
              'affectedClasses': 0,
            },
          );
          summary['affectedClasses'] = (summary['affectedClasses'] as int) + 1;
        }

        classReports.add({
          'className': className.toString().isEmpty ? classId : className.toString(),
          'hasQuotas': true,
          'totalAvailableSlots': totalSubjectSlots,
          'targetEffectiveSlots': targetEffectiveSlots,
          'filledClassSlots': filledClassSlots,
          'emptySlotCount': emptySlotCount,
          'guruKosongSlots': guruKosongSlots,
          'subjectsWithoutTeacher': classSubjectsWithoutTeacher,
          'shortfallSubjects': shortfallSubjects,
        });
      }

      setState(() {
        _statusMessage = 'Menyimpan ${generatedSchedules.length} jadwal ke database...';
      });

      // 3. Batch Write
      await _scheduleService.replaceAllSchedulesBySchool(
        schoolId: schoolId,
        schedules: generatedSchedules,
      );

      setState(() {
        _isLoading = false;
        _statusMessage = 'Selesai!';
      });

      if (!mounted) return;

      await _showGenerationReportModal(
        subjectsWithoutTeacher: subjectsUsedWithoutTeacher.toList()..sort(),
        subjectShortfallSummary: subjectShortfallSummary.values.toList()
          ..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String)),
        classReports: classReports
          ..sort((a, b) => (a['className'] as String)
              .toLowerCase()
              .compareTo((b['className'] as String).toLowerCase())),
        totalSlotsPerClass: _days.length * _slotsPerDay,
      );

      if (mounted) {
        Get.back();
      }

    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      Get.snackbar(
        'Gagal', 
        e.toString(),
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  String _formatShortfallReason(String reasonCode, int teacherCount, int totalDemand, int totalSlotsPerClass) {
    switch (reasonCode) {
      case 'no_teacher':
        return 'Belum ada guru pengampu';
      case 'insufficient_teachers':
        return 'Kurang guru pengampu (kebutuhan $totalDemand JP, kapasitas $teacherCount guru hanya ${teacherCount * totalSlotsPerClass} JP)';
      case 'teacher_conflict':
        return 'Jadwal guru bentrok di jam tersisa ($teacherCount guru)';
      case 'no_consecutive_slot':
        return 'Tidak ada slot berurutan yang tersisa di kelas (bentrok blok jam)';
      default:
        return 'Slot kelas penuh / bentrok jadwal';
    }
  }

  String _formatShortfallSolution(String reasonCode, int teacherCount, int totalDemand, int totalSlotsPerClass) {
    switch (reasonCode) {
      case 'no_teacher':
        return 'Solusi: Buka menu Guru & Mapel lalu tugaskan minimal 1 guru pengampu untuk mapel ini.';
      case 'insufficient_teachers':
        final needed = totalSlotsPerClass > 0
            ? ((totalDemand / totalSlotsPerClass).ceil() - teacherCount).clamp(1, 99)
            : 1;
        return 'Solusi: Tambahkan minimal $needed guru pengampu lagi di menu Guru & Mapel, atau kurangi JP mapel di pengaturan kelas.';
      case 'teacher_conflict':
        return 'Solusi: Coba klik Mulai Generate ulang untuk mencari kombinasi baru, tambah guru pengampu, atau sesuaikan slot yang bentrok secara manual.';
      case 'no_consecutive_slot':
        return 'Solusi: Blok 2 JP berurutan tidak kebagian tempat karena terpecah slot 1 JP/istirahat. Coba Generate Ulang, atau isi 2 slot Jam Kosong yang tersisa secara manual.';
      default:
        return 'Solusi: Kurangi total JP mapel di kelas terkait atau tambah jumlah hari/JP per hari pada konfigurasi generator.';
    }
  }

  Future<void> _showGenerationReportModal({
    required List<String> subjectsWithoutTeacher,
    required List<Map<String, dynamic>> subjectShortfallSummary,
    required List<Map<String, dynamic>> classReports,
    required int totalSlotsPerClass,
  }) async {
    final isDark = AuthBackground.isDarkMode.value;
    final dialogBg = isDark ? const Color(0xFF13102A) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
    final subTextColor = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF475569);
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : const Color(0xFFF8FAFC);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);

    int totalEmptySlots = 0;
    int totalGuruKosong = 0;
    int completeClasses = 0;
    int classesWithIssues = 0;

    for (final r in classReports) {
      final hasQuotas = r['hasQuotas'] as bool;
      final empty = r['emptySlotCount'] as int;
      final guruKosong = r['guruKosongSlots'] as int;
      final shortfalls = r['shortfallSubjects'] as List;
      final noTeacher = r['subjectsWithoutTeacher'] as List;

      totalEmptySlots += empty;
      totalGuruKosong += guruKosong;

      if (hasQuotas &&
          empty == 0 &&
          guruKosong == 0 &&
          shortfalls.isEmpty &&
          noTeacher.isEmpty) {
        completeClasses++;
      } else {
        classesWithIssues++;
      }
    }

    final int insufficientTeacherCount = subjectShortfallSummary
        .where((s) =>
            s['reasonCode'] == 'no_teacher' ||
            s['reasonCode'] == 'insufficient_teachers')
        .length;
    final int conflictSubjectCount = subjectShortfallSummary
        .where((s) =>
            s['reasonCode'] != 'no_teacher' &&
            s['reasonCode'] != 'insufficient_teachers')
        .length;

    final bool hasWarnings = subjectsWithoutTeacher.isNotEmpty ||
        subjectShortfallSummary.isNotEmpty ||
        totalEmptySlots > 0 ||
        totalGuruKosong > 0 ||
        classesWithIssues > 0;

    final Color statusColor =
        hasWarnings ? const Color(0xFFF59E0B) : const Color(0xFF10B981);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: dialogBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderColor, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: statusColor.withValues(alpha: isDark ? 0.22 : 0.14),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          hasWarnings
                              ? Icons.analytics_outlined
                              : Icons.check_circle_outline_rounded,
                          color: statusColor,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hasil Generate Jadwal Otomatis',
                              style: TextStyle(
                                color: textColor,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              hasWarnings
                                  ? 'Jadwal tersimpan dengan beberapa catatan yang perlu diperhatikan.'
                                  : 'Semua kelas terdistribusi sesuai JP dan semua mapel memiliki guru.',
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Summary chips
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildReportChip(
                        label: 'Kelas Sesuai JP: $completeClasses/${classReports.length}',
                        color: completeClasses == classReports.length
                            ? const Color(0xFF10B981)
                            : const Color(0xFF6366F1),
                      ),
                      _buildReportChip(
                        label: 'Kurang Guru: $insufficientTeacherCount mapel',
                        color: insufficientTeacherCount == 0
                            ? const Color(0xFF10B981)
                            : const Color(0xFFEF4444),
                      ),
                      _buildReportChip(
                        label: 'Bentrok / Slot Penuh: $conflictSubjectCount mapel',
                        color: conflictSubjectCount == 0
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B),
                      ),
                      _buildReportChip(
                        label: 'Total Jam Kosong: $totalEmptySlots slot',
                        color: totalEmptySlots == 0
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B),
                      ),
                      if (totalGuruKosong > 0)
                        _buildReportChip(
                          label: 'Guru Kosong: $totalGuruKosong JP',
                          color: const Color(0xFFEF4444),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(color: borderColor, height: 1),
                  const SizedBox(height: 14),

                  // Scrollable details
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (subjectShortfallSummary.isNotEmpty) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B).withValues(alpha: 0.28),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(
                                        Icons.lightbulb_outline_rounded,
                                        color: Color(0xFFF59E0B),
                                        size: 18,
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Penyebab Utama & Solusi Kekurangan JP',
                                          style: TextStyle(
                                            color: Color(0xFFF59E0B),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  ...subjectShortfallSummary.map((item) {
                                    final sName = item['name'] as String;
                                    final rCode = item['reasonCode'] as String;
                                    final tCount = item['teacherCount'] as int;
                                    final demand = item['totalDemand'] as int;
                                    final affected = item['affectedClasses'] as int;
                                    final isTeacherShortage =
                                        rCode == 'no_teacher' ||
                                        rCode == 'insufficient_teachers';
                                    final tagColor = isTeacherShortage
                                        ? const Color(0xFFEF4444)
                                        : const Color(0xFFF59E0B);
                                    final tagLabel = isTeacherShortage
                                        ? 'Kurang Guru'
                                        : 'Jadwal Bentrok';
                                    final desc = _formatShortfallReason(
                                      rCode,
                                      tCount,
                                      demand,
                                      totalSlotsPerClass,
                                    );
                                    final solution = _formatShortfallSolution(
                                      rCode,
                                      tCount,
                                      demand,
                                      totalSlotsPerClass,
                                    );

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                margin: const EdgeInsets.only(top: 1),
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: tagColor.withValues(alpha: 0.16),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  tagLabel,
                                                  style: TextStyle(
                                                    color: tagColor,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  '$sName ($affected kelas): $desc',
                                                  style: TextStyle(
                                                    color: textColor.withValues(alpha: 0.92),
                                                    fontSize: 12,
                                                    height: 1.4,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Padding(
                                            padding: const EdgeInsets.only(left: 4),
                                            child: Text(
                                              solution,
                                              style: const TextStyle(
                                                color: Color(0xFF10B981),
                                                fontSize: 11.5,
                                                height: 1.4,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          if (subjectsWithoutTeacher.isNotEmpty) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444).withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFFEF4444).withValues(alpha: 0.28),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(
                                        Icons.person_off_rounded,
                                        color: Color(0xFFEF4444),
                                        size: 18,
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Mata Pelajaran Belum Memiliki Guru Pengajar',
                                          style: TextStyle(
                                            color: Color(0xFFEF4444),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Mapel berikut dipakai di pengaturan JP kelas, tetapi belum memiliki guru pengampu di data Guru & Mapel:',
                                    style: TextStyle(color: subTextColor, fontSize: 12),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: subjectsWithoutTeacher
                                        .map(
                                          (name) => Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFEF4444)
                                                  .withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              name,
                                              style: const TextStyle(
                                                color: Color(0xFFEF4444),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          Text(
                            'Detail Distribusi JP per Kelas (Kapasitas: $totalSlotsPerClass slot/minggu)',
                            style: TextStyle(
                              color: textColor,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...classReports.map((report) {
                            final String cName = report['className'] as String;
                            final bool hasQuotas = report['hasQuotas'] as bool;
                            final int available = report['totalAvailableSlots'] as int;
                            final int target = report['targetEffectiveSlots'] as int;
                            final int filled = report['filledClassSlots'] as int;
                            final int empty = report['emptySlotCount'] as int;
                            final int guruKosong = report['guruKosongSlots'] as int;
                            final List<String> noTeacher =
                                List<String>.from(report['subjectsWithoutTeacher'] as List);
                            final List<Map<String, dynamic>> shortfalls =
                                List<Map<String, dynamic>>.from(
                                    report['shortfallSubjects'] as List);

                            final bool isOk = hasQuotas &&
                                empty == 0 &&
                                guruKosong == 0 &&
                                noTeacher.isEmpty &&
                                shortfalls.isEmpty;

                            final Color badgeColor = !hasQuotas
                                ? Colors.grey
                                : (isOk
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B));
                            final String badgeLabel = !hasQuotas
                                ? 'Belum Diatur JP'
                                : (isOk ? 'Sesuai JP' : 'Perlu Cek');

                            final List<String> reasons = [];
                            if (!hasQuotas) {
                              reasons.add(
                                'Belum ada pengaturan JP mata pelajaran di kelas ini, sehingga jadwal tidak di-generate.',
                              );
                            } else {
                              if (noTeacher.isNotEmpty) {
                                reasons.add(
                                  'Mapel tanpa guru pengajar: ${noTeacher.join(', ')}.',
                                );
                              }
                              if (guruKosong > 0) {
                                reasons.add(
                                  '$guruKosong JP berstatus "Guru Kosong" karena mapel belum punya guru atau semua guru bentrok di jam tersebut.',
                                );
                              }
                              if (shortfalls.isNotEmpty) {
                                for (final s in shortfalls) {
                                  final reasonText = _formatShortfallReason(
                                    (s['reasonCode'] ?? 'class_full') as String,
                                    (s['teacherCount'] ?? 0) as int,
                                    (s['totalDemand'] ?? 0) as int,
                                    available,
                                  );
                                  reasons.add(
                                    '${s['name']} (${s['placed']}/${s['target']} JP) → $reasonText.',
                                  );
                                }
                              }
                              if (target > available) {
                                reasons.add(
                                  'Total target JP ($target JP) melebihi kapasitas slot mingguan ($available slot).',
                                );
                              }
                              if (empty > 0) {
                                if (shortfalls.isNotEmpty) {
                                  reasons.add(
                                    '$empty slot menjadi "Jam Kosong" akibat mapel di atas gagal ditempatkan.',
                                  );
                                } else if (filled == target && target < available) {
                                  reasons.add(
                                    'Terdapat $empty slot "Jam Kosong" karena total JP kelas ($target JP) memang lebih sedikit dari kapasitas mingguan ($available slot).',
                                  );
                                } else {
                                  reasons.add(
                                    'Terdapat $empty slot "Jam Kosong" karena sebagian slot tidak terisi.',
                                  );
                                }
                              }
                              if (reasons.isEmpty) {
                                reasons.add(
                                  'Semua mapel terdistribusi sesuai JP ($filled/$target JP) tanpa jam kosong.',
                                );
                              }
                            }

                            return Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isOk
                                      ? borderColor
                                      : badgeColor.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          cName,
                                          style: TextStyle(
                                            color: textColor,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      if (hasQuotas)
                                        Text(
                                          '$filled/$target JP',
                                          style: TextStyle(
                                            color: subTextColor,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: badgeColor.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          badgeLabel,
                                          style: TextStyle(
                                            color: badgeColor,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ...reasons.map(
                                    (reason) => Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '• ',
                                            style: TextStyle(
                                              color: isOk
                                                  ? const Color(0xFF10B981)
                                                  : badgeColor,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              reason,
                                              style: TextStyle(
                                                color: subTextColor,
                                                fontSize: 12,
                                                height: 1.4,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Close button
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6366F1),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Selesai & Lihat Jadwal',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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

  Widget _buildReportChip({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Future<void> _selectDays() async {
    final allDays = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
    final selected = List<String>.from(_days);

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              backgroundColor: const Color(0xFF0F0C20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.1), width: 1.5),
              ),
              title: const Text('Pilih Hari Belajar', style: TextStyle(color: Colors.white)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: allDays.map((d) {
                    final isSelected = selected.contains(d);
                    return CheckboxListTile(
                      title: Text(d, style: const TextStyle(color: Colors.white)),
                      value: isSelected,
                      activeColor: const Color(0xFFEC4899),
                      checkColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                      onChanged: (val) {
                        setStateDialog(() {
                          if (val == true) {
                            selected.add(d);
                            // Sort based on allDays order
                            selected.sort((a, b) => allDays.indexOf(a).compareTo(allDays.indexOf(b)));
                          } else {
                            selected.remove(d);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal', style: TextStyle(color: Colors.white54)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEC4899),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    setState(() {
                      _days = selected;
                    });
                    Navigator.pop(ctx);
                  },
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AuthBackground.isDarkMode,
      builder: (context, isDark, _) {
        final titleColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final backButtonColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final textMainColor = isDark ? Colors.white : const Color(0xFF1E1B4B);
        final infoTextColor = isDark ? Colors.white : const Color(0xFF1E1B4B);

        return Scaffold(
          body: AuthBackground(
            child: Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.arrow_back_ios_new_rounded, color: backButtonColor, size: 20),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Generate Jadwal',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: titleColor),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                
                Expanded(
                  child: _isLoading 
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const CircularProgressIndicator(color: Color(0xFFEC4899)),
                            const SizedBox(height: 24),
                            Text(
                              _statusMessage,
                              style: TextStyle(color: textMainColor, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEC4899).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFEC4899).withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.info_outline_rounded, color: Color(0xFFEC4899)),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Fitur ini akan membuatkan jadwal penuh untuk semua kelas secara pro-rata menggunakan semua guru dan mata pelajaran yang ada. Anda masih bisa mengeditnya nanti di tiap kelas.',
                                    style: TextStyle(color: infoTextColor, fontSize: 13, height: 1.5),
                                  ),
                                )
                              ],
                            ),
                          ),
                      const SizedBox(height: 24),
                      
                      _buildConfigItem(
                        icon: Icons.calendar_month_rounded,
                        title: 'Hari Belajar',
                        value: _days.isEmpty ? 'Pilih Hari' : '${_days.first} - ${_days.last} (${_days.length} hr)',
                        onTap: _selectDays,
                      ),
                      const SizedBox(height: 12),
                      _buildConfigDropdown(
                        icon: Icons.view_list_rounded,
                        title: 'Jam Pelajaran per Hari',
                        value: _slotsPerDay,
                        items: [6, 7, 8, 9, 10],
                        suffix: 'Jam',
                        onChanged: (val) {
                          if (val != null) setState(() => _slotsPerDay = val);
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildConfigDropdown(
                        icon: Icons.timer_rounded,
                        title: 'Durasi per Jam',
                        value: _minutesPerSlot,
                        items: [30, 35, 40, 45, 50, 55, 60],
                        suffix: 'Menit',
                        onChanged: (val) {
                          if (val != null) setState(() => _minutesPerSlot = val);
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildConfigItem(
                        icon: Icons.play_circle_fill_rounded,
                        title: 'Jam Mulai Sekolah',
                        value: '${_startTime.hour.toString().padLeft(2, '0')}:${_startTime.minute.toString().padLeft(2, '0')}',
                        onTap: () async {
                          final time = await showTimePicker(
                            context: context,
                            initialTime: _startTime,
                          );
                          if (time != null) {
                            setState(() => _startTime = time);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildConfigDropdown(
                        icon: Icons.coffee_rounded,
                        title: 'Letak Istirahat 1',
                        value: _break1AfterSlot,
                        items: [0, 2, 3, 4, 5],
                        suffix: 'JP',
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _break1AfterSlot = val;
                              if (_break2AfterSlot > 0 && _break2AfterSlot <= _break1AfterSlot) {
                                _break2AfterSlot = 0;
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildConfigDropdown(
                        icon: Icons.timer_outlined,
                        title: 'Durasi Istirahat 1',
                        value: _break1DurationMin,
                        items: [15, 20, 30, 40, 45, 60],
                        suffix: 'Menit',
                        onChanged: (val) {
                          if (val != null) setState(() => _break1DurationMin = val);
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildConfigDropdown(
                        icon: Icons.coffee_rounded,
                        title: 'Letak Istirahat 2',
                        value: _break2AfterSlot,
                        items: [0, 4, 5, 6, 7],
                        suffix: 'JP',
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _break2AfterSlot = val;
                              if (_break1AfterSlot > 0 && _break2AfterSlot > 0 && _break2AfterSlot <= _break1AfterSlot) {
                                _break1AfterSlot = 0;
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildConfigDropdown(
                        icon: Icons.timer_outlined,
                        title: 'Durasi Istirahat 2',
                        value: _break2DurationMin,
                        items: [10, 15, 20, 30, 40, 45, 60],
                        suffix: 'Menit',
                        onChanged: (val) {
                          if (val != null) setState(() => _break2DurationMin = val);
                        },
                      ),

                      const SizedBox(height: 24),
                      // Summary / Sync info card
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08),
                          ),
                          boxShadow: isDark
                              ? const []
                              : [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.03),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  )
                                ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ringkasan Jadwal Mingguan',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: isDark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF1E1B4B),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildSummaryRow(
                              label: 'Total JP per Minggu',
                              value: '$_totalJpPerWeek JP',
                              isDark: isDark,
                              valueColor: const Color(0xFFEC4899),
                            ),
                            const SizedBox(height: 8),
                            _buildSummaryRow(
                              label: 'Durasi KBM per Hari',
                              value: '${(_slotsPerDay * _minutesPerSlot) ~/ 60} jam ${(_slotsPerDay * _minutesPerSlot) % 60} menit',
                              isDark: isDark,
                            ),
                            const SizedBox(height: 8),
                            _buildSummaryRow(
                              label: 'Estimasi Jam Pulang',
                              value: 'Pukul ${_calculateSchoolEndTime()} WIB',
                              isDark: isDark,
                              valueColor: const Color(0xFF10B981),
                            ),
                            const SizedBox(height: 16),
                            const Divider(color: Colors.white24, height: 1),
                            const SizedBox(height: 12),
                            Text(
                              'Sinkronisasi Konfigurasi:',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white70 : const Color(0xFF1E1B4B).withValues(alpha: 0.8),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '• 1 Hari = $_slotsPerDay JP @ $_minutesPerSlot Menit = ${(_slotsPerDay * _minutesPerSlot) ~/ 60} jam ${(_slotsPerDay * _minutesPerSlot) % 60} menit pembelajaran aktif per hari.',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white60 : const Color(0xFF6B7280),
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '• Dengan ${_days.length} hari belajar per minggu, maka alokasi jadwal otomatis ini akan menghasilkan total $_totalJpPerWeek JP per minggu untuk setiap kelas.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFEC4899),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 32),

                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          onPressed: _runGenerator,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEC4899),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            elevation: 8,
                            shadowColor: const Color(0xFFEC4899).withValues(alpha: 0.5),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.auto_awesome_rounded),
                              SizedBox(width: 10),
                              Text('Mulai Generate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
            ),
          ],
        ),
      ),
    );
      },
    );
  }

  Widget _buildConfigItem({required IconData icon, required String title, required String value, VoidCallback? onTap}) {
    final isDark = AuthBackground.isDarkMode.value;
    final cardBg = isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white;
    final cardBorder = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
    final cardTextColor = isDark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF1E1B4B);
    final iconColor = isDark ? Colors.white.withValues(alpha: 0.7) : const Color(0xFF1E1B4B).withValues(alpha: 0.7);
    final editIconColor = isDark ? Colors.white.withValues(alpha: 0.3) : const Color(0xFF1E1B4B).withValues(alpha: 0.4);
    final shadow = isDark
        ? const <BoxShadow>[]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cardBorder),
            boxShadow: shadow,
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 24),
              const SizedBox(width: 16),
              Expanded(
                child: Text(title, style: TextStyle(color: cardTextColor, fontSize: 15)),
              ),
              Text(
                value,
                style: const TextStyle(color: Color(0xFFEC4899), fontWeight: FontWeight.bold, fontSize: 15),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(Icons.edit_rounded, color: editIconColor, size: 16),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConfigDropdown({
    required IconData icon, 
    required String title, 
    required int value, 
    required List<int> items,
    required String suffix,
    required ValueChanged<int?> onChanged,
  }) {
    final isDark = AuthBackground.isDarkMode.value;
    final cardBg = isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white;
    final cardBorder = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08);
    final cardTextColor = isDark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF1E1B4B);
    final iconColor = isDark ? Colors.white.withValues(alpha: 0.7) : const Color(0xFF1E1B4B).withValues(alpha: 0.7);
    final dropdownBg = isDark ? const Color(0xFF0F0C20) : Colors.white;
    final arrowColor = isDark ? Colors.white.withValues(alpha: 0.5) : const Color(0xFF1E1B4B).withValues(alpha: 0.5);
    final shadow = isDark
        ? const <BoxShadow>[]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder),
        boxShadow: shadow,
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: Text(title, style: TextStyle(color: cardTextColor, fontSize: 15)),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: value,
              dropdownColor: dropdownBg,
              icon: Icon(Icons.arrow_drop_down_rounded, color: arrowColor),
              style: const TextStyle(color: Color(0xFFEC4899), fontWeight: FontWeight.bold, fontSize: 15),
              items: items.map((e) {
                String displayText = '$e $suffix';
                if (e == 0) {
                  displayText = 'Tidak Ada';
                } else if (title.contains('Istirahat') && !title.contains('Durasi')) {
                  displayText = 'Setelah Jam ke-$e';
                }
                return DropdownMenuItem<int>(
                  value: e,
                  child: Text(
                    displayText,
                    style: TextStyle(
                      color: isDark ? const Color(0xFFEC4899) : const Color(0xFF1E1B4B),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  int get _totalJpPerWeek => _days.length * _slotsPerDay;

  String _calculateSchoolEndTime() {
    int totalMinutes = _slotsPerDay * _minutesPerSlot;
    if (_break1AfterSlot > 0 && _slotsPerDay > _break1AfterSlot) {
      totalMinutes += _break1DurationMin;
    }
    if (_break2AfterSlot > 0 && _slotsPerDay > _break2AfterSlot) {
      totalMinutes += _break2DurationMin;
    }

    int startMinutes = _startTime.hour * 60 + _startTime.minute;
    int endMinutes = startMinutes + totalMinutes;

    final endHour = (endMinutes ~/ 60) % 24;
    final endMinute = endMinutes % 60;

    return '${endHour.toString().padLeft(2, '0')}:${endMinute.toString().padLeft(2, '0')}';
  }

  Widget _buildSummaryRow({
    required String label,
    required String value,
    required bool isDark,
    Color? valueColor,
  }) {
    final labelColor = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF1E1B4B).withValues(alpha: 0.6);
    final defaultValColor = isDark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF1E1B4B);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: labelColor),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: valueColor ?? defaultValColor,
          ),
        ),
      ],
    );
  }
}
