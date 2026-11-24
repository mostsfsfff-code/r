import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/profile/last_read.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/tajweed/tajweed_rule.dart';
import '../../core/theme/rafiq_background.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_primary_button.dart';
import '../../core/theme/rafiq_typography.dart';
import '../memorize_engine/recitation_screen.dart';
import 'surah_picker.dart';

const String _basmala = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

/// The Mushaf reader: one surah per page, turned like the pages of a book (swipe), with the index of surahs and a text
/// search one tap away. Tapping an ayah opens its actions; the two buttons start a recitation from the first ayah.
class SurahScreen extends ConsumerStatefulWidget {
  const SurahScreen({super.key, required this.surah});

  final Surah surah;

  @override
  ConsumerState<SurahScreen> createState() => _SurahScreenState();
}

class _SurahScreenState extends ConsumerState<SurahScreen> {
  late final PageController _pages = PageController(initialPage: widget.surah.id - 1);
  late int _cur = widget.surah.id; // 1-based surah id of the page on screen
  double _fontSize = 30;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    LastRead.save(_cur);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _goTo(int surahId) {
    _pages.animateToPage(surahId - 1, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  Future<void> _pick(List<Surah> all) async {
    final Surah? s = await showSurahPicker(context, currentId: _cur);
    if (s != null && mounted) {
      _pages.jumpToPage(s.id - 1);
    }
  }

  Future<void> _openSession(Surah surah, EvaluationMode mode, int startIndex) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final List<Ayah> ayahs = await ref.read(surahAyahsProvider(surah.id).future);
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => RecitationScreen(surah: surah, ayahs: ayahs, mode: mode, startAyahIndex: startIndex),
        ),
      );
      ref.invalidate(surahMasteryProvider(surah.id));
      ref.invalidate(surahOverviewsProvider);
      ref.invalidate(statsProvider);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showAyahSheet(Surah surah, Ayah ayah) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RafiqColors.surfaceCard,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(child: Container(width: 44, height: 4, decoration: BoxDecoration(color: RafiqColors.goldHairlineStrong, borderRadius: BorderRadius.circular(4)))),
                const SizedBox(height: 14),
                Text('${surah.nameAr} • الآية ${toArabicDigits(ayah.number)}', style: RafiqText.surahTitle),
                const SizedBox(height: 10),
                Text(ayah.text, style: RafiqText.quran.copyWith(fontSize: 24), textAlign: TextAlign.justify),
                const SizedBox(height: 12),
                FutureBuilder<List<Ayah>>(
                  future: ref.read(surahAyahsProvider(surah.id).future),
                  builder: (BuildContext context, AsyncSnapshot<List<Ayah>> snap) {
                    final List<Ayah>? all = snap.data;
                    if (all == null) {
                      return const SizedBox(height: 32, child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))));
                    }
                    final Set<TajweedRule> rules = <TajweedRule>{};
                    for (final AyahWord w in all[ayah.number - 1].words) {
                      rules.addAll(w.rules);
                    }
                    return Wrap(spacing: 8, runSpacing: 8, children: <Widget>[for (final TajweedRule r in rules) Chip(label: Text(r.arabicName))]);
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: RafiqPrimaryButton(
                        label: 'تلاوة من هنا',
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _openSession(surah, EvaluationMode.recite, ayah.number - 1);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: RafiqPrimaryButton(
                        secondary: true,
                        label: 'حفظ من هنا',
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _openSession(surah, EvaluationMode.memorize, ayah.number - 1);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Surah>? all = ref.watch(allSurahsProvider).value;
    if (all == null) {
      return const Scaffold(body: RafiqBackground(child: Center(child: CircularProgressIndicator())));
    }
    final Surah cur = all[_cur - 1];
    return Scaffold(
      body: RafiqBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              _TopBar(
                surah: cur,
                onBack: () => Navigator.of(context).maybePop(),
                onIndex: () => _pick(all),
                onSmaller: () => setState(() => _fontSize = (_fontSize - 2).clamp(22, 44)),
                onLarger: () => setState(() => _fontSize = (_fontSize + 2).clamp(22, 44)),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: all.length,
                  onPageChanged: (int i) {
                    setState(() => _cur = i + 1);
                    LastRead.save(i + 1);
                  },
                  itemBuilder: (BuildContext context, int i) => _SurahPage(
                    key: PageStorageKey<int>(i),
                    surah: all[i],
                    fontSize: _fontSize,
                    onAyahTap: (Ayah a) => _showAyahSheet(all[i], a),
                  ),
                ),
              ),
              _BottomBar(
                surah: cur,
                total: all.length,
                busy: _busy,
                onPrev: _cur > 1 ? () => _goTo(_cur - 1) : null,
                onNext: _cur < all.length ? () => _goTo(_cur + 1) : null,
                onRecite: () => _openSession(cur, EvaluationMode.recite, 0),
                onMemorize: () => _openSession(cur, EvaluationMode.memorize, 0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.surah, required this.onBack, required this.onIndex, required this.onSmaller, required this.onLarger});

  final Surah surah;
  final VoidCallback onBack;
  final VoidCallback onIndex;
  final VoidCallback onSmaller;
  final VoidCallback onLarger;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(
        children: <Widget>[
          IconButton(tooltip: 'رجوع', onPressed: onBack, icon: const Icon(Icons.arrow_forward_rounded, color: RafiqColors.textPrimary)),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onIndex,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: <Widget>[
                    Text('سورة ${surah.nameAr}', style: RafiqText.display.copyWith(fontSize: 24)),
                    Text('${surah.revelation} • ${toArabicDigits(surah.ayahCount)} آية', style: RafiqText.caption),
                  ],
                ),
              ),
            ),
          ),
          IconButton(tooltip: 'تصغير الخط', onPressed: onSmaller, icon: const Icon(Icons.text_decrease_rounded, color: RafiqColors.textSecondary)),
          IconButton(tooltip: 'تكبير الخط', onPressed: onLarger, icon: const Icon(Icons.text_increase_rounded, color: RafiqColors.textSecondary)),
          IconButton(tooltip: 'فهرس السور', onPressed: onIndex, icon: const Icon(Icons.format_list_numbered_rounded, color: RafiqColors.goldPrimary)),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.surah,
    required this.total,
    required this.busy,
    required this.onPrev,
    required this.onNext,
    required this.onRecite,
    required this.onMemorize,
  });

  final Surah surah;
  final int total;
  final bool busy;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback onRecite;
  final VoidCallback onMemorize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      decoration: const BoxDecoration(
        color: RafiqColors.bgAppIconDark,
        border: Border(top: BorderSide(color: RafiqColors.goldHairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              TextButton.icon(onPressed: onPrev, icon: const Icon(Icons.chevron_right_rounded), label: const Text('السورة السابقة')),
              Text('${toArabicDigits(surah.id)} / ${toArabicDigits(total)}', style: RafiqText.caption),
              TextButton.icon(
                onPressed: onNext,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_left_rounded),
                label: const Text('السورة التالية'),
              ),
            ],
          ),
          Row(
            children: <Widget>[
              Expanded(child: RafiqPrimaryButton(busy: busy, onPressed: onRecite, icon: Icons.graphic_eq_rounded, label: 'تلاوة وتصحيح')),
              const SizedBox(width: 10),
              Expanded(child: RafiqPrimaryButton(busy: busy, secondary: true, onPressed: onMemorize, icon: Icons.visibility_off_rounded, label: 'لنحفظ معاً')),
            ],
          ),
        ],
      ),
    );
  }
}

/// One surah as a page: ornamental header, basmala, then the ayat as continuous text with the ayah-end markers.
class _SurahPage extends ConsumerStatefulWidget {
  const _SurahPage({super.key, required this.surah, required this.fontSize, required this.onAyahTap});

  final Surah surah;
  final double fontSize;
  final ValueChanged<Ayah> onAyahTap;

  @override
  ConsumerState<_SurahPage> createState() => _SurahPageState();
}

class _SurahPageState extends ConsumerState<_SurahPage> {
  final List<TapGestureRecognizer> _taps = <TapGestureRecognizer>[];
  int? _selected;

  @override
  void dispose() {
    for (final TapGestureRecognizer t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Ayah>> ayahsAsync = ref.watch(surahTextsProvider(widget.surah.id));
    return ayahsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace s) => const Center(child: Text('تعذّر تحميل الآيات.', style: RafiqText.secondary)),
      data: (List<Ayah> ayahs) {
        for (final TapGestureRecognizer t in _taps) {
          t.dispose();
        }
        _taps.clear();
        final List<InlineSpan> spans = <InlineSpan>[];
        for (final Ayah a in ayahs) {
          final TapGestureRecognizer tap = TapGestureRecognizer()
            ..onTap = () {
              setState(() => _selected = a.number);
              widget.onAyahTap(a);
            };
          _taps.add(tap);
          final bool sel = _selected == a.number;
          spans.add(TextSpan(
            text: '${a.text} ',
            recognizer: tap,
            style: sel ? TextStyle(backgroundColor: RafiqColors.goldPrimary.withValues(alpha: 0.16)) : null,
          ));
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(onTap: tap.onTap, child: _AyahMarker(number: a.number, size: widget.fontSize * 0.95)),
          ));
          spans.add(const TextSpan(text: ' '));
        }
        final bool showBasmala = widget.surah.id != 1 && widget.surah.id != 9;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: <Widget>[
            _SurahBanner(surah: widget.surah),
            if (showBasmala)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(_basmala, textAlign: TextAlign.center, style: RafiqText.quran.copyWith(fontSize: widget.fontSize + 2, color: RafiqColors.goldLight)),
              ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: RafiqColors.surfaceStage,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: RafiqColors.goldFrame),
              ),
              child: Text.rich(
                TextSpan(children: spans, style: RafiqText.quran.copyWith(fontSize: widget.fontSize, height: 2.1)),
                textAlign: TextAlign.justify,
                textDirection: TextDirection.rtl,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AyahMarker extends StatelessWidget {
  const _AyahMarker({required this.number, required this.size});

  final int number;
  final double size;

  @override
  Widget build(BuildContext context) {
    final String label = toArabicDigits(number);
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: label.length > 2 ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: label.length > 2 ? BorderRadius.circular(size) : null,
        border: Border.all(color: RafiqColors.goldPrimary, width: 1.3),
      ),
      child: Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: size * 0.42, fontWeight: FontWeight.w700, color: RafiqColors.goldPrimary, height: 1.1)),
    );
  }
}

class _SurahBanner extends StatelessWidget {
  const _SurahBanner({required this.surah});

  final Surah surah;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: BoxDecoration(
        color: RafiqColors.surfaceHero,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: RafiqColors.goldPrimary, width: 1.2),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: RafiqColors.goldFrame),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(surah.revelation, style: RafiqText.caption)),
            Text('سورة ${surah.nameAr}', style: RafiqText.display.copyWith(fontSize: 28)),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('${toArabicDigits(surah.ayahCount)} آية', style: RafiqText.caption)),
          ],
        ),
      ),
    );
  }
}
