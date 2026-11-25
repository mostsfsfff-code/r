import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/audio_capture_service.dart';
import '../../core/audio_engine/engine_providers.dart';
import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/database/database_providers.dart';
import '../../core/data/mushaf_lines.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_typography.dart';
import 'recitation_session_controller.dart';
import 'word_issue.dart';
import 'widgets/accuracy_sheet.dart';
import '../../core/theme/mushaf_palette.dart';
import 'widgets/mushaf_chrome.dart';
import 'widgets/recitation_widgets.dart';
import '../mistakes/mistake_log_screen.dart';
import '../mushaf/mushaf_page_layout.dart';
import '../mistakes/mistakes_here.dart';

/// Shared screen for the two modes:
///  - [EvaluationMode.recite]: live recitation and correction;
///  - [EvaluationMode.memorize]: hands-free "لنحفظ معاً" with hidden words.
class RecitationScreen extends ConsumerStatefulWidget {
  const RecitationScreen({
    super.key,
    required this.surah,
    required this.ayahs,
    required this.mode,
    this.startAyahIndex = 0,
  });

  final Surah surah;
  final List<Ayah> ayahs;
  final EvaluationMode mode;
  final int startAyahIndex;

  @override
  ConsumerState<RecitationScreen> createState() => _RecitationScreenState();
}

class _RecitationScreenState extends ConsumerState<RecitationScreen>
    with WidgetsBindingObserver {
  late final RecitationSessionController _controller;
  PageController? _pager;
  int _firstPage = 1;
  int _lastPage = 1;
  int _shownPage = 1;
  final GlobalKey _curWordKey = GlobalKey();
  String _followed = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final RafiqDatabase database = ref.read(databaseProvider).value!;
    final PrepState prep = ref.read(modelPrepProvider);
    _controller = RecitationSessionController(
      database: database,
      engine: ref.read(muaalemEngineProvider),
      capture: AudioCaptureService(),
      surah: widget.surah,
      ayahs: widget.ayahs,
      mode: widget.mode,
      engineAvailable: prep.stage == PrepStage.ready,
      startAyahIndex: widget.startAyahIndex,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Never keep the microphone and the model running in the background.
    if (state == AppLifecycleState.paused) {
      _controller.stopListening();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _pager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool memorize = widget.mode == EvaluationMode.memorize;
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    final MushafLines? mushaf = ref.watch(mushafLinesProvider).value;
    if (pages == null || mushaf == null) {
      return const Scaffold(backgroundColor: MushafPalette.paperBottom, body: Center(child: CircularProgressIndicator()));
    }
    if (_pager == null) {
      _firstPage = pages.pageOf(widget.surah.id, 1);
      _lastPage = pages.pageOf(widget.surah.id, widget.ayahs.length);
      _shownPage = pages.pageOf(widget.surah.id, widget.startAyahIndex + 1).clamp(_firstPage, _lastPage).toInt();
      _pager = PageController(initialPage: _shownPage - _firstPage);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final RecitationSessionController c = _controller;

        final bool hasIssues = c.hasIssuesAnywhere;
        final bool untouched = !c.listening && !c.ayahComplete && c.statuses.every((WordStatus st) => st == WordStatus.pending);
        _follow(c, pages);

        return Scaffold(
          backgroundColor: MushafPalette.paperBottom,
          body: Column(
            children: <Widget>[
              MushafHeader(
                surahName: widget.surah.nameAr,
                subtitle: 'الآية ${toArabicDigits(c.currentAyah.number)} من ${toArabicDigits(c.ayahs.length)}${pageText(ref, widget.surah.id, c.currentAyah.number)}',
                onBack: () => Navigator.of(context).maybePop(),
                actions: <Widget>[
                  if (memorize)
                    MushafHeaderAction(
                      icon: c.showFirstLetter ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
                      tooltip: c.showFirstLetter ? 'إخفاء أول حرف' : 'إظهار أول حرف تلميحًا',
                      onPressed: c.toggleFirstLetter,
                    ),
                  MushafHeaderAction(icon: Icons.tune_rounded, tooltip: 'إعدادات التلاوة', onPressed: () => showRecitationSettings(context, c)),
                  MushafHeaderAction(icon: Icons.replay_rounded, tooltip: 'إعادة الآية', onPressed: c.restartAyah),
                  MushafHeaderAction(
                    icon: Icons.history_rounded,
                    tooltip: 'أخطائي هنا',
                    onPressed: () => showMistakesHere(
                      context,
                      ref,
                      ayahIds: <int>{c.currentAyah.id},
                      title: 'الآية ${toArabicDigits(c.currentAyah.number)} من سورة ${widget.surah.nameAr}',
                    ),
                  ),
                  MushafHeaderAction(icon: Icons.fact_check_outlined, tooltip: 'سجل أخطائي', onPressed: () => openMistakeLog(context)),
                  MushafHeaderAction(icon: Icons.verified_outlined, tooltip: 'عن دقة التصحيح', onPressed: () => showAccuracySheet(context)),
                ],
              ),
              Expanded(
                child: MushafPaper(
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        child: PageView.builder(
                          controller: _pager,
                          itemCount: _lastPage - _firstPage + 1,
                          onPageChanged: (int i) => _shownPage = _firstPage + i,
                          itemBuilder: (BuildContext context, int i) => _page(context, c, mushaf, _firstPage + i, memorize),
                        ),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 180),
                        alignment: Alignment.topCenter,
                        child: _statusArea(c, memorize, hasIssues, untouched),
                      ),
                    ],
                  ),
                ),
              ),
              MushafDock(controller: c),
            ],
          ),
        );
      },
    );
  }

  /// The notes under the page (no overlay: the page above is resized, so no printed line is ever covered).
  Widget _statusArea(RecitationSessionController c, bool memorize, bool hasIssues, bool untouched) {
    final List<Widget> items = <Widget>[
      if (!c.engineAvailable) const _NoModelBanner(),
      if (c.errorMessage != null || c.liveHint != null)
        _StatusBanner(icon: Icons.info_outline_rounded, message: c.errorMessage ?? c.liveHint!)
      else if (hasIssues)
        const _StatusBanner(icon: Icons.touch_app_rounded, message: 'اضغط على أي كلمة ملوّنة أو مظلّلة لمعرفة السبب')
      else if (untouched)
        _StatusBanner(
          icon: Icons.mic_none_rounded,
          message: memorize ? 'الكلمات مخفية: اقرأها من حفظك لتنكشف. المس رقم آية لتبدأ منها، واضغط عليه مطوّلًا لتنتهي عندها.' : 'اقرأ بصوتك وستتلوّن الكلمات. المس رقم آية لتبدأ منها، واضغط عليه مطوّلًا لتنتهي عندها.',
        ),
      if (c.surahComplete)
        const _CompletionNote(text: 'أتممت السورة، بارك الله فيك')
      else if (c.rangeComplete)
        const _CompletionNote(text: 'أتممت المقطع الذي اخترته'),
    ];
    if (items.isEmpty) {
      return const SizedBox(width: double.infinity);
    }
    return Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: Column(mainAxisSize: MainAxisSize.min, children: items));
  }

  /// " • صفحة ٢٠٢" for the ayah on screen, from the Madinah mushaf page map (empty until it has loaded).
  String pageText(WidgetRef ref, int surah, int ayah) {
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    return pages == null ? '' : ' • صفحة ${toArabicDigits(pages.pageOf(surah, ayah))}';
  }

  /// Turns to the page of the ayah being recited (when the ayah changes) and keeps the current word on screen.
  void _follow(RecitationSessionController c, MushafPages pages) {
    final String key = '${c.ayahIndex}:${c.currentWordIndex}';
    if (key == _followed) {
      return;
    }
    final bool ayahChanged = !_followed.startsWith('${c.ayahIndex}:');
    _followed = key;
    if (!c.listening && !ayahChanged) {
      return;
    }
    final int target = pages.pageOf(widget.surah.id, c.currentAyah.number).clamp(_firstPage, _lastPage).toInt();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final PageController? pager = _pager;
      if (ayahChanged && pager != null && pager.hasClients && target != _shownPage) {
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

  /// One printed page of the mushaf. Ayat of this surah are live words (colours, taps); ayat of a neighbouring surah that
  /// share the printed page are shown dimmed, as in the book.
  Widget _page(BuildContext context, RecitationSessionController c, MushafLines mushaf, int page, bool memorize) {
    final List<MushafLine> lines = mushaf.page(page);
    final bool hasForeign = lines.any((MushafLine l) => l.segments.any((MushafSegment s) => s.surahId != widget.surah.id));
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
          for (final MushafSegment s in l.segments) {
            if (s.surahId == widget.surah.id && s.ayahNumber <= c.ayahs.length) {
              words.putIfAbsent(s.ayahId, () => <String>[for (final AyahWord w in c.ayahs[s.ayahNumber - 1].words) w.text]);
            }
          }
        }
        return MushafPageLayout(
          page: page,
          lines: lines,
          surahName: (int id) => ref.read(allSurahsProvider).value?[id - 1].nameAr ?? '',
          wordsOf: (int id) => words[id],
          wordBuilder: (BuildContext context, int ayahId, int i, String text, double fontSize) {
            if (ayahId ~/ 1000 != widget.surah.id) {
              return Text(text, softWrap: false, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: fontSize, height: 1.5, color: MushafPalette.mutedInk));
            }
            final int ai = ayahId % 1000 - 1;
            final AyahProgress p = c.progressFor(ai);
            final WordStatus st = p.statuses[i];
            final bool isCur = ai == c.ayahIndex && i == p.currentWord && !p.complete;
            final bool flagged = st == WordStatus.warning || st == WordStatus.incorrect || st == WordStatus.uncertain || st == WordStatus.tajweed;
            return WordChip(
              paper: true,
              fontSize: fontSize,
              key: isCur ? _curWordKey : null,
              text: text,
              status: st,
              isCurrent: isCur,
              hidden: memorize && (st == WordStatus.pending || st == WordStatus.incorrect || st == WordStatus.uncertain),
              showFirstLetter: c.showFirstLetter,
              shakeToken: p.shakeTokens[i],
              onTap: flagged ? () => _showWordIssues(context, c, ai, i) : null,
            );
          },
          markerBuilder: (BuildContext context, int ayahId, double size) {
            final int number = ayahId % 1000;
            if (ayahId ~/ 1000 != widget.surah.id) {
              return MushafAyahMedallion(number: number, size: size);
            }
            final int ai = number - 1;
            final AyahProgress p = c.progressFor(ai);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => c.jumpToAyah(ai),
              onLongPress: () {
                final String? note = c.toggleEndAyah(ai);
                if (note != null) {
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(SnackBar(content: Text(note)));
                }
              },
              child: MushafAyahMedallion(number: number, size: size, current: ai == c.ayahIndex, done: p.complete, isEnd: c.endAyahIndex == ai),
            );
          },
        );
      },
    );
  }

  void _showWordIssues(BuildContext context, RecitationSessionController c, int ai, int i) {
    final AyahProgress prog = c.progressFor(ai);
    final WordStatus status = prog.statuses[i];
    final bool isError = status == WordStatus.incorrect;
    final bool isUncertain = status == WordStatus.uncertain;
    final bool isTajweed = status == WordStatus.tajweed;
    final Color accent = isError ? RafiqColors.wordErrorText : RafiqColors.wordUncertainText;
    final String label = isError ? 'خطأ' : (isTajweed ? 'خطأ في التجويد' : (isUncertain ? 'غير حاسم' : 'تنبيه'));
    final List<WordIssue> issues = prog.issues[i] ??
        const <WordIssue>[
          WordIssue(
            category: 'ملاحظة',
            text: 'لاحظنا اختلافًا في نطق هذه الكلمة.',
            tip: 'أعد قراءتها ببطء ووضوح.',
          ),
        ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RafiqColors.surfaceCard,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.6),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const GoldSheetHandle(),
                  Text(
                    c.ayahs[ai].words[i].text,
                    textAlign: TextAlign.center,
                    style: RafiqText.quran.copyWith(fontSize: 34),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(label, style: RafiqText.caption.copyWith(color: accent, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 16),
                  for (int k = 0; k < issues.length; k++) ...<Widget>[
                    if (k > 0) const Divider(height: 24, color: RafiqColors.goldHairline),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(issues[k].category, style: RafiqText.caption.copyWith(color: accent, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(issues[k].text, style: RafiqText.body.copyWith(fontSize: 16, height: 1.6)),
                          const SizedBox(height: 4),
                          Text(issues[k].tip, style: RafiqText.secondary.copyWith(fontSize: 14, height: 1.6)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Slim, non-intrusive pill above the mic dock (noise gate / early stop / verdict notes).
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: MushafPalette.greenDeep.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafPalette.gold.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: MushafPalette.gold),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, height: 1.5, color: MushafPalette.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompletionNote extends StatelessWidget {
  const _CompletionNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.check_circle_rounded, color: MushafPalette.correct, size: 22),
            const SizedBox(width: 8),
            Text(
              text,
              style: const TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w700, color: MushafPalette.correct),
            ),
          ],
        ),
      ],
    );
  }
}

class _NoModelBanner extends StatelessWidget {
  const _NoModelBanner();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: _StatusBanner(
        icon: Icons.mic_off_rounded,
        message: 'التصحيح الصوتي غير متاح الآن. يمكنك تصفح المصحف والإحصائيات فقط.',
      ),
    );
  }
}
