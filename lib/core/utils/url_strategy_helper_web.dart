// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'package:flutter/services.dart';

void updateBrowserUrl(String route) {
  try {
    SystemNavigator.routeInformationUpdated(
      uri: Uri.parse(route),
      location: route,
    );
  } catch (_) {}
  try {
    html.window.history.pushState(null, '', route);
  } catch (_) {}
}

void onBrowserPopState(void Function() onPop) {
  try {
    html.window.onPopState.listen((_) => onPop());
  } catch (_) {}
}

