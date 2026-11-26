import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/audio_capture_service.dart';
import '../../core/audio_engine/engine_providers.dart';
import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/data/mushaf_lines.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/recitation_session_controller.dart';
import '../memorize_engine/widgets/mushaf_chrome.dart';
import '../memorize_engine/widgets/recitation_widgets.dart';
import '../mistakes/mistake_log_screen.dart';
import '../mistakes/mistakes_here.dart';
import '../mushaf/mushaf_page_layout.dart';
import '../mushaf/page_physics.dart';
import '../mushaf/mushaf_reader_frame.dart';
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
  PageController? _pager;
  int _firstPage = 1;
  int _lastPage = 1;
  int _shownPage = 1;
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
    _pager?.dispose();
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

  /// The instruction of the current step, floated over the foot of the page.
  String _instruction(MemStep s) {
    switch (s.kind) {
      case StepKind.learn:
        return 'اقرأ الجزء ${toArabicDigits(s.chunk + 1)} • المرة ${toArabicDigits(s.rep)} من ${toArabicDigits(s.reps)}';
      case StepKind.relearn:
        return 'لنكرر ${s.from == widget.chunks[s.chunk].from ? 'الجزء ${toArabicDigits(s.chunk + 1)}' : 'الأجزاء ١–${toArabicDigits(s.chunk + 1)}'} • مرة ${toArabicDigits(s.rep)} من ${toArabicDigits(s.reps)}';
      case StepKind.recall:
        return 'سمّع الجزء ${toArabicDigits(s.chunk + 1)} من حفظك • النص مخفي';
      case StepKind.recallAll:
        return 'سمّع الأجزاء ١–${toArabicDigits(s.chunk + 1)} معًا من حفظك • النص مخفي';
    }
  }

  @override
  Widget build(BuildContext context) {
    final MemStep s = _flow.step;
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final MushafLines? mushaf = ref.watch(mushafLinesProvider).value;
    if (pages == null || mushaf == null) {
      return const Scaffold(backgroundColor: MushafPalette.paperBottom, body: Center(child: CircularProgressIndicator()));
    }
    if (_pager == null) {
      _firstPage = pages.pageOf(widget.surah.id, 1);
      _lastPage = pages.pageOf(widget.surah.id, widget.ayahs.length);
      _shownPage = pages.pageOf(widget.surah.id, widget.ayahs[widget.chunks.first.from].number).clamp(_firstPage, _lastPage).toInt();
      _pager = PageController(initialPage: _shownPage - _firstPage);
    }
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
          if (_done) {
            return Scaffold(
              backgroundColor: MushafPalette.paperBottom,
              body: Column(
                children: <Widget>[
                  MushafHeader(surahName: widget.surah.nameAr, subtitle: 'اكتمل الحفظ', onBack: () => Navigator.of(context).pop(), actions: const <Widget>[]),
                  Expanded(child: _Summary(flow: _flow, ayahs: widget.ayahs, chunks: widget.chunks, rangeText: _rangeText)),
                ],
              ),
            );
          }
          _follow(s, pages);
          final String? hint = _note ?? _c.errorMessage ?? _c.liveHint;
          final _NoteData note = _note != null
              ? _NoteData(Icons.check_circle_rounded, _note!)
              : (_c.errorMessage != null || _c.liveHint != null)
                  ? _NoteData(Icons.info_outline_rounded, hint!)
                  : (_paused && _c.engineAvailable)
                      ? const _NoteData(Icons.pause_circle_outline_rounded, 'متوقف مؤقتًا. اضغط الميكروفون أو زر المتابعة.')
                      : _NoteData(s.visible ? Icons.menu_book_rounded : Icons.visibility_off_rounded, _instruction(s));
          return Scaffold(
            backgroundColor: MushafPalette.paperBottom,
            body: MushafReaderFrame(
              title: widget.surah.nameAr,
              subtitle: 'الجزء ${toArabicDigits(s.chunk + 1)} من ${toArabicDigits(widget.chunks.length)} • ${_rangeText(s.from, s.to)}',
              onBack: () async {
                if (await _confirmExit() && context.mounted) {
                  Navigator.of(context).pop();
                }
              },
              actions: <Widget>[
                if (_c.engineAvailable) MushafBarAction(icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: _paused ? 'متابعة' : 'إيقاف مؤقت', onPressed: _togglePause),
                MushafBarMenu(
                  entries: <MushafMenuEntry>[
                    if (!s.visible)
                      MushafMenuEntry(
                        icon: _c.showFirstLetter ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
                        label: _c.showFirstLetter ? 'إخفاء أول حرف' : 'إظهار أول حرف تلميحًا',
                        onTap: _c.toggleFirstLetter,
                      ),
                    MushafMenuEntry(
                      icon: Icons.history_rounded,
                      label: 'أخطائي هنا',
                      onTap: () => showMistakesHere(
                        context,
                        ref,
                        ayahIds: <int>{for (int i = s.from; i <= s.to; i++) widget.ayahs[i].id},
                        title: '${_rangeText(s.from, s.to)} من سورة ${widget.surah.nameAr}',
                      ),
                    ),
                  ],
                ),
              ],
              pageBuilder: (BuildContext context, double fontScale) => PageView.builder(
                controller: _pager,
                physics: const MushafPagePhysics(),
                allowImplicitScrolling: true,
                itemCount: _lastPage - _firstPage + 1,
                onPageChanged: (int i) => _shownPage = _firstPage + i,
                itemBuilder: (BuildContext context, int i) => _page(context, mushaf, _firstPage + i, s, fontScale),
              ),
              bottom: _dock(s),
              floatingNote: _Note(icon: note.icon, text: note.text),
            ),
          );
        },
      ),
    );
  }

  Widget _dock(MemStep s) {
    if (_c.engineAvailable) {
      return MushafMiniDock(controller: _c);
    }
    return Center(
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

  /// Turns to the page of the ayah being read and keeps the word being read on screen.
  void _follow(MemStep s, MushafPages pages) {
    final String key = '${_c.ayahIndex}:${_c.currentWordIndex}:${s.kind.name}:${s.rep}';
    if (key == _followed) {
      return;
    }
    _followed = key;
    final int target = pages.pageOf(widget.surah.id, widget.ayahs[_c.ayahIndex].number).clamp(_firstPage, _lastPage).toInt();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final PageController? pager = _pager;
      if (pager != null && pager.hasClients && target != _shownPage) {
        final int index = target - _firstPage;
        if ((target - _shownPage).abs() > 1 || reduceMotion(context)) {
          pager.jumpToPage(index);
        } else {
          pager.animateToPage(index, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
        }
        _shownPage = target;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        final BuildContext? ctx = _curWordKey.currentContext;
        if (ctx == null) {
          return;
        }
        // Only a page taller than the screen scrolls (the nearest scrollable is that page's own vertical one).
        final ScrollableState scrollable = Scrollable.of(ctx);
        final RenderObject? box = ctx.findRenderObject();
        if (box != null && scrollable.position.maxScrollExtent > 0) {
          scrollable.position.ensureVisible(box, alignment: 0.5, duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
        }
      });
    });
  }

  /// One printed page of the mushaf. The ayat of the current step are live words; every other ayah on the page is calm
  /// (dimmed, and masked while the step is a recall from memory so nothing is given away).
  Widget _page(BuildContext context, MushafLines mushaf, int page, MemStep s, double fontScale) {
    final List<MushafLine> lines = mushaf.page(page);
    final bool hasForeign = lines.any((MushafLine l) => l.segments.any((MushafSegment g) => g.surahId != widget.surah.id));
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        final List<Ayah>? extra = hasForeign ? ref.watch(pageAyahsProvider(page)).value : const <Ayah>[];
        if (extra == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final Map<int, List<String>> words = <int, List<String>>{};
        for (final Ayah a in extra) {
          if (a.surahId != widget.surah.id) {
            words[a.id] = splitAyahWords(a.text);
          }
        }
        for (final MushafLine l in lines) {
          for (final MushafSegment g in l.segments) {
            if (g.surahId == widget.surah.id && g.ayahNumber <= widget.ayahs.length) {
              words.putIfAbsent(g.ayahId, () => <String>[for (final AyahWord w in widget.ayahs[g.ayahNumber - 1].words) w.text]);
            }
          }
        }
        bool live(int ayahId) => ayahId ~/ 1000 == widget.surah.id && ayahId % 1000 - 1 >= s.from && ayahId % 1000 - 1 <= s.to;
        return MushafPageLayout(
          page: page,
          fontScale: fontScale,
          lines: lines,
          surahName: (int id) => ref.read(allSurahsProvider).value?[id - 1].nameAr ?? '',
          wordsOf: (int id) => words[id],
          wordBuilder: (BuildContext context, int ayahId, int i, String text, double fontSize) {
            if (!live(ayahId)) {
              return Text(s.visible ? text : maskWord(text), softWrap: false, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: fontSize, height: 1.5, color: MushafPalette.mutedInk));
            }
            final int ai = ayahId % 1000 - 1;
            final AyahProgress p = _c.progressFor(ai);
            final WordStatus st = p.statuses[i];
            final bool isCur = ai == _c.ayahIndex && i == p.currentWord && !p.complete;
            return WordChip(
              paper: true,
              fontSize: fontSize,
              key: isCur ? _curWordKey : null,
              text: text,
              status: st,
              isCurrent: isCur,
              hidden: !s.visible && st == WordStatus.pending,
              showFirstLetter: _c.showFirstLetter,
              shakeToken: p.shakeTokens[i],
            );
          },
          markerBuilder: (BuildContext context, int ayahId, double size) {
            final int number = ayahId % 1000;
            if (!live(ayahId)) {
              return MushafAyahMedallion(number: number, size: size);
            }
            final int ai = number - 1;
            return MushafAyahMedallion(number: number, size: size, current: ai == _c.ayahIndex, done: _c.progressFor(ai).complete);
          },
        );
      },
    );
  }
}

class _NoteData {
  const _NoteData(this.icon, this.text);

  final IconData icon;
  final String text;
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: MushafPalette.greenDeep.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafPalette.gold.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 18, color: MushafPalette.gold),
          const SizedBox(width: 8),
          Flexible(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, height: 1.4, color: MushafPalette.white))),
        ],
      ),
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
        padding: const EdgeInsets.symmetric(vertical: 11),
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
