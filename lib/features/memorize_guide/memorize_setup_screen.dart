import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import '../mushaf/surah_picker.dart';
import 'memorize_flow.dart';
import 'memorize_guide_screen.dart';
import '../../core/theme/rafiq_loader.dart';
import '../../core/theme/app_motion.dart';

/// "هيا نحفظ معاً" step 1: what to memorize, how to cut it into parts, how many times each part is repeated.
class MemorizeSetupScreen extends ConsumerStatefulWidget {
  const MemorizeSetupScreen({super.key, this.surahId = 1, this.fromAyah = 1});

  final int surahId;
  final int fromAyah;

  @override
  ConsumerState<MemorizeSetupScreen> createState() => _MemorizeSetupScreenState();
}

class _MemorizeSetupScreenState extends ConsumerState<MemorizeSetupScreen> {
  late int _surahId = widget.surahId;
  late int _from = widget.fromAyah;
  int? _to;
  bool _bySize = true; // true: ayahs in each part; false: number of parts
  int _perChunk = 2;
  int _parts = 3;
  int _reps = 3;
  bool _starting = false;

  Surah? _surah(List<Surah> all) => all.where((Surah s) => s.id == _surahId).firstOrNull;

  int _toFor(Surah s) => (_to ?? (_from + 9)).clamp(_from, s.ayahCount);

  Future<void> _pickSurah(List<Surah> all) async {
    final MushafTarget? t = await showSurahPicker(context, currentSurahId: _surahId);
    if (t == null || !mounted) {
      return;
    }
    setState(() {
      _surahId = t.surahId;
      _from = t.ayah ?? 1;
      _to = null;
    });
  }

  Future<int?> _askNumber(String title, int min, int max, int current) {
    final TextEditingController text = TextEditingController(text: '$current');
    return showDialog<int>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: text, keyboardType: TextInputType.number, autofocus: true, decoration: InputDecoration(hintText: '$min – $max')),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
          TextButton(
            onPressed: () {
              final int? v = int.tryParse(text.text.trim());
              Navigator.of(ctx).pop(v?.clamp(min, max));
            },
            child: const Text('تم'),
          ),
        ],
      ),
    );
  }

  List<int> _sizes(int total) => _bySize ? splitSizes(total: total, perChunk: _perChunk) : splitSizes(total: total, parts: _parts);

  Future<void> _start(Surah s) async {
    if (_starting) {
      return;
    }
    setState(() => _starting = true);
    try {
      openStage = 'فتح قاعدة البيانات';
      final List<Ayah> ayahs = await ref.read(surahAyahsProvider(s.id).future).timeout(const Duration(seconds: 30));
      openStage = 'فتح شاشة الحفظ';
      if (!mounted) {
        return;
      }
      final int to = _toFor(s);
      final List<MemChunk> chunks = buildChunks(_from - 1, to - 1, _sizes(to - _from + 1));
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (BuildContext _) => MemorizeGuideScreen(surah: s, ayahs: ayahs, chunks: chunks, reps: _reps)),
      );
      ref.invalidate(surahMasteryProvider(s.id));
      ref.invalidate(surahOverviewsProvider);
      ref.invalidate(statsProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text('تعذّر بدء الحفظ عند: $openStage'), Directionality(textDirection: TextDirection.ltr, child: Text('$e', maxLines: 3, overflow: TextOverflow.ellipsis))])));
      }
    } finally {
      if (mounted) {
        setState(() => _starting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Surah>? all = ref.watch(allSurahsProvider).value;
    final Surah? s = all == null ? null : _surah(all);
    return Scaffold(
      backgroundColor: MushafPalette.paperBottom,
      body: Column(
        children: <Widget>[
          MushafHeader(
            surahName: 'هيا نحفظ معاً',
            bannerPrefix: '',
            subtitle: 'اختر ما تحفظه، وكيف يُقسَّم، وكم مرة يتكرر',
            onBack: () => Navigator.of(context).maybePop(),
            actions: const <Widget>[],
          ),
          Expanded(
            child: MushafPaper(
              child: s == null ? const Center(child: RafiqLoader()) : _form(context, all!, s),
            ),
          ),
        ],
      ),
    );
  }

  Widget _form(BuildContext context, List<Surah> all, Surah s) {
    final int to = _toFor(s);
    final int total = to - _from + 1;
    final List<int> sizes = _sizes(total);
    final List<MemChunk> chunks = buildChunks(_from - 1, to - 1, sizes);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: staggerIn(<Widget>[
        _Section(
          title: '١. ما الذي تريد حفظه؟',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _pickSurah(all),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(color: MushafPalette.greenDeep, borderRadius: BorderRadius.circular(14), border: Border.all(color: MushafPalette.gold)),
                  child: Row(
                    children: <Widget>[
                      Expanded(child: Text('سورة ${s.nameAr}', style: const TextStyle(fontFamily: 'Amiri', fontSize: 24, fontWeight: FontWeight.w700, color: MushafPalette.goldLight))),
                      Text('${toArabicDigits(s.ayahCount)} آية', style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.white)),
                      const SizedBox(width: 8),
                      const Icon(Icons.unfold_more_rounded, color: MushafPalette.gold),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _Stepper(
                label: 'من الآية',
                value: _from,
                min: 1,
                max: s.ayahCount,
                onChanged: (int v) => setState(() {
                  _from = v;
                  if ((_to ?? 0) < v) {
                    _to = null;
                  }
                }),
                onTapValue: () async {
                  final int? v = await _askNumber('من الآية', 1, s.ayahCount, _from);
                  if (v != null) {
                    setState(() {
                      _from = v;
                      if ((_to ?? 0) < v) {
                        _to = null;
                      }
                    });
                  }
                },
              ),
              const SizedBox(height: 8),
              _Stepper(
                label: 'إلى الآية',
                value: to,
                min: _from,
                max: s.ayahCount,
                onChanged: (int v) => setState(() => _to = v),
                onTapValue: () async {
                  final int? v = await _askNumber('إلى الآية', _from, s.ayahCount, to);
                  if (v != null) {
                    setState(() => _to = v);
                  }
                },
              ),
            ],
          ),
        ),
        _Section(
          title: '٢. كيف يُقسَّم؟',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: _ModeChip(label: 'آيات في كل جزء', on: _bySize, onTap: () => setState(() => _bySize = true))),
                  const SizedBox(width: 8),
                  Expanded(child: _ModeChip(label: 'عدد الأجزاء', on: !_bySize, onTap: () => setState(() => _bySize = false))),
                ],
              ),
              const SizedBox(height: 10),
              if (_bySize)
                _Stepper(
                  label: 'آيات في كل جزء',
                  value: _perChunk,
                  min: 1,
                  max: total,
                  onChanged: (int v) => setState(() => _perChunk = v),
                  onTapValue: () async {
                    final int? v = await _askNumber('آيات في كل جزء', 1, total, _perChunk);
                    if (v != null) {
                      setState(() => _perChunk = v);
                    }
                  },
                )
              else
                _Stepper(
                  label: 'عدد الأجزاء',
                  value: _parts.clamp(1, total),
                  min: 1,
                  max: total,
                  onChanged: (int v) => setState(() => _parts = v),
                  onTapValue: () async {
                    final int? v = await _askNumber('عدد الأجزاء', 1, total, _parts);
                    if (v != null) {
                      setState(() => _parts = v);
                    }
                  },
                ),
              const SizedBox(height: 10),
              Text(
                '${toArabicDigits(total)} آية ⟵ ${toArabicDigits(chunks.length)} ${chunks.length == 1 ? 'جزء' : 'أجزاء'}',
                style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (int i = 0; i < chunks.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: MushafPalette.paperCard.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(10), border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.5))),
                      child: Text(
                        chunks[i].length == 1 ? '${toArabicDigits(i + 1)}: ${toArabicDigits(chunks[i].from + 1)}' : '${toArabicDigits(i + 1)}: ${toArabicDigits(chunks[i].from + 1)}–${toArabicDigits(chunks[i].to + 1)}',
                        style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.ink),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        _Section(
          title: '٣. كم مرة يُكرَّر كل جزء؟',
          child: _Stepper(
            label: 'عدد التكرارات',
            value: _reps,
            min: 1,
            max: 30,
            onChanged: (int v) => setState(() => _reps = v),
            onTapValue: () async {
              final int? v = await _askNumber('عدد التكرارات', 1, 30, _reps);
              if (v != null) {
                setState(() => _reps = v);
              }
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
          child: Text(
            'تقرأ كل جزء والنص أمامك بعدد المرات، ثم يختفي النص فتسمّعه من حفظك. إن أصبتَ انتقلتَ إلى ما بعده، وإن لم تُصب كرّرتَه مرتين ثم تابعتَ. وبعد كل جزء تسمّع كل ما حفظتَه قبله معه.',
            style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, height: 1.7, color: MushafPalette.mutedInk),
          ),
        ),
        PressScale(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _starting ? null : () => _start(s),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: <Color>[MushafPalette.goldLight, MushafPalette.gold]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: MushafPalette.goldDark),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 15),
                child: Center(
                  child: _starting
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                      : const Text('ابدأ الحفظ', style: TextStyle(fontFamily: 'Tajawal', fontSize: 18, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep)),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MushafPalette.paperCard.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: const TextStyle(fontFamily: 'Amiri', fontSize: 21, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: on ? MushafPalette.greenDeep : MushafPalette.paperCard.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.45)),
        ),
        child: Center(child: Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w800, color: on ? MushafPalette.goldLight : MushafPalette.ink))),
      ),
    );
  }
}

/// − value + ; tapping the number types it (long ranges such as 286 ayahs are not reachable one step at a time).
class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, required this.value, required this.min, required this.max, required this.onChanged, required this.onTapValue});

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final VoidCallback onTapValue;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, bool enabled, VoidCallback f) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? f : null,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: enabled ? MushafPalette.greenDeep : MushafPalette.greenDeep.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: MushafPalette.gold),
        ),
      );
    }

    return Row(
      children: <Widget>[
        Expanded(child: Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w700, color: MushafPalette.ink))),
        btn(Icons.remove_rounded, value > min, () => onChanged(value - 1)),
        InkWell(
          onTap: onTapValue,
          child: Container(
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            alignment: Alignment.center,
            child: Text(toArabicDigits(value), style: const TextStyle(fontFamily: 'Tajawal', fontSize: 22, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep)),
          ),
        ),
        btn(Icons.add_rounded, value < max, () => onChanged(value + 1)),
      ],
    );
  }
}

/// The entry used by the mushaf screens.
Future<void> openMemorizeSetup(BuildContext context, {int surahId = 1, int fromAyah = 1}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (BuildContext _) => MemorizeSetupScreen(surahId: surahId, fromAyah: fromAyah)),
  );
}
