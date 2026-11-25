import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_palette.dart';
import 'ayah_search.dart';
import 'surah_search.dart';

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

  static const TextStyle _ink = TextStyle(fontFamily: 'Tajawal', fontSize: 16, color: MushafPalette.ink);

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
      for (final SurahOverview o in shown) {
        rows.add(_SurahRow(o: o, page: pages?.pageOf(o.surah.id, 1), current: o.surah.id == widget.currentId, onTap: () => widget.onSelectSurah(o.surah)));
      }
    }
    if (searching) {
      rows.add(_SectionTitle(found == null ? 'الآيات' : (found.total == 0 ? 'الآيات' : 'الآيات (${toArabicDigits(found.total)})')));
      if (index == null) {
        rows.add(const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())));
      } else if (found!.hits.isEmpty) {
        rows.add(Padding(
          padding: const EdgeInsets.all(14),
          child: Text(_query.trim().length < 2 ? 'اكتب كلمتين أو حرفين على الأقل للبحث في الآيات' : 'لا توجد آية بهذه الكلمات', style: const TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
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
            child: Text('عُرضت أول ${toArabicDigits(found.hits.length)} نتيجة، أضف كلمة لتضييق البحث', textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
          ));
        }
      }
    }
    if (rows.isEmpty) {
      rows.add(const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد نتائج', style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)))));
    }

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _q,
            autofocus: widget.autofocusSearch,
            textInputAction: TextInputAction.search,
            onChanged: (String v) => setState(() => _query = v),
            style: _ink,
            cursorColor: MushafPalette.greenMid,
            decoration: InputDecoration(
              hintText: 'ابحث باسم السورة أو بكلمة من الآية',
              hintStyle: const TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk),
              prefixIcon: const Icon(Icons.search_rounded, color: MushafPalette.goldDark),
              suffixIcon: searching
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, color: MushafPalette.mutedInk),
                      onPressed: () {
                        _q.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: MushafPalette.white.withValues(alpha: 0.6),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: MushafPalette.goldDark)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: MushafPalette.greenMid, width: 1.6)),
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
      child: Text(text, style: const TextStyle(fontFamily: 'Amiri', fontSize: 20, fontWeight: FontWeight.w700, color: MushafPalette.greenMid)),
    );
  }
}

BoxDecoration _card({bool strong = false}) => BoxDecoration(
      color: MushafPalette.white.withValues(alpha: strong ? 0.75 : 0.5),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: strong ? MushafPalette.greenMid : MushafPalette.goldDark.withValues(alpha: 0.55), width: strong ? 1.6 : 1),
    );

class _SurahRow extends StatelessWidget {
  const _SurahRow({required this.o, required this.page, required this.current, required this.onTap});

  final SurahOverview o;
  final int? page;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Surah s = o.surah;
    final double mem = o.memorizationFraction;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _card(strong: current),
          child: Row(
            children: <Widget>[
              _NumberBadge(label: toArabicDigits(s.id)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('سورة ${s.nameAr}', style: const TextStyle(fontFamily: 'Amiri', fontSize: 22, fontWeight: FontWeight.w700, color: MushafPalette.ink, height: 1.3)),
                    Text(
                      '${s.revelation} • ${toArabicDigits(s.ayahCount)} آية${page == null ? '' : ' • صفحة ${toArabicDigits(page!)}'}',
                      style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk),
                    ),
                    if (mem > 0) ...<Widget>[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(value: mem, minHeight: 4, color: MushafPalette.correct, backgroundColor: MushafPalette.goldDark.withValues(alpha: 0.25)),
                      ),
                    ],
                  ],
                ),
              ),
              Text(s.nameEn, textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12, color: MushafPalette.mutedInk)),
            ],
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
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: _card(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(ayah.text, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.justify, style: const TextStyle(fontFamily: 'AmiriQuran', fontSize: 21, height: 1.8, color: MushafPalette.ink)),
              const SizedBox(height: 4),
              Text(
                '${surah == null ? '' : 'سورة ${surah!.nameAr} • '}الآية ${toArabicDigits(ayah.number)}${page == null ? '' : ' • صفحة ${toArabicDigits(page!)}'}',
                style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, fontWeight: FontWeight.w700, color: MushafPalette.goldDark),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NumberBadge extends StatelessWidget {
  const _NumberBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: MushafPalette.greenDeep,
        border: Border.all(color: MushafPalette.gold, width: 1.6),
      ),
      child: Text(label, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w800, color: MushafPalette.goldLight)),
    );
  }
}
