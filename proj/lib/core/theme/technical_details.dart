import 'package:flutter/material.dart';

import 'rafiq_colors.dart';
import 'rafiq_typography.dart';

/// «التفاصيل التقنية»: collapsed by default; technical text (file names, numbers, English) lives only here,
/// in an explicit LTR monospace box, never inside an Arabic sentence.
class TechnicalDetails extends StatelessWidget {
  const TechnicalDetails({super.key, required this.details});

  final String details;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        iconColor: RafiqColors.goldPrimary,
        collapsedIconColor: RafiqColors.goldPrimary,
        title: const Text('التفاصيل التقنية', style: RafiqText.caption),
        children: <Widget>[
          Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: RafiqColors.techBox,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(details, style: RafiqText.mono),
            ),
          ),
        ],
      ),
    );
  }
}
