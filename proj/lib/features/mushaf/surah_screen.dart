import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/profile/last_read.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/tajweed/tajweed_rule.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/recitation_screen.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import 'surah_picker.dart';
import '../memorize_guide/memorize_setup_screen.dart';
import '../mistakes/mistakes_here.dart';

const String _basmala = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

/// The Mushaf reader: the 604 pages of the Madinah mushaf, turned by swiping like a book. Each page holds exactly the ayat
/// the printed mushaf has on that page (Tanzil page map), with its page number and juz. The index icon opens the surah
/// list and the search over the text of every ayah.
class SurahScreen extends ConsumerStatefulWidget {
  const SurahScreen({super.key, required this.initialPage, this.highlightAyahId});

  final int initialPage;

  /// An ayah id (surah * 1000 + ayah) to mark when the reader opens on a search result.
  final int? highlightAyahId;

  @override
  ConsumerState<SurahScreen> createState() => _SurahScreenState();
}

class _SurahScreenState extends ConsumerState<SurahScreen> {
  late final PageController _pages = PageController(initialPage: widget.initialPage - 1);
  late int _page = widget.initialPage;
  late int? _mark = widget.highlightAyahId;
  double _fontSize = 28;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    LastRead.save(_page);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _openIndex(MushafPages pages, List<Surah> all) async {
    final MushafTarget? t = await showSurahPicker(context, currentSurahId: pages.startSurah(_page));
    if (t == null || !mounted) {
      return;
    }
    final int page = pages.pageOf(t.surahId, t.ayah ?? 1);
    setState(() => _mark = t.ayah == null ? null : MushafPages.ayahId(t.surahId, t.ayah!));
    _pages.jumpToPage(page - 1);
  }

  Future<void> _openSession(Surah surah, EvaluationMode mode, int startIndex) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final List<Ayah> ayahs = await ref.read(surahAyahsProvider(surah.id).future);
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => RecitationScreen(surah: surah, ayahs: ayahs, mode: mode, startAyahIndex: startIndex.clamp(0, ayahs.length - 1)),
        ),
      );
      ref.invalidate(surahMasteryProvider(surah.id));
      ref.invalidate(surahOverviewsProvider);
      ref.invalidate(statsProvider);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showAyahSheet(Surah surah, Ayah ayah, int page) {
    setState(() => _mark = ayah.id);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: MushafPalette.paperTop,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(child: Container(width: 44, height: 4, decoration: BoxDecoration(color: MushafPalette.goldDark.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4)))),
                const SizedBox(height: 14),
                Text('سورة ${surah.nameAr} • الآية ${toArabicDigits(ayah.number)} • صفحة ${toArabicDigits(page)}', style: const TextStyle(fontFamily: 'Amiri', fontSize: 21, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
                const SizedBox(height: 10),
                Text(ayah.text, textAlign: TextAlign.justify, style: const TextStyle(fontFamily: 'AmiriQuran', fontSize: 24, height: 2, color: MushafPalette.ink)),
                const SizedBox(height: 10),
                FutureBuilder<List<Ayah>>(
                  future: ref.read(surahAyahsProvider(surah.id).future),
                  builder: (BuildContext context, AsyncSnapshot<List<Ayah>> snap) {
                    final List<Ayah>? all = snap.data;
                    if (all == null) {
                      return const SizedBox(height: 32);
                    }
                    final Set<TajweedRule> rules = <TajweedRule>{};
                    for (final AyahWord w in all[ayah.number - 1].words) {
                      rules.addAll(w.rules);
                    }
                    return Wrap(spacing: 8, runSpacing: 8, children: <Widget>[for (final TajweedRule r in rules) Chip(label: Text(r.arabicName))]);
                  },
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(child: _GoldButton(label: 'تلاوة من هنا', filled: true, onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openSession(surah, EvaluationMode.recite, ayah.number - 1);
                    })),
                    const SizedBox(width: 10),
                    Expanded(child: _GoldButton(label: 'هيا نحفظ معاً', filled: false, onTap: () {
                      Navigator.of(sheetContext).pop();
                      openMemorizeSetup(context, surahId: surah.id, fromAyah: ayah.number);
                    })),
                  ],
                ),
                const SizedBox(height: 10),
                _GoldButton(label: 'أخطائي هنا', filled: false, onTap: () {
                  Navigator.of(sheetContext).pop();
                  showMistakesHere(
                    context,
                    ref,
                    ayahIds: <int>{ayah.id},
                    title: 'الآية ${toArabicDigits(ayah.number)} من سورة ${surah.nameAr}',
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final List<Surah>? all = ref.watch(allSurahsProvider).value;
    if (pages == null || all == null) {
      return const Scaffold(backgroundColor: MushafPalette.paperBottom, body: Center(child: CircularProgressIndicator()));
    }
    final Surah headSurah = all[pages.startSurah(_page) - 1];
    return Scaffold(
      backgroundColor: MushafPalette.paperBottom,
      body: Column(
        children: <Widget>[
          MushafHeader(
            surahName: headSurah.nameAr,
            subtitle: 'الجزء ${toArabicDigits(pages.juzOfPage(_page))} • صفحة ${toArabicDigits(_page)}',
            onBack: () => Navigator.of(context).maybePop(),
            actions: <Widget>[
              MushafHeaderAction(icon: Icons.text_decrease_rounded, tooltip: 'تصغير الخط', onPressed: () => setState(() => _fontSize = (_fontSize - 2).clamp(20, 42))),
              MushafHeaderAction(icon: Icons.text_increase_rounded, tooltip: 'تكبير الخط', onPressed: () => setState(() => _fontSize = (_fontSize + 2).clamp(20, 42))),
              MushafHeaderAction(icon: Icons.format_list_numbered_rounded, tooltip: 'فهرس المصحف والبحث', onPressed: () => _openIndex(pages, all)),
            ],
          ),
          Expanded(
            child: MushafPaper(
              child: PageView.builder(
                controller: _pages,
                itemCount: MushafPages.pageCount,
                onPageChanged: (int i) {
                  setState(() => _page = i + 1);
                  LastRead.save(i + 1);
                },
                itemBuilder: (BuildContext context, int i) => _MushafPageView(
                  key: ValueKey<int>(i),
                  page: i + 1,
                  surahs: all,
                  fontSize: _fontSize,
                  markId: _mark,
                  onAyahTap: (Ayah a) => _showAyahSheet(all[a.surahId - 1], a, i + 1),
                ),
              ),
            ),
          ),
          MushafDockShell(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _GoldButton(
                    label: 'تلاوة وتصحيح',
                    filled: true,
                    busy: _busy,
                    onTap: () => _openSession(headSurah, EvaluationMode.recite, pages.startAyah(_page) - 1),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _GoldButton(
                    label: 'لنحفظ معاً',
                    filled: false,
                    onTap: () => openMemorizeSetup(context, surahId: headSurah.id, fromAyah: pages.startAyah(_page)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GoldButton extends StatelessWidget {
  const _GoldButton({required this.label, required this.filled, required this.onTap, this.busy = false});

  final String label;
  final bool filled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? MushafPalette.gold : MushafPalette.shade.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(30),
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: busy ? null : onTap,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), border: Border.all(color: MushafPalette.gold, width: 1.5)),
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
              : Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w800, color: filled ? MushafPalette.greenDeep : MushafPalette.goldLight)),
        ),
      ),
    );
  }
}

/// One printed page: its ayat in reading order, a surah banner (and the basmala) where a surah begins, the page number at the foot.
class _MushafPageView extends ConsumerStatefulWidget {
  const _MushafPageView({super.key, required this.page, required this.surahs, required this.fontSize, required this.markId, required this.onAyahTap});

  final int page;
  final List<Surah> surahs;
  final double fontSize;
  final int? markId;
  final ValueChanged<Ayah> onAyahTap;

  @override
  ConsumerState<_MushafPageView> createState() => _MushafPageViewState();
}

class _MushafPageViewState extends ConsumerState<_MushafPageView> {
  final List<TapGestureRecognizer> _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final TapGestureRecognizer t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Ayah>> async = ref.watch(pageAyahsProvider(widget.page));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل الصفحة.')),
      data: (List<Ayah> ayahs) {
        for (final TapGestureRecognizer t in _taps) {
          t.dispose();
        }
        _taps.clear();
        final List<Widget> blocks = <Widget>[];
        List<InlineSpan> run = <InlineSpan>[];
        void flush() {
          if (run.isEmpty) {
            return;
          }
          blocks.add(
            Text.rich(
              TextSpan(children: run, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: widget.fontSize, height: 2.1, color: MushafPalette.ink)),
              textAlign: TextAlign.justify,
              textDirection: TextDirection.rtl,
            ),
          );
          run = <InlineSpan>[];
        }

        for (final Ayah a in ayahs) {
          if (a.number == 1) {
            flush();
            blocks.add(_SurahBanner(name: widget.surahs[a.surahId - 1].nameAr));
            if (a.surahId != 1 && a.surahId != 9) {
              blocks.add(Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_basmala, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: widget.fontSize + 1, height: 1.9, color: MushafPalette.ink)),
              ));
            }
          }
          final TapGestureRecognizer tap = TapGestureRecognizer()..onTap = () => widget.onAyahTap(a);
          _taps.add(tap);
          final bool marked = widget.markId == a.id;
          run.add(TextSpan(
            text: '${a.text} ',
            recognizer: tap,
            style: marked ? TextStyle(backgroundColor: MushafPalette.correct.withValues(alpha: 0.22)) : null,
          ));
          run.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: GestureDetector(onTap: tap.onTap, child: _AyahMarker(number: a.number, size: widget.fontSize * 1.15))));
          run.add(const TextSpan(text: ' '));
        }
        flush();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
          children: <Widget>[
            ...blocks,
            const SizedBox(height: 8),
            Center(child: _PagePill(number: widget.page)),
          ],
        );
      },
    );
  }
}

class _SurahBanner extends StatelessWidget {
  const _SurahBanner({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(color: MushafPalette.greenDeep, borderRadius: BorderRadius.circular(14), border: Border.all(color: MushafPalette.gold, width: 1.6)),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        padding: const EdgeInsets.symmetric(vertical: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(11), border: Border.all(color: MushafPalette.gold.withValues(alpha: 0.55))),
        child: Text('سورة $name', style: const TextStyle(fontFamily: 'Amiri', fontSize: 28, fontWeight: FontWeight.w700, color: MushafPalette.goldLight, height: 1.3)),
      ),
    );
  }
}

class _AyahMarker extends StatelessWidget {
  const _AyahMarker({required this.number, required this.size});

  final int number;
  final double size;

  @override
  Widget build(BuildContext context) {
    final String label = toArabicDigits(number);
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: label.length > 2 ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: label.length > 2 ? BorderRadius.circular(size) : null,
        border: Border.all(color: MushafPalette.goldDark, width: 1.4),
        color: MushafPalette.white.withValues(alpha: 0.35),
      ),
      child: Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: size * 0.42, fontWeight: FontWeight.w800, color: MushafPalette.ink, height: 1.1)),
    );
  }
}

class _PagePill extends StatelessWidget {
  const _PagePill({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
      decoration: BoxDecoration(
        color: MushafPalette.paperTop,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MushafPalette.goldDark, width: 1.5),
      ),
      child: Text(toArabicDigits(number), style: const TextStyle(fontFamily: 'Amiri', fontSize: 20, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
    );
  }
}
