import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthBackground extends StatelessWidget {
  final Widget child;
  static final ValueNotifier<bool> isDarkMode = ValueNotifier<bool>(true);

  static Future<void> initTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      isDarkMode.value = prefs.getBool('is_dark_mode') ?? true;
    } catch (e) {
      debugPrint('Failed to load theme preference: \$e');
    }
    isDarkMode.addListener(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('is_dark_mode', isDarkMode.value);
      } catch (e) {
        debugPrint('Failed to save theme preference: \$e');
      }
    });
  }

  final bool fullScreen;
  const AuthBackground({super.key, required this.child, this.fullScreen = true});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: isDarkMode,
      builder: (context, isDark, _) {
        return Container(
          width: double.infinity,
          height: fullScreen ? double.infinity : null,
          color: isDark ? const Color(0xFF0B0E14) : const Color(0xFFEDF2FA),
          child: SafeArea(child: child),
        );
      },
    );
  }
}
