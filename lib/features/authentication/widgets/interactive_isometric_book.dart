import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Interactive, lively 3D isometric book illustration widget with floating
/// layered glass planes, animated hover floating, and pointer tilt interaction.
class InteractiveIsometricBook extends StatefulWidget {
  final bool isDarkMode;
  final double size;
  final String? subtitle;

  const InteractiveIsometricBook({
    super.key,
    required this.isDarkMode,
    this.size = 380,
    this.subtitle,
  });

  @override
  State<InteractiveIsometricBook> createState() => _InteractiveIsometricBookState();
}

class _InteractiveIsometricBookState extends State<InteractiveIsometricBook>
    with SingleTickerProviderStateMixin {
  late AnimationController _floatController;
  double _tiltX = 0.0;
  double _tiltY = 0.0;

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _floatController.dispose();
    super.dispose();
  }

  void _onPointerMove(PointerEvent event) {
    final centerX = widget.size / 2;
    final centerY = (widget.size * 0.95) / 2;
    if (centerX <= 0 || centerY <= 0) return;
    final dx = (event.localPosition.dx - centerX) / centerX;
    final dy = (event.localPosition.dy - centerY) / centerY;
    setState(() {
      _tiltX = (dx * 0.18).clamp(-0.25, 0.25);
      _tiltY = (-dy * 0.18).clamp(-0.25, 0.25);
    });
  }

  void _onPointerExit(PointerEvent event) {
    setState(() {
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final renderWidth = widget.size;
    final renderHeight = widget.size * 0.95;

    return SizedBox(
      width: renderWidth,
      height: renderHeight,
      child: MouseRegion(
        onHover: _onPointerMove,
        onExit: _onPointerExit,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) {
            final centerX = renderWidth / 2;
            final centerY = renderHeight / 2;
            if (centerX <= 0 || centerY <= 0) return;
            final dx = (details.localPosition.dx - centerX) / centerX;
            final dy = (details.localPosition.dy - centerY) / centerY;
            setState(() {
              _tiltX = (dx * 0.18).clamp(-0.25, 0.25);
              _tiltY = (-dy * 0.18).clamp(-0.25, 0.25);
            });
          },
          onPanEnd: (_) {
            setState(() {
              _tiltX = 0.0;
              _tiltY = 0.0;
            });
          },
          child: AnimatedBuilder(
            animation: _floatController,
            builder: (context, child) {
              // Smooth sine oscillation for floating
              final floatVal = math.sin(_floatController.value * 2 * math.pi);
              final floatOffset = floatVal * 10.0;

              return TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: _tiltX),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutQuad,
                builder: (context, animTiltX, _) {
                  return TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: _tiltY),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutQuad,
                    builder: (context, animTiltY, _) {
                      return Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0012)
                          ..rotateX(animTiltY)
                          ..rotateY(animTiltX),
                        child: CustomPaint(
                          size: Size(renderWidth, renderHeight),
                          painter: _IsometricBookPainter(
                            floatOffset: floatOffset,
                            isDarkMode: widget.isDarkMode,
                            floatProgress: _floatController.value,
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _IsometricBookPainter extends CustomPainter {
  final double floatOffset;
  final bool isDarkMode;
  final double floatProgress;

  _IsometricBookPainter({
    required this.floatOffset,
    required this.isDarkMode,
    required this.floatProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.52;
    final cy = size.height * 0.52;

    // --- 0. Radial ambient glow underneath ---
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          (isDarkMode ? const Color(0xFF8B5CF6) : const Color(0xFFC084FC))
              .withValues(alpha: isDarkMode ? 0.35 : 0.25),
          const Color(0xFF6366F1).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy + 40), radius: size.width * 0.42));
    canvas.drawCircle(Offset(cx, cy + 40), size.width * 0.42, glowPaint);

    // --- 1. Layered Floating Glass Isometric Planes (under the book) ---
    // Similar to the futuristic floating translucent planes under the laptop in reference
    _drawGlassLayer(
      canvas: canvas,
      center: Offset(cx, cy + 85 + (floatOffset * 0.3)),
      w: size.width * 0.62,
      h: size.width * 0.32,
      baseColor: const Color(0xFF7C3AED),
      opacity: isDarkMode ? 0.22 : 0.16,
      borderColor: const Color(0xFFA78BFA).withValues(alpha: 0.35),
    );

    _drawGlassLayer(
      canvas: canvas,
      center: Offset(cx - 10, cy + 50 + (floatOffset * 0.55)),
      w: size.width * 0.68,
      h: size.width * 0.35,
      baseColor: const Color(0xFFD946EF),
      opacity: isDarkMode ? 0.25 : 0.20,
      borderColor: const Color(0xFFF472B6).withValues(alpha: 0.4),
    );

    _drawGlassLayer(
      canvas: canvas,
      center: Offset(cx + 8, cy + 18 + (floatOffset * 0.8)),
      w: size.width * 0.72,
      h: size.width * 0.38,
      baseColor: const Color(0xFF6366F1),
      opacity: isDarkMode ? 0.35 : 0.26,
      borderColor: const Color(0xFF818CF8).withValues(alpha: 0.5),
    );

    // --- 2. The 3D Isometric Book ---
    // Center point shifted by floatOffset
    final bookCenter = Offset(cx, cy - 25 + floatOffset);
    _drawIsometricBook(canvas, bookCenter, size.width * 0.42);

    // --- 3. Floating Magical Sparkle Stars / Knowledge Particles ---
    _drawFloatingStars(canvas, size, floatOffset);
  }

  void _drawGlassLayer({
    required Canvas canvas,
    required Offset center,
    required double w,
    required double h,
    required Color baseColor,
    required double opacity,
    required Color borderColor,
  }) {
    // Rhombus in isometric projection
    final path = Path()
      ..moveTo(center.dx, center.dy - h / 2) // top
      ..lineTo(center.dx + w / 2, center.dy) // right
      ..lineTo(center.dx, center.dy + h / 2) // bottom
      ..lineTo(center.dx - w / 2, center.dy) // left
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          baseColor.withValues(alpha: opacity * 1.3),
          baseColor.withValues(alpha: opacity * 0.4),
        ],
      ).createShader(path.getBounds())
      ..style = PaintingStyle.fill;

    canvas.drawPath(path, fillPaint);

    final borderPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    canvas.drawPath(path, borderPaint);
  }

  void _drawIsometricBook(Canvas canvas, Offset center, double radius) {
    // Book dimensions
    final length = radius * 1.55; // Along bottom-right isometric axis
    final width = radius * 1.15;  // Along bottom-left isometric axis
    final thickness = radius * 0.38; // Vertical height/thickness

    // Isometric unit directions:
    // Axis U (pointing right-down ~30 deg): dx = cos(30°), dy = sin(30°)
    // Axis V (pointing left-down ~30 deg): dx = -cos(30°), dy = sin(30°)
    const angle = 28 * math.pi / 180;
    final ux = math.cos(angle);
    final uy = math.sin(angle);
    final vx = -math.cos(angle);
    final vy = math.sin(angle);

    // Top spine apex (origin of the top cover face)
    final topOrigin = center + Offset(-length * 0.15 * ux - width * 0.4 * vx, -thickness * 0.5);

    // Four vertices of the Top Cover:
    // P0: Top left (spine top)
    // P1: Top right (back edge)
    // P2: Front right (outer corner)
    // P3: Front left (spine front)
    final p0 = topOrigin;
    final p1 = p0 + Offset(length * ux, length * uy);
    final p2 = p1 + Offset(width * vx, width * vy);
    final p3 = p0 + Offset(width * vx, width * vy);

    // Four vertices of the Bottom Cover (shifted down by thickness):
    final b0 = p0 + Offset(0, thickness);
    final b1 = p1 + Offset(0, thickness);
    final b2 = p2 + Offset(0, thickness);
    final b3 = p3 + Offset(0, thickness);

    // ---- A. Bottom Cover (Hardcover base) ----
    final baseCoverPath = Path()
      ..moveTo(b0.dx, b0.dy)
      ..lineTo(b1.dx, b1.dy)
      ..lineTo(b2.dx, b2.dy)
      ..lineTo(b3.dx, b3.dy)
      ..close();
    final baseCoverPaint = Paint()
      ..color = const Color(0xFF312E81)
      ..style = PaintingStyle.fill;
    canvas.drawPath(baseCoverPath, baseCoverPaint);

    // ---- B. Pages Block (White/Cream paper block along the two open sides) ----
    // Front page block (between P3->P2 and B3->B2, indented slightly from cover):
    const indent = 5.0;
    const pageThickness = 0.85; // pages don't take 100% of cover thickness
    final pageTopLeft = p3 + Offset(indent * ux, indent * uy + thickness * (1 - pageThickness) * 0.5);
    final pageTopRight = p2 + Offset(-indent * ux, -indent * uy + thickness * (1 - pageThickness) * 0.5);
    final pageBotRight = pageTopRight + Offset(0, thickness * pageThickness);
    final pageBotLeft = pageTopLeft + Offset(0, thickness * pageThickness);

    final frontPagesPath = Path()
      ..moveTo(pageTopLeft.dx, pageTopLeft.dy)
      ..lineTo(pageTopRight.dx, pageTopRight.dy)
      ..lineTo(pageBotRight.dx, pageBotRight.dy)
      ..lineTo(pageBotLeft.dx, pageBotLeft.dy)
      ..close();

    final pagesGradient = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFFFDFEFE),
          const Color(0xFFE2E8F0),
          const Color(0xFFCBD5E1),
        ],
      ).createShader(frontPagesPath.getBounds());
    canvas.drawPath(frontPagesPath, pagesGradient);

    // Fine lines on pages to simulate paper leaves
    final linePaint = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.35)
      ..strokeWidth = 1.0;
    for (int i = 1; i <= 4; i++) {
      final t = i / 5.0;
      final start = Offset.lerp(pageTopLeft, pageBotLeft, t)!;
      final end = Offset.lerp(pageTopRight, pageBotRight, t)!;
      canvas.drawLine(start, end, linePaint);
    }

    // Right-side page block (between P1->P2 and B1->B2):
    final rightPageTopLeft = p1 + Offset(indent * vx, indent * vy + thickness * (1 - pageThickness) * 0.5);
    final rightPageTopRight = p2 + Offset(-indent * vx, -indent * vy + thickness * (1 - pageThickness) * 0.5);
    final rightPageBotRight = rightPageTopRight + Offset(0, thickness * pageThickness);
    final rightPageBotLeft = rightPageTopLeft + Offset(0, thickness * pageThickness);

    final rightPagesPath = Path()
      ..moveTo(rightPageTopLeft.dx, rightPageTopLeft.dy)
      ..lineTo(rightPageTopRight.dx, rightPageTopRight.dy)
      ..lineTo(rightPageBotRight.dx, rightPageBotRight.dy)
      ..lineTo(rightPageBotLeft.dx, rightPageBotLeft.dy)
      ..close();

    final rightPagesGradient = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          const Color(0xFFE2E8F0),
          const Color(0xFFCBD5E1),
          const Color(0xFF94A3B8),
        ],
      ).createShader(rightPagesPath.getBounds());
    canvas.drawPath(rightPagesPath, rightPagesGradient);

    // ---- C. Book Spine (along P0->P3 to B0->B3) ----
    final spinePath = Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(b3.dx, b3.dy)
      ..lineTo(b0.dx, b0.dy)
      ..close();

    final spinePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF4338CA), // Deep Indigo
          const Color(0xFF312E81),
          const Color(0xFF1E1B4B),
        ],
      ).createShader(spinePath.getBounds());
    canvas.drawPath(spinePath, spinePaint);

    // Gold rib lines on spine
    final goldSpinePaint = Paint()
      ..color = const Color(0xFFFBBF24).withValues(alpha: 0.8)
      ..strokeWidth = 2.0;
    for (int i = 1; i <= 3; i++) {
      final t = i / 4.0;
      final s = Offset.lerp(p0, p3, t)!;
      final e = Offset.lerp(b0, b3, t)!;
      canvas.drawLine(s, e, goldSpinePaint);
    }

    // ---- D. Golden Ribbon Bookmark (flowing out from front pages) ----
    final ribbonStart = Offset.lerp(pageTopLeft, pageTopRight, 0.42)!;
    final ribbonPath = Path()
      ..moveTo(ribbonStart.dx, ribbonStart.dy)
      ..cubicTo(
        ribbonStart.dx - 12, ribbonStart.dy + 25,
        ribbonStart.dx + 16, ribbonStart.dy + 45,
        ribbonStart.dx + 4, ribbonStart.dy + 65,
      )
      ..lineTo(ribbonStart.dx + 14, ribbonStart.dy + 60)
      ..cubicTo(
        ribbonStart.dx + 26, ribbonStart.dy + 42,
        ribbonStart.dx - 2, ribbonStart.dy + 24,
        ribbonStart.dx + 10, ribbonStart.dy,
      )
      ..close();

    final ribbonPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFBBF24), // Amber gold
          Color(0xFFF59E0B),
          Color(0xFFD97706),
        ],
      ).createShader(ribbonPath.getBounds());
    canvas.drawPath(ribbonPath, ribbonPaint);

    // ---- E. Top Hardcover Face (P0 - P1 - P2 - P3) with Sleek Gradient & Sheen ----
    // Slight open angle hover for dynamic feeling!
    final topCoverLift = Offset(0, -6 + math.sin(floatProgress * 2 * math.pi) * 2.5);
    final tp0 = p0 + topCoverLift * 0.2;
    final tp1 = p1 + topCoverLift * 0.7;
    final tp2 = p2 + topCoverLift;
    final tp3 = p3 + topCoverLift * 0.4;

    final topCoverPath = Path()
      ..moveTo(tp0.dx, tp0.dy)
      ..lineTo(tp1.dx, tp1.dy)
      ..lineTo(tp2.dx, tp2.dy)
      ..lineTo(tp3.dx, tp3.dy)
      ..close();

    final coverGradient = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF818CF8), // Indigo highlight
          const Color(0xFF6366F1), // Royal violet
          const Color(0xFF4F46E5),
          const Color(0xFF4338CA),
        ],
      ).createShader(topCoverPath.getBounds());
    canvas.drawPath(topCoverPath, coverGradient);

    // Gold border trim around top cover
    final coverBorderPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFCD34D), Color(0xFFF59E0B), Color(0xFFFBBF24)],
      ).createShader(topCoverPath.getBounds())
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    canvas.drawPath(topCoverPath, coverBorderPaint);

    // Inner embossed golden decorative frame
    final in0 = Offset.lerp(tp0, tp2, 0.12)!;
    final in1 = Offset.lerp(tp1, tp3, 0.12)!;
    final in2 = Offset.lerp(tp2, tp0, 0.12)!;
    final in3 = Offset.lerp(tp3, tp1, 0.12)!;
    final innerFramePath = Path()
      ..moveTo(in0.dx, in0.dy)
      ..lineTo(in1.dx, in1.dy)
      ..lineTo(in2.dx, in2.dy)
      ..lineTo(in3.dx, in3.dy)
      ..close();
    final innerFramePaint = Paint()
      ..color = const Color(0xFFFDE68A).withValues(alpha: 0.45)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawPath(innerFramePath, innerFramePaint);

    // ---- F. Embossed Center Crest / Knowledge Emblem on Cover ----
    final coverCenter = Offset(
      (tp0.dx + tp1.dx + tp2.dx + tp3.dx) / 4,
      (tp0.dy + tp1.dy + tp2.dy + tp3.dy) / 4,
    );

    _drawEmbossedCrest(canvas, coverCenter);

    // ---- G. Specular Sheen (Gloss diagonal light reflection across the cover) ----
    final sheenPath = Path()
      ..moveTo(tp0.dx + length * 0.25 * ux, tp0.dy + length * 0.25 * uy)
      ..lineTo(tp0.dx + length * 0.55 * ux, tp0.dy + length * 0.55 * uy)
      ..lineTo(tp3.dx + length * 0.45 * ux, tp3.dy + length * 0.45 * uy)
      ..lineTo(tp3.dx + length * 0.15 * ux, tp3.dy + length * 0.15 * uy)
      ..close();

    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.28),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(sheenPath.getBounds());
    canvas.drawPath(sheenPath, sheenPaint);
  }

  void _drawEmbossedCrest(Canvas canvas, Offset center) {
    // Elegant four-pointed golden star / school crest
    final starPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..style = PaintingStyle.fill;

    final glowPaint = Paint()
      ..color = const Color(0xFFFDE68A).withValues(alpha: 0.5)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

    canvas.drawCircle(center, 18, glowPaint);

    const rOuter = 20.0;
    const rInner = 8.0;
    final path = Path();
    for (int i = 0; i < 8; i++) {
      final r = (i.isEven) ? rOuter : rInner;
      final a = (i * math.pi / 4) - math.pi / 2;
      final px = center.dx + r * math.cos(a) * 0.88; // subtle isometric perspective compression
      final py = center.dy + r * math.sin(a) * 0.55;
      if (i == 0) {
        path.moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    path.close();
    canvas.drawPath(path, starPaint);

    // Inner bright diamond
    final innerDiamond = Path()
      ..moveTo(center.dx, center.dy - 6)
      ..lineTo(center.dx + 5, center.dy)
      ..lineTo(center.dx, center.dy + 6)
      ..lineTo(center.dx - 5, center.dy)
      ..close();
    canvas.drawPath(innerDiamond, Paint()..color = Colors.white);
  }

  void _drawFloatingStars(Canvas canvas, Size size, double floatOffset) {
    final cx = size.width * 0.52;
    final cy = size.height * 0.52;

    // List of floating sparkles with different orbit phases
    final stars = [
      Offset(cx - size.width * 0.32, cy - size.height * 0.28 + floatOffset * -0.8),
      Offset(cx + size.width * 0.35, cy - size.height * 0.24 + floatOffset * 0.9),
      Offset(cx + size.width * 0.28, cy + size.height * 0.22 + floatOffset * -0.6),
      Offset(cx - size.width * 0.26, cy + size.height * 0.18 + floatOffset * 0.7),
    ];

    for (int i = 0; i < stars.length; i++) {
      final pos = stars[i];
      final starSize = (i.isEven ? 10.0 : 8.0);
      _drawSparkle(canvas, pos, starSize, i);
    }
  }

  void _drawSparkle(Canvas canvas, Offset center, double size, int index) {
    final t = (floatProgress + index * 0.25) % 1.0;
    final pulse = 0.75 + 0.35 * math.sin(t * 2 * math.pi);
    final actualSize = size * pulse;

    final glow = Paint()
      ..color = const Color(0xFFFDE047).withValues(alpha: 0.55 * pulse)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawCircle(center, actualSize * 0.8, glow);

    final sparklePath = Path()
      ..moveTo(center.dx, center.dy - actualSize)
      ..cubicTo(center.dx, center.dy, center.dx, center.dy, center.dx + actualSize, center.dy)
      ..cubicTo(center.dx, center.dy, center.dx, center.dy, center.dx, center.dy + actualSize)
      ..cubicTo(center.dx, center.dy, center.dx, center.dy, center.dx - actualSize, center.dy)
      ..cubicTo(center.dx, center.dy, center.dx, center.dy, center.dx, center.dy - actualSize)
      ..close();

    final sparklePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawPath(sparklePath, sparklePaint);
  }

  @override
  bool shouldRepaint(covariant _IsometricBookPainter oldDelegate) {
    return oldDelegate.floatOffset != floatOffset ||
        oldDelegate.isDarkMode != isDarkMode ||
        oldDelegate.floatProgress != floatProgress;
  }
}
