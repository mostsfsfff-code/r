import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/data/mushaf_lines.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/data/qcf_glyphs.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';
import '../../core/data/madina_text.dart';

const String mushafBasmala = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

/// Words of an ayah (the app's own split), or null while they are not known yet.
typedef MushafWordsOf = List<String>? Function(int ayahId);

/// The widget of one word: it draws the printed glyph found in [MushafGlyphScope]; [text] is the word in letters.
typedef MushafWordBuilder = Widget Function(BuildContext context, int ayahId, int index, String text, double fontSize);

/// The ayah mark, [size] wide.
typedef MushafMarkerBuilder = Widget Function(BuildContext context, int ayahId, double size);

/// Gap between words of a re-poured (focus view) line; printed lines have none: the spacing is inside the glyphs.
const double _gapEm = 0.1;
const double _minFont = 12;
const double _maxFont = 34;
const double _maxFontWide = 40;

/// ONE font size for the whole mushaf: `width / _pageEm`. The QCF4 page fonts are drawn so that a full printed line is about 16 em
/// wide (90% of all lines are within 15.9 .. 16.4), so a line only needs a hair of horizontal fitting to meet both margins.
const double _pageEm = 16.4;

/// A printed line at least this wide is a full line (fitted to both margins); a narrower one is centred, as printed.
const double _fullLineEm = 14;

/// The printed page has 15 lines: the height limit uses 15 on every page (pages 1-2 have fewer lines) so the size cannot depend on the page.
const int _printedLines = 15;
const double _footerHeight = 34;

/// Tightest and widest line pitch (line height / font size).
const double _minLineRatio = 1.6;
const double _maxLineRatio = 1.95;

class _Item {
  const _Item.word(this.ayahId, this.index, this.text, this.glyph, this.family, this.em)
      : marker = false,
        quarter = false;

  /// The printed hizb mark, placed before the first word of the ayah [ayahId].
  const _Item.rub(this.ayahId, this.glyph, this.family, this.em)
      : marker = false,
        quarter = true,
        index = -1,
        text = '';

  const _Item.marker(this.ayahId, this.glyph, this.family, this.em)
      : marker = true,
        quarter = false,
        index = -1,
        text = '';

  final bool marker;
  final bool quarter;
  final int ayahId;
  final int index;
  final String text;
  final String glyph;
  final String family;
  final double em;
}

/// One printed page of the Madinah mushaf, drawn with the King Fahd Complex's own glyphs: the 15 lines are exactly the printed
/// lines, at ONE size on every page. The page depends ONLY on the box it is given, never on the reader's or the phone's text
/// size, so a line can never be broken differently from the book. Every word is its own widget, so the caller can colour and
/// tap words.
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
  /// printed page. [fontScale] applies to this view only (1.0 = fill).
  final bool focus;

  final int page;
  final List<MushafLine> lines;
  final String Function(int surahId) surahName;
  final MushafWordsOf wordsOf;
  final MushafWordBuilder wordBuilder;
  final MushafMarkerBuilder markerBuilder;
  final ScrollController? controller;
  final double sidePadding;

  /// The reader's text size in the focus view (see [ReaderPrefs]). The printed page ignores it.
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
      final AyahGlyphs? g = MushafGlyphs.of(seg.ayahId);
      if (words == null || g == null) {
        continue;
      }
      if (seg.from == 0 && g.quarter.isNotEmpty) {
        items.add(_Item.rub(seg.ayahId, g.quarter, g.family, g.quarterWidth));
      }
      for (int i = seg.from; i < seg.to && i < words.length && i < g.words.length; i++) {
        items.add(_Item.word(seg.ayahId, i, words[i], g.words[i], g.family, g.widths[i]));
      }
      if (seg.to >= g.words.length) {
        items.add(_Item.marker(seg.ayahId, g.mark, g.family, g.markWidth));
      }
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    // The phone's font size and bold-text settings must not reshape a printed page.
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling, boldText: false),
      // Its own layer: while the pages slide past, the page is moved as a picture and is not painted again.
      child: RepaintBoundary(child: LayoutBuilder(builder: _page)),
    );
  }

  Widget _page(BuildContext context, BoxConstraints box) {
    if (!MushafGlyphs.ready) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('خطوط المصحف غير مثبّتة. ثبّت النسخة الكاملة FULL مرة واحدة فوق التطبيق دون حذفه.',
              textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, color: MushafPalette.ink)),
        ),
      );
    }
    final double width = box.maxWidth - sidePadding * 2;
    final double height = box.maxHeight.isFinite ? box.maxHeight : 640;
    final List<List<_Item>?> items = <List<_Item>?>[
      for (final MushafLine l in lines) l.kind == MushafLineKind.text ? _itemsOf(l) : null,
    ];
    final List<Widget> rows;
    if (focus) {
      final List<_Item> flat = <_Item>[
        for (final List<_Item>? row in items)
          if (row != null) ...row,
      ];
      final double base = _focusFont(flat, width, height);
      final double f = (base * fontScale.clamp(0.5, 2.5)).clamp(14.0, 72.0).toDouble();
      rows = _reflowRows(context, flat, width, f);
    } else {
      // The same size on every page: it depends ONLY on the box (width, and height when the screen is too short for 15 lines).
      final double room = height - _footerHeight - 6;
      final double byWidth = (width - 1) / _pageEm;
      final double byHeight = room / (_printedLines * _minLineRatio);
      // A wide, short screen (phone on its side) keeps the page's shape and scrolls; it is never squeezed into the height.
      final bool wide = box.maxWidth > height;
      final double font = wide
          ? byWidth.clamp(_minFont, _maxFontWide).toDouble()
          : (byWidth < byHeight ? byWidth : byHeight).clamp(_minFont, _maxFont).toDouble();
      // A line is never wider than the font draws it, so the letters are never stretched.
      final double lineWidth = width < font * _pageEm + 1 ? width : font * _pageEm + 1;
      rows = <Widget>[
        ..._printedRows(context, items, lineWidth, font, wide ? double.infinity : room),
        SizedBox(height: _footerHeight, child: Center(child: MushafPagePill(number: page))),
      ];
    }
    return SingleChildScrollView(
      controller: controller,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: sidePadding),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: rows),
        ),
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
        rows.add(SizedBox(height: lineH, child: _textLine(context, items[li]!, width, font, lineH, printed: true)));
      } else {
        rows.add(_specialRow(line, font, lineH));
      }
    }
    return rows;
  }

  /// A word with what is glued to it on its line: the hizb mark in front, the ayah mark behind.
  List<List<_Item>> _units(List<_Item> flat) {
    final List<List<_Item>> units = <List<_Item>>[];
    int i = 0;
    while (i < flat.length) {
      int take = 1;
      if (flat[i].quarter && i + 1 < flat.length) {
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

  static bool _isWord(_Item it) => !it.marker && !it.quarter;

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

  /// The focus view: the passage poured into balanced lines.
  List<Widget> _reflowRows(BuildContext context, List<_Item> flat, double width, double font) {
    final double lineH = font * 1.95;
    return <Widget>[
      for (final List<_Item> row in _wrapBalanced(flat, width, font)) SizedBox(height: lineH, child: _textLine(context, row, width, font, lineH, printed: false)),
    ];
  }

  String _fontFamily(int font) {
    MushafGlyphs.useFont(font);
    return MushafGlyphs.family(font);
  }

  Widget _specialRow(MushafLine line, double font, double lineH) {
    switch (line.kind) {
      case MushafLineKind.surahHeader:
        return SizedBox(height: lineH, child: Center(child: MushafSurahBanner(name: surahName(line.surahId!), height: lineH * 0.98)));
      case MushafLineKind.basmala:
        return SizedBox(
          height: lineH,
          child: Center(
            child: Semantics(
              label: MadinaText.basmala,
              excludeSemantics: true,
              child: OverflowBox(
                minWidth: 0,
                minHeight: 0,
                maxHeight: double.infinity,
                maxWidth: double.infinity,
                child: MushafGlyphScope(
                  glyph: line.glyph,
                  family: _fontFamily(line.font),
                  fontSize: font,
                  width: MushafGlyphs.em(line.units) * font,
                  child: MushafWordText(color: MushafPalette.ink),
                ),
              ),
            ),
          ),
        );
      case MushafLineKind.text:
        return const SizedBox.shrink();
    }
  }

  /// The printed hizb mark with a spoken label.
  Widget _rubMark(_Item it) {
    final int quarter = quarterAt?.call(it.ayahId) ?? 0;
    final Widget mark = MushafWordText(color: MushafPalette.goldDark);
    if (quarter == 0) {
      return mark;
    }
    final int hizb = MushafPages.hizbOfQuarter(quarter);
    final int part = MushafPages.partOfQuarter(quarter);
    final bool juz = MushafPages.opensJuz(quarter);
    final String label = part == 0
        ? 'بداية الحزب ${toArabicDigits(hizb)}${juz ? ' وبداية الجزء ${toArabicDigits((quarter - 1) ~/ 8 + 1)}' : ''}'
        : (part == 1 ? 'ربع الحزب ${toArabicDigits(hizb)}' : (part == 2 ? 'نصف الحزب ${toArabicDigits(hizb)}' : 'ثلاثة أرباع الحزب ${toArabicDigits(hizb)}'));
    return Semantics(label: label, excludeSemantics: true, child: mark);
  }

  Widget _textLine(BuildContext context, List<_Item> row, double width, double font, double lineH, {required bool printed}) {
    if (row.isEmpty) {
      return const SizedBox.shrink();
    }
    double em = 0;
    for (final _Item it in row) {
      em += it.em;
    }
    final double gap = printed ? 0 : _gapEm * font;
    final double used = em * font + (row.length - 1) * gap;
    // Pages 1 and 2 are centred in the printed mushaf, and so is the short closing line of a surah.
    final bool full = printed && page > 2 && em >= _fullLineEm;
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
          // The glyph keeps its printed size: tashkeel may reach past the line box, as on paper.
          child: OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxHeight: double.infinity,
            maxWidth: double.infinity,
            child: MushafGlyphScope(
              glyph: it.glyph,
              family: it.family,
              fontSize: font,
              width: it.em * font,
              child: Builder(
                builder: (BuildContext context) => it.marker
                    ? markerBuilder(context, it.ayahId, it.em * font)
                    : (it.quarter ? _rubMark(it) : wordBuilder(context, it.ayahId, it.index, it.text, font)),
              ),
            ),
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
    if (full) {
      // Both margins: a horizontal fit of a few percent at most.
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

/// The printed ayah mark of the page font; [size] is its width. [current] is the ayah being recited (a soft ring breathes
/// around it), [done] a finished ayah (green), [marked] a search result / chosen ayah.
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
    final MushafGlyphScope scope = MushafGlyphScope.maybeOf(context)!;
    final Color ink = widget.done
        ? MushafPalette.correct
        : (widget.current ? MushafPalette.current : MushafPalette.ayahMark);
    // [halo] is the breathing ring of the ayah being recited.
    Widget rosette(double halo) => DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.marked
                ? MushafPalette.gold.withValues(alpha: 0.45)
                : MushafPalette.current.withValues(alpha: halo <= 0 ? 0 : 0.14 + 0.16 * (1 - (halo % 1))),
          ),
          child: Semantics(label: 'آية ${toArabicDigits(widget.number)}', excludeSemantics: true, child: scope.text(ink)),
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
