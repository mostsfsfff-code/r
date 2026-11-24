import 'package:flutter/material.dart';

import 'rafiq_colors.dart';

/// 88x88 squircle holding the emblem; the whole logo stays visible (BoxFit.contain, inner padding).
class RafiqLogoCard extends StatelessWidget {
  const RafiqLogoCard({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.1),
      decoration: BoxDecoration(
        color: RafiqColors.bgAppIconDark,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: RafiqColors.goldLogoBorder),
        boxShadow: const <BoxShadow>[BoxShadow(color: Colors.black45, blurRadius: 24)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
      ),
    );
  }
}
