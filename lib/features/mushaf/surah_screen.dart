import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/data/mushaf_lines.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/profile/last_read.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/tajweed/tajweed_rule.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/recitation_screen.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import 'mushaf_page_layout.dart';
import 'surah_picker.dart';
import '../memorize_guide/memorize_setup_screen.dart';
import '../mistakes/mistakes_here.dart';

/// The Mushaf reader: the 604 pages of the Madinah mushaf, turned by swiping like a book. Each page has exactly the printed
/// 15 lines of the mushaf (assets/mushaf_lines.json), justified to the page width, with its page number and juz. The index icon opens the surah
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

/// One printed page, laid out line by line exactly like the Madinah mushaf (see [MushafPageLayout]).
class _MushafPageView extends ConsumerWidget {
  const _MushafPageView({super.key, required this.page, required this.surahs, required this.markId, required this.onAyahTap});

  final int page;
  final List<Surah> surahs;
  final int? markId;
  final ValueChanged<Ayah> onAyahTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Ayah>> async = ref.watch(pageAyahsProvider(page));
    final MushafLines? lines = ref.watch(mushafLinesProvider).value;
    final List<Ayah>? ayahs = async.value;
    if (async.hasError) {
      return const Center(child: Text('تعذّر تحميل الصفحة.'));
    }
    if (ayahs == null || lines == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final Map<int, Ayah> byId = <int, Ayah>{for (final Ayah a in ayahs) a.id: a};
    final Map<int, List<String>> words = <int, List<String>>{for (final Ayah a in ayahs) a.id: splitAyahWords(a.text)};
    return MushafPageLayout(
      page: page,
      lines: lines.page(page),
      surahName: (int id) => surahs[id - 1].nameAr,
      wordsOf: (int id) => words[id],
      wordBuilder: (BuildContext context, int ayahId, int index, String text, double fontSize) {
        final bool marked = markId == ayahId;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onAyahTap(byId[ayahId]!),
          child: Container(
            color: marked ? MushafPalette.correct.withValues(alpha: 0.22) : null,
            child: Text(text, softWrap: false, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: fontSize, height: 1.5, color: MushafPalette.ink)),
          ),
        );
      },
      markerBuilder: (BuildContext context, int ayahId, double size) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onAyahTap(byId[ayahId]!),
        child: MushafAyahMedallion(number: ayahId % 1000, size: size, marked: markId == ayahId),
      ),
    );
  }
}
