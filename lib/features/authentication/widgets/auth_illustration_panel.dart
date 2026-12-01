import 'package:flutter/material.dart';

/// Renders the illustration image on login and register pages.
class AuthIllustrationPanel extends StatelessWidget {
  final bool isDarkMode;
  final bool isHorizontal; // true for wide desktop/tablet (right side), false for mobile (top header)
  final String? subtitle;

  const AuthIllustrationPanel({
    super.key,
    required this.isDarkMode,
    this.isHorizontal = true,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    if (isHorizontal) {
      return Center(
        child: Image.asset(
          'assets/Asset-Login-Register.png',
          width: 430,
          height: 430,
          fit: BoxFit.contain,
        ),
      );
    } else {
      // Mobile Top Header version
      return SizedBox(
        height: 220,
        child: Center(
          child: Image.asset(
            'assets/Asset-Login-Register.png',
            width: 230,
            height: 210,
            fit: BoxFit.contain,
          ),
        ),
      );
    }
  }
}
