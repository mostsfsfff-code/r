import 'package:flutter/material.dart';

import 'rafiq_colors.dart';

/// The emblem on a bound plate: ink-green, a gold keyline and a hairline inside it, square-cornered like a book cover; the
/// whole logo stays visible (BoxFit.contain, inner padding).
class RafiqLogoCard extends StatelessWidget {
  const RafiqLogoCard({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: RafiqColors.bgAppIconDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: RafiqColors.goldPrimary, width: 1.5),
      ),
      child: Container(
        margin: const EdgeInsets.all(4),
        padding: EdgeInsets.all(size * 0.08),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: RafiqColors.goldLight.withValues(alpha: 0.45), width: 0.8),
        ),
        child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
      ),
    );
  }
}
