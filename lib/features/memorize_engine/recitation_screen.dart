import 'dart:async';
import 'dart:math' as math;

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
import '../mushaf/ayah_info_sheet.dart';
import '../mushaf/mushaf_page_layout.dart';
import '../mushaf/page_physics.dart';
import '../mushaf/page_prefetch.dart';
import '../mushaf/mushaf_reader_frame.dart';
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
  int? _pressedAyah;

  /// "تسميع": the words are hidden (a line in place of each word) and are revealed, coloured, as the reader recites them.
  bool _test = false;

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
      // Recitation / test: the reader may begin anywhere (any ayah, any word); the app finds the place by itself.
      autoLocate: widget.mode == EvaluationMode.recite,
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

        final bool hide = memorize || _test;
        final _Note? note = _noteFor(c, memorize, hasIssues, untouched);
        return Scaffold(
          backgroundColor: MushafPalette.paperBottom,
          body: MushafReaderFrame(
            title: widget.surah.nameAr,
            subtitle: 'الآية ${toArabicDigits(c.currentAyah.number)} من ${toArabicDigits(c.ayahs.length)}${pageText(ref, widget.surah.id, c.currentAyah.number)}',
            onBack: () => Navigator.of(context).maybePop(),
            actions: <Widget>[
              MushafBarMenu(
                entries: <MushafMenuEntry>[
                  if (memorize)
                    MushafMenuEntry(
                      icon: c.showFirstLetter ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
                      label: c.showFirstLetter ? 'إخفاء أول حرف' : 'إظهار أول حرف تلميحًا',
                      onTap: c.toggleFirstLetter,
                    ),
                  MushafMenuEntry(icon: Icons.tune_rounded, label: 'إعدادات التلاوة', onTap: () => showRecitationSettings(context, c)),
                  MushafMenuEntry(
                    icon: Icons.history_rounded,
                    label: 'أخطائي هنا',
                    onTap: () => showMistakesHere(
                      context,
                      ref,
                      ayahIds: <int>{c.currentAyah.id},
                      title: 'الآية ${toArabicDigits(c.currentAyah.number)} من سورة ${widget.surah.nameAr}',
                    ),
                  ),
                  MushafMenuEntry(icon: Icons.fact_check_outlined, label: 'سجل أخطائي', onTap: () => openMistakeLog(context)),
                  MushafMenuEntry(icon: Icons.verified_outlined, label: 'عن دقة التصحيح', onTap: () => showAccuracySheet(context)),
                ],
              ),
            ],
            pageBuilder: (BuildContext context, double fontScale) => PageView.builder(
              controller: _pager,
              physics: const MushafPagePhysics(),
              allowImplicitScrolling: true,
              itemCount: _lastPage - _firstPage + 1,
              onPageChanged: (int i) {
                _shownPage = _firstPage + i;
                _warmAround(_shownPage, mushaf);
              },
              itemBuilder: (BuildContext context, int i) => _page(context, c, mushaf, _firstPage + i, hide, fontScale),
            ),
            bottom: MushafMiniDock(
              controller: c,
              leading: memorize
                  ? DockAction(icon: c.showFirstLetter ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded, label: 'تلميح', active: c.showFirstLetter, onTap: c.toggleFirstLetter)
                  : DockAction(icon: _test ? Icons.visibility_off_rounded : Icons.record_voice_over_rounded, label: 'تسميع', active: _test, onTap: () => setState(() => _test = !_test)),
              trailing: DockAction(icon: Icons.replay_rounded, label: 'إعادة', onTap: c.restartAyah),
            ),
            // The hint / verdict / error line floats over the foot of the page (where the page number sits): the page is never resized.
            floatingNote: note == null ? null : TimedNote(noteKey: note.text, child: _StatusBanner(icon: note.icon, message: note.text)),
          ),
        );
      },
    );
  }

  /// The single short line floated over the foot of the page.
  _Note? _noteFor(RecitationSessionController c, bool memorize, bool hasIssues, bool untouched) {
    if (c.errorMessage != null || c.liveHint != null) {
      return _Note(Icons.info_outline_rounded, c.errorMessage ?? c.liveHint!);
    }
    if (c.surahComplete) {
      return const _Note(Icons.check_circle_rounded, 'أتممت السورة، بارك الله فيك');
    }
    if (c.rangeComplete) {
      return const _Note(Icons.check_circle_rounded, 'أتممت المقطع الذي اخترته');
    }
    if (!c.engineAvailable) {
      return const _Note(Icons.mic_off_rounded, 'التصحيح الصوتي غير متاح الآن، يمكنك تصفح المصحف فقط');
    }
    if (hasIssues && !c.listening) {
      return const _Note(Icons.touch_app_rounded, 'اضغط على أي كلمة ملوّنة أو مظلّلة لمعرفة السبب');
    }
    if (untouched) {
      if (memorize) {
        return const _Note(Icons.mic_none_rounded, 'الكلمات مخفية: اقرأها من حفظك لتنكشف • اضغط مطوّلًا على آية لمعلوماتها');
      }
      return _Note(
        Icons.mic_none_rounded,
        _test ? 'التسميع: اضغط «ابدأ القراءة» وسمِّع من أي آية أو كلمة، وسيتابع معك التطبيق' : 'اضغط «ابدأ القراءة» واقرأ من أي موضع؛ يتعرّف عليه التطبيق ويتابع معك',
      );
    }
    return null;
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
  Widget _page(BuildContext context, RecitationSessionController c, MushafLines mushaf, int page, bool memorize, double fontScale) {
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
            words[a.id] = splitAyahWordsForDisplay(a.text);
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
          fontScale: fontScale,
          quarterAt: ref.read(mushafPagesProvider).value?.quarterStartingAt,
          lines: lines,
          surahName: (int id) => ref.read(allSurahsProvider).value?[id - 1].nameAr ?? '',
          wordsOf: (int id) => words[id],
          highlightAyahId: _pressedAyah,
          // A long press on an ayah of this surah: the ayah is shaded as one band and its information opens.
          onAyahLongPress: (int id) => _showAyahInfo(c, id),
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
              child: MushafAyahMedallion(number: number, size: size, current: ai == c.ayahIndex, done: p.complete, isEnd: c.endAyahIndex == ai),
            );
          },
        );
      },
    );
  }

  /// Measures the words of the pages around [page] ahead of the swipe (the first layout of a page is the costly one).
  void _warmAround(int page, MushafLines mushaf) {
    final List<String> words = <String>[];
    for (int p = math.max(_firstPage, page - 2); p <= math.min(_lastPage, page + 2); p++) {
      for (final MushafLine l in mushaf.page(p)) {
        for (final MushafSegment g in l.segments) {
          if (g.surahId != widget.surah.id || g.ayahNumber > widget.ayahs.length) {
            continue;
          }
          final List<AyahWord> w = widget.ayahs[g.ayahNumber - 1].words;
          for (int i = g.from; i < g.to && i < w.length; i++) {
            words.add(w[i].text);
          }
        }
      }
    }
    unawaited(warmWordWidths(words));
  }

  /// What a LONG press on an ayah opens: the ayah is shaded as one band and its information sheet comes up; the actions
  /// are the ones that matter while reciting (start here, stop here, my mistakes).
  Future<void> _showAyahInfo(RecitationSessionController c, int ayahId) async {
    final int ai = ayahId % 1000 - 1;
    if (ayahId ~/ 1000 != widget.surah.id || ai < 0 || ai >= c.ayahs.length) {
      return;
    }
    final MushafPages? pages = ref.read(mushafPagesProvider).value;
    setState(() => _pressedAyah = ayahId);
    await showAyahInfoSheet(
      context,
      surah: widget.surah,
      ayahNumber: ai + 1,
      page: pages?.pageOf(widget.surah.id, ai + 1) ?? 1,
      actions: <AyahInfoAction>[
        AyahInfoAction(label: 'ابدأ من هنا', icon: Icons.mic_rounded, primary: true, onTap: () => c.jumpToAyah(ai)),
        AyahInfoAction(
          label: c.endAyahIndex == ai ? 'إلغاء الوقوف' : 'الوقوف هنا',
          icon: Icons.flag_rounded,
          onTap: () {
            final String? note = c.toggleEndAyah(ai);
            if (note != null && mounted) {
              ScaffoldMessenger.of(context)
                ..clearSnackBars()
                ..showSnackBar(SnackBar(content: Text(note)));
            }
          },
        ),
        AyahInfoAction(
          label: 'أخطائي',
          icon: Icons.history_rounded,
          onTap: () => showMistakesHere(context, ref, ayahIds: <int>{ayahId}, title: 'الآية ${toArabicDigits(ai + 1)} من سورة ${widget.surah.nameAr}'),
        ),
      ],
    );
    if (mounted) {
      setState(() => _pressedAyah = null);
    }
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
                          if (issues[k].want != null) _ContrastRow(want: issues[k].want!, got: issues[k].got, gotColor: accent),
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

/// "Required / heard" pair of a finding, in the Quran font so a bare harakah or a letter pair is unmistakable.
class _ContrastRow extends StatelessWidget {
  const _ContrastRow({required this.want, required this.gotColor, this.got});

  final String want;
  final String? got;
  final Color gotColor;

  static Widget _chip(String label, String glyph, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(label, style: RafiqText.caption.copyWith(color: color)),
        Text(glyph, style: RafiqText.quran.copyWith(fontSize: 30, color: color)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final String? heard = got;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _chip('المطلوب', want, RafiqColors.wordCorrectText),
          if (heard != null) ...<Widget>[
            const SizedBox(width: 28),
            _chip('سُمع', heard, gotColor),
          ],
        ],
      ),
    );
  }
}

/// A short line of the dock: icon + text.
class _Note {
  const _Note(this.icon, this.text);

  final IconData icon;
  final String text;
}

/// Slim pill floated over the foot of the page.
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.icon, required this.message});

  final IconData icon;
  final String message;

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
          Flexible(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, height: 1.4, color: MushafPalette.white),
            ),
          ),
        ],
      ),
    );
  }
}
