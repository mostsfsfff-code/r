import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../reciter/minshawi_bar.dart';
import 'package:flutter/services.dart';

import '../../core/audio_engine/scoring/scoring_engine.dart' show Tier;
import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/mushaf_ornaments.dart';
import '../../core/theme/mushaf_palette.dart';
import '../memorize_engine/recitation_session_controller.dart' show WordStatus;
import '../memorize_engine/word_issue.dart';
import 'feedback_center_screen.dart';
import 'feedback_models.dart';
import 'feedback_store.dart';
import 'word_explainer.dart';
import '../../core/data/madina_text.dart';

/// Opens the sheet of a word the reader pressed: the verdict, WHY (in plain Arabic and, below it, the raw evidence for the
/// developer), and the buttons: object to the verdict, copy everything, open the list of objections.
/// [audio] gives the recording of the word's ayah (16 kHz mono 16-bit) when there is one.
Future<void> showWordSheet(BuildContext context, {required WordSnapshot snapshot, required Int16List? Function() audio}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: MushafPalette.shade.withValues(alpha: 0.38),
    builder: (BuildContext sheetContext) => _WordSheet(snapshot: snapshot, audio: audio),
  );
}

Color _tierColor(Tier t) => switch (t) {
      Tier.ok => MushafPalette.correct,
      Tier.doubt => MushafPalette.doubt,
      Tier.error => MushafPalette.wrong,
    };

Color _statusColor(WordStatus s) => switch (s) {
      WordStatus.correct => MushafPalette.correct,
      WordStatus.incorrect => MushafPalette.wrong,
      WordStatus.tajweed => MushafPalette.doubt,
      WordStatus.uncertain => MushafPalette.doubt,
      WordStatus.warning => MushafPalette.doubt,
      WordStatus.pending => MushafPalette.mutedInk,
    };

class _WordSheet extends StatefulWidget {
  const _WordSheet({required this.snapshot, required this.audio});

  final WordSnapshot snapshot;
  final Int16List? Function() audio;

  @override
  State<_WordSheet> createState() => _WordSheetState();
}

class _WordSheetState extends State<_WordSheet> {
  List<FeedbackRecord> _mine = <FeedbackRecord>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final List<FeedbackRecord> all = await FeedbackStore.list();
    if (!mounted) {
      return;
    }
    setState(() => _mine = <FeedbackRecord>[for (final FeedbackRecord r in all) if (r.key == widget.snapshot.key) r]);
  }

  String _copyEverything(WordExplanation e) {
    final WordSnapshot s = widget.snapshot;
    final StringBuffer b = StringBuffer()
      ..writeln('== ${s.key} • ${s.wordText} • ${s.statusLabel} ==')
      ..writeln('سورة ${s.surahName} • الآية ${s.ayahNumber} • الكلمة ${s.wordIndex + 1} من ${s.wordCount}')
      ..writeln(e.headline)
      ..writeln(e.reasons.map((String r) => '- $r').join('\n'))
      ..writeln()
      ..writeln('--- المطوّر ---')
      ..writeln(developerText(s))
      ..writeln('--- JSON ---')
      ..writeln(const JsonEncoder.withIndent('  ').convert(s.toJson()));
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final WordSnapshot s = widget.snapshot;
    final WordExplanation e = explainWord(s);
    final Color sc = _statusColor(s.status);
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
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.of(context).padding.bottom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _header(s, sc),
                      const SizedBox(height: 14),
                      _whyCard(e, sc),
                      const SizedBox(height: 14),
                      if (e.rows.isNotEmpty) _tokensCard(e),
                      if (e.rows.isNotEmpty) const SizedBox(height: 14),
                      _developerCard(s),
                      const SizedBox(height: 14),
                      if (_mine.isNotEmpty) ...<Widget>[_existing(), const SizedBox(height: 14)],
                      _actions(e),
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

  Widget _header(WordSnapshot s, Color sc) {
    return Column(
      children: <Widget>[
        Text(MadinaText.word(s.wordText), textDirection: TextDirection.rtl, textAlign: TextAlign.center, style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 40, height: 1.7, color: MushafPalette.ink)),
        Text('سورة ${s.surahName} • الآية ${toArabicDigits(s.ayahNumber)} • الكلمة ${toArabicDigits(s.wordIndex + 1)} من ${toArabicDigits(s.wordCount)}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: MushafPalette.mutedInk)),
        MinshawiBar(surah: s.surahId, ayah: s.ayahNumber, word: s.wordIndex),
        MyVoiceButton(pcm: widget.audio(), startSec: s.startSec, endSec: s.endSec),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(color: sc.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16), border: Border.all(color: sc.withValues(alpha: 0.7), width: 1.2)),
          child: Text(s.statusLabel, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, fontWeight: FontWeight.w800, color: sc)),
        ),
      ],
    );
  }

  Widget _whyCard(WordExplanation e, Color sc) {
    return _Card(
      accent: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Label(icon: Icons.help_outline_rounded, text: 'لماذا؟'),
          const SizedBox(height: 6),
          Text(e.headline, style: TextStyle(fontFamily: 'Tajawal', fontSize: 15.5, fontWeight: FontWeight.w800, color: sc)),
          const SizedBox(height: 6),
          for (final String r in e.reasons)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(padding: const EdgeInsets.only(top: 8, left: 8), child: Icon(Icons.circle, size: 6, color: MushafPalette.goldDark)),
                  Expanded(child: Text(r, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, height: 1.6, color: MushafPalette.ink))),
                ],
              ),
            ),
          _fold('ما لا يستطيع التطبيق رصده جيدًا', <Widget>[
            for (final String l in e.limits) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $l', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, height: 1.5, color: MushafPalette.mutedInk))),
          ]),
        ],
      ),
    );
  }

  Widget _tokensCard(WordExplanation e) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Label(icon: Icons.graphic_eq_rounded, text: 'أصوات الكلمة (${toArabicDigits(e.rows.length)})'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final TokenRow r in e.rows)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: _tierColor(r.tier).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12), border: Border.all(color: _tierColor(r.tier).withValues(alpha: 0.7))),
                  child: Text(r.sym, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: 20, height: 1.4, color: MushafPalette.ink)),
                ),
            ],
          ),
          _fold('تفصيل كل صوت', <Widget>[
            for (final TokenRow r in e.rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(width: 10, height: 10, margin: const EdgeInsets.only(top: 6, left: 8), decoration: BoxDecoration(shape: BoxShape.circle, color: _tierColor(r.tier))),
                    Expanded(
                      child: Text('${r.sym} (${r.kind}): ${r.detail}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, height: 1.5, color: MushafPalette.ink)),
                    ),
                  ],
                ),
              ),
          ]),
        ],
      ),
    );
  }

  Widget _developerCard(WordSnapshot s) {
    return _Card(
      child: _fold('للمطوّر: الأدلة الخام والإعدادات', <Widget>[
        Directionality(
          textDirection: TextDirection.ltr,
          child: SelectableText(developerText(s), style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.5)),
        ),
      ], leading: Icons.code_rounded),
    );
  }

  Widget _existing() {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Label(icon: Icons.flag_rounded, text: 'اعتراضات محفوظة على هذه الكلمة (${toArabicDigits(_mine.length)})'),
          for (final FeedbackRecord r in _mine)
            Row(
              children: <Widget>[
                Expanded(child: Text('${r.objection.kind.label}${r.wavPath == null ? ' • بلا تسجيل' : ''}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: MushafPalette.ink))),
                IconButton(
                  tooltip: 'حذف هذا الاعتراض',
                  icon: Icon(Icons.delete_outline_rounded, color: MushafPalette.wrong),
                  onPressed: () async {
                    await FeedbackStore.delete(r);
                    await _load();
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _actions(WordExplanation e) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: MushafPalette.greenDeep, foregroundColor: MushafPalette.goldLight, minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: MushafPalette.gold, width: 1.4))),
          onPressed: () async {
            final FeedbackRecord? saved = await showObjectionSheet(context, snapshot: widget.snapshot, audio: widget.audio);
            if (saved != null) {
              await _load();
            }
          },
          icon: const Icon(Icons.flag_outlined),
          label: const Text('اعترض على هذا الحكم', style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: _copyEverything(e)));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نُسخ كل شيء: الحكم والأسباب والأدلة والـ JSON')));
                  }
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('نسخ كل شيء', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  final NavigatorState nav = Navigator.of(context);
                  nav.pop();
                  unawaited(nav.push<void>(MaterialPageRoute<void>(builder: (BuildContext context) => const FeedbackCenterScreen())));
                },
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('سجل الاعتراضات', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _fold(String title, List<Widget> children, {IconData leading = Icons.expand_more_rounded}) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 6),
        iconColor: MushafPalette.goldDark,
        collapsedIconColor: MushafPalette.goldDark,
        title: Text(title, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w800, color: MushafPalette.greenMid)),
        children: <Widget>[Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)],
      ),
    );
  }
}

/// The objection form: what is wrong with the verdict, in the reader's words. Saves the record and the recording (named
/// automatically) and returns it, or null if the reader closed the form.
Future<FeedbackRecord?> showObjectionSheet(BuildContext context, {required WordSnapshot snapshot, required Int16List? Function() audio}) {
  return showModalBottomSheet<FeedbackRecord>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: MushafPalette.shade.withValues(alpha: 0.38),
    builder: (BuildContext sheetContext) => _ObjectionSheet(snapshot: snapshot, audio: audio),
  );
}

class _ObjectionSheet extends StatefulWidget {
  const _ObjectionSheet({required this.snapshot, required this.audio});

  final WordSnapshot snapshot;
  final Int16List? Function() audio;

  @override
  State<_ObjectionSheet> createState() => _ObjectionSheetState();
}

class _ObjectionSheetState extends State<_ObjectionSheet> {
  ObjectionKind? _kind;
  final Set<String> _cats = <String>{};
  final Set<String> _flagged = <String>{};
  final TextEditingController _note = TextEditingController();
  bool _certain = true;
  bool _saving = false;

  /// The recording of the ayah, taken once when the form opens.
  late final Int16List? _pcm = widget.audio();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ObjectionKind? k = _kind;
    if (k == null || _saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      final FeedbackRecord r = await FeedbackStore.save(
        snapshot: widget.snapshot,
        objection: Objection(kind: k, categories: _cats.toList(), flaggedWrong: _flagged.toList(), note: _note.text.trim(), certain: _certain),
        pcm: _pcm,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.wavPath == null ? 'حُفظ الاعتراض (بلا تسجيل): ${r.stem}' : 'حُفظ الاعتراض والتسجيل: ${r.stem}')));
      Navigator.of(context).pop(r);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر الحفظ. تحقق من مساحة التخزين وأعد المحاولة.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final WordSnapshot s = widget.snapshot;
    final bool hasAudio = _pcm != null;
    final ObjectionKind? k = _kind;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[MushafPalette.paperTop, MushafPalette.paperBottom]),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        border: Border(top: BorderSide(color: MushafPalette.gold.withValues(alpha: 0.95), width: 2)),
      ),
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.of(context).padding.bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Center(child: OrnamentRule(width: 120)),
                  const SizedBox(height: 8),
                  Text('اعتراضك على حكم «${s.wordText}»', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 19, fontWeight: FontWeight.w800, color: MushafPalette.heading)),
                  Text('حكم التطبيق: ${s.statusLabel} • ${s.key}', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, color: MushafPalette.mutedInk)),
                  const SizedBox(height: 14),
                  for (final ObjectionKind o in ObjectionKind.values) _kindTile(o),
                  if (k == ObjectionKind.missedError) ...<Widget>[
                    const SizedBox(height: 12),
                    _sectionTitle('ما نوع الخطأ الذي فيها؟ (اختر ما ينطبق)'),
                    _categoryChips(),
                  ],
                  if (k == ObjectionKind.falseError) ...<Widget>[
                    const SizedBox(height: 12),
                    if (s.issues.isNotEmpty) ...<Widget>[
                      _sectionTitle('أي ملاحظة من ملاحظات التطبيق غير صحيحة؟'),
                      for (final WordIssue i in s.issues) _issueTile(i),
                    ] else ...<Widget>[
                      _sectionTitle('ما الذي ظنّه التطبيق خطأً؟'),
                      _categoryChips(),
                    ],
                  ],
                  if (k == ObjectionKind.other) ...<Widget>[const SizedBox(height: 12), _sectionTitle('الموضوع'), _categoryChips()],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _note,
                    minLines: 3,
                    maxLines: 6,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, color: MushafPalette.ink),
                    decoration: InputDecoration(
                      labelText: k == ObjectionKind.missedError ? 'ما الذي نطقتَه بالضبط؟ وأين الخطأ؟' : 'اشرح اعتراضك بالتفصيل',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _certain,
                    onChanged: (bool v) => setState(() => _certain = v),
                    title: Text('أنا متأكد من حكمي', style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, color: MushafPalette.ink)),
                    subtitle: Text('أطفئه إن لم تكن متأكدًا ليعرف المطوّر أن الاعتراض يحتاج مراجعة', style: TextStyle(fontFamily: 'Tajawal', color: MushafPalette.mutedInk)),
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: (hasAudio ? MushafPalette.correct : MushafPalette.doubt).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: <Widget>[
                        Icon(hasAudio ? Icons.mic_rounded : Icons.mic_off_rounded, color: hasAudio ? MushafPalette.correct : MushafPalette.doubt),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            hasAudio ? 'سيُحفظ تسجيل هذه الآية تلقائيًا مع الاعتراض، باسم مثل ${s.key}_… بلا تسميتك.' : 'لا يوجد تسجيل لهذه الآية في هذه الجلسة (لم تُقرأ بصوتك). سيُحفظ الاعتراض بلا صوت.',
                            style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, height: 1.5, color: MushafPalette.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: MushafPalette.greenDeep, foregroundColor: MushafPalette.goldLight, minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: MushafPalette.gold, width: 1.4))),
                    onPressed: k == null || _saving ? null : _save,
                    icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Icon(Icons.save_alt_rounded),
                    label: const Text('حفظ الاعتراض والتسجيل', style: TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, fontWeight: FontWeight.w800, color: MushafPalette.greenMid)));

  Widget _kindTile(ObjectionKind o) {
    final bool on = _kind == o;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: on ? MushafPalette.greenDeep : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() {
            _kind = o;
            _cats.clear();
            _flagged.clear();
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? MushafPalette.gold : MushafPalette.goldDark.withValues(alpha: 0.5), width: on ? 1.6 : 1.1)),
            child: Row(
              children: <Widget>[
                Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, color: on ? MushafPalette.goldLight : MushafPalette.goldDark),
                const SizedBox(width: 12),
                Expanded(child: Text(o.label, style: TextStyle(fontFamily: 'Tajawal', fontSize: 15.5, fontWeight: FontWeight.w800, color: on ? MushafPalette.goldLight : MushafPalette.ink))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryChips() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final MapEntry<String, String> c in kObjectionCategories.entries)
          FilterChip(
            label: Text(c.value, style: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700)),
            selected: _cats.contains(c.key),
            onSelected: (bool v) => setState(() => v ? _cats.add(c.key) : _cats.remove(c.key)),
          ),
      ],
    );
  }

  Widget _issueTile(WordIssue i) {
    final String id = '${i.category}: ${i.text}';
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: _flagged.contains(id),
      onChanged: (bool? v) => setState(() => v == true ? _flagged.add(id) : _flagged.remove(id)),
      title: Text(id, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, height: 1.5, color: MushafPalette.ink)),
      subtitle: Text('هذه الملاحظة غير صحيحة', style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: MushafPalette.mutedInk)),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.accent = false});

  final Widget child;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: MushafPalette.paperCard.withValues(alpha: accent ? 0.7 : 0.5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: (accent ? MushafPalette.gold : MushafPalette.goldDark).withValues(alpha: accent ? 0.9 : 0.35), width: accent ? 1.6 : 1.1),
      ),
      child: child,
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 19, color: MushafPalette.goldDark),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w800, color: MushafPalette.heading))),
      ],
    );
  }
}
