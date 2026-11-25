import 'package:flutter/material.dart';

import 'rafiq_colors.dart';

/// 140 dp hairline (transparent -> gold -> transparent) around a 14 dp 8-pointed star.
class IslamicGoldDivider extends StatelessWidget {
  const IslamicGoldDivider({super.key, this.width = 140});

  final double width;

  @override
  Widget build(BuildContext context) {
    const Gradient left = LinearGradient(
      colors: <Color>[Color(0x00DFB45A), RafiqColors.goldPrimary],
    );
    const Gradient right = LinearGradient(
      colors: <Color>[RafiqColors.goldPrimary, Color(0x00DFB45A)],
    );
    return SizedBox(
      width: width,
      height: 14,
      child: Row(
        children: <Widget>[
          const Expanded(child: DecoratedBox(decoration: BoxDecoration(gradient: left), child: SizedBox(height: 1))),
          const SizedBox(width: 8),
          const CustomPaint(size: Size(14, 14), painter: _EightStarPainter()),
          const SizedBox(width: 8),
          const Expanded(child: DecoratedBox(decoration: BoxDecoration(gradient: right), child: SizedBox(height: 1))),
        ],
      ),
    );
  }
}

class _EightStarPainter extends CustomPainter {
  const _EightStarPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = RafiqColors.goldPrimary;
    final double c = size.width / 2;
    canvas.save();
    canvas.translate(c, c);
    final Path sq = Path()..addRect(Rect.fromCenter(center: Offset.zero, width: size.width * 0.72, height: size.width * 0.72));
    canvas.drawPath(sq, p);
    canvas.rotate(0.7853981633974483);
    canvas.drawPath(sq, p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
