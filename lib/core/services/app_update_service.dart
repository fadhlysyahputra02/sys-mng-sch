import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/routes/app_routes.dart';
import '../config/app_version.dart';
import '../widgets/app_update_dialog.dart';

/// Model konfigurasi pembaruan aplikasi yang disimpan di Firestore (`config/app_update`).
class AppUpdateConfig {
  final String version;
  final int buildNumber;
  final String releaseNotes;
  final String downloadUrl;
  final bool isForceUpdate;
  final bool isActive;
  final DateTime? updatedAt;
  final String? updatedBy;

  const AppUpdateConfig({
    required this.version,
    required this.buildNumber,
    required this.releaseNotes,
    required this.downloadUrl,
    this.isForceUpdate = false,
    this.isActive = true,
    this.updatedAt,
    this.updatedBy,
  });

  String get versionKey => '$version+$buildNumber';
  String get displayVersion => 'v$version+$buildNumber';

  factory AppUpdateConfig.fromMap(Map<String, dynamic> map) {
    final rawBuild = map['buildNumber'];
    int parsedBuild = 0;
    if (rawBuild is int) {
      parsedBuild = rawBuild;
    } else if (rawBuild is num) {
      parsedBuild = rawBuild.toInt();
    } else if (rawBuild != null) {
      parsedBuild = int.tryParse(rawBuild.toString().trim()) ?? 0;
    }

    DateTime? updated;
    final rawUpdated = map['updatedAt'];
    if (rawUpdated is Timestamp) {
      updated = rawUpdated.toDate();
    }

    return AppUpdateConfig(
      version: (map['version'] ?? '').toString().trim(),
      buildNumber: parsedBuild,
      releaseNotes: (map['releaseNotes'] ?? '').toString(),
      downloadUrl: (map['downloadUrl'] ?? '').toString().trim(),
      isForceUpdate: map['isForceUpdate'] == true,
      isActive: map['isActive'] ?? true,
      updatedAt: updated,
      updatedBy: map['updatedBy']?.toString(),
    );
  }

  Map<String, dynamic> toMap({String? updatedByEmail}) {
    return {
      'version': version.trim(),
      'buildNumber': buildNumber,
      'releaseNotes': releaseNotes.trim(),
      'downloadUrl': downloadUrl.trim(),
      'isForceUpdate': isForceUpdate,
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
      if (updatedByEmail != null && updatedByEmail.isNotEmpty)
        'updatedBy': updatedByEmail,
    };
  }
}

/// Service terpusat untuk mengelola konfigurasi update aplikasi dan
/// mendeteksi pembaruan secara real-time untuk seluruh pengguna.
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String _collection = 'config';
  static const String _docId = 'app_update';

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;
  AppUpdateConfig? _latestConfig;
  String? _dismissedVersionKey;
  bool _isDialogOpen = false;

  DocumentReference<Map<String, dynamic>> get _docRef =>
      FirebaseFirestore.instance.collection(_collection).doc(_docId);

  /// Memulai listener real-time untuk memantau pembaruan aplikasi.
  /// Dinonaktifkan di Web karena pembaruan aplikasi hanya untuk platform mobile/native.
  void startListening() {
    if (kIsWeb) return;
    _subscription?.cancel();
    _subscription = _docRef.snapshots().listen(
      (snapshot) {
        if (!snapshot.exists || snapshot.data() == null) {
          _latestConfig = null;
          return;
        }
        _latestConfig = AppUpdateConfig.fromMap(snapshot.data()!);
        evaluateAndShowDialog();
      },
      onError: (Object e) {
        debugPrint('AppUpdateService listener error: $e');
      },
    );
  }

  /// Menghentikan listener (jika diperlukan).
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// Stream konfigurasi update untuk halaman panel Super Admin.
  Stream<AppUpdateConfig?> watchConfig() {
    return _docRef.snapshots().map((snapshot) {
      if (!snapshot.exists || snapshot.data() == null) return null;
      return AppUpdateConfig.fromMap(snapshot.data()!);
    });
  }

  /// Menyimpan konfigurasi update ke Firestore (khusus Super Admin).
  Future<void> saveConfig(AppUpdateConfig config) async {
    final email = FirebaseAuth.instance.currentUser?.email;
    await _docRef.set(
      config.toMap(updatedByEmail: email),
      SetOptions(merge: true),
    );
  }

  /// Mengunggah file installer/APK ke Firebase Storage (`app_updates/<fileName>`)
  /// dan mengembalikan download URL.
  Future<String> uploadUpdateFile({
    required String fileName,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    final sanitizedName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final storageRef = FirebaseStorage.instance
        .ref()
        .child('app_updates')
        .child('${DateTime.now().millisecondsSinceEpoch}_$sanitizedName');

    final uploadTask = storageRef.putData(bytes);
    StreamSubscription<TaskSnapshot>? progressSub;
    if (onProgress != null) {
      progressSub = uploadTask.snapshotEvents.listen((event) {
        if (event.totalBytes > 0) {
          onProgress(event.bytesTransferred / event.totalBytes);
        }
      });
    }

    try {
      final snapshot = await uploadTask;
      return await snapshot.ref.getDownloadURL();
    } finally {
      await progressSub?.cancel();
    }
  }

  /// Dipanggil setiap kali rute GetX berubah agar dialog muncul setelah melewati SplashPage.
  void onRouteChanged(String? currentRoute) {
    if (kIsWeb) return;
    if (currentRoute == null ||
        currentRoute.isEmpty ||
        currentRoute == AppRoutes.splash ||
        currentRoute == AppRoutes.superAdmin) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      evaluateAndShowDialog();
    });
  }

  /// Mengevaluasi apakah pembaruan tersedia dan menampilkan dialog jika memenuhi syarat.
  void evaluateAndShowDialog() {
    if (kIsWeb) return;
    final config = _latestConfig;
    if (config == null || !isUpdateAvailable(config)) return;

    final currentRoute = Get.currentRoute;
    if (currentRoute.isEmpty ||
        currentRoute == AppRoutes.splash ||
        currentRoute == AppRoutes.superAdmin) {
      return;
    }

    if (!config.isForceUpdate && _dismissedVersionKey == config.versionKey) {
      return;
    }

    if (_isDialogOpen || Get.context == null) return;

    _isDialogOpen = true;
    Get.dialog<void>(
      AppUpdateDialog(
        config: config,
        onDismiss: () {
          _dismissedVersionKey = config.versionKey;
        },
      ),
      barrierDismissible: !config.isForceUpdate,
    ).whenComplete(() {
      _isDialogOpen = false;
    });
  }

  /// Membandingkan versi & build number dari server terhadap `AppVersion` lokal.
  static bool isUpdateAvailable(AppUpdateConfig config) {
    if (!config.isActive) return false;
    if (config.version.isEmpty || config.downloadUrl.isEmpty) return false;

    final remoteParts = _parseVersionParts(config.version);
    final localParts = _parseVersionParts(AppVersion.version);
    final maxLength =
        remoteParts.length > localParts.length ? remoteParts.length : localParts.length;

    for (int i = 0; i < maxLength; i++) {
      final r = i < remoteParts.length ? remoteParts[i] : 0;
      final l = i < localParts.length ? localParts[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }

    // Jika versi sama, bandingkan nomor build
    final localBuild = int.tryParse(AppVersion.buildNumber.trim()) ?? 0;
    return config.buildNumber > localBuild;
  }

  static List<int> _parseVersionParts(String version) {
    final cleanVersion = version.split('+').first.replaceAll(RegExp(r'^v', caseSensitive: false), '').trim();
    if (cleanVersion.isEmpty) return [0];
    return cleanVersion
        .split('.')
        .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }
}
