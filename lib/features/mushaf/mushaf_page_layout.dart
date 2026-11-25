import 'package:flutter/material.dart';

import '../../core/data/mushaf_lines.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_palette.dart';

const String mushafBasmala = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

/// Words of an ayah (the app's own split), or null while they are not known yet.
typedef MushafWordsOf = List<String>? Function(int ayahId);

/// The widget of one word. It is drawn inside a box of exactly the word's measured width, so it must not size itself.
typedef MushafWordBuilder = Widget Function(BuildContext context, int ayahId, int index, String text, double fontSize);

/// The ayah-end medallion, [size] x [size] (1.5x wider for three-digit numbers).
typedef MushafMarkerBuilder = Widget Function(BuildContext context, int ayahId, double size);

const double _gapEm = 0.16;
const double _markerEm = 1.3;
const double _markerEmWide = 1.9;
const double _minFont = 12;
const double _maxFont = 30;
const double _footerHeight = 34;

/// Tightest line pitch (line height / font size) that keeps the tashkeel of neighbouring lines apart.
const double _minLineRatio = 1.6;

final Map<String, double> _emCache = <String, double>{};

/// Width of [text] in AmiriQuran at font size 1 (text width is linear in font size).
double _wordEm(String text) {
  final double? hit = _emCache[text];
  if (hit != null) {
    return hit;
  }
  final TextPainter tp = TextPainter(
    text: TextSpan(text: text, style: const TextStyle(fontFamily: 'AmiriQuran', fontSize: 100)),
    textDirection: TextDirection.rtl,
    maxLines: 1,
  )..layout();
  final double em = tp.width / 100;
  tp.dispose();
  if (_emCache.length > 12000) {
    _emCache.clear();
  }
  _emCache[text] = em;
  return em;
}

double _markerWidthEm(int ayahNumber) => ayahNumber > 99 ? _markerEmWide : _markerEm;

class _Item {
  const _Item.word(this.ayahId, this.index, this.text, this.em) : marker = false;
  _Item.marker(this.ayahId)
      : marker = true,
        index = -1,
        text = '',
        em = _markerWidthEm(ayahId % 1000);

  final bool marker;
  final int ayahId;
  final int index;
  final String text;
  final double em;
}

/// One printed page of the Madinah mushaf, laid out like the book: the 15 lines are exactly the printed lines, each line is
/// justified to the full width of the page (the words are spread evenly; short closing lines stay centred), the font size
/// is the largest one at which the widest line of the page still fits, and the lines share the page height evenly.
/// The result depends ONLY on the box it is given and on [fontScale], so the reading page and the recitation page,
/// given the same box, lay the page out identically.
/// [fontScale] <= 1 keeps the printed lines at a smaller size; above 1 the words are re-flowed into more lines at the
/// larger size (the page then scrolls). Every word is its own widget, so the caller can colour and tap words.
class MushafPageLayout extends StatelessWidget {
  const MushafPageLayout({
    super.key,
    required this.page,
    required this.lines,
    required this.surahName,
    required this.wordsOf,
    required this.wordBuilder,
    required this.markerBuilder,
    this.controller,
    this.sidePadding = 6,
    this.fontScale = 1.0,
  });

  final int page;
  final List<MushafLine> lines;
  final String Function(int surahId) surahName;
  final MushafWordsOf wordsOf;
  final MushafWordBuilder wordBuilder;
  final MushafMarkerBuilder markerBuilder;
  final ScrollController? controller;
  final double sidePadding;

  /// The reader's text size (see [ReaderPrefs]); 1.0 = fitted to the screen width.
  final double fontScale;

  List<_Item> _itemsOf(MushafLine line) {
    final List<_Item> items = <_Item>[];
    for (final MushafSegment seg in line.segments) {
      final List<String>? words = wordsOf(seg.ayahId);
      if (words == null) {
        continue;
      }
      for (int i = seg.from; i < seg.to && i < words.length; i++) {
        items.add(_Item.word(seg.ayahId, i, words[i], _wordEm(words[i])));
      }
      if (seg.to >= words.length) {
        items.add(_Item.marker(seg.ayahId));
      }
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = box.maxWidth - sidePadding * 2;
        final double height = box.maxHeight.isFinite ? box.maxHeight : 640;
        final List<List<_Item>?> items = <List<_Item>?>[
          for (final MushafLine l in lines) l.kind == MushafLineKind.text ? _itemsOf(l) : null,
        ];
        double widest = 1;
        for (final List<_Item>? row in items) {
          if (row == null || row.isEmpty) {
            continue;
          }
          double em = (row.length - 1) * _gapEm;
          for (final _Item it in row) {
            em += it.em;
          }
          if (em > widest) {
            widest = em;
          }
        }
        // The largest font at which BOTH the widest line fits the width AND the whole page fits the height (a printed page is
        // seen whole; it only scrolls when the screen is too short even for the smallest readable font).
        final double room = height - _footerHeight - 6;
        final double byWidth = (width - 1) / widest;
        final double byHeight = room / (lines.length * _minLineRatio);
        final double fit = (byWidth < byHeight ? byWidth : byHeight).clamp(_minFont, _maxFont).toDouble();
        final double scale = fontScale.clamp(0.5, 2.5).toDouble();
        final double font = fit * scale;
        final bool reflow = scale > 1.001;
        final List<Widget> rows = reflow ? _reflowRows(context, items, width, font) : _printedRows(context, items, width, font, room);
        return SingleChildScrollView(
          controller: controller,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: sidePadding),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  ...rows,
                  SizedBox(height: _footerHeight, child: Center(child: MushafPagePill(number: page))),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// The printed lines, one row each, sharing the page height evenly.
  List<Widget> _printedRows(BuildContext context, List<List<_Item>?> items, double width, double font, double room) {
    final double lineH = (room / lines.length).clamp(font * _minLineRatio, font * 3.4).toDouble();
    final List<Widget> rows = <Widget>[];
    for (int li = 0; li < lines.length; li++) {
      final MushafLine line = lines[li];
      if (line.kind == MushafLineKind.text) {
        rows.add(SizedBox(height: lineH, child: _textLine(context, items[li]!, width, font, lineH, justifyAlways: false)));
      } else {
        rows.add(_specialRow(line, font, lineH));
      }
    }
    return rows;
  }

  /// Larger text: the words between two banners are poured again into lines of the screen width.
  List<Widget> _reflowRows(BuildContext context, List<List<_Item>?> items, double width, double font) {
    final double lineH = font * 1.95;
    final List<Widget> rows = <Widget>[];
    final List<_Item> block = <_Item>[];
    void flush() {
      if (block.isEmpty) {
        return;
      }
      final List<List<_Item>> wrapped = _wrap(block, width, font);
      for (int i = 0; i < wrapped.length; i++) {
        rows.add(SizedBox(height: lineH, child: _textLine(context, wrapped[i], width, font, lineH, justifyAlways: i < wrapped.length - 1)));
      }
      block.clear();
    }

    for (int li = 0; li < lines.length; li++) {
      final MushafLine line = lines[li];
      if (line.kind == MushafLineKind.text) {
        block.addAll(items[li]!);
      } else {
        flush();
        rows.add(_specialRow(line, font, font * 2.1));
      }
    }
    flush();
    return rows;
  }

  /// Greedy line breaking; an ayah-end medallion always stays on the line of the word before it.
  List<List<_Item>> _wrap(List<_Item> flat, double width, double font) {
    final double natural = _gapEm * font;
    final List<List<_Item>> out = <List<_Item>>[];
    List<_Item> cur = <_Item>[];
    double used = 0;
    int i = 0;
    while (i < flat.length) {
      int take = 1;
      double w = flat[i].em * font;
      if (!flat[i].marker && i + 1 < flat.length && flat[i + 1].marker) {
        w += natural + flat[i + 1].em * font;
        take = 2;
      }
      double add = cur.isEmpty ? w : natural + w;
      if (cur.isNotEmpty && used + add > width) {
        out.add(cur);
        cur = <_Item>[];
        used = 0;
        add = w;
      }
      for (int k = 0; k < take; k++) {
        cur.add(flat[i + k]);
      }
      used += add;
      i += take;
    }
    if (cur.isNotEmpty) {
      out.add(cur);
    }
    return out;
  }

  Widget _specialRow(MushafLine line, double font, double lineH) {
    switch (line.kind) {
      case MushafLineKind.surahHeader:
        return SizedBox(height: lineH, child: MushafSurahBanner(name: surahName(line.surahId!), height: lineH * 0.86));
      case MushafLineKind.basmala:
        return SizedBox(
          height: lineH,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(mushafBasmala, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: font * 1.1, height: 1.5, color: MushafPalette.ink)),
            ),
          ),
        );
      case MushafLineKind.text:
        return const SizedBox.shrink();
    }
  }

  Widget _textLine(BuildContext context, List<_Item> row, double width, double font, double lineH, {required bool justifyAlways}) {
    if (row.isEmpty) {
      return const SizedBox.shrink();
    }
    double sum = 0;
    for (final _Item it in row) {
      sum += it.em * font;
    }
    final double natural = _gapEm * font;
    // Printed lines are justified; only a short closing line (end of a surah) keeps its natural spacing and is centred.
    final bool justify = row.length > 1 && (justifyAlways || sum >= width * 0.6);
    final double gap = justify ? ((width - sum) / (row.length - 1)).clamp(natural * 0.5, double.infinity).toDouble() : natural;
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < row.length; i++) {
      final _Item it = row[i];
      if (i > 0) {
        children.add(SizedBox(width: gap));
      }
      final double w = it.em * font;
      children.add(SizedBox(
        width: w,
        height: lineH,
        child: Center(
          child: it.marker
              ? markerBuilder(context, it.ayahId, font * _markerEm)
              : FittedBox(fit: BoxFit.scaleDown, child: wordBuilder(context, it.ayahId, it.index, it.text, font)),
        ),
      ));
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(textDirection: TextDirection.rtl, mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// The green-and-gold surah title band printed where a surah begins.
class MushafSurahBanner extends StatelessWidget {
  const MushafSurahBanner({super.key, required this.name, required this.height});

  final String name;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        height: height,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: MushafPalette.greenDeep, borderRadius: BorderRadius.circular(10), border: Border.all(color: MushafPalette.gold, width: 1.6)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('سورة $name', style: TextStyle(fontFamily: 'Amiri', fontSize: height * 0.56, fontWeight: FontWeight.w700, color: MushafPalette.goldLight, height: 1.2)),
        ),
      ),
    );
  }
}

/// The ayah-end medallion. Width = [size] (1.5x for three-digit numbers), height = [size].
class MushafAyahMedallion extends StatelessWidget {
  const MushafAyahMedallion({super.key, required this.number, required this.size, this.current = false, this.done = false, this.marked = false, this.isEnd = false});

  final int number;
  final double size;
  final bool current;
  final bool done;
  final bool marked;

  /// The reader chose to stop at this ayah (small gold flag).
  final bool isEnd;

  @override
  Widget build(BuildContext context) {
    final bool wide = number > 99;
    final Widget disc = Container(
      width: wide ? size * 1.45 : size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: wide ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: wide ? BorderRadius.circular(size) : null,
        border: Border.all(color: current ? MushafPalette.current : MushafPalette.goldDark, width: current ? 2.2 : 1.3),
        color: done
            ? MushafPalette.correct.withValues(alpha: 0.16)
            : marked
                ? MushafPalette.correct.withValues(alpha: 0.3)
                : MushafPalette.white.withValues(alpha: 0.35),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(toArabicDigits(number), style: TextStyle(fontFamily: 'Tajawal', fontSize: size * 0.48, fontWeight: FontWeight.w800, color: done ? MushafPalette.correct : MushafPalette.ink, height: 1.1)),
        ),
      ),
    );
    if (!isEnd) {
      return disc;
    }
    return Stack(clipBehavior: Clip.none, children: <Widget>[disc, const Positioned(top: -7, right: -2, child: Icon(Icons.flag_rounded, size: 15, color: MushafPalette.goldDark))]);
  }
}

class MushafPagePill extends StatelessWidget {
  const MushafPagePill({super.key, required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 1),
      decoration: BoxDecoration(color: MushafPalette.paperTop, borderRadius: BorderRadius.circular(16), border: Border.all(color: MushafPalette.goldDark, width: 1.5)),
      child: Text(toArabicDigits(number), style: const TextStyle(fontFamily: 'Amiri', fontSize: 18, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
    );
  }
}
