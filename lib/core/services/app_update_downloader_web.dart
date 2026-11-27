/// Stub untuk Flutter Web (instalasi APK tidak berlaku di browser).
Future<String> downloadApkInApp({
  required String url,
  required void Function(double progress, int receivedBytes, int totalBytes)
      onProgress,
}) {
  throw UnsupportedError('In-app APK download is only supported on Android.');
}

Future<String> triggerAndroidApkInstall(String filePath) {
  throw UnsupportedError('APK install is only supported on Android.');
}
