import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mutashabihat.dart';
import '../../core/data/quran_seed.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/dark_mode.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';
import '../../core/theme/rafiq_loader.dart';
import '../../core/data/madina_text.dart';

/// Opens the sheet of the ayat whose wording is the same as, or close to, an ayah: first the exact repeats (just where they
/// are), then the near ones, each with its text and the words that DIFFER marked. [onGoToAyah] (when given) adds a button that
/// takes the reader to that ayah.
Future<void> showMutashabihatSheet(
  BuildContext context, {
  required Surah surah,
  required int ayahNumber,
  void Function(int surahId, int ayahNumber)? onGoToAyah,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: MushafPalette.shade.withValues(alpha: 0.38),
    builder: (BuildContext sheetContext) => _SimilarBody(
      surah: surah,
      ayahNumber: ayahNumber,
      onGoToAyah: onGoToAyah == null
          ? null
          : (int s, int a) {
              Navigator.of(sheetContext).pop();
              onGoToAyah(s, a);
            },
    ),
  );
}

enum _Filter { all, exact, similar }

class _SimilarBody extends ConsumerStatefulWidget {
  const _SimilarBody({required this.surah, required this.ayahNumber, required this.onGoToAyah});

  final Surah surah;
  final int ayahNumber;
  final void Function(int surahId, int ayahNumber)? onGoToAyah;

  @override
  ConsumerState<_SimilarBody> createState() => _SimilarBodyState();
}

class _SimilarBodyState extends ConsumerState<_SimilarBody> {
  _Filter _filter = _Filter.all;

  int get _ayahId => widget.surah.id * 1000 + widget.ayahNumber;

  static TextStyle get _quran => TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 23, height: 2.0, color: MushafPalette.ink);

  @override
  Widget build(BuildContext context) {
    final Mutashabihat? data = ref.watch(mutashabihatProvider).value;
    final List<SurahSeed>? seeds = ref.watch(quranSeedsProvider).value;
    final List<SimilarAyah> all = data?.of(_ayahId) ?? const <SimilarAyah>[];
    final List<SimilarAyah> exact = <SimilarAyah>[for (final SimilarAyah s in all) if (s.exact) s];
    final List<SimilarAyah> similar = <SimilarAyah>[for (final SimilarAyah s in all) if (!s.exact) s];
    final bool both = exact.isNotEmpty && similar.isNotEmpty;
    final bool showExact = exact.isNotEmpty && _filter != _Filter.similar;
    final bool showSimilar = similar.isNotEmpty && _filter != _Filter.exact;
    final List<String>? sourceWords = seeds == null ? null : splitAyahWordsForDisplay(seeds[widget.surah.id - 1].ayahs[widget.ayahNumber - 1]);

    final List<Widget> sections = <Widget>[
      if (sourceWords != null) _sourceCard(sourceWords),
      if (both) _filterBar(exact.length, similar.length),
      if (showSimilar && sourceWords != null) _legend(),
      if (showExact) _exactSection(exact, seeds),
      if (showSimilar && seeds != null && sourceWords != null) _similarSection(similar, seeds, sourceWords),
      if (data == null || seeds == null) const Padding(padding: EdgeInsets.symmetric(vertical: 30), child: Center(child: RafiqLoader(compact: true))),
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.paperTop, MushafPalette.paperBottom]),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        border: Border(top: BorderSide(color: MushafPalette.gold.withValues(alpha: 0.95), width: 2)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(height: 8),
              const OrnamentRule(width: 120),
              _header(all.length),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 18 + MediaQuery.of(context).padding.bottom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < sections.length; i++)
                        FadeSlideIn(
                          delay: Duration(milliseconds: 40 * (i > 5 ? 5 : i)),
                          duration: const Duration(milliseconds: 380),
                          child: Padding(padding: const EdgeInsets.only(bottom: 16), child: sections[i]),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(shape: BoxShape.circle, color: MushafPalette.greenDeep, border: Border.all(color: MushafPalette.gold, width: 1.4)),
            child: const Icon(Icons.compare_arrows_rounded, color: MushafPalette.goldLight, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('المتشابهات', style: TextStyle(fontFamily: 'Tajawal', fontSize: 21, height: 1.2, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep)),
                Text('سورة ${widget.surah.nameAr} • الآية ${toArabicDigits(widget.ayahNumber)}${count > 0 ? ' • ${toArabicDigits(count)} ${count == 1 ? 'آية' : 'آيات'}' : ''}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: MushafPalette.mutedInk)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The ayah the reader pressed, large and calm, so every comparison below has its reference in front of the eyes.
  Widget _sourceCard(List<String> words) {
    return _Card(
      accent: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _Label(icon: Icons.menu_book_rounded, text: 'الآية المحددة'),
          const SizedBox(height: 6),
          Text.rich(TextSpan(text: words.join(' ')), style: _quran.copyWith(fontSize: 25), textDirection: TextDirection.rtl),
        ],
      ),
    );
  }

  Widget _filterBar(int exact, int similar) {
    Widget chip(_Filter f, String label) {
      final bool on = _filter == f;
      return Expanded(
        child: Material(
          color: on ? MushafPalette.greenDeep : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => setState(() => _filter = f),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: on ? MushafPalette.gold : MushafPalette.greenMid.withValues(alpha: 0.55), width: 1.3)),
              child: Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w800, color: on ? MushafPalette.goldLight : MushafPalette.greenDeep)),
            ),
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        chip(_Filter.all, 'الكل'),
        const SizedBox(width: 8),
        chip(_Filter.exact, 'تطابق تام ${toArabicDigits(exact)}'),
        const SizedBox(width: 8),
        chip(_Filter.similar, 'متشابهة ${toArabicDigits(similar)}'),
      ],
    );
  }

  Widget _legend() {
    Widget swatch(Color c, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(width: 22, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk)),
          ],
        );
    return Wrap(
      spacing: 18,
      runSpacing: 6,
      children: <Widget>[
        swatch(MushafPalette.paperTop, 'كلمات مشتركة'),
        swatch(MushafPalette.gold.withValues(alpha: 0.42), 'كلمات تختلف عن الآية المحددة'),
      ],
    );
  }

  /// Exact repeats: the words are the same as the pressed ayah, so only WHERE they are is listed (as pills), not the text again.
  Widget _exactSection(List<SimilarAyah> exact, List<SurahSeed>? seeds) {
    final List<Surah> surahs = ref.watch(allSurahsProvider).value ?? const <Surah>[];
    String nameOf(int id) => surahs.isNotEmpty && id <= surahs.length ? surahs[id - 1].nameAr : (seeds == null ? '' : seeds[id - 1].nameAr);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Label(icon: Icons.content_copy_rounded, text: 'تطابق تام (${toArabicDigits(exact.length)})', note: 'نفس الكلمات بنفس الترتيب'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final SimilarAyah s in exact)
                _Pill(
                  label: '${nameOf(s.surahId)} ${toArabicDigits(s.ayahNumber)}',
                  onTap: widget.onGoToAyah == null ? null : () => widget.onGoToAyah!(s.surahId, s.ayahNumber),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _similarSection(List<SimilarAyah> similar, List<SurahSeed> seeds, List<String> sourceWords) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Label(icon: Icons.difference_rounded, text: 'متشابهات في اللفظ (${toArabicDigits(similar.length)})', note: 'مرتبة من الأقرب إلى الأبعد'),
        const SizedBox(height: 10),
        for (final SimilarAyah s in similar) ...<Widget>[
          _similarCard(s, seeds, sourceWords),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _similarCard(SimilarAyah s, List<SurahSeed> seeds, List<String> sourceWords) {
    final SurahSeed seed = seeds[s.surahId - 1];
    final List<String> words = splitAyahWordsForDisplay(seed.ayahs[s.ayahNumber - 1]);
    final List<bool> diff = wordDifferences(sourceWords, words).onlyInB;
    final Color tone = s.percent >= 80 ? MushafPalette.correct : (s.percent >= 60 ? MushafPalette.goldDark : MushafPalette.mutedInk);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text('سورة ${seed.nameAr} • الآية ${toArabicDigits(s.ayahNumber)}', style: const TextStyle(fontFamily: 'Tajawal', fontSize: 15.5, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: tone.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(14), border: Border.all(color: tone.withValues(alpha: 0.6))),
                child: Text('${toArabicDigits(s.percent)}٪ تشابه', style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, fontWeight: FontWeight.w800, color: tone)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: s.percent / 100, minHeight: 5, backgroundColor: MushafPalette.goldDark.withValues(alpha: 0.15), valueColor: AlwaysStoppedAnimation<Color>(tone)),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: <InlineSpan>[
                for (int i = 0; i < words.length; i++) ...<InlineSpan>[
                  TextSpan(text: words[i], style: diff[i] ? TextStyle(background: Paint()..color = MushafPalette.gold.withValues(alpha: 0.42)) : null),
                  if (i < words.length - 1) const TextSpan(text: ' '),
                ],
              ],
            ),
            style: _quran,
            textDirection: TextDirection.rtl,
          ),
          if (widget.onGoToAyah != null) ...<Widget>[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _Pill(label: 'اذهب إلى الآية', icon: Icons.arrow_back_rounded, filled: true, onTap: () => widget.onGoToAyah!(s.surahId, s.ayahNumber)),
            ),
          ],
        ],
      ),
    );
  }
}

/// A calm, soft-edged container: the one surface every part of the sheet sits on.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.accent = false});

  final Widget child;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppDarkMode.isDark ? Colors.white.withValues(alpha: accent ? 0.09 : 0.05) : Colors.white.withValues(alpha: accent ? 0.7 : 0.5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: (accent ? MushafPalette.gold : MushafPalette.goldDark).withValues(alpha: accent ? 0.9 : 0.35), width: accent ? 1.6 : 1.1),
      ),
      child: child,
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.icon, required this.text, this.note});

  final IconData icon;
  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 19, color: MushafPalette.goldDark),
        const SizedBox(width: 8),
        Text(text, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep)),
        if (note != null) ...<Widget>[
          const SizedBox(width: 8),
          Flexible(child: Text('• $note', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk))),
        ],
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.onTap, this.icon, this.filled = false});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? MushafPalette.greenDeep : MushafPalette.paperTop,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: filled ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.6), width: 1.2)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w800, color: filled ? MushafPalette.goldLight : MushafPalette.greenDeep)),
              if (icon != null) ...<Widget>[const SizedBox(width: 6), Icon(icon, size: 16, color: filled ? MushafPalette.goldLight : MushafPalette.greenDeep)],
            ],
          ),
        ),
      ),
    );
  }
}
