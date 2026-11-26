import 'package:flutter/material.dart';

import 'mushaf_ornaments.dart';
import 'rafiq_colors.dart';

/// A number in the gold-leaf rosette used for the ayah ends of the mushaf (surah numbers, counters).
class StarBadge extends StatelessWidget {
  const StarBadge({super.key, required this.label, this.size = 46});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) => AyahRosette(label: label, height: size, wide: label.length > 3);
}

/// Thin gold rule with a small lozenge in the middle; separates sections without drawing a box.
class GoldDivider extends StatelessWidget {
  const GoldDivider({super.key, this.width = 180});

  final double width;

  @override
  Widget build(BuildContext context) => OrnamentRule(width: width, color: RafiqColors.goldPrimary);
}
