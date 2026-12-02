import '../../core/audio_engine/muaalem/muaalem_engine.dart' show TokenDiag;
import '../memorize_engine/recitation_session_controller.dart' show WordStatus;
import '../memorize_engine/word_issue.dart';

/// Identifies the build in every record (so a record can be matched with the code that produced the verdict).
const String kFeedbackBuildTag = 'rafiq-2026-11-29';

/// What the app knew about ONE word at the moment the reader pressed it: the text, the verdict, the reasons, and all the evidence.
class WordSnapshot {
  const WordSnapshot({
    required this.surahId,
    required this.surahName,
    required this.ayahNumber,
    required this.wordIndex,
    required this.wordCount,
    required this.wordText,
    required this.phonemes,
    required this.ayahWords,
    required this.status,
    required this.verified,
    required this.issues,
    required this.tokens,
    required this.ayahDecoded,
    required this.ayahExpected,
    required this.perf,
    required this.tajweedOn,
    required this.level,
    required this.audioSeconds,
    this.startSec,
    this.endSec,
  });

  final int surahId;
  final String surahName;
  final int ayahNumber;

  /// 0-based.
  final int wordIndex;
  final int wordCount;
  final String wordText;

  /// The expected sounds of the word (QPS script) as the judge uses them.
  final String phonemes;
  final List<String> ayahWords;
  final WordStatus status;

  /// true = decided by a full-context pass.
  final bool verified;
  final List<WordIssue> issues;
  final List<TokenDiag> tokens;

  /// What the model heard for the WHOLE ayah (free decode), and what was expected.
  final String ayahDecoded;
  final String ayahExpected;
  final Map<String, Object?> perf;
  final bool tajweedOn;
  final String level;

  /// Length of the saved audio of this ayah in seconds (null = no recording of it).
  final double? audioSeconds;

  /// Where the word was heard inside the ayah's audio (seconds), from the first and last token it was aligned to.
  final double? startSec;
  final double? endSec;

  /// S002A026W05: the same label in the file names, the objection list and the copied text.
  String get key => 'S${surahId.toString().padLeft(3, '0')}A${ayahNumber.toString().padLeft(3, '0')}W${(wordIndex + 1).toString().padLeft(2, '0')}';

  String get statusLabel => switch (status) {
        WordStatus.correct => 'صحيحة',
        WordStatus.incorrect => 'خطأ',
        WordStatus.tajweed => 'خطأ في حكم تجويد',
        WordStatus.uncertain => 'غير حاسم',
        WordStatus.warning => 'تنبيه',
        WordStatus.pending => 'لم تُحكم بعد',
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'key': key,
        'surah': surahId,
        'surah_name': surahName,
        'ayah': ayahNumber,
        'word_number': wordIndex + 1,
        'words_in_ayah': wordCount,
        'word_text': wordText,
        'ayah_text': ayahWords.join(' '),
        'expected_sounds': phonemes,
        'verdict': <String, Object?>{
          'status': status.name,
          'label': statusLabel,
          'decided_by_full_context_pass': verified,
          'findings': <Map<String, Object?>>[
            for (final WordIssue i in issues)
              <String, Object?>{'category': i.category, 'text': i.text, 'tip': i.tip, 'certain': i.hard, 'expected': i.want, 'heard': i.got},
          ],
        },
        'tokens': <Map<String, Object?>>[for (final TokenDiag t in tokens) t.toJson()],
        'ayah_free_decode': ayahDecoded,
        'ayah_expected_sounds': ayahExpected,
        'audio': <String, Object?>{'ayah_seconds': audioSeconds, 'word_start_s': startSec, 'word_end_s': endSec, 'sample_rate': 16000},
        'settings': <String, Object?>{'tajweed_rules_judged': tajweedOn, 'sensitivity': level},
        'engine': perf,
        'build': kFeedbackBuildTag,
      };
}

/// What the reader disagrees with.
enum ObjectionKind {
  /// The word was judged correct but has a mistake.
  missedError('missed', 'رُصدت صحيحة وفيها خطأ'),

  /// The word was judged wrong (or doubtful) but is right, or does not have that mistake.
  falseError('false', 'رُصدت خطأ وليس فيها هذا الخطأ'),

  /// Anything else the developer should know.
  other('other', 'ملاحظة أخرى');

  const ObjectionKind(this.code, this.label);

  final String code;
  final String label;

  static ObjectionKind fromCode(String c) => ObjectionKind.values.firstWhere((ObjectionKind k) => k.code == c, orElse: () => ObjectionKind.other);
}

/// The kinds of mistake the reader can point to (the same list for "it has this mistake" and "it does not").
const Map<String, String> kObjectionCategories = <String, String>{
  'harakah': 'الحركة (فتحة/ضمة/كسرة)',
  'letter': 'الحرف (إبدال/حذف)',
  'shadda': 'الشدّة',
  'sukun': 'السكون',
  'madd': 'المدّ (طوله)',
  'ghunna': 'الغنّة',
  'ikhfa_idgham': 'الإخفاء / الإدغام / الإقلاب',
  'qalqala': 'القلقلة',
  'tafkhim': 'التفخيم والترقيق',
  'word': 'كلمة ناقصة / مكرّرة / مبدّلة',
  'waqf': 'الوقف / آخر الآية',
  'noise': 'الصوت لم يُسمع جيدًا / ضوضاء',
  'other': 'أخرى',
};

class Objection {
  const Objection({required this.kind, required this.categories, required this.note, this.flaggedWrong = const <String>[], this.certain = true});

  final ObjectionKind kind;
  final List<String> categories;
  final String note;

  /// For [ObjectionKind.falseError]: the findings of the app the reader says are wrong.
  final List<String> flaggedWrong;
  final bool certain;

  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.code,
        'kind_label': kind.label,
        'categories': categories,
        'categories_labels': <String>[for (final String c in categories) kObjectionCategories[c] ?? c],
        'findings_the_reader_says_are_wrong': flaggedWrong,
        'note': note,
        'reader_is_certain': certain,
      };

  static Objection fromJson(Map<String, Object?> j) => Objection(
        kind: ObjectionKind.fromCode(j['kind'] as String? ?? 'other'),
        categories: <String>[for (final Object? c in (j['categories'] as List<Object?>? ?? const <Object?>[])) c! as String],
        flaggedWrong: <String>[for (final Object? c in (j['findings_the_reader_says_are_wrong'] as List<Object?>? ?? const <Object?>[])) c! as String],
        note: j['note'] as String? ?? '',
        certain: j['reader_is_certain'] as bool? ?? true,
      );
}

/// A saved objection: the JSON file and (when there was one) the recording, both named from the same stem.
class FeedbackRecord {
  const FeedbackRecord({required this.stem, required this.created, required this.json, required this.objection, this.wavPath, this.wavBytes = 0});

  /// 20261129-153012_S002A026W05_missed
  final String stem;
  final DateTime created;
  final Map<String, Object?> json;
  final Objection objection;
  final String? wavPath;
  final int wavBytes;

  String get key => (json['key'] as String?) ?? '';
  String get wordText => (json['word_text'] as String?) ?? '';
  int get surah => (json['surah'] as int?) ?? 0;
  String get surahName => (json['surah_name'] as String?) ?? '';
  int get ayah => (json['ayah'] as int?) ?? 0;
  int get wordNumber => (json['word_number'] as int?) ?? 0;
  String get verdictLabel => ((json['verdict'] as Map<Object?, Object?>?)?['label'] as String?) ?? '';
  double get audioSeconds => wavBytes <= 44 ? 0 : (wavBytes - 44) / 32000.0;
}
