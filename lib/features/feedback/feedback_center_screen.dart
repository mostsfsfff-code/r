import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/tajweed/arabic_text.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/mushaf_palette.dart';
import 'feedback_models.dart';
import 'feedback_store.dart';
import '../../core/theme/rafiq_loader.dart';
import '../../core/data/madina_text.dart';

/// Every objection the reader made, newest first: one card per word with its verdict, objection, notes and recording; a copy icon and a
/// delete icon on each card, and at the top: copy everything, send everything (one zip with all the records and recordings), delete all.
class FeedbackCenterScreen extends StatefulWidget {
  const FeedbackCenterScreen({super.key});

  @override
  State<FeedbackCenterScreen> createState() => _FeedbackCenterScreenState();
}

class _FeedbackCenterScreenState extends State<FeedbackCenterScreen> {
  List<FeedbackRecord>? _records;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final List<FeedbackRecord> r = await FeedbackStore.list();
    if (mounted) {
      setState(() => _records = r);
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _copyAll() async {
    final List<FeedbackRecord> all = _records ?? <FeedbackRecord>[];
    if (all.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: FeedbackStore.copyAllText(all)));
    _toast('نُسخت ${toArabicDigits(all.length)} اعتراضات بكل بياناتها');
  }

  Future<void> _export() async {
    if (_busy || (_records ?? <FeedbackRecord>[]).isEmpty) {
      return;
    }
    setState(() => _busy = true);
    try {
      final File zip = await FeedbackStore.exportZip();
      await Share.shareXFiles(<XFile>[XFile(zip.path, mimeType: 'application/zip')], subject: 'اعتراضات رفيق', text: 'سجل الاعتراضات مع التسجيلات (${_records!.length})');
    } catch (_) {
      _toast('تعذّر التصدير. تحقق من المساحة وأعد المحاولة.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('حذف')),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _deleteAll() async {
    if ((_records ?? <FeedbackRecord>[]).isEmpty || !await _confirm('حذف كل الاعتراضات؟', 'ستُحذف كل السجلات والتسجيلات الصوتية ولا يمكن التراجع.')) {
      return;
    }
    await FeedbackStore.deleteAll();
    await _load();
  }

  Future<void> _deleteOne(FeedbackRecord r) async {
    if (!await _confirm('حذف اعتراض «${r.wordText}»؟', 'سيُحذف السجل وتسجيله الصوتي ولا يمكن التراجع.')) {
      return;
    }
    await FeedbackStore.delete(r);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final List<FeedbackRecord>? all = _records;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(all == null ? 'سجل الاعتراضات' : 'سجل الاعتراضات (${toArabicDigits(all.length)})'),
          actions: <Widget>[
            IconButton(tooltip: 'نسخ كل شيء', onPressed: _copyAll, icon: const Icon(Icons.copy_all_rounded)),
            IconButton(
              tooltip: 'إرسال الكل (ملف واحد بالتسجيلات)',
              onPressed: _busy ? null : _export,
              icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Icon(Icons.ios_share_rounded),
            ),
            IconButton(tooltip: 'حذف الكل', onPressed: _deleteAll, icon: const Icon(Icons.delete_sweep_rounded)),
            const SizedBox(width: 4),
          ],
        ),
        body: all == null
            ? const Center(child: RafiqLoader())
            : all.isEmpty
                ? _empty()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                    itemCount: all.length,
                    separatorBuilder: (BuildContext _, int __) => const SizedBox(height: 12),
                    itemBuilder: (BuildContext context, int i) => FadeSlideIn(delay: Duration(milliseconds: 40 * (i < 8 ? i : 8)), child: _card(all[i])),
                  ),
      ),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.fact_check_outlined, size: 56, color: MushafPalette.goldDark),
              const SizedBox(height: 14),
              Text('لا توجد اعتراضات بعد', style: TextStyle(fontFamily: 'Tajawal', fontSize: 18, fontWeight: FontWeight.w800, color: MushafPalette.greenDeep)),
              const SizedBox(height: 8),
              Text('أثناء التلاوة اضغط على أي كلمة لتعرف لماذا حُكم عليها بما حُكم، ثم اضغط «اعترض» إن لم توافق. يُحفظ تسجيل الآية تلقائيًا.', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, height: 1.7, color: MushafPalette.mutedInk)),
            ],
          ),
        ),
      );

  Widget _card(FeedbackRecord r) {
    final Color kc = switch (r.objection.kind) {
      ObjectionKind.missedError => MushafPalette.wrong,
      ObjectionKind.falseError => MushafPalette.doubt,
      ObjectionKind.other => MushafPalette.mutedInk,
    };
    final String when = '${r.created.year}-${r.created.month.toString().padLeft(2, '0')}-${r.created.day.toString().padLeft(2, '0')} ${r.created.hour.toString().padLeft(2, '0')}:${r.created.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
      decoration: BoxDecoration(
        color: MushafPalette.paperCard.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: MushafPalette.goldDark.withValues(alpha: 0.4), width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(MadinaText.word(r.wordText), textDirection: TextDirection.rtl, style: TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 28, height: 1.6, color: MushafPalette.ink)),
                    Text('سورة ${r.surahName} • آية ${toArabicDigits(r.ayah)} • كلمة ${toArabicDigits(r.wordNumber)}', style: TextStyle(fontFamily: 'Tajawal', fontSize: 13, color: MushafPalette.mutedInk)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'نسخ هذا الاعتراض',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: FeedbackStore.copyText(r)));
                  _toast('نُسخ الاعتراض ببياناته الكاملة');
                },
                icon: Icon(Icons.copy_rounded, color: MushafPalette.greenMid),
              ),
              IconButton(tooltip: 'حذف هذا الاعتراض', onPressed: () => _deleteOne(r), icon: Icon(Icons.delete_outline_rounded, color: MushafPalette.wrong)),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              _chip('حكم التطبيق: ${r.verdictLabel}', MushafPalette.greenMid),
              _chip(r.objection.kind.label, kc),
              if (!r.objection.certain) _chip('غير متأكد', MushafPalette.doubt),
              _chip(r.wavPath == null ? 'بلا تسجيل' : 'تسجيل ${r.audioSeconds.toStringAsFixed(1)} ث', r.wavPath == null ? MushafPalette.mutedInk : MushafPalette.correct),
            ],
          ),
          if (r.objection.categories.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(<String>[for (final String c in r.objection.categories) kObjectionCategories[c] ?? c].join(' • '), style: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, fontWeight: FontWeight.w700, color: MushafPalette.ink)),
          ],
          if (r.objection.note.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(r.objection.note, style: TextStyle(fontFamily: 'Tajawal', fontSize: 14, height: 1.6, color: MushafPalette.ink)),
          ],
          const SizedBox(height: 6),
          Text('${r.stem}  •  $when', textDirection: TextDirection.ltr, style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: MushafPalette.mutedInk)),
        ],
      ),
    );
  }

  Widget _chip(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withValues(alpha: 0.6))),
        child: Text(t, style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, fontWeight: FontWeight.w800, color: c)),
      );
}
