import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'rafiq_colors.dart';

/// Every screen sits on this: warm paper, a little darker toward the edges (the way a page ages from its margins), with
/// a fine fibre grain. The grain is deterministic and painted once.
class RafiqBackground extends StatelessWidget {
  const RafiqBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.55),
          radius: 1.25,
          colors: <Color>[RafiqColors.bgGradientTop, RafiqColors.bgGradientEdge],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RepaintBoundary(child: CustomPaint(painter: _GrainPainter())),
          child,
        ],
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random rnd = math.Random(11);
    final int n = math.min(900, (size.width * size.height / 1100).round());
    final Paint fibre = Paint()
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < n; i++) {
      final double x = rnd.nextDouble() * size.width;
      final double y = rnd.nextDouble() * size.height;
      final double len = 2 + rnd.nextDouble() * 5;
      final double a = rnd.nextDouble() * math.pi;
      fibre.color = RafiqColors.patternStroke.withValues(alpha: 0.10 + rnd.nextDouble() * 0.16);
      canvas.drawLine(Offset(x, y), Offset(x + math.cos(a) * len, y + math.sin(a) * len), fibre);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
