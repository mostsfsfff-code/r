import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_engine/audio_capture_service.dart';
import '../../core/audio_engine/engine_providers.dart';
import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/database/database_providers.dart';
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
import 'widgets/recitation_widgets.dart';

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
          appBar: AppBar(
            centerTitle: true,
            title: _TitlePill(
              surah: widget.surah.nameAr,
              ayah: toArabicDigits(c.currentAyah.number),
              subtitle: memorize ? 'لنحفظ معاً' : 'تلاوة وتصحيح',
            ),
            actions: <Widget>[
              if (memorize)
                IconButton(
                  tooltip: c.showFirstLetter ? 'إخفاء أول حرف' : 'إظهار أول حرف تلميحًا',
                  onPressed: c.toggleFirstLetter,
                  color: RafiqColors.goldPrimary,
                  icon: Icon(c.showFirstLetter ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded),
                ),
              IconButton(
                tooltip: 'إعادة الآية',
                onPressed: c.restartAyah,
                color: RafiqColors.goldPrimary,
                icon: const Icon(Icons.replay_rounded),
              ),
              IconButton(
                tooltip: 'عن دقة التصحيح',
                onPressed: () => showAccuracySheet(context),
                color: RafiqColors.goldPrimary,
                icon: const Icon(Icons.verified_outlined),
              ),
            ],
          ),
          body: RafiqBackground(
            child: SafeArea(
              child: Column(
                children: <Widget>[
                  _SurahProgress(controller: c),
                  _TajweedToggle(controller: c),
                  _HadrToggle(controller: c),
                  if (!c.engineAvailable) const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: _NoModelBanner()),
                  if (hasIssues)
                    const _Hint('اضغط على أي كلمة ملوّنة لمعرفة السبب')
                  else if (untouched)
                    _Hint(memorize
                        ? 'الكلمات مخفية: اقرأها من حفظك لتنكشف. المس رقم أي آية لتبدأ منها.'
                        : 'اقرأ بصوتك وستتلوّن الكلمات. المس رقم أي آية لتبدأ منها.'),
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(4, 2, 4, 4), // wide stage: the text gets the screen
                      decoration: BoxDecoration(
                        color: RafiqColors.surfaceStage,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: RafiqColors.goldFrame),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(6, 8, 6, 28),
                          itemCount: groups + 2,
                          itemBuilder: (BuildContext context, int index) {
                            if (index == 0) {
                              return _SurahHeader(name: widget.surah.nameAr);
                            }
                            if (index == groups + 1) {
                              return c.surahComplete
                                  ? const Padding(
                                      padding: EdgeInsets.only(top: 12),
                                      child: _CompletionNote(text: 'أتممت السورة، بارك الله فيك'),
                                    )
                                  : const SizedBox(height: 8);
                            }
                            return _group(context, c, index - 1, memorize);
                          },
                        ),
                      ),
                    ),
                  ),
                  _MicDock(controller: c),
                ],
              ),
            ),
          ),
        );
      },
    );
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
        final bool flagged = st == WordStatus.warning || st == WordStatus.incorrect || st == WordStatus.uncertain;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: WordChip(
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
          onTap: () => c.jumpToAyah(ai),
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
    final Color accent = isError ? RafiqColors.wordErrorText : RafiqColors.wordUncertainText;
    final String label = isError ? 'خطأ' : (isUncertain ? 'غير حاسم' : 'تنبيه');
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

/// Surah & ayah badge framed as an ornamental gold pill.
class _TitlePill extends StatelessWidget {
  const _TitlePill({required this.surah, required this.ayah, required this.subtitle});

  final String surah;
  final String ayah;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
          decoration: BoxDecoration(
            color: RafiqColors.surfaceCard,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: RafiqColors.goldHairlineStrong),
          ),
          child: Text(
            '$surah • آية $ayah',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RafiqText.surahTitle.copyWith(fontSize: 17),
          ),
        ),
        const SizedBox(height: 2),
        Text(subtitle, style: RafiqText.caption.copyWith(fontSize: 11.5)),
      ],
    );
  }
}

/// The user's checkbox: tajweed rules are judged only while it is ticked.
class _TajweedToggle extends StatelessWidget {
  const _TajweedToggle({required this.controller});

  final RecitationSessionController controller;

  @override
  Widget build(BuildContext context) {
    final bool on = controller.tajweedEnabled;
    return InkWell(
      onTap: () => controller.setTajweedEnabled(!on),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Row(
          children: <Widget>[
            Checkbox(
              value: on,
              onChanged: (bool? v) => controller.setTajweedEnabled(v ?? false),
              activeColor: RafiqColors.goldPrimary,
              visualDensity: VisualDensity.compact,
            ),
            Expanded(
              child: Text(
                on ? 'رصد أحكام التجويد: مفعّل' : 'رصد أحكام التجويد: متوقف (الحروف والحركات فقط)',
                style: RafiqText.secondary.copyWith(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The user's checkbox "حدر": ticked = fast-recitation path (letters and whole words only).
class _HadrToggle extends StatelessWidget {
  const _HadrToggle({required this.controller});

  final RecitationSessionController controller;

  @override
  Widget build(BuildContext context) {
    final bool on = controller.hadrEnabled;
    return InkWell(
      onTap: () => controller.setHadrEnabled(!on),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Row(
          children: <Widget>[
            Checkbox(
              value: on,
              onChanged: (bool? v) => controller.setHadrEnabled(v ?? false),
              activeColor: RafiqColors.goldPrimary,
              visualDensity: VisualDensity.compact,
            ),
            Expanded(
              child: Text(
                on ? 'حدر: مفعّل (تُرصد الحروف والكلمات فقط)' : 'حدر',
                style: RafiqText.secondary.copyWith(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, textAlign: TextAlign.center, style: RafiqText.caption.copyWith(fontSize: 14)),
    );
  }
}

/// Slim progress line: which ayah of the surah, plus previous / next.
class _SurahProgress extends StatelessWidget {
  const _SurahProgress({required this.controller});

  final RecitationSessionController controller;

  @override
  Widget build(BuildContext context) {
    final int total = controller.ayahs.length;
    final int number = controller.currentAyah.number;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(
        children: <Widget>[
          Text('${toArabicDigits(number)} / ${toArabicDigits(total)}', style: RafiqText.caption),
          const SizedBox(width: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: total <= 1 ? 1.0 : (controller.ayahIndex + 1) / total,
                minHeight: 3,
                color: RafiqColors.goldPrimary,
                backgroundColor: RafiqColors.progressTrack,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SurahHeader extends StatelessWidget {
  const _SurahHeader({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: <Widget>[
          const IslamicGoldDivider(),
          const SizedBox(height: 8),
          Text('سورة $name', textAlign: TextAlign.center, style: RafiqText.surahTitle.copyWith(fontSize: 26)),
          const SizedBox(height: 8),
          const IslamicGoldDivider(),
        ],
      ),
    );
  }
}

/// Ayah-end medallion (tap = start reciting from this ayah).
class _AyahMarker extends StatelessWidget {
  const _AyahMarker({required this.number, required this.current, required this.done, required this.onTap});

  final int number;
  final bool current;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ring = current ? RafiqColors.goldPrimary : RafiqColors.goldHairlineStrong;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ring, width: current ? 2 : 1.2),
          color: done ? RafiqColors.wordCorrectBg : null,
        ),
        child: Text(
          toArabicDigits(number),
          style: RafiqText.caption.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: done ? RafiqColors.wordCorrectText : RafiqColors.goldPrimary,
          ),
        ),
      ),
    );
  }
}

/// Status banner + floating 76 dp mic button (idle / recording / processing).
class _MicDock extends StatelessWidget {
  const _MicDock({required this.controller});

  final RecitationSessionController controller;

  @override
  Widget build(BuildContext context) {
    final RecitationSessionController c = controller;
    final bool processing = c.busy && !c.listening;
    final double? snr = (c.livePerf['snrDb'] as num?)?.toDouble();
    Color? dot;
    if (c.listening && snr != null) {
      dot = snr >= 18
          ? RafiqColors.wordCorrectText
          : (snr >= 8 ? RafiqColors.wordUncertainText : RafiqColors.wordErrorText);
    }
    final String caption = processing
        ? 'لحظة…'
        : (c.listening ? 'جارٍ الاستماع… اضغط للإيقاف' : 'اضغط على الميكروفون وابدأ القراءة');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (c.errorMessage != null || c.liveHint != null) ...<Widget>[
            _StatusBanner(icon: Icons.info_outline_rounded, message: c.errorMessage ?? c.liveHint!),
            const SizedBox(height: 10),
          ],
          AnimatedSize(
            duration: AppMotion.medium,
            child: c.listening
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: LiveWaveform(levels: c.levels, color: RafiqColors.goldPrimary),
                  )
                : const SizedBox(width: double.infinity),
          ),
          MicPulseButton(
            listening: c.listening,
            enabled: !c.busy,
            busy: processing,
            dotColor: dot,
            onPressed: c.toggleListening,
            tooltip: c.listening ? 'إيقاف' : 'ابدأ الاستماع',
          ),
          Text(caption, textAlign: TextAlign.center, style: RafiqText.caption.copyWith(fontSize: 14)),
        ],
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
        color: RafiqColors.surfaceCardElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: RafiqColors.goldHairline),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: RafiqColors.goldPrimary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RafiqText.secondary.copyWith(fontSize: 13.5, height: 1.5),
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
        const IslamicGoldDivider(),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.check_circle_rounded, color: RafiqColors.wordCorrectText, size: 22),
            const SizedBox(width: 8),
            Text(
              text,
              style: RafiqText.body.copyWith(fontWeight: FontWeight.w700, color: RafiqColors.wordCorrectText),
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
