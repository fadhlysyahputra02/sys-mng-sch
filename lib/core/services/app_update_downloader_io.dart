import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const MethodChannel _updateChannel =
    MethodChannel('com.sysmngsch.sys_mng_school/app_update');

/// Mengunduh file APK langsung ke direktori cache aplikasi dengan callback progres.
Future<String> downloadApkInApp({
  required String url,
  required void Function(double progress, int receivedBytes, int totalBytes)
      onProgress,
}) async {
  final dir = await getTemporaryDirectory();
  final filePath = '${dir.path}/app_update.apk';
  final file = File(filePath);
  if (await file.exists()) {
    await file.delete();
  }

  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Gagal mengunduh update (HTTP ${response.statusCode})',
        uri: Uri.parse(url),
      );
    }

    final totalBytes = response.contentLength;
    int receivedBytes = 0;
    final sink = file.openWrite();

    try {
      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final progress =
            totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
        onProgress(progress, receivedBytes, totalBytes);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    return filePath;
  } finally {
    client.close();
  }
}

/// Memicu Android Package Installer secara langsung dari dalam aplikasi.
/// Mengembalikan `"STARTED"` atau `"PERMISSION_REQUIRED"`.
Future<String> triggerAndroidApkInstall(String filePath) async {
  final result = await _updateChannel.invokeMethod<String>(
    'installApk',
    {'filePath': filePath},
  );
  return result ?? 'STARTED';
}
