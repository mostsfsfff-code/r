import 'package:flutter/material.dart';

import 'rafiq_colors.dart';
import 'rafiq_typography.dart';

/// The only primary action button: 56 dp pill, vertical gold gradient, single-line Arabic label, icon on the
/// leading (right, RTL) side. Never wraps; give it a short label.
class RafiqPrimaryButton extends StatelessWidget {
  const RafiqPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.compact = false,
    this.busy = false,
    this.secondary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool compact;
  final bool busy;

  /// Quiet variant: transparent with a gold hairline border and gold text (same 56 dp pill).
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !busy;
    final double height = compact ? 44 : 56;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: secondary
                ? null
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[RafiqColors.goldButtonTop, RafiqColors.goldButtonBottom],
                  ),
            border: secondary ? Border.all(color: RafiqColors.goldPrimary) : null,
            boxShadow: secondary
                ? null
                : const <BoxShadow>[
                    BoxShadow(color: Color(0x59000000), blurRadius: 12, offset: Offset(0, 4)),
                  ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: enabled ? onPressed : null,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 20 : 28),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    if (busy)
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: secondary ? RafiqColors.goldPrimary : RafiqColors.onGoldText),
                      )
                    else if (icon != null)
                      Icon(icon, size: 20, color: secondary ? RafiqColors.goldPrimary : RafiqColors.onGoldText),
                    if (busy || icon != null) const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        style: secondary ? RafiqText.button.copyWith(color: RafiqColors.goldPrimary) : RafiqText.button,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
