import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'islamic_pattern.dart' show starPath;
import 'rafiq_colors.dart';

/// Every screen sits on this: vertical gradient (#102E1E at the top centre fading to #0A1E13 at the edges)
/// under a crisp 8-fold star lattice (#1A3E2A at 35 %, 1 px). The lattice is painted once.
class RafiqBackground extends StatelessWidget {
  const RafiqBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -1),
          radius: 1.35,
          colors: <Color>[RafiqColors.bgGradientTop, RafiqColors.bgGradientEdge],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RepaintBoundary(child: CustomPaint(painter: _LatticePainter())),
          child,
        ],
      ),
    );
  }
}

class _LatticePainter extends CustomPainter {
  const _LatticePainter();

  static const double _cell = 84;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = RafiqColors.patternStroke.withValues(alpha: RafiqColors.patternOpacity);
    final int cols = (size.width / _cell).ceil() + 1;
    final int rows = (size.height / _cell).ceil() + 1;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final double cx = c * _cell + (r.isOdd ? _cell / 2 : 0);
        final double cy = r * _cell * 0.86;
        canvas.drawPath(starPath(cx, cy, _cell * 0.46), p);
        canvas.drawCircle(Offset(cx, cy), _cell * 0.16, p);
        final double a = math.pi / 4;
        canvas.drawLine(
          Offset(cx + math.cos(a) * _cell * 0.46, cy + math.sin(a) * _cell * 0.46),
          Offset(cx + math.cos(a) * _cell * 0.62, cy + math.sin(a) * _cell * 0.62),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
