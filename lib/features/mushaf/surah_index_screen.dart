import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/profile/last_read.dart';
import '../../core/profile/profile_repository.dart';
import '../../core/profile/user_profile.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/rafiq_background.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_typography.dart';
import '../memorize_engine/widgets/accuracy_sheet.dart';
import 'surah_list.dart';
import 'surah_screen.dart';

final lastReadProvider = FutureProvider.autoDispose<int?>((ref) => LastRead.load());

/// The Mushaf tab: all 114 surahs with a text search, and a card that returns to where the reader stopped.
class SurahIndexScreen extends ConsumerWidget {
  const SurahIndexScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, Surah s) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (BuildContext context) => SurahScreen(surah: s)),
    );
    ref.invalidate(surahOverviewsProvider);
    ref.invalidate(lastReadProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SurahOverview>> overviews = ref.watch(surahOverviewsProvider);
    final UserProfile? profile = ref.watch(profileProvider).value;
    final int? last = ref.watch(lastReadProvider).value;

    return Scaffold(
      body: RafiqBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            (profile?.name ?? '').isEmpty ? 'المصحف الشريف' : 'أهلاً ${profile!.name}',
                            style: RafiqText.secondary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const Text('المصحف الشريف', style: RafiqText.display),
                        ],
                      ),
                    ),
                    Material(
                      color: RafiqColors.surfaceCard,
                      shape: const CircleBorder(side: BorderSide(color: RafiqColors.goldHairlineStrong)),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => showAccuracySheet(context),
                        child: const SizedBox(width: 42, height: 42, child: Icon(Icons.verified_outlined, size: 20, color: RafiqColors.goldPrimary)),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: overviews.when(
                  data: (List<SurahOverview> items) {
                    SurahOverview? resume;
                    for (final SurahOverview o in items) {
                      if (o.surah.id == last) {
                        resume = o;
                      }
                    }
                    return SurahList(
                      items: items,
                      currentId: last,
                      onSelect: (Surah s) => _open(context, ref, s),
                      header: resume == null ? null : _ResumeCard(surah: resume.surah, onTap: () => _open(context, ref, resume!.surah)),
                    );
                  },
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل السور.', style: RafiqText.secondary)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.surah, required this.onTap});

  final Surah surah;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: RafiqColors.surfaceHero,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: RafiqColors.goldHairlineStrong),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.bookmark_rounded, color: RafiqColors.goldPrimary, size: 30),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('تابع القراءة', style: RafiqText.caption),
                      Text('سورة ${surah.nameAr}', style: RafiqText.display.copyWith(fontSize: 24)),
                      Text('${toArabicDigits(surah.ayahCount)} آية', style: RafiqText.caption),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded, color: RafiqColors.goldPrimary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
