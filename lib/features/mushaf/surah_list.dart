import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';
import 'ayah_search.dart';
import 'surah_search.dart';
import '../../core/theme/rafiq_loader.dart';
import '../../core/data/madina_text.dart';

/// Search field + the 114 surahs, on the parchment page. Typing searches the surah names AND the text of every ayah:
/// «الرحمن» lists every ayah that has the word, each with its surah, number and mushaf page.
class SurahList extends ConsumerStatefulWidget {
  const SurahList({
    super.key,
    required this.items,
    required this.onSelectSurah,
    required this.onSelectAyah,
    this.currentId,
    this.header,
    this.autofocusSearch = false,
    this.controller,
  });

  final List<SurahOverview> items;
  final ValueChanged<Surah> onSelectSurah;
  final ValueChanged<Ayah> onSelectAyah;
  final int? currentId;
  final Widget? header;
  final bool autofocusSearch;
  final ScrollController? controller;

  @override
  ConsumerState<SurahList> createState() => _SurahListState();
}

class _SurahListState extends ConsumerState<SurahList> {
  final TextEditingController _q = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  static TextStyle get _ink => TextStyle(fontFamily: 'Tajawal', fontSize: 16, color: MushafPalette.ink);

  @override
  Widget build(BuildContext context) {
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final AyahSearchIndex? index = ref.watch(ayahSearchIndexProvider).value;
    final bool searching = _query.trim().isNotEmpty;

    final List<SurahOverview> shown = <SurahOverview>[
      for (final SurahOverview o in widget.items)
        if (surahMatches(id: o.surah.id, nameAr: o.surah.nameAr, nameEn: o.surah.nameEn, query: _query)) o,
    ];
    final AyahSearchResult? found = searching && index != null ? index.search(_query) : null;
    final Map<int, Surah> byId = <int, Surah>{for (final SurahOverview o in widget.items) o.surah.id: o.surah};

    final List<Widget> rows = <Widget>[];
    if (!searching && widget.header != null) {
      rows.add(widget.header!);
    }
    if (shown.isNotEmpty) {
      if (searching) {
        rows.add(const _SectionTitle('السور'));
      }
      for (int n = 0; n < shown.length; n++) {
        final SurahOverview o = shown[n];
        rows.add(_SurahRow(order: n, o: o, page: pages?.pageOf(o.surah.id, 1), current: o.surah.id == widget.currentId, onTap: () => widget.onSelectSurah(o.surah)));
      }
    }
    if (searching) {
      rows.add(_SectionTitle(found == null ? 'الآيات' : (found.total == 0 ? 'الآيات' : 'الآيات (${toArabicDigits(found.total)})')));
      if (index == null) {
        rows.add(const Padding(padding: EdgeInsets.all(16), child: Center(child: RafiqLoader())));
      } else if (found!.hits.isEmpty) {
        rows.add(Padding(
          padding: const EdgeInsets.all(14),
          child: Text(_query.trim().length < 2 ? 'اكتب كلمتين أو حرفين على الأقل للبحث في الآيات' : 'لا توجد آية بهذه الكلمات', style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
        ));
      } else {
        for (final AyahHit h in found.hits) {
          rows.add(_AyahRow(
            ayah: h.ayah,
            surah: byId[h.ayah.surahId],
            page: pages?.pageOf(h.ayah.surahId, h.ayah.number),
            onTap: () => widget.onSelectAyah(h.ayah),
          ));
        }
        if (found.total > found.hits.length) {
          rows.add(Padding(
            padding: const EdgeInsets.all(12),
            child: Text('عُرضت أول ${toArabicDigits(found.hits.length)} نتيجة، أضف كلمة لتضييق البحث', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
          ));
        }
      }
    }
    if (rows.isEmpty) {
      rows.add(Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد نتائج', style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)))));
    }

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: TextField(
            controller: _q,
            autofocus: widget.autofocusSearch,
            textInputAction: TextInputAction.search,
            onChanged: (String v) => setState(() => _query = v),
            style: _ink,
            cursorColor: MushafPalette.greenMid,
            decoration: InputDecoration(
              hintText: 'ابحث باسم السورة أو بكلمة من الآية',
              hintStyle: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk),
              prefixIcon: Icon(Icons.search_rounded, color: MushafPalette.goldDark),
              suffixIcon: searching
                  ? IconButton(
                      icon: Icon(Icons.close_rounded, color: MushafPalette.mutedInk),
                      onPressed: () {
                        _q.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: MushafPalette.paperCard.withValues(alpha: 0.85),
              contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: MushafPalette.goldDark.withValues(alpha: 0.55))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: MushafPalette.greenMid, width: 1.8)),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: widget.controller,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemCount: rows.length,
            itemBuilder: (BuildContext context, int i) => rows[i],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
      child: Text(text, style: TextStyle(fontFamily: 'Amiri', fontSize: 21, fontWeight: FontWeight.w700, color: MushafPalette.rubric)),
    );
  }
}

/// A line of a table of contents: a hairline under it, nothing else.
BoxDecoration _entry({bool current = false}) => BoxDecoration(
      color: current ? MushafPalette.gold.withValues(alpha: 0.20) : MushafPalette.paperCard.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: current ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.30), width: current ? 1.6 : 1),
    );

/// An entry of the index (0.9.14): a card with the surah number in a rosette, the name, where it was revealed and how many ayahs, a progress bar once memorisation started, and the page in a chip.
/// (Before: a dotted leader to a bare number, and rows whose hairlines an [Ink] drew under the opaque parchment - they never showed.)
class _SurahRow extends StatelessWidget {
  const _SurahRow({required this.o, required this.page, required this.current, required this.onTap, required this.order});

  final SurahOverview o;
  final int? page;
  final bool current;
  final VoidCallback onTap;
  final int order;

  @override
  Widget build(BuildContext context) {
    final Surah s = o.surah;
    final double mem = o.memorizationFraction;
    return FadeSlideIn(
      delay: Duration(milliseconds: 28 * (order % 9)),
      duration: const Duration(milliseconds: 380),
      offset: const Offset(0.04, 0),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: PressScale(
          scale: 0.985,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: DecoratedBox(
              decoration: _entry(current: current),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: <Widget>[
                    AyahRosette(label: toArabicDigits(s.id), height: 46, wide: s.id > 99),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('سورة ${s.nameAr}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Amiri', fontSize: 23, fontWeight: FontWeight.w700, color: MushafPalette.ink, height: 1.25)),
                          Text('${s.revelation} • ${toArabicDigits(s.ayahCount)} آية', style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk)),
                          if (mem > 0) ...<Widget>[
                            const SizedBox(height: 6),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(3),
                                    child: LinearProgressIndicator(value: mem, minHeight: 5, color: MushafPalette.correct, backgroundColor: MushafPalette.goldDark.withValues(alpha: 0.22)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text('${toArabicDigits((mem * 100).round())}٪ محفوظ', style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, fontWeight: FontWeight.w700, color: MushafPalette.correct)),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (page != null) ...<Widget>[
                      const SizedBox(width: 10),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: MushafPalette.gold.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.5)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text('صفحة', style: TextStyle(fontFamily: 'Tajawal', fontSize: 10.5, color: MushafPalette.mutedInk)),
                              Text(toArabicDigits(page!), style: TextStyle(fontFamily: 'Amiri', fontSize: 19, height: 1.1, fontWeight: FontWeight.w700, color: MushafPalette.goldDark)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AyahRow extends StatelessWidget {
  const _AyahRow({required this.ayah, required this.surah, required this.page, required this.onTap});

  final Ayah ayah;
  final Surah? surah;
  final int? page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: _entry(),
          child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(ayahDisplayText(ayah.text), maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.justify, style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 21, height: 1.8, color: MushafPalette.ink)),
            const SizedBox(height: 4),
            Text(
              '${surah == null ? '' : 'سورة ${surah!.nameAr} • '}الآية ${toArabicDigits(ayah.number)}${page == null ? '' : ' • صفحة ${toArabicDigits(page!)}'}',
              style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, fontWeight: FontWeight.w700, color: MushafPalette.rubric),
            ),
          ],
        ),
      ),
        ),
      ),
    );
  }
}
