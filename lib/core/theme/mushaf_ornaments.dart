import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'islamic_pattern.dart' show starPath;
import 'dark_mode.dart';
import 'mushaf_palette.dart';

/// Illuminated-manuscript ornaments, all drawn in code (no images): the lobed ayah-end rosette, the pointed cartouche
/// used for the page number and for the surah title, and the gold rule that separates things. Every colour comes from
/// [MushafPalette]; nothing here depends on the size of the screen, only on the box it is given.

/// Outline of a lobed stadium (a circle when [rect] is square): [lobes] rounded petals separated by sharp cusps. The
/// petals reach the edge of [rect]; the cusps are [amp] inside it.
Path lobedStadiumPath(Rect rect, {required double amp, required int lobes}) {
  final double h = rect.height;
  final double rr = h / 2 - amp;
  final double sl = math.max(0.0, rect.width - h);
  final double perimeter = 2 * sl + 2 * math.pi * rr;
  final Offset c = rect.center;
  final int samples = math.max(120, lobes * 16);
  final Path path = Path();
  for (int i = 0; i < samples; i++) {
    final double s = perimeter * i / samples;
    Offset base;
    Offset normal;
    if (s < sl) {
      base = Offset(c.dx - sl / 2 + s, c.dy - rr);
      normal = const Offset(0, -1);
    } else if (s < sl + math.pi * rr) {
      final double a = -math.pi / 2 + (s - sl) / rr;
      normal = Offset(math.cos(a), math.sin(a));
      base = Offset(c.dx + sl / 2, c.dy) + normal * rr;
    } else if (s < 2 * sl + math.pi * rr) {
      base = Offset(c.dx + sl / 2 - (s - sl - math.pi * rr), c.dy + rr);
      normal = const Offset(0, 1);
    } else {
      final double a = math.pi / 2 + (s - 2 * sl - math.pi * rr) / rr;
      normal = Offset(math.cos(a), math.sin(a));
      base = Offset(c.dx - sl / 2, c.dy) + normal * rr;
    }
    final double bump = amp * math.cos(math.pi * lobes * s / perimeter).abs();
    final Offset p = base + normal * bump;
    if (i == 0) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
  }
  path.close();
  return path;
}

/// A cartouche: a long lozenge with soft, pointed (ogee) ends. [tip] is how far each point reaches into the box.
Path cartouchePath(Rect r, {double? tip}) {
  final double t = tip ?? r.height * 0.62;
  final double l = r.left;
  final double rt = r.right;
  final double tp = r.top;
  final double b = r.bottom;
  final double m = r.center.dy;
  final double h = r.height;
  return Path()
    ..moveTo(l + t, tp)
    ..lineTo(rt - t, tp)
    ..cubicTo(rt - t * 0.45, tp, rt - t * 0.30, tp + h * 0.30, rt, m)
    ..cubicTo(rt - t * 0.30, tp + h * 0.70, rt - t * 0.45, b, rt - t, b)
    ..lineTo(l + t, b)
    ..cubicTo(l + t * 0.45, b, l + t * 0.30, tp + h * 0.70, l, m)
    ..cubicTo(l + t * 0.30, tp + h * 0.30, l + t * 0.45, tp, l + t, tp)
    ..close();
}

Shader _foil(Rect r) => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[MushafPalette.goldFoilHi, MushafPalette.gold, MushafPalette.goldDark, MushafPalette.gold, MushafPalette.goldFoilHi],
      stops: <double>[0.0, 0.28, 0.55, 0.78, 1.0],
    ).createShader(r);

/// The ayah-end marker: a gold-leaf lobed rosette around a cream disc, ringed in emerald, with the number in the middle.
/// [tone] tints the disc (reading state); [halo] > 0 draws a soft ring around it (the ayah being recited).
class AyahRosette extends StatelessWidget {
  const AyahRosette({super.key, required this.label, required this.height, this.wide = false, this.disc, this.numberColor, this.haloColor, this.halo = 0, this.plain = false});

  /// The night page's ayah mark: a thin gold ring and a gold number on the page itself, nothing filled.
  final bool plain;

  final String label;
  final double height;
  final bool wide;
  final Color? disc;
  final Color? numberColor;
  final Color? haloColor;
  final double halo;

  @override
  Widget build(BuildContext context) {
    final double w = wide ? height * 1.45 : height;
    return SizedBox(
      width: w,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          if (halo > 0 && haloColor != null)
            Positioned.fill(
              child: CustomPaint(painter: _HaloPainter(color: haloColor!, t: halo)),
            ),
          Positioned.fill(
            child: CustomPaint(painter: plain ? const _RingPainter() : _RosettePainter(disc: disc ?? MushafPalette.paperTop) as CustomPainter),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: height * 0.2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: TextStyle(fontFamily: 'Amiri', fontSize: height * 0.43, height: 1.0, fontWeight: FontWeight.w700, color: plain ? _RingPainter.gold : numberColor ?? ((disc ?? MushafPalette.paperTop).computeLuminance() < 0.3 ? MushafPalette.goldLight : MushafPalette.greenDeep))),
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter();

  static const Color gold = Color(0xFFC6A552);

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = (Offset.zero & size).deflate(size.height * 0.07);
    final double h = r.height;
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..color = gold;
    final int lobes = r.width > h * 1.1 ? 28 : 16;
    canvas.drawPath(lobedStadiumPath(r, amp: h * 0.045, lobes: lobes), line..strokeWidth = math.max(0.8, h * 0.045));
    final Rect ir = r.deflate(h * 0.13);
    canvas.drawRRect(RRect.fromRectAndRadius(ir, Radius.circular(ir.height / 2)), line..strokeWidth = math.max(0.6, h * 0.025));
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) => false;
}

class _RosettePainter extends CustomPainter {
  const _RosettePainter({required this.disc});

  final Color disc;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = (Offset.zero & size).deflate(0.6);
    final double h = r.height;
    final int lobes = r.width > h * 1.1 ? math.max(12, (2 * (r.width - h) + math.pi * h) ~/ (h * 0.27)) : 12;
    final Path outer = lobedStadiumPath(r, amp: h * 0.07, lobes: lobes.isEven ? lobes : lobes + 1);
    canvas.drawPath(outer.shift(Offset(0, h * 0.04)), Paint()..color = MushafPalette.shade.withValues(alpha: 0.18)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6));
    canvas.drawPath(outer, Paint()..shader = _foil(r));
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = MushafPalette.goldFoilLo.withValues(alpha: 0.9),
    );
    final Rect ir = r.deflate(h * 0.165);
    final RRect disk = RRect.fromRectAndRadius(ir, Radius.circular(ir.height / 2));
    canvas.drawRRect(disk, Paint()..color = disc);
    canvas.drawRRect(
      disk,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, h * 0.05)
        ..color = MushafPalette.greenMid,
    );
    final Rect gr = ir.deflate(h * 0.06);
    canvas.drawRRect(
      RRect.fromRectAndRadius(gr, Radius.circular(gr.height / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = MushafPalette.gold.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _RosettePainter oldDelegate) => oldDelegate.disc != disc;
}

class _HaloPainter extends CustomPainter {
  const _HaloPainter({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect base = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    for (int k = 0; k < 2; k++) {
      final double f = (t + k * 0.5) % 1.0;
      final double grow = size.height * (0.06 + 0.34 * f);
      canvas.drawRRect(
        base.inflate(grow),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 * (1 - f) + 0.4
          ..color = color.withValues(alpha: 0.55 * (1 - f)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HaloPainter oldDelegate) => oldDelegate.t != t || oldDelegate.color != color;
}

/// The footer of a printed page: the page number in a pointed cartouche (gold-leaf frame, emerald hairline) between two
/// gold wings that fade into the paper.
class PageCartouche extends StatelessWidget {
  const PageCartouche({super.key, required this.label, this.height = 28});

  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final double w = math.max(height * 2.5, label.length * height * 0.46 + height * 1.7);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _Wing(height: height, mirrored: false),
        SizedBox(
          width: w,
          height: height,
          child: CustomPaint(
            painter: const _CartouchePainter(),
            child: Center(
              child: Text(label, style: TextStyle(fontFamily: 'Amiri', fontSize: height * 0.62, height: 1.0, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
            ),
          ),
        ),
        _Wing(height: height, mirrored: true),
      ],
    );
  }
}

class _CartouchePainter extends CustomPainter {
  const _CartouchePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = (Offset.zero & size).deflate(1);
    final Path outer = cartouchePath(r);
    canvas.drawPath(outer.shift(Offset(0, size.height * 0.05)), Paint()..color = MushafPalette.shade.withValues(alpha: 0.16)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8));
    canvas.drawPath(
      outer,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.paperTop, MushafPalette.paperDeep]).createShader(r),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..shader = _foil(r),
    );
    final Rect ir = r.deflate(size.height * 0.15);
    canvas.drawPath(
      cartouchePath(ir),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = MushafPalette.greenMid.withValues(alpha: 0.85),
    );
    // A small gold dot at each point of the cartouche.
    final Paint dot = Paint()..color = MushafPalette.goldDark;
    canvas.drawCircle(Offset(r.left + size.height * 0.34, r.center.dy), size.height * 0.055, dot);
    canvas.drawCircle(Offset(r.right - size.height * 0.34, r.center.dy), size.height * 0.055, dot);
  }

  @override
  bool shouldRepaint(covariant _CartouchePainter oldDelegate) => false;
}

class _Wing extends StatelessWidget {
  const _Wing({required this.height, required this.mirrored});

  final double height;
  final bool mirrored;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: height * 1.9,
      height: height,
      child: CustomPaint(painter: _WingPainter(mirrored: mirrored)),
    );
  }
}

class _WingPainter extends CustomPainter {
  const _WingPainter({required this.mirrored});

  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    // near = the end that touches the cartouche, far = the end that fades out.
    final double near = mirrored ? 2 : size.width - 2;
    final double far = mirrored ? size.width : 0;
    final Rect line = Rect.fromLTRB(math.min(near, far), y - 1, math.max(near, far), y + 1);
    final List<Color> colors = mirrored
        ? <Color>[MushafPalette.goldDark, MushafPalette.gold.withValues(alpha: 0)]
        : <Color>[MushafPalette.gold.withValues(alpha: 0), MushafPalette.goldDark];
    canvas.drawRect(
      Rect.fromLTRB(line.left, y - 0.7, line.right, y + 0.7),
      Paint()..shader = LinearGradient(colors: colors).createShader(line),
    );
    final double dir = mirrored ? 1 : -1;
    final double d = size.height * 0.16;
    final Offset dc = Offset(near + dir * size.height * 0.36, y);
    final Path diamond = Path()
      ..moveTo(dc.dx - d, dc.dy)
      ..lineTo(dc.dx, dc.dy - d)
      ..lineTo(dc.dx + d, dc.dy)
      ..lineTo(dc.dx, dc.dy + d)
      ..close();
    canvas.drawPath(diamond, Paint()..color = MushafPalette.goldDark);
    canvas.drawCircle(Offset(near + dir * size.height * 0.82, y), size.height * 0.06, Paint()..color = MushafPalette.gold);
  }

  @override
  bool shouldRepaint(covariant _WingPainter oldDelegate) => oldDelegate.mirrored != mirrored;
}

/// The title band printed where a surah begins: an emerald cartouche in a gold-leaf frame with a hairline inside it and
/// a small star at each end; the name in gold on it.
class SurahTitleBand extends StatelessWidget {
  const SurahTitleBand({super.key, required this.name, required this.height, this.prefix = 'سورة '});

  final String name;
  final double height;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _BandPainter(night: AppDarkMode.isDark),
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: height * 1.1),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$prefix$name', style: TextStyle(fontFamily: 'Amiri', fontSize: height * 0.56, fontWeight: FontWeight.w700, color: MushafPalette.goldLight, height: 1.2)),
            ),
          ),
        ),
      ),
    );
  }
}

class _BandPainter extends CustomPainter {
  const _BandPainter({required this.night});

  final bool night;

  /// The night band: black like the page, a fine gold double frame and a gold scroll at each end.
  void _paintNight(Canvas canvas, Size size) {
    final Rect r = (Offset.zero & size).deflate(1.0);
    final double h = r.height;
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFC6A552);
    canvas.drawPath(cartouchePath(r, tip: h * 0.55), line..strokeWidth = 1.2);
    canvas.drawPath(cartouchePath(r.deflate(h * 0.12), tip: h * 0.45), line..strokeWidth = 0.7);
    for (final double side in <double>[1, -1]) {
      // drawn for the left end, mirrored for the right one
      canvas.save();
      if (side < 0) {
        canvas.translate(size.width, 0);
        canvas.scale(-1, 1);
      }
      final double x = r.left + h * 0.55;
      final double y = r.center.dy;
      for (final double up in <double>[1, -1]) {
        final Path scroll = Path()
          ..moveTo(x, y)
          ..cubicTo(x + h * 0.35, y - up * h * 0.05, x + h * 0.45, y - up * h * 0.38, x + h * 0.85, y - up * h * 0.28)
          ..cubicTo(x + h * 1.1, y - up * h * 0.2, x + h * 0.95, y - up * h * 0.02, x + h * 0.8, y - up * h * 0.12)
          ..moveTo(x + h * 0.55, y - up * h * 0.1)
          ..quadraticBezierTo(x + h * 1.2, y, x + h * 1.75, y);
        canvas.drawPath(scroll, line..strokeWidth = 0.9);
      }
      canvas.drawCircle(Offset(x, y), h * 0.07, Paint()..color = line.color);
      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (night) {
      _paintNight(canvas, size);
      return;
    }
    final Rect r = (Offset.zero & size).deflate(1.2);
    final Path outer = cartouchePath(r, tip: size.height * 0.9);
    canvas.drawPath(
      outer,
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.greenMid, MushafPalette.greenDeep]).createShader(r),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..shader = _foil(r),
    );
    final Rect ir = r.deflate(size.height * 0.11);
    canvas.drawPath(
      cartouchePath(ir, tip: size.height * 0.78),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = MushafPalette.goldLight.withValues(alpha: 0.55),
    );
    final Paint star = Paint()..color = MushafPalette.gold;
    final double sr = size.height * 0.15;
    canvas.drawPath(starPath(r.left + size.height * 0.62, r.center.dy, sr), star);
    canvas.drawPath(starPath(r.right - size.height * 0.62, r.center.dy, sr), star);
  }

  @override
  bool shouldRepaint(covariant _BandPainter oldDelegate) => oldDelegate.night != night;
}

/// A hairline rule with a small gold diamond in the middle, for separating blocks on parchment.
class OrnamentRule extends StatelessWidget {
  const OrnamentRule({super.key, this.width = 160, this.color});

  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 12,
      child: CustomPaint(painter: _RulePainter(color ?? MushafPalette.goldDark)),
    );
  }
}

class _RulePainter extends CustomPainter {
  const _RulePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final double mid = size.width / 2;
    canvas.drawRect(
      Rect.fromLTRB(0, y - 0.5, mid - 10, y + 0.5),
      Paint()..shader = LinearGradient(colors: <Color>[color.withValues(alpha: 0), color]).createShader(Rect.fromLTRB(0, 0, mid - 10, 1)),
    );
    canvas.drawRect(
      Rect.fromLTRB(mid + 10, y - 0.5, size.width, y + 0.5),
      Paint()..shader = LinearGradient(colors: <Color>[color, color.withValues(alpha: 0)]).createShader(Rect.fromLTRB(mid + 10, 0, size.width, 1)),
    );
    final Path d = Path()
      ..moveTo(mid - 5, y)
      ..lineTo(mid, y - 4.5)
      ..lineTo(mid + 5, y)
      ..lineTo(mid, y + 4.5)
      ..close();
    canvas.drawPath(d, Paint()..color = color);
    canvas.drawCircle(Offset(mid - 9, y), 1.2, Paint()..color = color);
    canvas.drawCircle(Offset(mid + 9, y), 1.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RulePainter oldDelegate) => oldDelegate.color != color;
}

/// The gold double rule (a thick line and a hairline) that edges the two bars, like the frame of a printed page.
class MushafDoubleRulePainter extends CustomPainter {
  const MushafDoubleRulePainter({required this.fromTop});

  /// true: the thick line is at the top of the box (bottom bar); false: at the bottom (top bar).
  final bool fromTop;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint thick = Paint()
      ..color = MushafPalette.gold.withValues(alpha: 0.95)
      ..strokeWidth = 1.4;
    final Paint thin = Paint()
      ..color = MushafPalette.goldLight.withValues(alpha: 0.5)
      ..strokeWidth = 0.6;
    final double a = fromTop ? 0.7 : size.height - 0.7;
    final double b = fromTop ? 3.6 : size.height - 3.6;
    canvas.drawLine(Offset(0, a), Offset(size.width, a), thick);
    canvas.drawLine(Offset(0, b), Offset(size.width, b), thin);
  }

  @override
  bool shouldRepaint(covariant MushafDoubleRulePainter oldDelegate) => oldDelegate.fromTop != fromTop;
}


/// The rub' al-hizb mark (the eight-pointed star ۞) printed where a quarter of the hizb begins: a gold-foil octagram (two
/// squares) with a halo, a deep-green heart ringed in gold and a small eight-petal flower. A quarter that opens a hizb also gets
/// an outer ring of beads and the hizb number in the heart; one that opens a juz gets a second ring.
/// Drawn in code, only from [MushafPalette]; [size] is its width and height.
class RubElHizbMark extends StatelessWidget {
  const RubElHizbMark({super.key, required this.size, this.hizb, this.opensJuz = false});

  final double size;

  /// The hizb number (1..60) to write in the heart; null = a plain quarter (no number).
  final String? hizb;
  final bool opensJuz;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(child: CustomPaint(painter: _RubPainter(beads: hizb != null, ring: opensJuz))),
          if (hizb != null)
            Padding(
              padding: EdgeInsets.all(size * 0.3),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(hizb!, style: TextStyle(fontFamily: 'Amiri', fontSize: size * 0.3, height: 1.0, fontWeight: FontWeight.w800, color: MushafPalette.goldLight)),
              ),
            ),
        ],
      ),
    );
  }
}

class _RubPainter extends CustomPainter {
  const _RubPainter({required this.beads, required this.ring});

  final bool beads;
  final bool ring;

  /// The outline of two squares of circumradius [r] turned by 45 degrees: eight points, eight notches.
  static Path _octagram(Offset c, double r) {
    final Path path = Path();
    final double inner = r * 0.765;
    for (int i = 0; i < 16; i++) {
      final double a = i * math.pi / 8 - math.pi / 2;
      final double rr = i.isEven ? r : inner;
      final Offset p = Offset(c.dx + rr * math.cos(a), c.dy + rr * math.sin(a));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double R = size.shortestSide / 2;
    final double starR = beads ? R * 0.78 : R * 0.94;
    // halo
    canvas.drawCircle(
      c,
      R,
      Paint()..shader = RadialGradient(colors: <Color>[MushafPalette.gold.withValues(alpha: 0.38), MushafPalette.gold.withValues(alpha: 0.0)]).createShader(Rect.fromCircle(center: c, radius: R)),
    );
    if (ring) {
      canvas.drawCircle(c, R * 0.97, Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(1.0, R * 0.05)..color = MushafPalette.goldDark);
    }
    if (beads) {
      final Paint bead = Paint()..color = MushafPalette.goldDark;
      for (int i = 0; i < 16; i++) {
        final double a = i * math.pi / 8;
        canvas.drawCircle(Offset(c.dx + R * 0.9 * math.cos(a), c.dy + R * 0.9 * math.sin(a)), R * 0.055, bead);
      }
    }
    // gold-foil octagram with a fine dark-gold edge
    final Path star = _octagram(c, starR);
    canvas.drawPath(
      star,
      Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: <Color>[MushafPalette.goldFoilHi, MushafPalette.gold, MushafPalette.goldFoilLo]).createShader(Rect.fromCircle(center: c, radius: starR)),
    );
    canvas.drawPath(star, Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(0.8, R * 0.045)..strokeJoin = StrokeJoin.miter..color = MushafPalette.goldDark);
    // deep-green heart ringed in gold
    final double heart = starR * 0.5;
    canvas.drawCircle(c, heart, Paint()..color = MushafPalette.greenDeep);
    canvas.drawCircle(c, heart, Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(0.8, R * 0.05)..color = MushafPalette.goldLight);
    if (!beads) {
      // a plain quarter: a small eight-petal flower in the heart
      final Paint petal = Paint()..color = MushafPalette.goldLight;
      for (int i = 0; i < 8; i++) {
        final double a = i * math.pi / 4;
        canvas.drawCircle(Offset(c.dx + heart * 0.42 * math.cos(a), c.dy + heart * 0.42 * math.sin(a)), heart * 0.2, petal);
      }
      canvas.drawCircle(c, heart * 0.16, Paint()..color = MushafPalette.greenDeep);
    }
  }

  @override
  bool shouldRepaint(_RubPainter old) => old.beads != beads || old.ring != ring;
}
