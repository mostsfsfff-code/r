import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_motion.dart';
import 'islamic_pattern.dart' show starPath;
import 'rafiq_colors.dart';

/// Rounded progress bar whose fill animates smoothly to every new [value] (0..1).
class AnimatedProgressBar extends StatelessWidget {
  const AnimatedProgressBar({super.key, required this.value, this.height = 8, this.color});

  final double value;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color fill = color ?? RafiqColors.inkGreenSoft;
    final double target = value.clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        color: RafiqColors.progressTrack,
        alignment: AlignmentDirectional.centerStart,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: target),
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 800),
          curve: AppMotion.enter,
          builder: (BuildContext context, double v, Widget? child) {
            return FractionallySizedBox(widthFactor: v, child: child);
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              color: fill,
            ),
            child: SizedBox(height: height),
          ),
        ),
      ),
    );
  }
}

/// A slow, quiet ornament around [child] (logo, hero element): an eight-pointed star outline turns behind it, one turn in
/// half a minute, while the child itself breathes by two per cent. No glow. [color] is the colour of the star outline.
class BreathingGlow extends StatefulWidget {
  const BreathingGlow({super.key, required this.child, required this.color, this.radius = 28});

  final Widget child;
  final Color color;
  final double radius;

  @override
  State<BreathingGlow> createState() => _BreathingGlowState();
}

class _BreathingGlowState extends State<BreathingGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 30),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (!reduceMotion(context)) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final double breath = 1.0 + 0.02 * math.sin(_controller.value * 2 * math.pi * 15);
        return CustomPaint(
          painter: _StarRingPainter(turn: _controller.value * 2 * math.pi, color: widget.color),
          child: Transform.scale(scale: breath, child: child),
        );
      },
    );
  }
}

class _StarRingPainter extends CustomPainter {
  const _StarRingPainter({required this.turn, required this.color});

  final double turn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide * 0.82;
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: 0.55);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(turn);
    canvas.drawPath(starPath(0, 0, r), line);
    canvas.rotate(-2 * turn);
    canvas.drawPath(starPath(0, 0, r * 0.86), line..color = color.withValues(alpha: 0.3));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StarRingPainter oldDelegate) => oldDelegate.turn != turn || oldDelegate.color != color;
}

/// Round microphone button. While [listening] expanding gold rings pulse around it and the icon morphs
/// between mic and stop. [enabled] false greys it out (e.g. while the engine is busy).
class MicPulseButton extends StatefulWidget {
  const MicPulseButton({
    super.key,
    required this.listening,
    required this.enabled,
    required this.onPressed,
    required this.tooltip,
    this.size = 76,
    this.busy = false,
    this.dotColor,
  });

  final bool listening;

  /// Verdict being computed: a 2.5 px gold progress ring runs around the (disabled) button.
  final bool busy;

  /// Small live indicator dot (input quality); null hides it.
  final Color? dotColor;
  final bool enabled;
  final VoidCallback onPressed;
  final String tooltip;
  final double size;

  @override
  State<MicPulseButton> createState() => _MicPulseButtonState();
}

class _MicPulseButtonState extends State<MicPulseButton> with SingleTickerProviderStateMixin {
  late final AnimationController _rings = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MicPulseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool animate = widget.listening && !reduceMotion(context);
    if (animate && !_rings.isAnimating) {
      _rings.repeat();
    } else if (!animate && _rings.isAnimating) {
      _rings.stop();
      _rings.value = 0;
    }
  }

  @override
  void dispose() {
    _rings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double s = widget.size;
    const Color base = RafiqColors.goldPrimary;
    return Tooltip(
      message: widget.tooltip,
      child: SizedBox(
        width: s * 1.6,
        height: s * 1.6,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (widget.busy)
              SizedBox(
                width: s + 14,
                height: s + 14,
                child: const CircularProgressIndicator(strokeWidth: 2.5, color: RafiqColors.goldPrimary),
              ),
            if (widget.listening)
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(s * 1.6),
                  painter: _RingsPainter(_rings, base, s / 2),
                ),
              ),
            AnimatedContainer(
              duration: AppMotion.medium,
              curve: AppMotion.enter,
              width: s,
              height: s,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: widget.enabled || widget.busy
                      ? const <Color>[RafiqColors.goldButtonTop, RafiqColors.goldButtonBottom]
                      : const <Color>[RafiqColors.goldHairlineStrong, RafiqColors.goldHairlineStrong],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: RafiqColors.inkGreen.withValues(alpha: widget.enabled ? 0.28 : 0),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.enabled ? widget.onPressed : null,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: AppMotion.fast,
                      transitionBuilder: (Widget child, Animation<double> a) => ScaleTransition(
                        scale: a,
                        child: RotationTransition(turns: Tween<double>(begin: 0.85, end: 1).animate(a), child: child),
                      ),
                      child: Icon(
                        widget.listening ? Icons.stop_rounded : Icons.mic_rounded,
                        key: ValueKey<bool>(widget.listening),
                        size: s * 0.46,
                        color: RafiqColors.onGoldText,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.dotColor != null)
              Positioned(
                top: s * 0.3,
                right: s * 0.3,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: widget.dotColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: RafiqColors.bgAppIconDark, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.animation, this.color, this.baseRadius) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final double baseRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double reach = size.shortestSide / 2 - baseRadius;
    for (int k = 0; k < 3; k++) {
      final double t = (animation.value + k / 3) % 1.0;
      final double r = baseRadius + reach * t;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = color.withValues(alpha: 0.32 * (1 - t))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * math.max(0.3, 1 - t),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingsPainter oldDelegate) => oldDelegate.color != color;
}
