import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/util/wav.dart';
import '../../core/util/zip_writer.dart';
import 'feedback_models.dart';

/// The objection records on the phone. One record = two files in the same folder, named by the app (never by the reader):
///   20261129-153012_S002A026W05_missed.json   everything: the word, the verdict, the reasons, all the evidence, the objection
///   20261129-153012_S002A026W05_missed.wav    the recording of the whole ayah (16 kHz mono) the word belongs to
/// stem = date-time + surah/ayah/word + kind: sorted by name they are sorted by time, and the name says what it is about.
class FeedbackStore {
  FeedbackStore._();

  static Future<Directory> dir() async {
    final Directory root = await getApplicationDocumentsDirectory();
    final Directory d = Directory(p.join(root.path, 'rafiq_feedback'));
    if (!await d.exists()) {
      await d.create(recursive: true);
    }
    return d;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String stemOf(DateTime t, WordSnapshot s, ObjectionKind k) =>
      '${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}_${s.key}_${k.code}';

  /// Saves an objection with the recording [pcm] of the ayah (16 kHz mono 16-bit; null = there is none). Returns the stem.
  static Future<FeedbackRecord> save({required WordSnapshot snapshot, required Objection objection, Int16List? pcm}) async {
    final Directory d = await dir();
    final DateTime now = DateTime.now();
    String stem = stemOf(now, snapshot, objection.kind);
    int n = 2;
    while (await File(p.join(d.path, '$stem.json')).exists()) {
      stem = '${stemOf(now, snapshot, objection.kind)}_$n'; // two objections to the same word in the same second
      n++;
    }
    String? wavPath;
    int wavBytes = 0;
    if (pcm != null && pcm.isNotEmpty) {
      final Uint8List wav = pcm16ToWav(pcm);
      wavPath = p.join(d.path, '$stem.wav');
      await File(wavPath).writeAsBytes(wav, flush: true);
      wavBytes = wav.length;
    }
    final Map<String, Object?> json = <String, Object?>{
      'record': stem,
      'created': now.toIso8601String(),
      ...snapshot.toJson(),
      'objection': objection.toJson(),
      'recording_file': wavPath == null ? null : '$stem.wav',
      'recording_missing_reason': wavPath == null ? 'لا يوجد تسجيل محفوظ لهذه الآية في هذه الجلسة' : null,
    };
    await File(p.join(d.path, '$stem.json')).writeAsString(const JsonEncoder.withIndent('  ').convert(json), flush: true);
    return FeedbackRecord(stem: stem, created: now, json: json, objection: objection, wavPath: wavPath, wavBytes: wavBytes);
  }

  /// All records, newest first.
  static Future<List<FeedbackRecord>> list() async {
    final Directory d = await dir();
    final List<FeedbackRecord> out = <FeedbackRecord>[];
    await for (final FileSystemEntity e in d.list()) {
      if (e is! File || !e.path.endsWith('.json')) {
        continue;
      }
      try {
        final Map<String, Object?> json = jsonDecode(await e.readAsString()) as Map<String, Object?>;
        final String stem = p.basenameWithoutExtension(e.path);
        final File wav = File(p.join(d.path, '$stem.wav'));
        final bool has = await wav.exists();
        out.add(FeedbackRecord(
          stem: stem,
          created: DateTime.tryParse(json['created'] as String? ?? '') ?? (await e.lastModified()),
          json: json,
          objection: Objection.fromJson((json['objection'] as Map<Object?, Object?>? ?? <Object?, Object?>{}).cast<String, Object?>()),
          wavPath: has ? wav.path : null,
          wavBytes: has ? await wav.length() : 0,
        ));
      } catch (_) {
        // a damaged file is skipped, never a crash
      }
    }
    out.sort((FeedbackRecord a, FeedbackRecord b) => b.created.compareTo(a.created));
    return out;
  }

  /// Deletes the record and its recording.
  static Future<void> delete(FeedbackRecord r) async {
    final Directory d = await dir();
    for (final String ext in <String>['json', 'wav']) {
      final File f = File(p.join(d.path, '${r.stem}.$ext'));
      if (await f.exists()) {
        await f.delete();
      }
    }
  }

  static Future<void> deleteAll() async {
    final Directory d = await dir();
    await for (final FileSystemEntity e in d.list()) {
      if (e is File) {
        await e.delete();
      }
    }
  }

  /// The text of one record, readable by a person and by the developer (also what the copy icon puts on the clipboard).
  static String copyText(FeedbackRecord r) {
    final StringBuffer b = StringBuffer()
      ..writeln('== اعتراض ${r.stem} ==')
      ..writeln('الكلمة: ${r.wordText}  (${r.key}: سورة ${r.surahName} • آية ${r.ayah} • كلمة ${r.wordNumber})')
      ..writeln('حكم التطبيق: ${r.verdictLabel}')
      ..writeln('الاعتراض: ${r.objection.kind.label}')
      ..writeln('النوع: ${(<String>[for (final String c in r.objection.categories) kObjectionCategories[c] ?? c]).join('، ')}')
      ..writeln('ملاحظة: ${r.objection.note.isEmpty ? '-' : r.objection.note}')
      ..writeln('التسجيل: ${r.wavPath == null ? 'لا يوجد' : '${r.stem}.wav (${r.audioSeconds.toStringAsFixed(1)} ث)'}')
      ..writeln()
      ..writeln('--- البيانات الكاملة (JSON) ---')
      ..writeln(const JsonEncoder.withIndent('  ').convert(r.json));
    return b.toString();
  }

  static String copyAllText(List<FeedbackRecord> all) => all.map(copyText).join('\n\n');

  /// ONE zip with every record, its recording, a readable index and a README for the developer. Returns the file.
  static Future<File> exportZip() async {
    final List<FeedbackRecord> all = await list();
    final ZipWriter zip = ZipWriter();
    final DateTime now = DateTime.now();
    zip.add('README.txt', utf8.encode(_readme(all, now)), time: now);
    zip.add('index.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(<Map<String, Object?>>[
      for (final FeedbackRecord r in all)
        <String, Object?>{
          'record': r.stem,
          'key': r.key,
          'word': r.wordText,
          'surah': r.surah,
          'ayah': r.ayah,
          'word_number': r.wordNumber,
          'app_verdict': r.verdictLabel,
          'objection': r.objection.kind.code,
          'categories': r.objection.categories,
          'recording': r.wavPath == null ? null : '${r.stem}.wav',
        },
    ])), time: now);
    for (final FeedbackRecord r in all) {
      zip.add('${r.stem}.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(r.json)), time: r.created);
      if (r.wavPath != null) {
        zip.add('${r.stem}.wav', await File(r.wavPath!).readAsBytes(), time: r.created);
      }
    }
    final Directory tmp = await getTemporaryDirectory();
    final String name = 'rafiq_feedback_${now.year}${_two(now.month)}${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}.zip';
    final File out = File(p.join(tmp.path, name));
    await out.writeAsBytes(zip.finish(), flush: true);
    return out;
  }

  static String _readme(List<FeedbackRecord> all, DateTime now) => '''Rafiq - objection records ($kFeedbackBuildTag)
Exported: ${now.toIso8601String()}
Records: ${all.length}

Each record is a pair of files with the same name:
  <date-time>_S<surah>A<ayah>W<word>_<kind>.json   the word, the app's verdict and WHY (every token: expected sound, what the model heard,
                                                  score and the thresholds it was compared with, tajweed events), the settings and the
                                                  reader's objection (kind: missed = judged correct but has a mistake,
                                                  false = judged wrong but is right, other = a note)
  <date-time>_S<surah>A<ayah>W<word>_<kind>.wav   the recording of the WHOLE ayah (16 kHz, mono, 16-bit); the word is at
                                                  audio.word_start_s .. audio.word_end_s inside it (seconds)
index.json lists them all.
Frames in the tokens are 25 per second from the start of the recording.
''';
}
