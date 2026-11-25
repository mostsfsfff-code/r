import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/audio_capture_service.dart';
import '../../core/audio_engine/engine_providers.dart';
import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/recitation_session_controller.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import '../memorize_engine/widgets/recitation_widgets.dart';
import '../mistakes/mistake_log_screen.dart';
import '../mistakes/mistakes_here.dart';
import 'memorize_flow.dart';

/// "هيا نحفظ معاً": runs a [MemorizeFlow] with the recitation engine. Each step is one guided pass
/// (`RecitationSessionController.beginPass`): visible text to read, or hidden text to recite from memory.
class MemorizeGuideScreen extends ConsumerStatefulWidget {
  const MemorizeGuideScreen({super.key, required this.surah, required this.ayahs, required this.chunks, required this.reps});

  final Surah surah;
  final List<Ayah> ayahs;
  final List<MemChunk> chunks;
  final int reps;

  @override
  ConsumerState<MemorizeGuideScreen> createState() => _MemorizeGuideScreenState();
}

class _MemorizeGuideScreenState extends ConsumerState<MemorizeGuideScreen> with WidgetsBindingObserver {
  late final RecitationSessionController _c;
  late final MemorizeFlow _flow;
  final GlobalKey _curWordKey = GlobalKey();
  final ScrollController _scroll = ScrollController();
  Timer? _timer;
  String? _note;
  bool _transitioning = true;
  bool _paused = false;
  bool _done = false;
  String _followed = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _flow = MemorizeFlow(chunks: widget.chunks, reps: widget.reps);
    final RafiqDatabase database = ref.read(databaseProvider).value!;
    _c = RecitationSessionController(
      database: database,
      engine: ref.read(muaalemEngineProvider),
      capture: AudioCaptureService(),
      surah: widget.surah,
      ayahs: widget.ayahs,
      mode: EvaluationMode.memorize,
      engineAvailable: ref.read(modelPrepProvider).stage == PrepStage.ready,
      startAyahIndex: widget.chunks.first.from,
    );
    _c.addListener(_onController);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startStep());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _paused = true;
      _c.stopListening();
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _c.removeListener(_onController);
    _c.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A guided pass was read to its last ayah and judged: say how it went, then move the plan on.
  void _onController() {
    if (_transitioning || _done || !_c.passDone) {
      return;
    }
    _transitioning = true;
    final MemStep s = _flow.step;
    final bool clean = _c.passClean;
    _note = switch (s.kind) {
      StepKind.learn => s.rep < s.reps ? 'أحسنت، المرة ${toArabicDigits(s.rep)} من ${toArabicDigits(s.reps)}' : 'والآن سمّعه من حفظك',
      StepKind.relearn => s.rep < s.reps ? 'أحسنت، مرة أخرى' : 'لننتقل إلى ما بعده',
      StepKind.recall || StepKind.recallAll => clean ? 'أحسنت، حفظتَه' : 'لم يستقم من الحفظ. لنكرره مرتين',
    };
    _flow.completePass(clean: clean);
    if (mounted) {
      setState(() {});
    }
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) {
        return;
      }
      if (_flow.finished) {
        setState(() {
          _done = true;
          _note = null;
        });
        return;
      }
      _startStep();
    });
  }

  Future<void> _startStep() async {
    final MemStep s = _flow.step;
    await _c.beginPass(from: s.from, to: s.to, record: s.graded);
    if (!mounted) {
      return;
    }
    setState(() {
      _note = null;
      _transitioning = false;
    });
    if (!_paused && _c.engineAvailable) {
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 700), () {
        if (mounted && !_paused && !_transitioning && !_c.listening && !_c.busy) {
          _c.startListening();
        }
      });
    }
  }

  Future<void> _togglePause() async {
    if (_paused) {
      setState(() => _paused = false);
      if (_c.engineAvailable && !_c.listening && !_c.busy && !_transitioning) {
        await _c.startListening();
      }
    } else {
      setState(() => _paused = true);
      await _c.stopListening();
    }
  }

  /// Without the model the reader judges himself: the buttons stand in for the microphone.
  void _manual(bool clean) {
    if (_transitioning) {
      return;
    }
    final MemStep s = _flow.step;
    _c.markPassByHand(from: s.from, to: s.to, clean: clean);
  }

  Future<bool> _confirmExit() async {
    if (_done) {
      return true;
    }
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('إنهاء جلسة الحفظ؟'),
        content: const Text('لن تُستأنف هذه الجلسة من حيث توقفتَ.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('أكمل')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('إنهاء')),
        ],
      ),
    );
    return yes == true;
  }

  String _rangeText(int from, int to) => from == to ? 'الآية ${toArabicDigits(widget.ayahs[from].number)}' : 'الآيات ${toArabicDigits(widget.ayahs[from].number)}–${toArabicDigits(widget.ayahs[to].number)}';

  @override
  Widget build(BuildContext context) {
    final MemStep s = _flow.step;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        if (await _confirmExit() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, Widget? child) {
          return Scaffold(
            backgroundColor: MushafPalette.paperBottom,
            body: Column(
              children: <Widget>[
                MushafHeader(
                  surahName: widget.surah.nameAr,
                  subtitle: _done
                      ? 'اكتمل الحفظ'
                      : '${_rangeText(widget.chunks.first.from, widget.chunks.last.to)} • الجزء ${toArabicDigits(s.chunk + 1)} من ${toArabicDigits(widget.chunks.length)}',
                  onBack: () async {
                    if (await _confirmExit() && context.mounted) {
                      Navigator.of(context).pop();
                    }
                  },
                  actions: <Widget>[
                    if (!_done && !s.visible)
                      MushafHeaderAction(
                        icon: _c.showFirstLetter ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
                        tooltip: _c.showFirstLetter ? 'إخفاء أول حرف' : 'إظهار أول حرف تلميحًا',
                        onPressed: _c.toggleFirstLetter,
                      ),
                    if (!_done)
                      MushafHeaderAction(
                        icon: Icons.history_rounded,
                        tooltip: 'أخطائي هنا',
                        onPressed: () => showMistakesHere(
                          context,
                          ref,
                          ayahIds: <int>{for (int i = s.from; i <= s.to; i++) widget.ayahs[i].id},
                          title: '${_rangeText(s.from, s.to)} من سورة ${widget.surah.nameAr}',
                        ),
                      ),
                    if (!_done && _c.engineAvailable)
                      MushafHeaderAction(
                        icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        tooltip: _paused ? 'متابعة' : 'إيقاف مؤقت',
                        onPressed: _togglePause,
                      ),
                  ],
                ),
                Expanded(child: _done ? _Summary(flow: _flow, ayahs: widget.ayahs, chunks: widget.chunks, rangeText: _rangeText) : _body(context, s)),
                if (!_done) _dock(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _dock() {
    if (_c.engineAvailable) {
      return MushafDock(controller: _c);
    }
    final MemStep s = _flow.step;
    return MushafDockShell(
      child: s.graded
          ? Row(
              children: <Widget>[
                Expanded(child: _DockButton(label: 'لم أحفظه', filled: false, onTap: () => _manual(false))),
                const SizedBox(width: 10),
                Expanded(child: _DockButton(label: 'حفظتُه', filled: true, onTap: () => _manual(true))),
              ],
            )
          : _DockButton(label: 'أتممتُ المرة ${toArabicDigits(s.rep)} من ${toArabicDigits(s.reps)}', filled: true, onTap: () => _manual(true)),
    );
  }

  Widget _body(BuildContext context, MemStep s) {
    final String title;
    final String sub;
    switch (s.kind) {
      case StepKind.learn:
        title = 'اقرأ الجزء ${toArabicDigits(s.chunk + 1)}';
        sub = 'المرة ${toArabicDigits(s.rep)} من ${toArabicDigits(s.reps)} • النص أمامك';
      case StepKind.relearn:
        title = 'لنكرر ${s.from == widget.chunks[s.chunk].from ? 'الجزء ${toArabicDigits(s.chunk + 1)}' : 'الأجزاء ١–${toArabicDigits(s.chunk + 1)}'}';
        sub = 'مرة إضافية ${toArabicDigits(s.rep)} من ${toArabicDigits(s.reps)} • النص أمامك';
      case StepKind.recall:
        title = 'سمّع الجزء ${toArabicDigits(s.chunk + 1)} من حفظك';
        sub = 'النص مخفي • تنكشف الكلمة حين تقرؤها';
      case StepKind.recallAll:
        title = 'سمّع الأجزاء ١–${toArabicDigits(s.chunk + 1)} معًا من حفظك';
        sub = 'النص مخفي • ${_rangeText(s.from, s.to)}';
    }
    _follow(s);
    return MushafPaper(
      child: Stack(
        children: <Widget>[
          ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
            children: <Widget>[
              _PlanStrip(chunks: widget.chunks, current: s.chunk, weak: _flow.weakChunks),
              const SizedBox(height: 10),
              _StepBanner(title: title, sub: sub, hidden: !s.visible),
              const SizedBox(height: 6),
              _words(context, s),
            ],
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: _note != null
                ? _Note(icon: Icons.check_circle_rounded, text: _note!)
                : (_c.errorMessage != null || _c.liveHint != null)
                    ? _Note(icon: Icons.info_outline_rounded, text: _c.errorMessage ?? _c.liveHint!)
                    : (_paused && _c.engineAvailable)
                        ? const _Note(icon: Icons.pause_circle_outline_rounded, text: 'متوقف مؤقتًا. اضغط الميكروفون أو زر المتابعة.')
                        : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  /// Keeps the word being read on screen.
  void _follow(MemStep s) {
    final String key = '${_c.ayahIndex}:${_c.currentWordIndex}:${s.kind.name}:${s.rep}';
    if (key == _followed) {
      return;
    }
    _followed = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? ctx = _curWordKey.currentContext;
      if (mounted && ctx != null) {
        Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
      }
    });
  }

  Widget _words(BuildContext context, MemStep s) {
    final List<InlineSpan> spans = <InlineSpan>[];
    for (int ai = s.from; ai <= s.to; ai++) {
      final AyahProgress p = _c.progressFor(ai);
      final List<AyahWord> words = widget.ayahs[ai].words;
      for (int i = 0; i < words.length; i++) {
        final WordStatus st = p.statuses[i];
        final bool isCur = ai == _c.ayahIndex && i == p.currentWord && !p.complete;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: WordChip(
            paper: true,
            key: isCur ? _curWordKey : null,
            text: words[i].text,
            status: st,
            isCurrent: isCur,
            hidden: !s.visible && st == WordStatus.pending,
            showFirstLetter: _c.showFirstLetter,
            shakeToken: p.shakeTokens[i],
          ),
        ));
      }
      spans.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: _Medal(number: widget.ayahs[ai].number, done: p.complete)));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text.rich(TextSpan(children: spans), textDirection: TextDirection.rtl, textAlign: TextAlign.justify),
    );
  }
}

class _PlanStrip extends StatelessWidget {
  const _PlanStrip({required this.chunks, required this.current, required this.weak});

  final List<MemChunk> chunks;
  final int current;
  final Set<int> weak;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < chunks.length; i++)
            Container(
              width: 34,
              height: 34,
              margin: const EdgeInsets.only(left: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < current ? MushafPalette.correct.withValues(alpha: 0.2) : (i == current ? MushafPalette.greenDeep : MushafPalette.white.withValues(alpha: 0.4)),
                border: Border.all(color: weak.contains(i) ? MushafPalette.doubt : (i == current ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.5)), width: weak.contains(i) ? 2 : 1.3),
              ),
              child: Text(toArabicDigits(i + 1), style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, fontWeight: FontWeight.w800, color: i == current ? MushafPalette.goldLight : MushafPalette.ink)),
            ),
        ],
      ),
    );
  }
}

class _StepBanner extends StatelessWidget {
  const _StepBanner({required this.title, required this.sub, required this.hidden});

  final String title;
  final String sub;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: <Color>[MushafPalette.greenDeep, MushafPalette.greenMid]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MushafPalette.gold, width: 1.2),
      ),
      child: Row(
        children: <Widget>[
          Icon(hidden ? Icons.visibility_off_rounded : Icons.menu_book_rounded, color: MushafPalette.gold, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: const TextStyle(fontFamily: 'Amiri', fontSize: 21, fontWeight: FontWeight.w700, color: MushafPalette.goldLight)),
                Text(sub, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.white)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: MushafPalette.greenDeep.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafPalette.gold.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: MushafPalette.gold),
          const SizedBox(width: 10),
          Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14, height: 1.5, color: MushafPalette.white))),
        ],
      ),
    );
  }
}

class _Medal extends StatelessWidget {
  const _Medal({required this.number, required this.done});

  final int number;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      margin: const EdgeInsets.symmetric(horizontal: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: number > 99 ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: number > 99 ? BorderRadius.circular(20) : null,
        border: Border.all(color: MushafPalette.goldDark, width: 1.5),
        color: done ? MushafPalette.correct.withValues(alpha: 0.16) : MushafPalette.white.withValues(alpha: 0.35),
      ),
      child: Text(toArabicDigits(number), style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, fontWeight: FontWeight.w800, color: done ? MushafPalette.correct : MushafPalette.ink, height: 1.1)),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({required this.label, required this.filled, required this.onTap});

  final String label;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          gradient: filled ? const LinearGradient(colors: <Color>[MushafPalette.goldLight, MushafPalette.gold]) : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: MushafPalette.gold, width: 1.4),
        ),
        child: Center(child: Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w800, color: filled ? MushafPalette.greenDeep : MushafPalette.goldLight))),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.flow, required this.ayahs, required this.chunks, required this.rangeText});

  final MemorizeFlow flow;
  final List<Ayah> ayahs;
  final List<MemChunk> chunks;
  final String Function(int, int) rangeText;

  @override
  Widget build(BuildContext context) {
    final List<int> weak = flow.weakChunks.toList()..sort();
    return MushafPaper(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 30, 20, 30),
        children: <Widget>[
          const Icon(Icons.verified_rounded, size: 64, color: MushafPalette.correct),
          const SizedBox(height: 12),
          const Text('أتممتَ جلسة الحفظ، بارك الله فيك', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Amiri', fontSize: 27, fontWeight: FontWeight.w700, color: MushafPalette.greenDeep)),
          const SizedBox(height: 10),
          Text(
            '${toArabicDigits(chunks.length)} ${chunks.length == 1 ? 'جزء' : 'أجزاء'} • ${toArabicDigits(flow.recallPasses)} تسميعًا من الحفظ • ${toArabicDigits(flow.recallFailures)} منها احتاج إلى إعادة',
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14, height: 1.7, color: MushafPalette.mutedInk),
          ),
          const SizedBox(height: 18),
          if (weak.isEmpty)
            const Text('لم يتعثّر لسانك في أي جزء من الحفظ.', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w700, color: MushafPalette.correct))
          else ...<Widget>[
            const Text('أجزاء تحتاج إلى مراجعة:', style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w800, color: MushafPalette.ink)),
            const SizedBox(height: 6),
            for (final int k in weak)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: MushafPalette.white.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12), border: Border.all(color: MushafPalette.doubt.withValues(alpha: 0.7))),
                  child: Text('الجزء ${toArabicDigits(k + 1)} • ${rangeText(chunks[k].from, chunks[k].to)}', style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, color: MushafPalette.ink)),
                ),
              ),
          ],
          const SizedBox(height: 24),
          _DockButton(label: 'سجل أخطائي', filled: false, onTap: () => openMistakeLog(context)),
          const SizedBox(height: 10),
          _DockButton(label: 'إنهاء', filled: true, onTap: () => Navigator.of(context).pop()),
        ],
      ),
    );
  }
}
