import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_typography.dart';
import 'surah_list.dart';

/// Full-height sheet with the searchable list of surahs; returns the chosen surah.
Future<Surah?> showSurahPicker(BuildContext context, {required int currentId}) {
  return showModalBottomSheet<Surah>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: RafiqColors.bgDeepEmerald,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (BuildContext sheetContext) => _Picker(currentId: currentId),
  );
}

class _Picker extends ConsumerWidget {
  const _Picker({required this.currentId});

  final int currentId;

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
            Container(width: 44, height: 4, decoration: BoxDecoration(color: RafiqColors.goldHairlineStrong, borderRadius: BorderRadius.circular(4))),
            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('فهرس السور', style: RafiqText.display)),
            Expanded(
              child: items.when(
                data: (List<SurahOverview> list) => SurahList(
                  items: list,
                  currentId: currentId,
                  autofocusSearch: false,
                  controller: scroll,
                  onSelect: (Surah s) => Navigator.of(context).pop(s),
                ),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل السور.', style: RafiqText.secondary)),
              ),
            ),
          ],
        );
      },
    );
  }
}
