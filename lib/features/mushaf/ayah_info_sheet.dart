import 'dart:async';

import 'package:flutter/material.dart';
import '../reciter/minshawi_bar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/data/mutashabihat.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/tajweed/tajweed_rule.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';
import 'mutashabihat_sheet.dart';
import '../../core/theme/rafiq_loader.dart';
import '../../core/data/madina_text.dart';

/// A button at the foot of the ayah sheet.
class AyahInfoAction {
  const AyahInfoAction({required this.label, required this.icon, required this.onTap, this.primary = false});

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;
}

/// What a LONG press on an ayah opens: where the ayah is (surah, number, page, juz, place in the mushaf), what is in it
/// (words, letters, tajweed rules, each explained on tap), how the reader stands with it (mastery, attempts, earlier
/// mistakes), and the actions that make sense on the screen that opened it. Completes when the sheet is dismissed, so
/// the caller can drop its highlight then.
Future<void> showAyahInfoSheet(
  BuildContext context, {
  required Surah surah,
  required int ayahNumber,
  required int page,
  List<AyahInfoAction> actions = const <AyahInfoAction>[],
  void Function(int surahId, int ayahNumber)? onGoToAyah,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: MushafPalette.shade.withValues(alpha: 0.38),
    builder: (BuildContext sheetContext) => _AyahInfoBody(surah: surah, ayahNumber: ayahNumber, page: page, actions: actions, onGoToAyah: onGoToAyah, close: () => Navigator.of(sheetContext).pop()),
  );
}

class _AyahInfoBody extends ConsumerStatefulWidget {
  const _AyahInfoBody({required this.surah, required this.ayahNumber, required this.page, required this.actions, required this.onGoToAyah, required this.close});

  final Surah surah;
  final int ayahNumber;
  final int page;
  final List<AyahInfoAction> actions;
  final void Function(int surahId, int ayahNumber)? onGoToAyah;
  final VoidCallback close;

  @override
  ConsumerState<_AyahInfoBody> createState() => _AyahInfoBodyState();
}

class _AyahInfoBodyState extends ConsumerState<_AyahInfoBody> {
  TajweedRule? _rule;

  int get _ayahId => widget.surah.id * 1000 + widget.ayahNumber;

  String _ago(DateTime t) {
    final Duration d = DateTime.now().difference(t);
    if (d.inMinutes < 2) {
      return 'الآن';
    }
    if (d.inHours < 1) {
      return 'قبل ${toArabicDigits(d.inMinutes)} دقيقة';
    }
    if (d.inDays < 1) {
      return 'قبل ${toArabicDigits(d.inHours)} ساعة';
    }
    if (d.inDays == 1) {
      return 'أمس';
    }
    if (d.inDays < 30) {
      return 'قبل ${toArabicDigits(d.inDays)} يومًا';
    }
    return 'قبل ${toArabicDigits(d.inDays ~/ 30)} شهرًا';
  }

  @override
  Widget build(BuildContext context) {
    final List<Ayah>? ayahs = ref.watch(surahAyahsProvider(widget.surah.id)).value;
    final Ayah? ayah = ayahs != null && widget.ayahNumber <= ayahs.length ? ayahs[widget.ayahNumber - 1] : null;
    final AyahStanding standing = ref.watch(ayahStandingProvider(_ayahId)).value ?? AyahStanding.none;
    final List<MistakeEntry> mistakes = (ref.watch(mistakeEntriesProvider).value ?? const <MistakeEntry>[]).where((MistakeEntry e) => e.ayahId == _ayahId).toList();
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final List<Surah> surahs = ref.watch(allSurahsProvider).value ?? const <Surah>[];

    int before = 0;
    for (final Surah s in surahs) {
      if (s.id < widget.surah.id) {
        before += s.ayahCount;
      }
    }
    final Map<TajweedRule, int> rules = <TajweedRule, int>{};
    int letters = 0;
    if (ayah != null) {
      for (final AyahWord w in ayah.words) {
        letters += baseLetterCount(w.text);
        for (final TajweedRule r in w.rules) {
          rules[r] = (rules[r] ?? 0) + 1;
        }
      }
    }

    final List<Widget> sections = <Widget>[
      _header(),
      if (ayah != null) _textCard(ayah) else const Padding(padding: EdgeInsets.symmetric(vertical: 26), child: Center(child: RafiqLoader(compact: true))),
      MinshawiBar(surah: widget.surah.id, ayah: widget.ayahNumber),
      _similarButton(),
      _stats(<_Stat>[
        _Stat('الجزء', pages == null ? '…' : toArabicDigits(pages.juzOfId(_ayahId))),
        _Stat('الصفحة', toArabicDigits(widget.page)),
        _Stat('نزلت في', widget.surah.revelation),
        _Stat('الكلمات', ayah == null ? '…' : toArabicDigits(ayah.words.length)),
        _Stat('الحروف', ayah == null ? '…' : toArabicDigits(letters)),
        _Stat('ترتيبها في المصحف', surahs.isEmpty ? '…' : toArabicDigits(before + widget.ayahNumber)),
      ]),
      _standing(standing),
      if (ayah != null) _tajweed(rules),
      if (mistakes.isNotEmpty) _mistakes(mistakes),
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.paperTop, MushafPalette.paperBottom]),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        border: Border(top: BorderSide(color: MushafPalette.gold.withValues(alpha: 0.95), width: 2)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 8),
            const OrnamentRule(width: 120),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (int i = 0; i < sections.length; i++)
                      FadeSlideIn(
                        delay: Duration(milliseconds: 40 * (i > 6 ? 6 : i)),
                        duration: const Duration(milliseconds: 420),
                        child: Padding(padding: const EdgeInsets.only(bottom: 14), child: sections[i]),
                      ),
                  ],
                ),
              ),
            ),
            _actionBar(ayah),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: <Widget>[
        AyahRosette(label: toArabicDigits(widget.ayahNumber), height: 50, wide: widget.ayahNumber > 99),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('سورة ${widget.surah.nameAr}', style: TextStyle(fontFamily: 'Amiri', fontSize: 26, height: 1.2, fontWeight: FontWeight.w700, color: MushafPalette.heading)),
              Text('الآية ${toArabicDigits(widget.ayahNumber)} من ${toArabicDigits(widget.surah.ayahCount)} • صفحة ${toArabicDigits(widget.page)}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w600, color: MushafPalette.mutedInk)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _textCard(Ayah ayah) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: MushafPalette.paperCard.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.55)),
      ),
      child: Text(ayahDisplayText(ayah.text), textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 25, height: 2.0, color: MushafPalette.ink)),
    );
  }

  Widget _stats(List<_Stat> stats) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double w = (box.maxWidth - 16) / 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[for (final _Stat s in stats) SizedBox(width: w, child: _StatTile(stat: s))],
        );
      },
    );
  }

  Widget _standing(AyahStanding st) {
    final double v = (st.mastery / 100).clamp(0.0, 1.0).toDouble();
    final bool never = st.attempts == 0;
    return _Panel(
      title: 'مستواك في هذه الآية',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (never)
            Text('لم تتدرّب على هذه الآية بعد. ابدأ تلاوتها ليظهر مستواك هنا.', style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, height: 1.6, color: MushafPalette.mutedInk))
          else ...<Widget>[
            Row(
              children: <Widget>[
                Text('${toArabicDigits(st.mastery)}٪', style: TextStyle(fontFamily: 'Amiri', fontSize: 24, fontWeight: FontWeight.w700, color: MushafPalette.heading)),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: v),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (BuildContext context, double t, Widget? _) => LinearProgressIndicator(value: t, minHeight: 8, color: MushafPalette.correct, backgroundColor: MushafPalette.goldDark.withValues(alpha: 0.22)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${toArabicDigits(st.attempts)} محاولة${st.lastPracticed == null ? '' : ' • آخر تدريب ${_ago(st.lastPracticed!)}'}',
              style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, color: MushafPalette.mutedInk),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tajweed(Map<TajweedRule, int> rules) {
    final List<TajweedRule> list = rules.keys.toList();
    return _Panel(
      title: 'أحكام التجويد في الآية',
      child: list.isEmpty
          ? Text('لا حكم تجويد يُرصد في هذه الآية.', style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, color: MushafPalette.mutedInk))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final TajweedRule r in list)
                      _RuleChip(
                        label: '${r.arabicName}${rules[r]! > 1 ? ' ×${toArabicDigits(rules[r]!)}' : ''}',
                        selected: _rule == r,
                        onTap: () => setState(() => _rule = _rule == r ? null : r),
                      ),
                  ],
                ),
                AnimatedSize(
                  duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _rule == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(_rule!.tip, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, height: 1.7, color: MushafPalette.ink)),
                        ),
                ),
                if (_rule == null) Padding(padding: EdgeInsets.only(top: 8), child: Text('المس حكمًا لقراءة شرحه.', style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk))),
              ],
            ),
    );
  }

  /// The "المتشابهات" button, right under the ayah: how many ayat are worded like this one, and a tap opens them all.
  Widget _similarButton() {
    final AsyncValue<Mutashabihat> data = ref.watch(mutashabihatProvider);
    final int? count = data.value?.countOf(_ayahId);
    final bool ready = count != null && count > 0;
    final String sub = count == null ? 'جارٍ التحميل…' : (count == 0 ? 'لا توجد آيات تشبهها في اللفظ' : '${toArabicDigits(count)} ${count == 1 ? 'آية تشبهها' : 'آيات تشبهها'} في اللفظ');
    return Material(
      color: ready ? MushafPalette.greenDeep : Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: !ready
            ? null
            : () {
                final NavigatorState nav = Navigator.of(context);
                widget.close();
                unawaited(showMutashabihatSheet(nav.context, surah: widget.surah, ayahNumber: widget.ayahNumber, onGoToAyah: widget.onGoToAyah));
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: ready ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.35), width: ready ? 1.6 : 1.1)),
          child: Row(
            children: <Widget>[
              Icon(Icons.compare_arrows_rounded, size: 26, color: ready ? MushafPalette.goldLight : MushafPalette.mutedInk.withValues(alpha: 0.6)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('المتشابهات', style: TextStyle(fontFamily: 'Tajawal', fontSize: 16.5, fontWeight: FontWeight.w800, color: ready ? MushafPalette.goldLight : MushafPalette.mutedInk)),
                    Text(sub, style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: ready ? MushafPalette.white.withValues(alpha: 0.85) : MushafPalette.mutedInk.withValues(alpha: 0.8))),
                  ],
                ),
              ),
              if (ready) const Icon(Icons.chevron_left_rounded, size: 26, color: MushafPalette.goldLight),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mistakes(List<MistakeEntry> mistakes) {
    return _Panel(
      title: 'مواضع سبق الخطأ فيها',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final MistakeEntry e in mistakes)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: MushafPalette.wrong.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14), border: Border.all(color: MushafPalette.wrong.withValues(alpha: 0.45))),
              child: Text('${e.wordText} • ${ruleDisplayName(e.ruleType)}${e.count > 1 ? ' ×${toArabicDigits(e.count)}' : ''}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, fontWeight: FontWeight.w700, color: MushafPalette.wrong)),
            ),
        ],
      ),
    );
  }

  Widget _actionBar(Ayah? ayah) {
    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: MushafPalette.goldDark.withValues(alpha: 0.4)))),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'نسخ الآية',
            onPressed: ayah == null
                ? null
                : () async {
                    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
                    await Clipboard.setData(ClipboardData(text: '${ayah.text} ﴿${toArabicDigits(widget.ayahNumber)}﴾ [سورة ${widget.surah.nameAr}]'));
                    widget.close();
                    messenger
                      ..clearSnackBars()
                      ..showSnackBar(const SnackBar(content: Text('نُسخت الآية')));
                  },
            icon: Icon(Icons.copy_rounded, color: MushafPalette.goldDark),
          ),
          for (final AyahInfoAction a in widget.actions) ...<Widget>[
            const SizedBox(width: 8),
            Expanded(
              child: _SheetButton(
                action: a,
                onTap: () {
                  widget.close();
                  a.onTap();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat {
  const _Stat(this.label, this.value);

  final String label;
  final String value;
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.stat});

  final _Stat stat;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: MushafPalette.paperCard.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: <Widget>[
          FittedBox(fit: BoxFit.scaleDown, child: Text(stat.value, maxLines: 1, style: TextStyle(fontFamily: 'Amiri', fontSize: 21, height: 1.2, fontWeight: FontWeight.w700, color: MushafPalette.heading))),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, child: Text(stat.label, maxLines: 1, style: TextStyle(fontFamily: 'Tajawal', fontSize: 11.5, color: MushafPalette.mutedInk))),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: MushafPalette.paperCard.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: TextStyle(fontFamily: 'Amiri', fontSize: 19, fontWeight: FontWeight.w700, color: MushafPalette.rubric)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _RuleChip extends StatelessWidget {
  const _RuleChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? MushafPalette.greenDeep : MushafPalette.paperTop,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? MushafPalette.gold : MushafPalette.goldDark, width: selected ? 1.6 : 1),
        ),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 220),
          style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w700, color: selected ? MushafPalette.goldLight : MushafPalette.greenDeep),
          child: Text(label),
        ),
      ),
    );
  }
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({required this.action, required this.onTap});

  final AyahInfoAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool p = action.primary;
    return Material(
      color: p ? MushafPalette.greenDeep : Colors.transparent,
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), border: Border.all(color: p ? MushafPalette.gold : MushafPalette.greenMid, width: 1.4)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(action.icon, size: 18, color: p ? MushafPalette.goldLight : MushafPalette.greenDeep),
              const SizedBox(width: 6),
              Flexible(child: Text(action.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w800, color: p ? MushafPalette.goldLight : MushafPalette.greenDeep))),
            ],
          ),
        ),
      ),
    );
  }
}
