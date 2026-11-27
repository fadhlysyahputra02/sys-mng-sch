import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Custom 3D Book-Fold / Smooth Slide transition for authentication pages.
/// Simulates a 3D card fold & page-turn effect with perspective depth, subtle slide,
/// and smooth cubic easing.
class AuthFoldTransition extends CustomTransition {
  @override
  Widget buildTransition(
    BuildContext context,
    Curve? curve,
    Alignment? alignment,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enterAnim = CurvedAnimation(
      parent: animation,
      curve: Curves.easeInOutCubicEmphasized,
      reverseCurve: Curves.easeInOutCubic,
    );
    final exitAnim = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeInOutCubicEmphasized,
      reverseCurve: Curves.easeInOutCubic,
    );

    return AnimatedBuilder(
      animation: Listenable.merge([enterAnim, exitAnim]),
      builder: (context, _) {
        final enterVal = enterAnim.value;
        final exitVal = exitAnim.value;

        // If this page is exiting (being covered by incoming page):
        if (exitVal > 0.001) {
          final exitAngle = exitVal * -0.22;
          final exitSlideX = exitVal * -45.0;
          final exitScale = 1.0 - (0.05 * exitVal);
          final exitOpacity = (1.0 - (0.4 * exitVal)).clamp(0.0, 1.0);

          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..translate(exitSlideX, 0.0, 0.0)
              ..rotateY(exitAngle)
              ..scale(exitScale, exitScale, 1.0),
            child: Opacity(
              opacity: exitOpacity,
              child: child,
            ),
          );
        }

        // If this page is entering:
        final angle = (1.0 - enterVal) * 0.32;
        final slideX = (1.0 - enterVal) * 55.0;
        final scale = 0.95 + (0.05 * enterVal);
        final opacity = enterVal.clamp(0.0, 1.0);

        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.001)
            ..translate(slideX, 0.0, 0.0)
            ..rotateY(angle)
            ..scale(scale, scale, 1.0),
          child: Opacity(
            opacity: opacity,
            child: child,
          ),
        );
      },
    );
  }
}

