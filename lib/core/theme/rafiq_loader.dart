import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_motion.dart';
import 'mushaf_palette.dart';
import '../data/madina_text.dart';

/// A line shown under the loader: a hadith, an ayah, or a word of encouragement, with where it comes from.
class LoaderQuote {
  const LoaderQuote(this.text, this.source, {this.quranic = false});

  final String text;
  final String source;

  /// An ayah (drawn in the Quran font, between ornate brackets).
  final bool quranic;
}

/// Short, well-known sayings to read while something loads. The ayat are copied from the app's own Quran text (a test checks it);
/// the hadiths are in their well-known wording with their narrators.
const List<LoaderQuote> kLoaderQuotes = <LoaderQuote>[
  LoaderQuote('خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ', 'رواه البخاري'),
  LoaderQuote('اقْرَءُوا الْقُرْآنَ فَإِنَّهُ يَأْتِي يَوْمَ الْقِيَامَةِ شَفِيعًا لِأَصْحَابِهِ', 'رواه مسلم'),
  LoaderQuote('الْمَاهِرُ بِالْقُرْآنِ مَعَ السَّفَرَةِ الْكِرَامِ الْبَرَرَةِ', 'متفق عليه'),
  LoaderQuote('مَنْ قَرَأَ حَرْفًا مِنْ كِتَابِ اللَّهِ فَلَهُ بِهِ حَسَنَةٌ، وَالْحَسَنَةُ بِعَشْرِ أَمْثَالِهَا', 'رواه الترمذي'),
  LoaderQuote('يُقَالُ لِصَاحِبِ الْقُرْآنِ: اقْرَأْ وَارْتَقِ وَرَتِّلْ كَمَا كُنْتَ تُرَتِّلُ فِي الدُّنْيَا، فَإِنَّ مَنْزِلَتَكَ عِنْدَ آخِرِ آيَةٍ تَقْرَؤُهَا', 'رواه أبو داود والترمذي'),
  LoaderQuote('أَهْلُ الْقُرْآنِ هُمْ أَهْلُ اللَّهِ وَخَاصَّتُهُ', 'رواه أحمد وابن ماجه'),
  LoaderQuote('إِنَّ اللَّهَ يَرْفَعُ بِهَذَا الْكِتَابِ أَقْوَامًا وَيَضَعُ بِهِ آخَرِينَ', 'رواه مسلم'),
  LoaderQuote('مَثَلُ الْمُؤْمِنِ الَّذِي يَقْرَأُ الْقُرْآنَ كَمَثَلِ الْأُتْرُجَّةِ، رِيحُهَا طَيِّبٌ وَطَعْمُهَا طَيِّبٌ', 'متفق عليه'),
  LoaderQuote('وَرَتِّلِ ٱلْقُرْءَانَ تَرْتِيلًا', 'المزمل ٤', quranic: true),
  LoaderQuote('وَلَقَدْ يَسَّرْنَا ٱلْقُرْءَانَ لِلذِّكْرِ فَهَلْ مِن مُّدَّكِرٍ', 'القمر ١٧', quranic: true),
  LoaderQuote('إِنَّ هَـٰذَا ٱلْقُرْءَانَ يَهْدِى لِلَّتِى هِىَ أَقْوَمُ', 'الإسراء ٩', quranic: true),
  LoaderQuote('أَلَا بِذِكْرِ ٱللَّهِ تَطْمَئِنُّ ٱلْقُلُوبُ', 'الرعد ٢٨', quranic: true),
  LoaderQuote('آيةٌ كل يوم، وستختم القرآن مطمئنًّا. الاستمرار أحبّ من الكثرة.', 'رفيقك في الحفظ'),
  LoaderQuote('ابدأ بقلبٍ حاضر، فكل كلمة تُتقنها خطوة نحو الحفظ.', 'رفيقك في الحفظ'),
];

/// The loading mark of the app: a pair of gold octagrams turning against each other around a breathing heart, with three small beads
/// in orbit, and under it a line to read (a hadith, an ayah, a word of encouragement) that changes every few seconds. Quiet by design:
/// small, soft, never in the way. [compact] = the mark alone, for a sheet or a card.
class RafiqLoader extends StatefulWidget {
  const RafiqLoader({super.key, this.compact = false});

  final bool compact;

  @override
  State<RafiqLoader> createState() => _RafiqLoaderState();
}

class _RafiqLoaderState extends State<RafiqLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();
  late int _quote = math.Random().nextInt(kLoaderQuotes.length);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!widget.compact) {
      _timer = Timer.periodic(const Duration(milliseconds: 5600), (Timer _) {
        if (mounted) {
          setState(() => _quote = (_quote + 1) % kLoaderQuotes.length);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool still = reduceMotion(context);
    final double size = widget.compact ? 40 : 64;
    return Semantics(
      label: 'جارٍ التحميل',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: size,
            height: size,
            child: still
                ? CustomPaint(painter: _LoaderPainter(0.12))
                : AnimatedBuilder(animation: _spin, builder: (BuildContext context, Widget? _) => CustomPaint(painter: _LoaderPainter(_spin.value))),
          ),
          if (!widget.compact) ...<Widget>[
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 750),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (Widget child, Animation<double> a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(a), child: child),
                ),
                child: _QuoteView(key: ValueKey<int>(_quote), quote: kLoaderQuotes[_quote]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuoteView extends StatelessWidget {
  const _QuoteView({super.key, required this.quote});

  final LoaderQuote quote;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            quote.quranic ? '﴿ ${MadinaText.text(quote.text) ?? quote.text} ﴾' : quote.text,
            textAlign: TextAlign.center,
            textDirection: TextDirection.rtl,
            style: TextStyle(fontFamily: quote.quranic ? (MadinaText.text(quote.text) != null ? MadinaText.fontFamily : 'AmiriQuran') : 'Amiri', fontSize: 14.5, height: 1.9, color: MushafPalette.ink.withValues(alpha: 0.82)),
          ),
          const SizedBox(height: 5),
          Text(quote.source, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, color: MushafPalette.goldDark.withValues(alpha: 0.95))),
        ],
      ),
    );
  }
}

class _LoaderPainter extends CustomPainter {
  _LoaderPainter(this.t);

  /// 0..1, one full turn.
  final double t;

  static Path _octagram(double r) {
    final Path p = Path();
    final double inner = r * 0.765;
    for (int i = 0; i < 16; i++) {
      final double a = i * math.pi / 8 - math.pi / 2;
      final double rr = i.isEven ? r : inner;
      final double x = rr * math.cos(a);
      final double y = rr * math.sin(a);
      if (i == 0) {
        p.moveTo(x, y);
      } else {
        p.lineTo(x, y);
      }
    }
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide / 2;
    final double breath = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 2); // two breaths per turn
    canvas.save();
    canvas.translate(c.dx, c.dy);
    // halo
    canvas.drawCircle(
      Offset.zero,
      r * (0.8 + 0.12 * breath),
      Paint()..shader = RadialGradient(colors: <Color>[MushafPalette.gold.withValues(alpha: 0.28), MushafPalette.gold.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    // outer octagram, turning one way
    canvas.save();
    canvas.rotate(t * 2 * math.pi);
    canvas.drawPath(_octagram(r * 0.86), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.7..strokeJoin = StrokeJoin.round..color = MushafPalette.gold);
    canvas.restore();
    // inner octagram, turning the other way, a little softer
    canvas.save();
    canvas.rotate(-t * 2 * math.pi * 0.7 + math.pi / 8);
    canvas.drawPath(_octagram(r * 0.58), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..strokeJoin = StrokeJoin.round..color = MushafPalette.goldDark.withValues(alpha: 0.9));
    canvas.restore();
    // the heart breathes
    canvas.drawCircle(Offset.zero, r * (0.13 + 0.05 * breath), Paint()..color = MushafPalette.gold.withValues(alpha: 0.9));
    // three beads in orbit, the last two fading behind the first
    for (int k = 0; k < 3; k++) {
      final double a = t * 2 * math.pi * 1.4 - k * 0.42;
      canvas.drawCircle(Offset(r * 0.97 * math.cos(a), r * 0.97 * math.sin(a)), r * (0.07 - k * 0.018), Paint()..color = MushafPalette.goldLight.withValues(alpha: 1 - k * 0.32));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LoaderPainter old) => old.t != t;
}
