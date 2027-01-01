import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_motion.dart';
import '../../../core/theme/rafiq_colors.dart';
import '../../../core/tajweed/arabic_text.dart';
import '../recitation_session_controller.dart';
import '../../../core/theme/mushaf_palette.dart';
import '../../../core/data/madina_text.dart';
import '../../../core/data/qcf_glyphs.dart';

/// Shakes its child whenever [shakeToken] changes.
class ShakeWidget extends StatefulWidget {
  const ShakeWidget({super.key, required this.shakeToken, required this.child});

  final int shakeToken;
  final Widget child;

  @override
  State<ShakeWidget> createState() => _ShakeWidgetState();
}

class _ShakeWidgetState extends State<ShakeWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void didUpdateWidget(ShakeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shakeToken != widget.shakeToken) {
      _controller.forward(from: 0);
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
        final double t = _controller.value;
        final double dx = math.sin(t * math.pi * 8) * 10 * (1 - t);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }
}

/// One word of the ayah. Plain text on a calm page: the status is the colour of the word itself (green right,
/// red wrong, amber doubtful). No background, no underline, no boxes or borders.
class WordChip extends StatelessWidget {
  const WordChip({
    super.key,
    required this.text,
    required this.status,
    required this.isCurrent,
    required this.hidden,
    required this.showFirstLetter,
    required this.shakeToken,
    this.onTap,
    this.paper = false,
    this.fontSize,
  });

  /// Font size set by the mushaf page layout (which also sizes the box around the word, so no side padding is added).
  final double? fontSize;

  /// Parchment page: ink on paper, with colours picked for contrast there.
  final bool paper;

  /// Opens the explanation of what is wrong; null for words that have nothing to explain.
  final VoidCallback? onTap;
  final String text;
  final WordStatus status;
  final bool isCurrent;
  final bool hidden;
  final bool showFirstLetter;
  final int shakeToken;

  @override
  Widget build(BuildContext context) {
    // The WORD ITSELF takes the colour: green = read right, red = wrong, amber = doubtful. No background, no underline,
    // no marker on top of it. The word being read is brighter; unread words stay calm.
    Color color = paper ? MushafPalette.ink : RafiqColors.wordUnreadText;
    switch (status) {
      case WordStatus.correct:
        color = paper ? MushafPalette.correct : RafiqColors.wordCorrectText;
        break;
      case WordStatus.warning:
      case WordStatus.uncertain:
        color = paper ? MushafPalette.doubt : RafiqColors.wordUncertainText;
        break;
      case WordStatus.incorrect:
        color = paper ? MushafPalette.wrong : RafiqColors.wordErrorText;
        break;
      case WordStatus.tajweed:
        color = paper ? MushafPalette.ink : RafiqColors.textPrimary; // letters were right: ink colour, SHADED yellow instead (below)
        break;
      case WordStatus.pending:
        if (isCurrent) {
          color = paper ? MushafPalette.current : RafiqColors.goldDeep;
        }
        break;
    }

    String display = text;
    // On a printed page the word is drawn with its glyph; the letters are only used for the first-letter hint.
    final MushafGlyphScope? scope = paper ? MushafGlyphScope.maybeOf(context) : null;
    final bool asLine = hidden && !showFirstLetter && scope != null;
    if (hidden && !asLine) {
      display = showFirstLetter ? '${firstLetterWithMarks(text)} …' : maskWord(text);
    }

    final bool pop = status != WordStatus.pending;
    return ShakeWidget(
      shakeToken: shakeToken,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          // A new key restarts the tween: the word "pops" once each time its verdict changes.
          key: ValueKey<WordStatus>(status),
          tween: Tween<double>(begin: pop && !reduceMotion(context) ? 0.9 : 1.0, end: 1.0),
          duration: const Duration(milliseconds: 420),
          curve: AppMotion.emphasized,
          builder: (BuildContext context, double scale, Widget? child) {
            return Transform.scale(scale: scale, child: child);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(horizontal: fontSize == null ? 6 : 0, vertical: 2),
            decoration: status == WordStatus.tajweed
                ? BoxDecoration(
                    color: paper ? MushafPalette.tajweedShade.withValues(alpha: 0.7) : RafiqColors.wordUncertainText.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(6),
                  )
                : null,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              style: TextStyle(
                fontFamily: MadinaText.fontFamily,
                fontWeight: MadinaText.weight,
                fontSize: fontSize ?? (paper ? 29 : (hidden ? 30 : 33)),
                height: fontSize != null ? 1.5 : (paper ? 2.0 : 1.95),
                color: color,
              ),
              child: asLine
                  ? _HiddenWordLine(width: scope.width, fontSize: fontSize!, color: MushafPalette.ink.withValues(alpha: 0.55))
                  : scope == null
                      ? Text(display, softWrap: false, textDirection: TextDirection.rtl)
                      : hidden
                          ? SizedBox(width: scope.width, child: FittedBox(fit: BoxFit.scaleDown, child: Text(display, softWrap: false, textDirection: TextDirection.rtl)))
                          // the colour comes from the animated default style above
                          : Builder(builder: (BuildContext context) => scope.text(DefaultTextStyle.of(context).style.color ?? color)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds [builder] again ONLY when [stamp] changes. The recitation screens listen to the session controller, which reports every
/// partial verdict; without this every report re-laid out all the words of every visible page (some 150 words each), which is what
/// made page turns stutter while reciting. The stamp is a hash of everything the page really shows (word states, current word...).
class StampedChild extends StatelessWidget {
  const StampedChild({super.key, required this.stamp, required this.builder});

  final int stamp;
  final WidgetBuilder builder;

  // Flutter keeps the existing element (and skips its build) when the new widget is == to the old one.
  @override
  bool operator ==(Object other) => other is StampedChild && other.stamp == stamp;

  @override
  int get hashCode => stamp;

  @override
  Widget build(BuildContext context) => builder(context);
}

/// A hidden word (recitation test / memorization): a rounded LINE as wide as the word, sitting on the text baseline, so the reader sees
/// how many words there are and how long each one is, not a row of dots.
class _HiddenWordLine extends StatelessWidget {
  const _HiddenWordLine({required this.width, required this.fontSize, required this.color});

  final double width;
  final double fontSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final double h = math.max(2.5, fontSize * 0.075);
    return SizedBox(
      width: width,
      height: fontSize * 1.5,
      child: Align(
        alignment: const Alignment(0, 0.35),
        child: Container(width: math.max(8, width * 0.86), height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(h))),
      ),
    );
  }
}

/// Live bar waveform driven by the microphone RMS level.
class LiveWaveform extends StatelessWidget {
  const LiveWaveform({super.key, required this.levels, required this.color});

  final List<double> levels;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      width: double.infinity,
      child: CustomPaint(
        painter: _WaveformPainter(levels: levels, color: color),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({required this.levels, required this.color});

  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    final int n = levels.length;
    if (n == 0) {
      return;
    }
    final double gap = size.width / n;
    final double mid = size.height / 2;
    for (int i = 0; i < n; i++) {
      final double h = math.max(3.0, levels[i] * size.height).toDouble();
      final double x = gap * i + gap / 2;
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) => true;
}
