import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_palette.dart';
import '../mushaf/surah_screen.dart';
import 'mistake_log_screen.dart';

/// "أخطائي هنا": every mistake logged before in these ayahs, from recitation and from memorization alike (one log).
/// [ayahIds] are ayah ids (surah * 1000 + ayah); [title] says where, e.g. «الآية ٥ من سورة البقرة».
Future<void> showMistakesHere(BuildContext context, WidgetRef ref, {required Set<int> ayahIds, required String title}) async {
  final RafiqDatabase db = await ref.read(databaseProvider.future);
  final List<MistakeEntry> all = await db.getMistakeEntries();
  final MushafPages? pages = ref.read(mushafPagesProvider).value;
  final List<MistakeEntry> here = all.where((MistakeEntry e) => ayahIds.contains(e.ayahId)).toList();
  if (!context.mounted) {
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MushafPalette.paperTop,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (BuildContext sheetContext) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.78),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(child: Container(width: 44, height: 4, decoration: BoxDecoration(color: MushafPalette.goldDark.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4)))),
              const SizedBox(height: 12),
              const Text('أخطائي هنا', style: TextStyle(fontFamily: 'Amiri', fontSize: 25, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
              Text(title, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: MushafPalette.mutedInk)),
              const SizedBox(height: 10),
              if (here.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.check_circle_outline_rounded, size: 46, color: MushafPalette.correct),
                        SizedBox(height: 10),
                        Text('لا أخطاء مسجّلة في هذا الموضع', style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w800, color: MushafPalette.ink)),
                        SizedBox(height: 4),
                        Text('لم تُخطئ فيه من قبل في التلاوة ولا في الحفظ.', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: MushafPalette.mutedInk)),
                      ],
                    ),
                  ),
                )
              else ...<Widget>[
                Text('${toArabicDigits(here.length)} موضعًا سبق الخطأ فيه', style: const TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w700, color: MushafPalette.ink)),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 6),
                    children: <Widget>[
                      for (final MistakeEntry e in here)
                        MistakeTile(
                          entry: e,
                          page: pages?.pageOf(e.surahId, e.ayahNumber) ?? 0,
                          onTap: pages == null
                              ? null
                              : () => Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(builder: (BuildContext _) => SurahScreen(initialPage: pages.pageOf(e.surahId, e.ayahNumber), highlightAyahId: e.ayahId)),
                                  ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
