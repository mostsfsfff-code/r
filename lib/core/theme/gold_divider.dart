import 'package:flutter/material.dart';

import 'mushaf_ornaments.dart';
import 'rafiq_colors.dart';

/// A hairline that fades out at both ends with a small gold lozenge between two dots in the middle.
class IslamicGoldDivider extends StatelessWidget {
  const IslamicGoldDivider({super.key, this.width = 140});

  final double width;

  @override
  Widget build(BuildContext context) => OrnamentRule(width: width, color: RafiqColors.goldPrimary);
}
