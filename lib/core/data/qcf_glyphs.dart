import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// The printed shapes of one ayah in the King Fahd Complex QCF4 page fonts: one glyph per word of the app's split (the kashida
/// and the letter joins are inside the glyph), the ayah mark and, where a quarter begins, the hizb mark.
class AyahGlyphs {
  const AyahGlyphs(this.family, this.words, this.widths, this.mark, this.markWidth, this.quarter, this.quarterWidth);

  final String family;
  final List<String> words;

  /// Advance widths in em.
  final List<double> widths;
  final String mark;
  final double markWidth;

  /// Empty where the print has no hizb mark.
  final String quarter;
  final double quarterWidth;
}

/// assets/qcf_glyphs.json (tools/build_mushaf_lines.py), loaded once before the first screen.
abstract final class MushafGlyphs {
  static final Map<int, AyahGlyphs> _ayahs = <int, AyahGlyphs>{};
  static double _upm = 2500;

  static String family(int font) => 'QCF${font.toString().padLeft(2, '0')}';
  static double em(num units) => units / _upm;
  static AyahGlyphs? of(int ayahId) => _ayahs[ayahId];

  static Future<void> ensureLoaded() async {
    if (_ayahs.isNotEmpty) {
      return;
    }
    final Map<String, Object?> root = json.decode(await rootBundle.loadString('assets/qcf_glyphs.json')) as Map<String, Object?>;
    _upm = (root['unitsPerEm']! as num).toDouble();
    (root['ayahs']! as Map<String, Object?>).forEach((String id, Object? raw) {
      final List<Object?> r = raw! as List<Object?>;
      _ayahs[int.parse(id)] = AyahGlyphs(
        family(r[0]! as int),
        (r[1]! as List<Object?>).cast<String>(),
        <double>[for (final Object? w in r[2]! as List<Object?>) em(w! as num)],
        r[3]! as String,
        em(r[4]! as num),
        r[5]! as String,
        em(r[6]! as num),
      );
    });
  }
}

/// The glyph of the word (or ayah mark) being built, handed down by the page layout to the word / medallion widgets.
class MushafGlyphScope extends InheritedWidget {
  const MushafGlyphScope({super.key, required this.glyph, required this.family, required this.fontSize, required this.width, required super.child});

  final String glyph;
  final String family;
  final double fontSize;

  /// The printed advance of the glyph in logical pixels.
  final double width;

  static MushafGlyphScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MushafGlyphScope>();

  TextStyle style(Color color) => TextStyle(
        fontFamily: family,
        fontSize: fontSize,
        height: 1.6,
        leadingDistribution: TextLeadingDistribution.even,
        fontWeight: FontWeight.w400,
        color: color,
      );

  Widget text(Color color) => Text(glyph, softWrap: false, textDirection: TextDirection.rtl, style: style(color));

  @override
  bool updateShouldNotify(MushafGlyphScope old) => old.glyph != glyph || old.family != family || old.fontSize != fontSize || old.width != width;
}

/// A plain (not judged) word of a printed page.
class MushafWordText extends StatelessWidget {
  const MushafWordText({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => MushafGlyphScope.maybeOf(context)!.text(color);
}
