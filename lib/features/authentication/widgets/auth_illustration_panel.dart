import 'package:flutter/material.dart';
import 'interactive_isometric_book.dart';

/// Renders the signature organic curved purple background with the
/// floating interactive 3D isometric book on top, matching the reference UI design.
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
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // The organic purple curved background wave
          Positioned.fill(
            child: CustomPaint(
              painter: _CurvedWavePainter(
                isDarkMode: isDarkMode,
                isHorizontal: true,
              ),
            ),
          ),

          // Subtle floating background orbs for added depth
          Positioned(
            top: 40,
            right: 40,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withValues(alpha: isDarkMode ? 0.12 : 0.20),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),

          // The interactive 3D book in the center
          Center(
            child: Padding(
              padding: const EdgeInsets.only(left: 30, right: 20, top: 20, bottom: 20),
              child: InteractiveIsometricBook(
                isDarkMode: isDarkMode,
                size: 380,
                subtitle: subtitle,
              ),
            ),
          ),
        ],
      );
    } else {
      // Mobile Top Header version
      return SizedBox(
        height: 260,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _CurvedWavePainter(
                  isDarkMode: isDarkMode,
                  isHorizontal: false,
                ),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: InteractiveIsometricBook(
                  isDarkMode: isDarkMode,
                  size: 240,
                  subtitle: subtitle,
                ),
              ),
            ),
          ],
        ),
      );
    }
  }
}

/// Paints the signature smooth organic curved wave background seen in the reference image.
class _CurvedWavePainter extends CustomPainter {
  final bool isDarkMode;
  final bool isHorizontal;

  _CurvedWavePainter({
    required this.isDarkMode,
    required this.isHorizontal,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (isHorizontal) {
      // --- Right-side organic curved wave ---
      final path = Path();
      // Start top left curve
      path.moveTo(size.width * 0.18, 0);
      path.cubicTo(
        size.width * 0.02, size.height * 0.35,
        size.width * 0.28, size.height * 0.70,
        0, size.height,
      );
      path.lineTo(size.width, size.height);
      path.lineTo(size.width, 0);
      path.close();

      final gradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDarkMode
            ? [
                const Color(0xFF7C3AED), // Rich Violet
                const Color(0xFF6366F1), // Royal Indigo
                const Color(0xFF4F46E5), // Deep Purple
              ]
            : [
                const Color(0xFF8B5CF6), // Bright Violet
                const Color(0xFF7C3AED),
                const Color(0xFF6366F1),
              ],
      );

      final paint = Paint()
        ..shader = gradient.createShader(Offset.zero & size)
        ..style = PaintingStyle.fill;

      // Soft shadow along the curve
      canvas.drawShadow(path, const Color(0xFF6366F1).withValues(alpha: 0.3), 16, false);
      canvas.drawPath(path, paint);

      // Delicate accent wave highlight along the curve contour
      final highlightPath = Path();
      highlightPath.moveTo(size.width * 0.24, 0);
      highlightPath.cubicTo(
        size.width * 0.08, size.height * 0.36,
        size.width * 0.32, size.height * 0.72,
        size.width * 0.05, size.height,
      );
      final highlightPaint = Paint()
        ..color = Colors.white.withValues(alpha: isDarkMode ? 0.18 : 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0;
      canvas.drawPath(highlightPath, highlightPaint);
    } else {
      // --- Vertical mobile header curved wave ---
      final path = Path();
      path.moveTo(0, 0);
      path.lineTo(size.width, 0);
      path.lineTo(size.width, size.height * 0.75);
      path.cubicTo(
        size.width * 0.70, size.height * 0.98,
        size.width * 0.35, size.height * 0.65,
        0, size.height * 0.88,
      );
      path.close();

      final gradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDarkMode
            ? [
                const Color(0xFF7C3AED),
                const Color(0xFF6366F1),
                const Color(0xFF4F46E5),
              ]
            : [
                const Color(0xFF8B5CF6),
                const Color(0xFF7C3AED),
                const Color(0xFF6366F1),
              ],
      );

      final paint = Paint()
        ..shader = gradient.createShader(Offset.zero & size)
        ..style = PaintingStyle.fill;

      canvas.drawShadow(path, const Color(0xFF6366F1).withValues(alpha: 0.3), 12, false);
      canvas.drawPath(path, paint);

      // Curve highlight
      final highlightPath = Path();
      highlightPath.moveTo(size.width, size.height * 0.71);
      highlightPath.cubicTo(
        size.width * 0.70, size.height * 0.94,
        size.width * 0.35, size.height * 0.61,
        0, size.height * 0.84,
      );
      final highlightPaint = Paint()
        ..color = Colors.white.withValues(alpha: isDarkMode ? 0.18 : 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawPath(highlightPath, highlightPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CurvedWavePainter oldDelegate) {
    return oldDelegate.isDarkMode != isDarkMode ||
        oldDelegate.isHorizontal != isHorizontal;
  }
}

