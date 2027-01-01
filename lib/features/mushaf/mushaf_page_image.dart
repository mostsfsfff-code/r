import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../core/data/mushaf_lines.dart';
import '../../core/data/qcf_glyphs.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_palette.dart';

/// A reading page painted ONCE into a picture, before the reader gets to it. Swiping then only moves a finished image:
/// nothing is built, laid out or rasterised while the finger is down.
class _Page {
  _Page(this.image, this.height, this.marks);

  final ui.Image image;
  final double height;
  final List<(Rect, int)> marks; // where each ayah lies, for the long press
}

class MushafPageImages {
  MushafPageImages._();

  static const int _keep = 9;
  static final LinkedHashMap<String, Future<_Page>> _cache = LinkedHashMap<String, Future<_Page>>();
  static Future<void> _queue = Future<void>.value();

  static String _key(int page, Size box, double dpr, int? mark) => '$page|$box|$dpr|${MushafPalette.paperTop.toARGB32()}|$mark';

  static Future<_Page> _get(int page, List<MushafLine> lines, Size box, double dpr, int? mark, Color? markColor, String Function(int) name) {
    final String key = _key(page, box, dpr, mark);
    final Future<_Page> made = _cache.remove(key) ?? _paint(page, lines, box, dpr, mark, markColor, name);
    _cache[key] = made; // newest last
    while (_cache.length > _keep) {
      // not disposed here: a RawImage may still hold it; the engine frees it with the last reference
      _cache.remove(_cache.keys.first);
    }
    return made;
  }

  /// Paints the neighbours one at a time, nearest first, and only while the pager is at rest.
  static void warm(int page, MushafLines lines, Size box, double dpr, String Function(int) name, ScrollController pager) {
    for (final int p in <int>[page + 1, page - 1, page + 2, page - 2, page + 3]) {
      if (p < 1 || p > 604) {
        continue;
      }
      _queue = _queue.then((_) async {
        while (pager.hasClients && pager.position.isScrollingNotifier.value) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        await _get(p, lines.page(p), box, dpr, null, null, name);
      }).catchError((Object e) {});
    }
  }

  static Future<_Page> _paint(int page, List<MushafLine> lines, Size box, double dpr, int? mark, Color? markColor, String Function(int) name) async {
    await Future.wait(<Future<void>>[
      for (final MushafLine l in lines) ...<Future<void>>[
        if (l.kind == MushafLineKind.basmala) MushafGlyphs.fontReady(l.font),
        for (final MushafSegment s in l.segments) MushafGlyphs.fontReady(MushafGlyphs.fontOf(s.ayahId)!),
      ],
    ]);
    // The same geometry as MushafPageLayout.
    final double width = box.width - 12;
    final double room = box.height - 40;
    final bool wide = box.width > box.height;
    final double byWidth = (width - 1) / 16.4;
    final double font = wide ? byWidth.clamp(12, 40).toDouble() : math.min(byWidth, room / (15 * 1.6)).clamp(12, 34).toDouble();
    final double lineWidth = math.min(width, font * 16.4 + 1);
    final double lineH = wide ? font * 1.95 : (room / lines.length).clamp(font * 1.6, font * 1.95).toDouble();
    final double total = lineH * lines.length + 34;
    final double height = math.max(box.height, total);
    final double left = (box.width - lineWidth) / 2;

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder)..scale(dpr);
    final List<(Rect, int)> marks = <(Rect, int)>[];

    void text(String s, String family, double size, Color color, Offset centre) {
      final TextPainter t = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: family, fontSize: size, height: 1.0, color: color)),
        textDirection: TextDirection.rtl,
      )..layout();
      t.paint(canvas, centre - Offset(t.width / 2, t.height / 2));
      t.dispose();
    }

    // One glyph, its left edge at [x], on the printed baseline of the line centred at [cy].
    void glyph(String s, String family, Color color, double x, double cy) {
      final TextPainter t = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: family, fontSize: font, color: color)),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, Offset(x, cy + 0.345 * font - t.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
      t.dispose();
    }

    double y = (height - total) / 2;
    for (final MushafLine line in lines) {
      final double cy = y + lineH / 2;
      if (line.kind == MushafLineKind.surahHeader) {
        final RRect band = RRect.fromRectAndRadius(Rect.fromLTWH(left, cy - lineH * 0.45, lineWidth, lineH * 0.9), Radius.circular(lineH * 0.3));
        final Paint gold = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = MushafPalette.goldDark;
        canvas.drawRRect(band, gold);
        canvas.drawRRect(band.deflate(3), gold..strokeWidth = 0.6);
        text('سورة ${name(line.surahId!)}', 'Amiri', font, MushafPalette.heading, Offset(box.width / 2, cy));
      } else if (line.kind == MushafLineKind.basmala) {
        glyph(line.glyph, MushafGlyphs.family(line.font), MushafPalette.ink, (box.width - MushafGlyphs.em(line.units) * font) / 2, cy);
      } else {
        // (glyph, family, width in em, colour, ayah), right to left
        final List<(String, String, double, Color, int)> row = <(String, String, double, Color, int)>[];
        for (final MushafSegment seg in line.segments) {
          final AyahGlyphs? g = MushafGlyphs.of(seg.ayahId);
          if (g == null) {
            continue;
          }
          if (seg.from == 0 && g.quarter.isNotEmpty) {
            row.add((g.quarter, g.family, g.quarterWidth, MushafPalette.goldDark, seg.ayahId));
          }
          for (int i = seg.from; i < seg.to && i < g.words.length; i++) {
            row.add((g.words[i], g.family, g.widths[i], MushafPalette.ink, seg.ayahId));
          }
          if (seg.to >= g.words.length) {
            row.add((g.mark, g.family, g.markWidth, MushafPalette.ayahMark, seg.ayahId));
          }
        }
        final double em = row.fold(0, (double a, (String, String, double, Color, int) it) => a + it.$3);
        final double natural = em * font;
        final bool full = page > 2 && em >= 14;
        final double k = full ? lineWidth / natural : math.min(1.0, lineWidth / natural);
        final double right = (box.width + natural * k) / 2;
        double x = right;
        for (final (String, String, double, Color, int) it in row) {
          final double w = it.$3 * font * k;
          final Rect r = Rect.fromLTWH(x - w, y, w, lineH);
          marks.add((r, it.$5));
          if (it.$5 == mark) {
            canvas.drawRect(r, Paint()..color = markColor ?? MushafPalette.gold.withValues(alpha: 0.30));
          }
          x -= w;
        }
        canvas.save();
        canvas.translate(right, 0);
        canvas.scale(k, 1);
        double at = 0;
        for (final (String, String, double, Color, int) it in row) {
          at -= it.$3 * font;
          glyph(it.$1, it.$2, it.$4, at, cy);
        }
        canvas.restore();
      }
      y += lineH;
    }
    text(toArabicDigits(page), 'Amiri', 17, MushafPalette.heading, Offset(box.width / 2, y + 17));

    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage((box.width * dpr).ceil(), (height * dpr).ceil());
    picture.dispose();
    return _Page(image, height, marks);
  }
}

class MushafPageImage extends StatefulWidget {
  const MushafPageImage({
    super.key,
    required this.page,
    required this.lines,
    required this.surahName,
    required this.pager,
    required this.onAyahLongPress,
    this.markId,
    this.markColor,
  });

  final int page;
  final MushafLines lines;
  final String Function(int) surahName;
  final ScrollController pager;
  final ValueChanged<int> onAyahLongPress;
  final int? markId;
  final Color? markColor;

  @override
  State<MushafPageImage> createState() => _MushafPageImageState();
}

class _MushafPageImageState extends State<MushafPageImage> {
  _Page? _shown;
  String? _wanted;

  void _want(Size box, double dpr) {
    final String key = MushafPageImages._key(widget.page, box, dpr, widget.markId);
    if (key == _wanted) {
      return;
    }
    _wanted = key;
    unawaited(MushafPageImages._get(widget.page, widget.lines.page(widget.page), box, dpr, widget.markId, widget.markColor, widget.surahName).then((_Page p) {
      if (mounted && _wanted == key) {
        setState(() => _shown = p);
        MushafPageImages.warm(widget.page, widget.lines, box, dpr, widget.surahName, widget.pager);
      }
    }).catchError((Object e) {
      debugPrint('page ${widget.page}: $e');
    }));
  }

  @override
  Widget build(BuildContext context) {
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints box) {
      if (!MushafGlyphs.ready) {
        return const Center(child: Text('خطوط المصحف غير مثبّتة. ثبّت النسخة الكاملة FULL مرة واحدة.', textAlign: TextAlign.center));
      }
      _want(box.biggest, dpr);
      final _Page? p = _shown;
      if (p == null) {
        return const SizedBox.expand();
      }
      return SingleChildScrollView(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: (LongPressStartDetails d) {
            for (final (Rect, int) m in p.marks) {
              if (m.$1.contains(d.localPosition)) {
                unawaited(HapticFeedback.selectionClick());
                widget.onAyahLongPress(m.$2);
                return;
              }
            }
          },
          child: RawImage(image: p.image, width: box.maxWidth, height: p.height, fit: BoxFit.fill),
        ),
      );
    });
  }
}
