import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader, rootBundle;
import 'package:path_provider/path_provider.dart';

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

  static const int _fontCount = 47;
  static String? _dir;

  /// False when the page fonts are neither on the phone nor in this APK (a LIGHT apk installed before any FULL one).
  static bool ready = false;

  static String _file(int n) => 'QCF4_Hafs_${'$n'.padLeft(2, '0')}_W.ttf';

  /// The FULL apk carries the page fonts; they are copied ONCE to the app's own storage, which every later update keeps.
  /// The LIGHT apk carries none and reads that copy.
  static Future<void> _install() async {
    final Directory dir = Directory('${(await getApplicationSupportDirectory()).path}/qcf');
    await dir.create(recursive: true);
    _dir = dir.path;
    try {
      for (int n = 1; n <= _fontCount; n++) {
        final File file = File('${dir.path}/${_file(n)}');
        if (await file.exists()) {
          continue;
        }
        final ByteData data = await rootBundle.load('assets/fonts/qcf/${_file(n)}');
        // never leave a half-written font under its final name
        final File part = File('${file.path}.part');
        await part.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
        await part.rename(file.path);
      }
      ready = true;
    } catch (e) {
      debugPrint('mushaf fonts not installed: $e');
    }
  }

  /// Registers a page font the first time a page needs it; the text repaints by itself when it arrives.
  static void useFont(int n) => unawaited(fontReady(n));

  static final Map<int, Future<void>> _loading = <int, Future<void>>{};

  /// Completes when page font [n] can be painted with.
  static Future<void> fontReady(int n) {
    if (!ready) {
      return Future<void>.value();
    }
    return _loading[n] ??= (FontLoader(family(n))..addFont(File('$_dir/${_file(n)}').readAsBytes().then((List<int> b) => ByteData.sublistView(Uint8List.fromList(b)))))
        .load()
        .catchError((Object e) {
      _loading.remove(n);
    });
  }

  static double em(num units) => units / _upm;
  static final Map<int, int> _fontOf = <int, int>{};

  static int? fontOf(int ayahId) => _fontOf[ayahId];

  static AyahGlyphs? of(int ayahId) {
    final int? font = _fontOf[ayahId];
    if (font != null) {
      useFont(font);
    }
    return _ayahs[ayahId];
  }

  static Future<void> ensureLoaded() async {
    if (_ayahs.isNotEmpty) {
      return;
    }
    await _install();
    final Map<String, Object?> root = json.decode(await rootBundle.loadString('assets/qcf_glyphs.json')) as Map<String, Object?>;
    _upm = (root['unitsPerEm']! as num).toDouble();
    (root['ayahs']! as Map<String, Object?>).forEach((String id, Object? raw) {
      final List<Object?> r = raw! as List<Object?>;
      _fontOf[int.parse(id)] = r[0]! as int;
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
