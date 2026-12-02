import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/profile/last_read.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/dark_mode.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/widgets/accuracy_sheet.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import '../memorize_guide/memorize_setup_screen.dart';
import '../mistakes/mistake_log_screen.dart';
import 'surah_list.dart';
import 'surah_screen.dart';
import '../../core/theme/rafiq_loader.dart';

final lastReadProvider = FutureProvider.autoDispose<int?>((ref) => LastRead.load());

/// The Mushaf tab: the index of all 114 surahs with text search (surah names and ayah text), and a card that returns to
/// the page where the reader stopped.
/// A warm line under the title, by the time of the day: the app greets the reader instead of just listing what it holds.
String _warmSubtitle() {
  final int h = DateTime.now().hour;
  if (h >= 4 && h < 11) {
    return 'صباح النور • ابدأ يومك بآياتٍ من كتاب الله';
  }
  if (h >= 11 && h < 15) {
    return 'طاب يومك • خذ لنفسك لحظةً مع القرآن';
  }
  if (h >= 15 && h < 19) {
    return 'مساؤك طمأنينة • وِردُك اليوم بانتظارك';
  }
  return 'ليلتك سكينة • اختم يومك بآياتٍ تُنيرها';
}

class SurahIndexScreen extends ConsumerWidget {
  const SurahIndexScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, int page, {int? highlightAyahId}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (BuildContext context) => SurahScreen(initialPage: page, highlightAyahId: highlightAyahId)),
    );
    ref.invalidate(surahOverviewsProvider);
    ref.invalidate(lastReadProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SurahOverview>> overviews = ref.watch(surahOverviewsProvider);
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final int? lastPage = ref.watch(lastReadProvider).value;

    return Scaffold(
      backgroundColor: MushafPalette.paperBottom,
      body: Column(
        children: <Widget>[
          MushafHeader(
            surahName: 'المصحف الشريف',
            bannerPrefix: '',
            subtitle: _warmSubtitle(),
            actions: <Widget>[MushafHeaderAction(icon: Icons.school_rounded, tooltip: 'هيا نحفظ معاً', onPressed: () => openMemorizeSetup(context)), MushafHeaderAction(icon: Icons.fact_check_outlined, tooltip: 'سجل أخطائي', onPressed: () => openMistakeLog(context)), MushafHeaderAction(icon: Icons.verified_outlined, tooltip: 'عن دقة التصحيح', onPressed: () => showAccuracySheet(context)), MushafHeaderAction(icon: AppDarkMode.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, tooltip: AppDarkMode.isDark ? 'الوضع النهاري' : 'الوضع الليلي', onPressed: AppDarkMode.toggle)],
          ),
          Expanded(
            child: MushafPaper(
              child: overviews.when(
                data: (List<SurahOverview> items) {
                  Widget? resume;
                  if (pages != null && lastPage != null) {
                    final int sid = pages.startSurah(lastPage);
                    final Surah? s = items.where((SurahOverview o) => o.surah.id == sid).map((SurahOverview o) => o.surah).firstOrNull;
                    if (s != null) {
                      resume = _ResumeCard(surah: s, page: lastPage, onTap: () => _open(context, ref, lastPage));
                    }
                  }
                  return SurahList(
                    items: items,
                    currentId: lastPage == null || pages == null ? null : pages.startSurah(lastPage),
                    header: resume,
                    onSelectSurah: (Surah s) => _open(context, ref, pages?.pageOf(s.id, 1) ?? 1),
                    onSelectAyah: (Ayah a) => _open(context, ref, pages?.pageOf(a.surahId, a.number) ?? 1, highlightAyahId: a.id),
                  );
                },
                loading: () => const Center(child: RafiqLoader()),
                error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل السور.')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Continue reading": a small bound plate (ink-green, gold keyline) with the page number in a rosette.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.surah, required this.page, required this.onTap});

  final Surah surah;
  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 2),
      child: PressScale(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: MushafPalette.greenDeep,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: MushafPalette.gold, width: 1.5),
            ),
            child: Container(
              margin: const EdgeInsets.all(3.5),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: MushafPalette.goldLight.withValues(alpha: 0.4), width: 0.8)),
              child: Row(
                children: <Widget>[
                  AyahRosette(label: toArabicDigits(page), height: 54, wide: page > 99),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('تابع القراءة', style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.goldLight)),
                        Text('سورة ${surah.nameAr}', style: const TextStyle(fontFamily: 'Amiri', fontSize: 25, height: 1.25, fontWeight: FontWeight.w700, color: MushafPalette.white)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left_rounded, color: MushafPalette.gold),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
