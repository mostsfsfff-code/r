import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/data/mushaf_lines.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/dark_mode.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';
import '../../core/data/madina_text.dart';

const String mushafBasmala = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

/// Words of an ayah (the app's own split), or null while they are not known yet.
typedef MushafWordsOf = List<String>? Function(int ayahId);

/// The widget of one word. It is drawn inside a box of exactly the word's measured width, so it must not size itself.
typedef MushafWordBuilder = Widget Function(BuildContext context, int ayahId, int index, String text, double fontSize);

/// The ayah-end medallion, [size] x [size] (1.5x wider for three-digit numbers).
typedef MushafMarkerBuilder = Widget Function(BuildContext context, int ayahId, double size);

const double _gapEm = 0.16;

/// The smallest gap between two words of a PRINTED line (the printed mushaf sets them close).
const double _printedGapEm = 0.06;
/// A justified printed line with wide gaps is widened horizontally (the printed mushaf stretches letters, not spaces), up to [_maxStretchX].
const double _printedEvenGapEm = 0.22;
const double _maxStretchX = 1.15;
const double _markerEm = 1.1;
const double _markerEmWide = 1.6;

/// Width (in em) of the rub' al-hizb mark printed before the first word of a quarter's first ayah.
const double _rubEm = 1.5;
const double _minFont = 12;
const double _maxFont = 30;

/// ONE font size for the whole mushaf: `width / _pageEm` on EVERY page. A printed line is NEVER broken differently from the Madinah mushaf: a line
/// wider than the page is condensed horizontally (same height), a narrower one is justified. 18 em keeps about 95% of the printed lines uncondensed
/// (tools/mushaf_line_widths.py measures it).
const double _pageEm = 18.0;

/// The printed page has 15 lines: the height limit uses 15 on every page (pages 1-2 have fewer lines) so the size cannot depend on the page.
const int _printedLines = 15;
const double _footerHeight = 34;

/// Tightest line pitch (line height / font size) that keeps the tashkeel of neighbouring lines apart.
const double _minLineRatio = 1.6;

/// Widest line pitch: the lines stay close together as one block, centred on a tall screen with the spare space above and below.
const double _maxLineRatio = 2.05;

final Map<String, double> _emCache = <String, double>{};

/// Width of [text] in the Madinah-mushaf font (UthmanicHafs) at font size 1 (text width is linear in font size).
double _wordEm(String text) {
  final double? hit = _emCache[text];
  if (hit != null) {
    return hit;
  }
  final TextPainter tp = TextPainter(
    text: TextSpan(text: text, style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 100)),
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

/// Measures [text] ahead of time (fills the cache the page layout reads), so the first layout of a page is quick.
double measureMushafWord(String text) => _wordEm(text);

double _markerWidthEm(int ayahNumber) => ayahNumber > 99 ? _markerEmWide : _markerEm;

class _Item {
  const _Item.word(this.ayahId, this.index, this.text, this.em)
      : marker = false,
        quarter = 0;

  /// The rub' al-hizb mark of quarter [quarter] (1..240), placed before the first word of the ayah [ayahId].
  const _Item.rub(this.ayahId, this.quarter)
      : marker = false,
        index = -1,
        text = '',
        em = _rubEm;

  _Item.marker(this.ayahId)
      : marker = true,
        quarter = 0,
        index = -1,
        text = '',
        em = _markerWidthEm(ayahId % 1000);

  final bool marker;

  /// > 0 for a rub' al-hizb mark (the quarter number), 0 for words and ayah-end medallions.
  final int quarter;
  final int ayahId;
  final int index;
  final String text;
  final double em;
}

/// One printed page of the Madinah mushaf, laid out like the book: the 15 lines are exactly the printed lines, each line is
/// justified to the full width of the page (the words are spread evenly; short closing lines stay centred), the font size
/// is the SAME on every page (`width / _pageEm`, also capped by the height of 15 lines), and the lines share the page height evenly.
/// The result depends ONLY on the box it is given and on [fontScale], so the reading page and the recitation page,
/// given the same box, lay the page out identically.
/// [fontScale] <= 1 keeps the printed lines at a smaller size; above 1 the words are re-flowed into more lines at the
/// larger size (the page then scrolls). Every word is its own widget, so the caller can colour and tap words.
/// A long press anywhere on an ayah (on its words AND on the gaps between them) reports that ayah through
/// [onAyahLongPress]; the ayah in [highlightAyahId] is shaded as ONE continuous band from its first word to its end
/// medallion, through every line it spans.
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
    this.highlightAyahId,
    this.highlightColor,
    this.onAyahLongPress,
    this.focus = false,
    this.quarterAt,
  });

  /// The quarter (1..240) that begins at an ayah id, or null: the page then prints the ornate rub' al-hizb mark before that
  /// ayah's first word, as the Madinah mushaf does (it closes the previous quarter and opens the next).
  final int? Function(int ayahId)? quarterAt;

  /// "Focus" view (guided memorization): [lines] hold ONLY the chosen ayat (one entry per ayah); they are poured into lines of the
  /// screen width at the LARGEST size that fills the box (the page then scrolls only if the passage is too long), instead of the
  /// printed page. [fontScale] is then relative to that fill size (1.0 = fill).
  final bool focus;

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

  /// Ayah id (surah * 1000 + ayah) shaded as one continuous band, and the colour of the band.
  final int? highlightAyahId;
  final Color? highlightColor;

  /// A long press on an ayah of this page.
  final ValueChanged<int>? onAyahLongPress;

  List<_Item> _itemsOf(MushafLine line) {
    final List<_Item> items = <_Item>[];
    for (final MushafSegment seg in line.segments) {
      final List<String>? words = wordsOf(seg.ayahId);
      if (words == null) {
        continue;
      }
      if (seg.from == 0) {
        final int? q = quarterAt?.call(seg.ayahId);
        if (q != null) {
          items.add(_Item.rub(seg.ayahId, q));
        }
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
    // Its own layer: while the pages slide past, the page is moved as a picture and is not painted again.
    return RepaintBoundary(
      child: LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = box.maxWidth - sidePadding * 2;
        final double height = box.maxHeight.isFinite ? box.maxHeight : 640;
        final List<List<_Item>?> items = <List<_Item>?>[
          for (final MushafLine l in lines) l.kind == MushafLineKind.text ? _itemsOf(l) : null,
        ];
        if (focus) {
          final List<_Item> flat = <_Item>[
            for (final List<_Item>? row in items)
              if (row != null) ...row,
          ];
          final double base = _focusFont(flat, width, height);
          final double f = (base * fontScale.clamp(0.5, 2.5)).clamp(14.0, 72.0).toDouble();
          return SingleChildScrollView(
            controller: controller,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: sidePadding),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: _reflowRows(context, items, width, f, balanced: true)),
              ),
            ),
          );
        }
        // The same size on every page: it depends ONLY on the box (width, and height when the screen is too short for 15 lines), never on the words.
        final double room = height - _footerHeight - 6;
        final double byWidth = (width - 1) / _pageEm;
        final double byHeight = room / (_printedLines * _minLineRatio);
        final double fit = (byWidth < byHeight ? byWidth : byHeight).clamp(_minFont, _maxFont).toDouble();
        final double scale = fontScale.clamp(0.5, 2.5).toDouble();
        final double font = fit * scale;
        // At the default size (or smaller) the lines are ALWAYS the printed ones; only a larger text size pours the words again.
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
      ),
    );
  }

  /// The printed lines, one row each, sharing the page height evenly.
  List<Widget> _printedRows(BuildContext context, List<List<_Item>?> items, double width, double font, double room) {
    final double lineH = (room / lines.length).clamp(font * _minLineRatio, font * _maxLineRatio).toDouble();
    final List<Widget> rows = <Widget>[];
    for (int li = 0; li < lines.length; li++) {
      final MushafLine line = lines[li];
      if (line.kind == MushafLineKind.text) {
        rows.add(SizedBox(height: lineH, child: _textLine(context, items[li]!, width, font, lineH, justifyAlways: false, printed: true)));
      } else {
        rows.add(_specialRow(line, font, lineH));
      }
    }
    return rows;
  }

  /// Larger text: the words between two banners are poured again into lines of the screen width.
  /// A word with what is glued to it on its line: the rub' al-hizb mark in front, the ayah medallion behind.
  List<List<_Item>> _units(List<_Item> flat) {
    final List<List<_Item>> units = <List<_Item>>[];
    int i = 0;
    while (i < flat.length) {
      int take = 1;
      if (flat[i].quarter > 0 && i + 1 < flat.length) {
        take = 2;
      }
      if (!flat[i + take - 1].marker && i + take < flat.length && flat[i + take].marker) {
        take++;
      }
      units.add(flat.sublist(i, i + take));
      i += take;
    }
    return units;
  }

  static bool _isWord(_Item it) => !it.marker && it.quarter == 0;

  /// Breaks a passage into lines with the LEAST raggedness (every line about as full as the others) instead of filling each line
  /// greedily: no line with a lone word, no short line hanging under a long one. A lone word is allowed only when nothing else fits.
  /// The last line may be short, as in print.
  List<List<_Item>> _wrapBalanced(List<_Item> flat, double width, double font) {
    final List<List<_Item>> units = _units(flat);
    final int n = units.length;
    if (n == 0) {
      return <List<_Item>>[];
    }
    final double natural = _gapEm * font;
    final List<double> uw = <double>[
      for (final List<_Item> u in units) u.fold<double>(0, (double a, _Item it) => a + it.em * font) + (u.length - 1) * natural,
    ];
    final List<double> best = List<double>.filled(n + 1, double.infinity);
    final List<int> from = List<int>.filled(n + 1, 0);
    best[0] = 0;
    for (int j = 1; j <= n; j++) {
      double used = 0;
      for (int i = j - 1; i >= 0; i--) {
        used += uw[i] + (i < j - 1 ? natural : 0);
        if (used > width && i < j - 1) {
          break; // a longer line cannot fit (one wide unit alone is allowed: its row is scaled down)
        }
        final bool last = j == n;
        final double slack = used > width ? 0 : (width - used) / width;
        double cost = last ? 0 : slack * slack;
        if (j - i == 1 && n > 1) {
          cost += last ? 0.35 : 1.2; // a lone word on a line
        }
        if (best[i] + cost < best[j]) {
          best[j] = best[i] + cost;
          from[j] = i;
        }
      }
    }
    final List<List<_Item>> out = <List<_Item>>[];
    int j = n;
    while (j > 0) {
      final int i = from[j];
      out.add(<_Item>[for (int k = i; k < j; k++) ...units[k]]);
      j = i;
    }
    return out.reversed.toList();
  }

  /// The size of the text of a focused passage (before the reader's +/-): the LARGEST one, at most 40, at which the passage fits the box
  /// AND reads well: no line with a lone word (unless the passage is three words or fewer). A two-ayah passage of a few short words no
  /// longer becomes one giant word per line.
  double _focusFont(List<_Item> flat, double width, double height) {
    final int words = flat.where(_isWord).length;
    double fits = 16;
    bool haveFits = false;
    for (double f = 40; f >= 16; f -= 1) {
      final List<List<_Item>> ls = _wrapBalanced(flat, width, f);
      if (ls.length * f * 1.95 > height) {
        continue;
      }
      if (!haveFits) {
        fits = f;
        haveFits = true;
      }
      final bool lone = words > 3 && ls.any((List<_Item> l) => l.where(_isWord).length < 2);
      if (!lone) {
        return f;
      }
    }
    return haveFits ? fits : 16;
  }

  List<Widget> _reflowRows(BuildContext context, List<List<_Item>?> items, double width, double font, {bool balanced = false}) {
    final double lineH = font * 1.95;
    final List<Widget> rows = <Widget>[];
    final List<_Item> block = <_Item>[];
    void flush() {
      if (block.isEmpty) {
        return;
      }
      final List<List<_Item>> wrapped = balanced ? _wrapBalanced(block, width, font) : _wrap(block, width, font);
      for (int i = 0; i < wrapped.length; i++) {
        rows.add(SizedBox(height: lineH, child: _textLine(context, wrapped[i], width, font, lineH, justifyAlways: i < wrapped.length - 1, maxStretch: balanced ? 1.9 : null)));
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
      // the rub' al-hizb mark never ends a line: it travels with the word it opens
      if (flat[i].quarter > 0 && i + 1 < flat.length) {
        w += natural + flat[i + 1].em * font;
        take = 2;
      }
      if (!flat[i + take - 1].marker && i + take < flat.length && flat[i + take].marker) {
        w += natural + flat[i + take].em * font;
        take++;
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
        return SizedBox(height: lineH, child: Center(child: MushafSurahBanner(name: surahName(line.surahId!), height: lineH * 0.98)));
      case MushafLineKind.basmala:
        return SizedBox(
          height: lineH,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(MadinaText.basmala, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: font * 1.1, height: 1.5, color: MushafPalette.ink)),
            ),
          ),
        );
      case MushafLineKind.text:
        return const SizedBox.shrink();
    }
  }

  /// The rub' al-hizb mark with a spoken label: the hizb number inside it when the quarter opens a hizb.
  Widget _rubMark(int quarter, double size) {
    final int hizb = MushafPages.hizbOfQuarter(quarter);
    final int part = MushafPages.partOfQuarter(quarter);
    final bool juz = MushafPages.opensJuz(quarter);
    final String label = part == 0
        ? 'بداية الحزب ${toArabicDigits(hizb)}${juz ? ' وبداية الجزء ${toArabicDigits((quarter - 1) ~/ 8 + 1)}' : ''}'
        : (part == 1 ? 'ربع الحزب ${toArabicDigits(hizb)}' : (part == 2 ? 'نصف الحزب ${toArabicDigits(hizb)}' : 'ثلاثة أرباع الحزب ${toArabicDigits(hizb)}'));
    return Semantics(label: label, child: RubElHizbMark(size: size, hizb: part == 0 ? toArabicDigits(hizb) : null, opensJuz: juz));
  }

  Widget _textLine(BuildContext context, List<_Item> row, double width, double font, double lineH, {required bool justifyAlways, double? maxStretch, bool printed = false}) {
    if (row.isEmpty) {
      return const SizedBox.shrink();
    }
    double sum = 0;
    for (final _Item it in row) {
      sum += it.em * font;
    }
    final double natural = (printed ? _printedGapEm : _gapEm) * font;
    // Printed lines are justified; only a short closing line (end of a surah) keeps its natural spacing and is centred.
    // Pages 1 and 2 are centred in the printed mushaf.
    final bool justify = row.length > 1 && (justifyAlways || (sum >= width * 0.6 && !(printed && page <= 2)));
    double gap = justify ? ((width - sum) / (row.length - 1)).clamp(printed ? natural : natural * 0.5, double.infinity).toDouble() : natural;
    if (maxStretch != null && gap > natural * maxStretch) {
      gap = natural * maxStretch; // a short line is centred with decent gaps, not stretched across the page
    }
    double stretch = 1;
    if (printed && justify) {
      stretch = (width / (sum + (row.length - 1) * _printedEvenGapEm * font)).clamp(1.0, _maxStretchX).toDouble();
      if (stretch > 1) {
        gap = (width / stretch - sum) / (row.length - 1);
      }
    }
    final List<Widget> children = <Widget>[];
    final double radius = math.min(lineH * 0.3, 16).toDouble();
    int i = 0;
    while (i < row.length) {
      // A run = the consecutive words (and the medallion) of ONE ayah on this line. The gaps between them belong to the
      // run, so the shading and the long press are continuous across it.
      int j = i;
      while (j + 1 < row.length && row[j + 1].ayahId == row[i].ayahId) {
        j++;
      }
      if (i > 0) {
        children.add(SizedBox(width: gap));
      }
      final List<Widget> cells = <Widget>[];
      bool startsAyah = false;
      for (int k = i; k <= j; k++) {
        final _Item it = row[k];
        if (k > i) {
          cells.add(SizedBox(width: gap));
        }
        if (!it.marker && it.index == 0) {
          startsAyah = true;
        }
        cells.add(SizedBox(
          width: it.em * font,
          height: lineH,
          child: Center(
            child: it.marker
                ? markerBuilder(context, it.ayahId, font * _markerEm)
                : (it.quarter > 0 ? _rubMark(it.quarter, font * _rubEm * 0.95) : FittedBox(fit: BoxFit.scaleDown, child: wordBuilder(context, it.ayahId, it.index, it.text, font))),
          ),
        ));
      }
      final int ayahId = row[i].ayahId;
      children.add(_AyahRun(
        highlighted: highlightAyahId == ayahId,
        color: highlightColor ?? MushafPalette.gold.withValues(alpha: 0.34),
        roundStart: startsAyah,
        roundEnd: row[j].marker,
        radius: radius,
        onLongPress: onAyahLongPress == null ? null : () => onAyahLongPress!(ayahId),
        child: Row(textDirection: TextDirection.rtl, mainAxisSize: MainAxisSize.min, children: cells),
      ));
      i = j + 1;
    }
    final Widget line = Row(textDirection: TextDirection.rtl, mainAxisSize: MainAxisSize.min, children: children);
    final double used = sum + (row.length - 1) * gap;
    if (printed && (used > width + 0.01 || stretch > 1)) {
      // Condense or widen horizontally only: the letters keep their height and the line keeps its words.
      return SizedBox(width: width, height: lineH, child: FittedBox(fit: BoxFit.fill, child: SizedBox(width: used + 0.01, height: lineH, child: line)));
    }
    return FittedBox(fit: BoxFit.scaleDown, child: line);
  }
}

/// One ayah's stretch of a line. It shades itself (a continuous band, rounded only where the ayah really begins and
/// really ends) when [highlighted], and reports a long press anywhere on it, gaps included.
class _AyahRun extends StatelessWidget {
  const _AyahRun({
    required this.highlighted,
    required this.color,
    required this.roundStart,
    required this.roundEnd,
    required this.radius,
    required this.onLongPress,
    required this.child,
  });

  final bool highlighted;
  final Color color;
  final bool roundStart;
  final bool roundEnd;
  final double radius;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Radius r = Radius.circular(radius);
    // The line runs right to left: its start is the RIGHT edge.
    final BorderRadius corners = BorderRadius.only(
      topRight: roundStart ? r : Radius.zero,
      bottomRight: roundStart ? r : Radius.zero,
      topLeft: roundEnd ? r : Radius.zero,
      bottomLeft: roundEnd ? r : Radius.zero,
    );
    final Widget band = AnimatedContainer(
      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(color: highlighted ? color : color.withValues(alpha: 0), borderRadius: corners),
      child: child,
    );
    if (onLongPress == null) {
      return band;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () {
        HapticFeedback.mediumImpact();
        onLongPress!();
      },
      child: band,
    );
  }
}

/// The illuminated surah title band printed where a surah begins.
class MushafSurahBanner extends StatelessWidget {
  const MushafSurahBanner({super.key, required this.name, required this.height});

  final String name;
  final double height;

  @override
  Widget build(BuildContext context) => SurahTitleBand(name: name, height: height);
}

/// The ayah-end medallion: a gold-leaf rosette with the number on a cream disc. Width = [size] (1.45x for three-digit
/// numbers), height = [size]. [current] is the ayah being recited (a soft ring breathes around it), [done] a finished
/// ayah (green disc), [marked] a search result / chosen ayah.
class MushafAyahMedallion extends StatefulWidget {
  const MushafAyahMedallion({super.key, required this.number, required this.size, this.current = false, this.done = false, this.marked = false, this.isEnd = false});

  final int number;
  final double size;
  final bool current;
  final bool done;
  final bool marked;

  /// The reader chose to stop at this ayah (small gold flag).
  final bool isEnd;

  @override
  State<MushafAyahMedallion> createState() => _MushafAyahMedallionState();
}

class _MushafAyahMedallionState extends State<MushafAyahMedallion> with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MushafAyahMedallion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool run = widget.current && !reduceMotion(context);
    if (run && !_breath.isAnimating) {
      _breath.repeat();
    } else if (!run && _breath.isAnimating) {
      _breath.stop();
      _breath.value = 0;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = widget.number > 99;
    Color disc = MushafPalette.paperTop;
    Color? ink; // null: the rosette picks what reads on its disc (day and night)
    if (widget.done) {
      disc = MushafPalette.correct;
      ink = MushafPalette.white;
    } else if (widget.marked) {
      disc = MushafPalette.goldFoilHi;
      ink = MushafPalette.greenDeep;
    } else if (widget.current) {
      disc = MushafPalette.paperBottom;
    }
    Widget rosette(double halo) => AyahRosette(
          label: toArabicDigits(widget.number),
          height: widget.size,
          wide: wide,
          disc: disc,
          numberColor: ink,
          haloColor: MushafPalette.current,
          halo: halo,
          plain: AppDarkMode.isDark && !widget.done && !widget.marked,
        );
    final Widget core = widget.current && !reduceMotion(context)
        ? AnimatedBuilder(animation: _breath, builder: (BuildContext context, Widget? _) => rosette(0.02 + _breath.value))
        : rosette(widget.current ? 0.3 : 0);
    // A short "settle" each time the state of the ayah changes (current, finished, chosen).
    final Widget settled = AnimatedScale(
      scale: widget.current ? 1.1 : 1.0,
      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 360),
      curve: Curves.easeOutBack,
      child: core,
    );
    if (!widget.isEnd) {
      return settled;
    }
    return Stack(clipBehavior: Clip.none, children: <Widget>[settled, Positioned(top: -7, right: -2, child: Icon(Icons.flag_rounded, size: 15, color: MushafPalette.goldDark))]);
  }
}

/// The footer of a printed page: the page number in an illuminated cartouche.
class MushafPagePill extends StatelessWidget {
  const MushafPagePill({super.key, required this.number});

  final int number;

  @override
  Widget build(BuildContext context) => PageCartouche(label: toArabicDigits(number));
}
