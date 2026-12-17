import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/tajweed/mistake_kinds.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import '../mushaf/surah_screen.dart';
import '../../core/theme/rafiq_loader.dart';
import '../../core/theme/app_motion.dart';
import '../../core/data/madina_text.dart';

/// Opens "سجل أخطائي" (from the mushaf index and from the recitation screen).
Future<void> openMistakeLog(BuildContext context) {
  return Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (BuildContext _) => const MistakeLogScreen()));
}

enum _Filter { all, pronunciation, tajweed }

/// Every mistake the reader made, in mushaf order: surah, then page, then ayah. Red = a wrong letter/vowel/word,
/// yellow = a tajweed rule. A tap opens that page of the mushaf with the ayah marked.
class MistakeLogScreen extends ConsumerStatefulWidget {
  const MistakeLogScreen({super.key});

  @override
  ConsumerState<MistakeLogScreen> createState() => _MistakeLogScreenState();
}

class _MistakeLogScreenState extends ConsumerState<MistakeLogScreen> {
  _Filter _filter = _Filter.all;

  Future<void> _confirmClear() async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('مسح سجل الأخطاء؟'),
        content: const Text('سيُحذف السجل كله من هذا الجهاز ولا يمكن التراجع.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('مسح')),
        ],
      ),
    );
    if (yes != true) {
      return;
    }
    final RafiqDatabase db = await ref.read(databaseProvider.future);
    await db.clearMistakes();
    ref.invalidate(mistakeEntriesProvider);
    ref.invalidate(statsProvider);
  }

  bool _matches(MistakeEntry e) {
    switch (_filter) {
      case _Filter.all:
        return true;
      case _Filter.pronunciation:
        return groupOfRuleType(e.ruleType) == MistakeGroup.pronunciation;
      case _Filter.tajweed:
        return groupOfRuleType(e.ruleType) == MistakeGroup.tajweed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<MistakeEntry>> entries = ref.watch(mistakeEntriesProvider);
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final Map<int, String> names = <int, String>{
      for (final Surah s in ref.watch(allSurahsProvider).value ?? const <Surah>[]) s.id: s.nameAr,
    };
    final List<MistakeEntry> all = entries.value ?? const <MistakeEntry>[];
    final int pronCount = all.where((MistakeEntry e) => groupOfRuleType(e.ruleType) == MistakeGroup.pronunciation).length;
    final int tajCount = all.length - pronCount;

    return Scaffold(
      backgroundColor: MushafPalette.paperBottom,
      body: Column(
        children: <Widget>[
          MushafHeader(
            surahName: 'سجل أخطائي',
            bannerPrefix: '',
            subtitle: all.isEmpty ? 'لا أخطاء مسجّلة' : '${toArabicDigits(all.length)} موضعًا • ${toArabicDigits(all.map((MistakeEntry e) => e.surahId).toSet().length)} سورة',
            onBack: () => Navigator.of(context).maybePop(),
            actions: <Widget>[
              if (all.isNotEmpty) MushafHeaderAction(icon: Icons.delete_outline_rounded, tooltip: 'مسح السجل', onPressed: _confirmClear),
            ],
          ),
          Expanded(
            child: MushafPaper(
              child: entries.when(
                loading: () => const Center(child: RafiqLoader()),
                error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل السجل.')),
                data: (List<MistakeEntry> _) {
                  if (all.isEmpty) {
                    return const _Empty();
                  }
                  final List<MistakeEntry> shown = all.where(_matches).toList();
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                    children: staggerIn(<Widget>[
                      _FilterBar(
                        value: _filter,
                        counts: <int>[all.length, pronCount, tajCount],
                        onChanged: (_Filter f) => setState(() => _filter = f),
                      ),
                      const SizedBox(height: 10),
                      if (shown.isEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: 40),
                          child: Center(child: Text('لا شيء في هذا القسم.', style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk))),
                        )
                      else
                        ..._grouped(context, shown, pages, names),
                    ]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Surah banner -> page line -> rows. Entries arrive sorted by surah, ayah, word; pages follow the ayah order.
  List<Widget> _grouped(BuildContext context, List<MistakeEntry> shown, MushafPages? pages, Map<int, String> names) {
    final List<Widget> out = <Widget>[];
    int? surah;
    int? page;
    for (final MistakeEntry e in shown) {
      final int p = pages?.pageOf(e.surahId, e.ayahNumber) ?? 0;
      if (e.surahId != surah) {
        final int n = shown.where((MistakeEntry x) => x.surahId == e.surahId).length;
        out.add(_SurahBand(name: names[e.surahId] ?? 'سورة ${toArabicDigits(e.surahId)}', count: n));
        surah = e.surahId;
        page = null;
      }
      if (p != page && p != 0) {
        out.add(_PageLine(page: p));
        page = p;
      }
      out.add(MistakeTile(
        entry: e,
        page: p,
        onTap: p == 0
            ? null
            : () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(builder: (BuildContext _) => SurahScreen(initialPage: p, highlightAyahId: e.ayahId)),
                ),
      ));
    }
    return out;
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.value, required this.counts, required this.onChanged});

  final _Filter value;
  final List<int> counts;
  final ValueChanged<_Filter> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget chip(_Filter f, String label, Color dot, int n) {
      final bool on = value == f;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onChanged(f),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: on ? MushafPalette.greenDeep : MushafPalette.paperCard.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(width: 9, height: 9, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text('$label ${toArabicDigits(n)}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w800, color: on ? MushafPalette.goldLight : MushafPalette.ink)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        chip(_Filter.all, 'الكل', MushafPalette.gold, counts[0]),
        const SizedBox(width: 8),
        chip(_Filter.pronunciation, 'النطق', MushafPalette.wrong, counts[1]),
        const SizedBox(width: 8),
        chip(_Filter.tajweed, 'التجويد', MushafPalette.tajweedShade, counts[2]),
      ],
    );
  }
}

class _SurahBand extends StatelessWidget {
  const _SurahBand({required this.name, required this.count});

  final String name;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 14, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: <Color>[MushafPalette.greenDeep, MushafPalette.greenMid]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafPalette.gold, width: 1.2),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: Text('سورة $name', style: const TextStyle(fontFamily: 'Amiri', fontSize: 23, fontWeight: FontWeight.w700, color: MushafPalette.goldLight))),
          Text('${toArabicDigits(count)} موضع', style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.white)),
        ],
      ),
    );
  }
}

class _PageLine extends StatelessWidget {
  const _PageLine({required this.page});

  final int page;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
      child: Row(
        children: <Widget>[
          Text('صفحة ${toArabicDigits(page)}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, fontWeight: FontWeight.w800, color: MushafPalette.goldDark)),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: MushafPalette.goldDark.withValues(alpha: 0.35))),
        ],
      ),
    );
  }
}

/// One mistake: the word, the rule that failed, where, how many times and when.
class MistakeTile extends StatelessWidget {
  const MistakeTile({super.key, required this.entry, required this.page, required this.onTap});

  final MistakeEntry entry;
  final int page;
  final VoidCallback? onTap;

  static String _when(DateTime t) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final int days = today.difference(DateTime(t.year, t.month, t.day)).inDays;
    if (days <= 0) {
      return 'اليوم';
    }
    if (days == 1) {
      return 'أمس';
    }
    return '${toArabicDigits(t.day)}/${toArabicDigits(t.month)}/${toArabicDigits(t.year)}';
  }

  @override
  Widget build(BuildContext context) {
    final bool tajweed = groupOfRuleType(entry.ruleType) == MistakeGroup.tajweed;
    final Color accent = tajweed ? MushafPalette.tajweedShade : MushafPalette.wrong;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: MushafPalette.paperCard.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: <Widget>[
                Container(width: 5, height: 46, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: tajweed ? BoxDecoration(color: MushafPalette.tajweedShade.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)) : null,
                  child: Text(MadinaText.word(entry.wordText), style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 27, height: 1.7, color: tajweed ? MushafPalette.ink : MushafPalette.wrong)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(mistakeLabel(entry.ruleType), style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w800, color: MushafPalette.ink)),
                      const SizedBox(height: 2),
                      Text(
                        'الآية ${toArabicDigits(entry.ayahNumber)}${page == 0 ? '' : ' • صفحة ${toArabicDigits(page)}'}',
                        style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(color: MushafPalette.greenDeep, borderRadius: BorderRadius.circular(10)),
                      child: Text('×${toArabicDigits(entry.count)}', style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, fontWeight: FontWeight.w800, color: MushafPalette.goldLight)),
                    ),
                    const SizedBox(height: 4),
                    Text(_when(entry.lastAt), style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, color: MushafPalette.mutedInk)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.fact_check_outlined, size: 56, color: MushafPalette.goldDark),
            SizedBox(height: 14),
            Text('لا أخطاء مسجّلة بعد', style: TextStyle(fontFamily: 'Amiri', fontSize: 24, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
            SizedBox(height: 8),
            Text(
              'اقرأ بصوتك وسيجمع رَفِيق هنا كل ما يحتاج مراجعة، مرتّبًا بالسورة والصفحة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, height: 1.7, color: MushafPalette.mutedInk),
            ),
          ],
        ),
      ),
    );
  }
}
