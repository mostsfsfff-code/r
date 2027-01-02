import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/data/mushaf_lines.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/profile/last_read.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/recitation_screen.dart';
import 'mushaf_page_image.dart';
import 'ayah_info_sheet.dart';
import 'mushaf_reader_frame.dart';
import 'page_prefetch.dart';
import 'page_physics.dart';
import 'surah_picker.dart';
import '../memorize_guide/memorize_setup_screen.dart';
import '../mistakes/mistakes_here.dart';
import '../../core/theme/rafiq_loader.dart';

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
  int? _pressed;
  Timer? _saveTimer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    LastRead.save(_page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(prefetchPagesAround(context, _page, stillWanted: () => mounted));
      }
    });
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    LastRead.save(_page);
    _pages.dispose();
    super.dispose();
  }

  /// Saves the page the reader rests on, not every page that flashes by during a fast swipe.
  void _onPageChanged(int i) {
    final int page = i + 1;
    setState(() => _page = page);
    final MushafLines? lines = ref.read(mushafLinesProvider).value;
    if (lines != null) {
      MushafPageImages.warm(page, lines, _pages);
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () => LastRead.save(page));
    unawaited(prefetchPagesAround(context, page, stillWanted: () => mounted && _page == page));
  }

  Future<void> _openIndex(MushafPages pages, List<Surah> all) async {
    final MushafTarget? t = await showSurahPicker(context, currentSurahId: pages.startSurah(_page));
    if (t == null || !mounted) {
      return;
    }
    final int page = pages.pageOf(t.surahId, t.ayah ?? 1);
    setState(() => _mark = t.ayah == null ? null : MushafPages.ayahId(t.surahId, t.ayah!));
    if ((page - _page).abs() <= 3 && !reduceMotion(context)) {
      await _pages.animateToPage(page - 1, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    } else {
      _pages.jumpToPage(page - 1);
    }
  }

  /// From the similar-ayat sheet: turn to that ayah (marked), wherever it is in the mushaf.
  Future<void> _goToAyah(int surahId, int ayah) async {
    final MushafPages? pages = ref.read(mushafPagesProvider).value;
    if (pages == null || !mounted) {
      return;
    }
    final int page = pages.pageOf(surahId, ayah);
    setState(() => _mark = MushafPages.ayahId(surahId, ayah));
    if ((page - _page).abs() <= 3 && !reduceMotion(context)) {
      await _pages.animateToPage(page - 1, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    } else {
      _pages.jumpToPage(page - 1);
    }
  }

  Future<void> _openSession(Surah surah, EvaluationMode mode, int startIndex) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      openStage = 'فتح قاعدة البيانات';
      final List<Ayah> ayahs = await ref.read(surahAyahsProvider(surah.id).future).timeout(const Duration(seconds: 30));
      openStage = 'فتح شاشة الجلسة';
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text('تعذّر فتح الجلسة عند: $openStage'), Directionality(textDirection: TextDirection.ltr, child: Text('$e', maxLines: 3, overflow: TextOverflow.ellipsis))])));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// A long press on an ayah: the whole ayah is shaded as one band and its information sheet opens; the shading goes when
  /// the sheet is closed.
  Future<void> _showAyahInfo(Surah surah, Ayah ayah, int page) async {
    setState(() => _pressed = ayah.id);
    await showAyahInfoSheet(
      context,
      surah: surah,
      ayahNumber: ayah.number,
      page: page,
      onGoToAyah: _goToAyah,
      actions: <AyahInfoAction>[
        AyahInfoAction(label: 'تلاوة من هنا', icon: Icons.mic_rounded, primary: true, onTap: () => _openSession(surah, EvaluationMode.recite, ayah.number - 1)),
        AyahInfoAction(label: 'هيا نحفظ معاً', icon: Icons.school_rounded, onTap: () => openMemorizeSetup(context, surahId: surah.id, fromAyah: ayah.number)),
        AyahInfoAction(
          label: 'أخطائي',
          icon: Icons.history_rounded,
          onTap: () => showMistakesHere(
            context,
            ref,
            ayahIds: <int>{ayah.id},
            title: 'الآية ${toArabicDigits(ayah.number)} من سورة ${surah.nameAr}',
          ),
        ),
      ],
    );
    if (mounted) {
      setState(() => _pressed = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final List<Surah>? all = ref.watch(allSurahsProvider).value;
    if (pages == null || all == null) {
      return Scaffold(backgroundColor: MushafPalette.paperBottom, body: Center(child: RafiqLoader()));
    }
    final Surah headSurah = all[pages.startSurah(_page) - 1];
    return Scaffold(
      backgroundColor: MushafPalette.paperBottom,
      body: MushafReaderFrame(
        title: headSurah.nameAr,
        subtitle: 'الجزء ${toArabicDigits(pages.juzOfPage(_page))} • صفحة ${toArabicDigits(_page)}',
        onBack: () => Navigator.of(context).maybePop(),
        actions: <Widget>[
          MushafBarAction(icon: Icons.format_list_numbered_rounded, tooltip: 'فهرس المصحف والبحث', onPressed: () => _openIndex(pages, all)),
        ],
        pageBuilder: (BuildContext context, double fontScale) => PageView.builder(
          controller: _pages,
          physics: const MushafPagePhysics(),
          // The two neighbours are built before the swipe starts, so a fast swipe lands on a finished page.
          allowImplicitScrolling: true,
          itemCount: MushafPages.pageCount,
          onPageChanged: _onPageChanged,
          itemBuilder: (BuildContext context, int i) => Consumer(
            key: ValueKey<int>(i),
            builder: (BuildContext context, WidgetRef ref, Widget? _) {
              final MushafLines? lines = ref.watch(mushafLinesProvider).value;
              final List<Ayah> ayahs = ref.watch(pageAyahsProvider(i + 1)).value ?? const <Ayah>[];
              if (lines == null) {
                return const SizedBox.expand();
              }
              return MushafPageImage(
                page: i + 1,
                lines: lines,
                pager: _pages,
                surahName: (int id) => all[id - 1].nameAr,
                markId: _pressed ?? _mark,
                markColor: _pressed != null ? null : MushafPalette.correct.withValues(alpha: 0.24),
                onAyahLongPress: (int id) {
                  for (final Ayah a in ayahs) {
                    if (a.id == id) {
                      _showAyahInfo(all[a.surahId - 1], a, i + 1);
                    }
                  }
                },
              );
            },
          ),
        ),
        bottom: Row(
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
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), border: Border.all(color: MushafPalette.gold, width: 1.5)),
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
              : Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w800, color: filled ? MushafPalette.greenDeep : MushafPalette.goldLight)),
        ),
      ),
    );
  }
}

