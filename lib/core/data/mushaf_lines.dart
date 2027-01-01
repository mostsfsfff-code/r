import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

enum MushafLineKind { surahHeader, basmala, text }

/// Words [from, to) (0-based, the app's own word split) of one ayah that sit on a printed line.
class MushafSegment {
  const MushafSegment(this.ayahId, this.from, this.to);

  /// surah * 1000 + ayah.
  final int ayahId;
  final int from;
  final int to;

  int get surahId => ayahId ~/ 1000;
  int get ayahNumber => ayahId % 1000;
}

/// One printed line of the Madinah mushaf.
class MushafLine {
  const MushafLine.header(this.surahId)
      : kind = MushafLineKind.surahHeader,
        font = 0,
        glyph = '',
        units = 0,
        segments = const <MushafSegment>[];
  const MushafLine.basmala(this.font, this.glyph, this.units)
      : kind = MushafLineKind.basmala,
        surahId = null,
        segments = const <MushafSegment>[];
  const MushafLine.text(this.segments)
      : kind = MushafLineKind.text,
        font = 0,
        glyph = '',
        units = 0,
        surahId = null;

  final MushafLineKind kind;
  final int? surahId;

  /// The printed basmala: its page font, glyph and advance (font units).
  final int font;
  final String glyph;
  final int units;
  final List<MushafSegment> segments;
}

/// The exact line breaks of the Madinah mushaf: 604 pages, 15 lines each (assets/mushaf_lines.json, built by
/// tools/build_mushaf_lines.py from the King Fahd Complex QCF4 fonts, 1441H print).
class MushafLines {
  MushafLines._(this._pages);

  final List<List<MushafLine>> _pages;

  static Future<MushafLines> load() async {
    final Map<String, Object?> root = json.decode(await rootBundle.loadString('assets/mushaf_lines.json')) as Map<String, Object?>;
    final List<List<MushafLine>> pages = <List<MushafLine>>[];
    for (final Object? page in root['pages']! as List<Object?>) {
      final List<MushafLine> lines = <MushafLine>[];
      for (final Object? raw in page! as List<Object?>) {
        final List<Object?> row = raw! as List<Object?>;
        final String kind = row[0]! as String;
        if (kind == 'h') {
          lines.add(MushafLine.header(row[1]! as int));
        } else if (kind == 'b') {
          lines.add(MushafLine.basmala(row[1]! as int, row[2]! as String, row[3]! as int));
        } else {
          lines.add(MushafLine.text(<MushafSegment>[
            for (final Object? s in row[1]! as List<Object?>)
              _segment(s! as List<Object?>),
          ]));
        }
      }
      pages.add(lines);
    }
    return MushafLines._(pages);
  }

  static MushafSegment _segment(List<Object?> s) => MushafSegment(s[0]! as int, s[1]! as int, s[2]! as int);

  /// Lines of a page (1..604).
  List<MushafLine> page(int page) => _pages[page - 1];
}
