import 'package:flutter/material.dart';

import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/animated_widgets.dart';
import '../../core/theme/ornaments.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_typography.dart';
import 'surah_search.dart';

/// Search field + the list of all 114 surahs. Used by the Mushaf tab and by the picker inside the reader.
class SurahList extends StatefulWidget {
  const SurahList({
    super.key,
    required this.items,
    required this.onSelect,
    this.currentId,
    this.header,
    this.autofocusSearch = false,
    this.controller,
  });

  final List<SurahOverview> items;
  final ValueChanged<Surah> onSelect;
  final int? currentId;

  /// Shown above the list while the search box is empty (greeting, "continue" card).
  final Widget? header;
  final bool autofocusSearch;
  final ScrollController? controller;

  @override
  State<SurahList> createState() => _SurahListState();
}

class _SurahListState extends State<SurahList> {
  final TextEditingController _q = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<SurahOverview> shown = <SurahOverview>[
      for (final SurahOverview o in widget.items)
        if (surahMatches(id: o.surah.id, nameAr: o.surah.nameAr, nameEn: o.surah.nameEn, query: _query)) o,
    ];
    final bool searching = _query.trim().isNotEmpty;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _q,
            autofocus: widget.autofocusSearch,
            textInputAction: TextInputAction.search,
            onChanged: (String v) => setState(() => _query = v),
            style: const TextStyle(fontFamily: 'Tajawal', fontSize: 16, color: RafiqColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'ابحث باسم السورة أو رقمها',
              hintStyle: RafiqText.secondary.copyWith(color: RafiqColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: RafiqColors.goldPrimary),
              suffixIcon: searching
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, color: RafiqColors.textSecondary),
                      onPressed: () {
                        _q.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: RafiqColors.surfaceCard,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: RafiqColors.goldHairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: RafiqColors.goldPrimary, width: 1.4),
              ),
            ),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('لا توجد سورة بهذا الاسم', style: RafiqText.secondary))
              : ListView.builder(
                  controller: widget.controller,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: shown.length + (!searching && widget.header != null ? 1 : 0),
                  itemBuilder: (BuildContext context, int i) {
                    if (!searching && widget.header != null) {
                      if (i == 0) {
                        return widget.header!;
                      }
                      i -= 1;
                    }
                    return _SurahRow(o: shown[i], current: shown[i].surah.id == widget.currentId, onTap: () => widget.onSelect(shown[i].surah));
                  },
                ),
        ),
      ],
    );
  }
}

class _SurahRow extends StatelessWidget {
  const _SurahRow({required this.o, required this.current, required this.onTap});

  final SurahOverview o;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Surah s = o.surah;
    final double mem = o.memorizationFraction;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: current ? RafiqColors.surfaceCardElevated : RafiqColors.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: current ? RafiqColors.goldPrimary : RafiqColors.goldHairline),
            ),
            child: Row(
              children: <Widget>[
                StarBadge(label: toArabicDigits(s.id), size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(s.nameAr, style: RafiqText.surahTitle.copyWith(fontSize: 22)),
                      const SizedBox(height: 2),
                      Text('${s.revelation} • ${toArabicDigits(s.ayahCount)} آية', style: RafiqText.caption),
                      if (mem > 0) ...<Widget>[
                        const SizedBox(height: 6),
                        AnimatedProgressBar(value: mem, height: 4),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(s.nameEn, style: RafiqText.caption.copyWith(color: RafiqColors.textMuted, fontSize: 12), textDirection: TextDirection.ltr),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
