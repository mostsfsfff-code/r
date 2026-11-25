import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/audio_capture_service.dart';
import '../../core/audio_engine/engine_providers.dart';
import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/database/database_providers.dart';
import '../../core/data/mushaf_pages.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/animated_widgets.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/gold_divider.dart';
import '../../core/theme/rafiq_background.dart';
import '../../core/theme/rafiq_colors.dart';
import '../../core/theme/rafiq_typography.dart';
import 'recitation_session_controller.dart';
import 'word_issue.dart';
import 'widgets/accuracy_sheet.dart';
import '../../core/theme/mushaf_palette.dart';
import 'widgets/mushaf_chrome.dart';
import 'widgets/recitation_widgets.dart';
import '../mistakes/mistake_log_screen.dart';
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
  final ScrollController _scroll = ScrollController();
  final GlobalKey _curWordKey = GlobalKey();
  String _followed = '';
  static const int _groupSize = 6;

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
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool memorize = widget.mode == EvaluationMode.memorize;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final RecitationSessionController c = _controller;

        final bool hasIssues = c.hasIssuesAnywhere;
        final bool untouched = !c.listening && !c.ayahComplete && c.statuses.every((WordStatus st) => st == WordStatus.pending);
        _follow(c);
        final int groups = (c.ayahs.length + _groupSize - 1) ~/ _groupSize;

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
                  child: Stack(
                    children: <Widget>[
                      ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 34),
                        itemCount: groups + 2,
                        itemBuilder: (BuildContext context, int index) {
                          if (index == 0) {
                            return MushafPageHeader(surahName: widget.surah.nameAr, showBasmala: widget.surah.id != 1 && widget.surah.id != 9);
                          }
                          if (index == groups + 1) {
                            return c.surahComplete
                                ? const Padding(padding: EdgeInsets.only(top: 12), child: _CompletionNote(text: 'أتممت السورة، بارك الله فيك'))
                                : c.rangeComplete
                                    ? const Padding(padding: EdgeInsets.only(top: 12), child: _CompletionNote(text: 'أتممت المقطع الذي اخترته'))
                                    : const SizedBox(height: 8);
                          }
                          return _group(context, c, index - 1, memorize);
                        },
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 6,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (!c.engineAvailable) const _NoModelBanner(),
                            if (c.errorMessage != null || c.liveHint != null) _StatusBanner(icon: Icons.info_outline_rounded, message: c.errorMessage ?? c.liveHint!)
                            else if (hasIssues) const _StatusBanner(icon: Icons.touch_app_rounded, message: 'اضغط على أي كلمة ملوّنة أو مظلّلة لمعرفة السبب')
                            else if (untouched)
                              _StatusBanner(
                                icon: Icons.mic_none_rounded,
                                message: memorize ? 'الكلمات مخفية: اقرأها من حفظك لتنكشف. المس رقم آية لتبدأ منها، واضغط عليه مطوّلًا لتنتهي عندها.' : 'اقرأ بصوتك وستتلوّن الكلمات. المس رقم آية لتبدأ منها، واضغط عليه مطوّلًا لتنتهي عندها.',
                              ),
                          ],
                        ),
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

  /// " • صفحة ٢٠٢" for the ayah on screen, from the Madinah mushaf page map (empty until it has loaded).
  String pageText(WidgetRef ref, int surah, int ayah) {
    final MushafPages? pages = ref.watch(mushafPagesProvider).value;
    return pages == null ? '' : ' • صفحة ${toArabicDigits(pages.pageOf(surah, ayah))}';
  }

  /// Keeps the word being recited on screen (and jumps across the surah when the ayah changes).
  void _follow(RecitationSessionController c) {
    final String key = '${c.ayahIndex}:${c.currentWordIndex}';
    if (key == _followed) {
      return;
    }
    final bool ayahChanged = !_followed.startsWith('${c.ayahIndex}:');
    _followed = key;
    if (!c.listening && !ayahChanged) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      void ensure() {
        final BuildContext? ctx = _curWordKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.3,
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      }

      if (_curWordKey.currentContext != null) {
        ensure();
      } else if (_scroll.hasClients) {
        final int groups = (c.ayahs.length + _groupSize - 1) ~/ _groupSize;
        final double target = _scroll.position.maxScrollExtent * (c.ayahIndex ~/ _groupSize) / (groups <= 1 ? 1 : groups);
        _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ensure();
          }
        });
      }
    });
  }

  /// A run of ayahs flowing like a printed mushaf page: words are inline, each ayah ends with its number medallion.
  Widget _group(BuildContext context, RecitationSessionController c, int g, bool memorize) {
    final int from = g * _groupSize;
    final int to = (from + _groupSize) > c.ayahs.length ? c.ayahs.length : from + _groupSize;
    final List<InlineSpan> spans = <InlineSpan>[];
    for (int ai = from; ai < to; ai++) {
      final AyahProgress p = c.progressFor(ai);
      final List<AyahWord> words = c.ayahs[ai].words;
      final bool isCurrentAyah = ai == c.ayahIndex;
      for (int i = 0; i < words.length; i++) {
        final WordStatus st = p.statuses[i];
        final bool isCur = isCurrentAyah && i == p.currentWord && !p.complete;
        final bool flagged = st == WordStatus.warning || st == WordStatus.incorrect || st == WordStatus.uncertain || st == WordStatus.tajweed;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: WordChip(
            paper: true,
            key: isCur ? _curWordKey : null,
            text: words[i].text,
            status: st,
            isCurrent: isCur,
            hidden: memorize && (st == WordStatus.pending || st == WordStatus.incorrect || st == WordStatus.uncertain),
            showFirstLetter: c.showFirstLetter,
            shakeToken: p.shakeTokens[i],
            onTap: flagged ? () => _showWordIssues(context, c, ai, i) : null,
          ),
        ));
      }
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _AyahMarker(
          number: c.ayahs[ai].number,
          current: isCurrentAyah,
          done: p.complete,
          isEnd: c.endAyahIndex == ai,
          onTap: () => c.jumpToAyah(ai),
          onLongPress: () {
            final String? note = c.toggleEndAyah(ai);
            if (note != null) {
              ScaffoldMessenger.of(context)
                ..clearSnackBars()
                ..showSnackBar(SnackBar(content: Text(note)));
            }
          },
        ),
      ));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text.rich(
        TextSpan(children: spans),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.justify,
      ),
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

/// Ayah-end medallion (tap = start reciting from this ayah): gold ring, green once the ayah is done.
class _AyahMarker extends StatelessWidget {
  const _AyahMarker({required this.number, required this.current, required this.done, required this.isEnd, required this.onTap, required this.onLongPress});

  final int number;
  final bool current;
  final bool done;

  /// The reader chose to stop at this ayah (small gold flag on the medallion).
  final bool isEnd;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          _medallion(),
          if (isEnd)
            const Positioned(top: -7, right: -2, child: Icon(Icons.flag_rounded, size: 17, color: MushafPalette.goldDark)),
        ],
      ),
    );
  }

  Widget _medallion() {
    return Container(
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      margin: const EdgeInsets.symmetric(horizontal: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: number > 99 ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: number > 99 ? BorderRadius.circular(20) : null,
        border: Border.all(color: current ? MushafPalette.current : MushafPalette.goldDark, width: current ? 2.4 : 1.5),
        color: done ? MushafPalette.correct.withValues(alpha: 0.16) : MushafPalette.white.withValues(alpha: 0.35),
      ),
      child: Text(
        toArabicDigits(number),
        style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, fontWeight: FontWeight.w800, color: done ? MushafPalette.correct : MushafPalette.ink, height: 1.1),
      ),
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
