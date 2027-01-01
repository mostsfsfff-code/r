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
import 'home_header.dart';
import 'surah_list.dart';
import 'surah_screen.dart';
import '../../core/theme/rafiq_loader.dart';

final lastReadProvider = FutureProvider.autoDispose<int?>((ref) => LastRead.load());

/// The Mushaf tab: the index of all 114 surahs with text search (surah names and ayah text), and a card that returns to
/// the page where the reader stopped.
/// A greeting by the time of the day, in two parts: a short title that fits ONE line (it wrapped over two before) and the line under it.
(String, String) _greeting() {
  final int h = DateTime.now().hour;
  if (h >= 4 && h < 11) {
    return ('صباح النور', 'ابدأ يومك بآياتٍ من كتاب الله');
  }
  if (h >= 11 && h < 15) {
    return ('طاب يومك', 'خذ لنفسك لحظةً مع القرآن');
  }
  if (h >= 15 && h < 19) {
    return ('مساؤك طمأنينة', 'وِردُك اليوم بانتظارك');
  }
  return ('ليلتك سكينة', 'اختم يومك بآياتٍ تُنيرها');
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

    final (String, String) hello = _greeting();
    return Scaffold(
      backgroundColor: MushafPalette.paperBottom,
      body: Column(
        children: <Widget>[
          HomeHeader(
            greeting: hello.$1,
            detail: hello.$2,
            actions: <Widget>[
              HomeRoundButton(
                icon: AppDarkMode.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                tooltip: AppDarkMode.isDark ? 'الوضع النهاري' : 'الوضع الليلي',
                onPressed: AppDarkMode.toggle,
              ),
            ],
          ),
          Expanded(
            child: MushafPaper(
              child: overviews.when(
                data: (List<SurahOverview> items) {
                  final int startPage = lastPage ?? 1;
                  final int sid = pages == null ? 1 : pages.startSurah(startPage);
                  final Surah? s = items.where((SurahOverview o) => o.surah.id == sid).map((SurahOverview o) => o.surah).firstOrNull;
                  final Widget top = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (s != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12, top: 4),
                          child: HomeResumeCard(
                            caption: lastPage == null ? 'ابدأ القراءة' : 'تابع القراءة',
                            title: 'سورة ${s.nameAr}',
                            page: startPage,
                            onTap: () => _open(context, ref, startPage),
                          ),
                        ),
                      if (pages != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: <Widget>[
                              for (final SurahOverview o in items)
                                if (const <int>{18, 36, 55, 56, 67}.contains(o.surah.id))
                                  ActionChip(
                                    label: Text(o.surah.nameAr, style: TextStyle(fontFamily: 'Amiri', fontSize: 16, color: MushafPalette.heading)),
                                    backgroundColor: MushafPalette.paperDeep,
                                    side: BorderSide(color: MushafPalette.gold.withValues(alpha: 0.6)),
                                    shape: const StadiumBorder(),
                                    onPressed: () => _open(context, ref, pages.pageOf(o.surah.id, 1)),
                                  ),
                            ],
                          ),
                        ),
                      HomeQuickActions(
                        onMemorize: () => openMemorizeSetup(context),
                        onMistakes: () => openMistakeLog(context),
                        onAccuracy: () => showAccuracySheet(context),
                      ),
                    ],
                  );
                  return SurahList(
                    items: items,
                    currentId: lastPage == null || pages == null ? null : pages.startSurah(lastPage),
                    header: top,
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

