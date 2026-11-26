import 'package:flutter/material.dart';

import 'app_motion.dart';
import 'rafiq_colors.dart';
import 'rafiq_typography.dart';

/// The only primary action button: 56 dp plate in ink-green with a gold keyline and a hairline inside it (like the
/// stamped cover of a book), single-line Arabic label, icon on the leading (right, RTL) side. Presses in a little.
/// Never wraps; give it a short label.
class RafiqPrimaryButton extends StatefulWidget {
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

  /// Quiet variant: transparent with an ink-green keyline and ink-green text (same 56 dp plate).
  final bool secondary;

  @override
  State<RafiqPrimaryButton> createState() => _RafiqPrimaryButtonState();
}

class _RafiqPrimaryButtonState extends State<RafiqPrimaryButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onPressed != null && !widget.busy;
    final double height = widget.compact ? 44 : 56;
    final bool secondary = widget.secondary;
    final Color ink = secondary ? RafiqColors.inkGreenSoft : RafiqColors.onInk;
    final BorderRadius outer = BorderRadius.circular(14);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: AnimatedScale(
          scale: _down && enabled && !reduceMotion(context) ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              borderRadius: outer,
              color: secondary ? null : RafiqColors.inkGreen,
              border: Border.all(color: secondary ? RafiqColors.inkGreenSoft : RafiqColors.goldPrimary, width: secondary ? 1.3 : 1.5),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: outer,
                onHighlightChanged: (bool v) => setState(() => _down = v),
                onTap: enabled ? widget.onPressed : null,
                child: Container(
                  margin: EdgeInsets.all(secondary ? 0 : 3),
                  padding: EdgeInsets.symmetric(horizontal: widget.compact ? 18 : 26),
                  decoration: secondary
                      ? null
                      : BoxDecoration(borderRadius: BorderRadius.circular(11), border: Border.all(color: RafiqColors.goldLight.withValues(alpha: 0.45), width: 0.8)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (widget.busy)
                        SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: ink))
                      else if (widget.icon != null)
                        Icon(widget.icon, size: 20, color: ink),
                      if (widget.busy || widget.icon != null) const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          style: RafiqText.button.copyWith(color: ink),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
