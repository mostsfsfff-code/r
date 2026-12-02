import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/theme/mushaf_palette.dart';
import 'surah_list.dart';
import '../../core/theme/rafiq_loader.dart';

/// What the user picked in the index: a whole surah (opens at its first page) or one ayah (opens at its page).
class MushafTarget {
  const MushafTarget.surah(this.surahId) : ayah = null;
  const MushafTarget.ayah(this.surahId, int this.ayah);

  final int surahId;
  final int? ayah;
}

/// Full-height sheet with the surah list and the ayah-text search; returns where to go.
Future<MushafTarget?> showSurahPicker(BuildContext context, {required int currentSurahId}) {
  return showModalBottomSheet<MushafTarget>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MushafPalette.paperTop,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (BuildContext sheetContext) => _Picker(currentSurahId: currentSurahId),
  );
}

class _Picker extends ConsumerWidget {
  const _Picker({required this.currentSurahId});

  final int currentSurahId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SurahOverview>> items = ref.watch(surahOverviewsProvider);
    return DraggableScrollableSheet(
      initialChildSize: 0.94,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (BuildContext context, ScrollController scroll) {
        return Column(
          children: <Widget>[
            const SizedBox(height: 10),
            Container(width: 44, height: 4, decoration: BoxDecoration(color: MushafPalette.goldDark.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4))),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('فهرس المصحف والبحث', style: TextStyle(fontFamily: 'Amiri', fontSize: 26, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
            ),
            Expanded(
              child: items.when(
                data: (List<SurahOverview> list) => SurahList(
                  items: list,
                  currentId: currentSurahId,
                  controller: scroll,
                  onSelectSurah: (Surah s) => Navigator.of(context).pop(MushafTarget.surah(s.id)),
                  onSelectAyah: (Ayah a) => Navigator.of(context).pop(MushafTarget.ayah(a.surahId, a.number)),
                ),
                loading: () => const Center(child: RafiqLoader()),
                error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل السور.')),
              ),
            ),
          ],
        );
      },
    );
  }
}
