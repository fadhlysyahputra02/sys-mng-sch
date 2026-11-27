import 'package:flutter/services.dart';

void updateBrowserUrl(String route) {
  try {
    SystemNavigator.routeInformationUpdated(
      uri: Uri.parse(route),
      location: route,
    );
  } catch (_) {}
}

void onBrowserPopState(void Function() onPop) {}

