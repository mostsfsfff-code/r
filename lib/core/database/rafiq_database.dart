import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../data/quran_seed.dart';
import '../tajweed/arabic_text.dart';
import '../tajweed/phonetic_script_builder.dart';
import '../tajweed/tajweed_analyzer.dart';
import '../tajweed/tajweed_rule.dart';
import 'models.dart';

/// The word rows (text shown, phonemes, tajweed rules) of some ayat: pure Dart, no database, so it runs in a BACKGROUND isolate.
/// [ayahs] = [[ayah id, ayah text], ...]. Analysing all the words of a long surah (6 000 for Al-Baqara) used to run on the UI thread
/// the first time a surah was opened: the app froze for that long (and again whenever a recitation moved to another surah).
List<Map<String, Object?>> buildWordRows(List<List<Object?>> ayahs) {
  final List<Map<String, Object?>> rows = <Map<String, Object?>>[];
  for (final List<Object?> a in ayahs) {
    final int ayahId = a[0]! as int;
    final List<String> words = splitAyahWords(a[1]! as String);
    final List<String> shown = madinahWords(words); // what is drawn; the analysis below uses the original text
    for (int w = 0; w < words.length; w++) {
      final bool isLast = w == words.length - 1;
      final ArabicLetter? nextFirst = isLast ? null : firstSoundLetter(words[w + 1]);
      final List<TajweedRule> rules = analyzeTajweedRules(
        letters: parseArabicWord(words[w]),
        isAyahEnd: isLast,
        nextFirst: nextFirst,
      );
      rows.add(<String, Object?>{
        'ayah_id': ayahId,
        'position': w,
        'text': shown[w],
        'phonemes': buildPhoneticScript(words[w], atWaqf: isLast),
        'rules': rules.map((TajweedRule r) => r.code).join(','),
      });
    }
  }
  return rows;
}

/// Mastery value (0-100) from which an ayah counts as mastered.
const int kMasteredThreshold = 80;

class RafiqDatabase {
  Database? _db;

  /// Bump when the seeded content (text, phonemes, rules) changes.
  static const int _dbVersion = 3; // 2: all 114 surahs (words are built lazily per surah); 3: Madinah-mushaf tanween marks in the shown word text

  Future<void> open() async {
    if (_db != null) {
      return;
    }
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final String path = p.join(dir.path, 'rafiq.db');
    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (Database db, int version) async {
        await _createSchema(db);
        await _seedContent(db, await loadSurahSeeds());
      },
      onUpgrade: (Database db, int oldVersion, int newVersion) async {
        // Progress (memorization_progress, tajweed_mistakes) is keyed by surah*1000+ayah and survives.
        await db.execute('DELETE FROM words');
        await db.execute('DELETE FROM ayahs');
        await db.execute('DELETE FROM surahs');
        await _seedContent(db, await loadSurahSeeds());
      },
    );
  }

  Future<void> close() async {
    _closing = true;
    final Database? db = _db;
    _db = null;
    if (db != null) {
      await db.close();
    }
  }

  Database _requireDb() {
    final Database? db = _db;
    if (db == null) {
      throw StateError('RafiqDatabase is not open');
    }
    return db;
  }

  // ---------------------------------------------------------------- schema

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
CREATE TABLE surahs (
  id INTEGER PRIMARY KEY,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  revelation TEXT NOT NULL,
  ayah_count INTEGER NOT NULL
)''');
    await db.execute('''
CREATE TABLE ayahs (
  id INTEGER PRIMARY KEY,
  surah_id INTEGER NOT NULL,
  ayah_number INTEGER NOT NULL,
  text TEXT NOT NULL,
  UNIQUE (surah_id, ayah_number)
)''');
    await db.execute('''
CREATE TABLE words (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ayah_id INTEGER NOT NULL,
  position INTEGER NOT NULL,
  text TEXT NOT NULL,
  phonemes TEXT NOT NULL,
  rules TEXT NOT NULL,
  UNIQUE (ayah_id, position)
)''');
    await db.execute('''
CREATE TABLE memorization_progress (
  ayah_id INTEGER PRIMARY KEY,
  mastery INTEGER NOT NULL DEFAULT 0,
  attempts INTEGER NOT NULL DEFAULT 0,
  words_checked INTEGER NOT NULL DEFAULT 0,
  words_correct INTEGER NOT NULL DEFAULT 0,
  tajweed_checked INTEGER NOT NULL DEFAULT 0,
  tajweed_passed INTEGER NOT NULL DEFAULT 0,
  last_practiced INTEGER
)''');
    await db.execute('''
CREATE TABLE tajweed_mistakes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ayah_id INTEGER NOT NULL,
  word_position INTEGER NOT NULL,
  word_text TEXT NOT NULL,
  rule_type TEXT NOT NULL,
  message TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  created_at_iso TEXT NOT NULL
)''');
    await db.execute(
      'CREATE INDEX idx_mistakes_rule ON tajweed_mistakes (rule_type)',
    );
  }

  static Future<void> _seedContent(Database db, List<SurahSeed> seeds) async {
    final Batch batch = db.batch();
    for (final SurahSeed surah in seeds) {
      batch.insert('surahs', <String, Object?>{
        'id': surah.id,
        'name_ar': surah.nameAr,
        'name_en': surah.nameEn,
        'revelation': surah.revelation,
        'ayah_count': surah.ayahs.length,
      });
      for (int a = 0; a < surah.ayahs.length; a++) {
        batch.insert('ayahs', <String, Object?>{
          'id': surah.id * 1000 + a + 1,
          'surah_id': surah.id,
          'ayah_number': a + 1,
          'text': surah.ayahs[a],
        });
      }
    }
    await batch.commit(noResult: true);
  }

  /// Words (phonemes + tajweed rules) of one surah are built the first time it is opened for recitation: seeding
  /// all 77 000 words of the Quran at install would freeze a weak phone for many seconds.
  Future<void> _ensureWords(Database db, int surahId) {
    // one build per surah at a time (the background warm-up and a recitation may ask for the same surah together)
    return _building[surahId] ??= _buildWords(db, surahId).whenComplete(() => _building.remove(surahId));
  }

  final Map<int, Future<void>> _building = <int, Future<void>>{};
  bool _closing = false;

  /// Builds, in the background, the words of every surah that has none yet (one at a time, with pauses): a recitation that moves to
  /// another surah then finds its words ready instead of waiting for them.
  Future<void> warmAllWords() async {
    for (int s = 1; s <= 114; s++) {
      if (_closing) {
        return;
      }
      try {
        await _ensureWords(_requireDb(), s);
      } catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> _buildWords(Database db, int surahId) async {
    final List<Map<String, Object?>> have = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM words w JOIN ayahs a ON a.id = w.ayah_id WHERE a.surah_id = ?',
      <Object?>[surahId],
    );
    if (((have.first['n'] ?? 0) as num).toInt() > 0) {
      return;
    }
    final List<Map<String, Object?>> ayahRows = await db.query(
      'ayahs',
      where: 'surah_id = ?',
      whereArgs: <Object?>[surahId],
      orderBy: 'ayah_number ASC',
    );
    final List<List<Object?>> input = <List<Object?>>[
      for (final Map<String, Object?> row in ayahRows) <Object?>[row['id'], row['text']],
    ];
    final List<Map<String, Object?>> rows = await Isolate.run(() => buildWordRows(input));
    final Batch batch = db.batch();
    for (final Map<String, Object?> row in rows) {
      batch.insert('words', row);
    }
    await batch.commit(noResult: true);
  }

  /// The ayat of one mushaf page: ids in [fromId, toId) (id = surah * 1000 + ayah, so id order is reading order).
  Future<List<Ayah>> getAyahRange(int fromId, int toId) async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.query(
      'ayahs',
      where: 'id >= ? AND id < ?',
      whereArgs: <Object?>[fromId, toId],
      orderBy: 'id ASC',
    );
    return <Ayah>[
      for (final Map<String, Object?> r in rows)
        Ayah(id: r['id'] as int, surahId: r['surah_id'] as int, number: r['ayah_number'] as int, text: r['text'] as String, words: const <AyahWord>[]),
    ];
  }

  /// Every ayah (text only), for the full-text search index.
  Future<List<Ayah>> getAllAyahTexts() async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.query('ayahs', orderBy: 'id ASC');
    return <Ayah>[
      for (final Map<String, Object?> r in rows)
        Ayah(id: r['id'] as int, surahId: r['surah_id'] as int, number: r['ayah_number'] as int, text: r['text'] as String, words: const <AyahWord>[]),
    ];
  }

  /// Ayah texts only (no words): what the reader shows. Cheap for every surah.
  Future<List<Ayah>> getAyahTexts(int surahId) async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.query(
      'ayahs',
      where: 'surah_id = ?',
      whereArgs: <Object?>[surahId],
      orderBy: 'ayah_number ASC',
    );
    return <Ayah>[
      for (final Map<String, Object?> r in rows)
        Ayah(id: r['id'] as int, surahId: surahId, number: r['ayah_number'] as int, text: r['text'] as String, words: const <AyahWord>[]),
    ];
  }

  // --------------------------------------------------------------- queries

  Future<List<Surah>> getSurahs() async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows =
        await db.query('surahs', orderBy: 'id ASC');
    return rows.map(_surahFromRow).toList();
  }

  Surah _surahFromRow(Map<String, Object?> row) {
    return Surah(
      id: row['id'] as int,
      nameAr: row['name_ar'] as String,
      nameEn: row['name_en'] as String,
      revelation: row['revelation'] as String,
      ayahCount: row['ayah_count'] as int,
    );
  }

  Future<List<SurahOverview>> getSurahOverviews() async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.rawQuery('''
SELECT s.id, s.name_ar, s.name_en, s.revelation, s.ayah_count,
  COALESCE(SUM(CASE WHEN p.mastery >= $kMasteredThreshold THEN 1 ELSE 0 END), 0) AS mastered,
  COALESCE(SUM(p.tajweed_checked), 0) AS tchecked,
  COALESCE(SUM(p.tajweed_passed), 0) AS tpassed
FROM surahs s
LEFT JOIN ayahs a ON a.surah_id = s.id
LEFT JOIN memorization_progress p ON p.ayah_id = a.id
GROUP BY s.id
ORDER BY s.id ASC
''');
    return rows.map((Map<String, Object?> row) {
      return SurahOverview(
        surah: _surahFromRow(row),
        masteredAyahs: (row['mastered'] as num).toInt(),
        tajweedChecked: (row['tchecked'] as num).toInt(),
        tajweedPassed: (row['tpassed'] as num).toInt(),
      );
    }).toList();
  }

  /// Words already built per surah, kept for the life of the app: reopening a surah costs nothing.
  final Map<int, List<Ayah>> _ayahsWithWords = <int, List<Ayah>>{};

  /// The ayat of a surah WITH their words. The words are read if stored; otherwise they are built in a background isolate
  /// and returned straight away. Storing them is a best-effort write that happens AFTER the answer, so opening a session
  /// never waits for (or fails because of) a database write or another build.
  Future<List<Ayah>> getAyahsWithWords(int surahId) async {
    final List<Ayah>? cached = _ayahsWithWords[surahId];
    if (cached != null) {
      return cached;
    }
    final Database db = _requireDb();
    openStage = 'قراءة نصوص السورة';
    final List<Map<String, Object?>> ayahRows = await db.query(
      'ayahs',
      where: 'surah_id = ?',
      whereArgs: <Object?>[surahId],
      orderBy: 'ayah_number ASC',
    );
    openStage = 'قراءة الكلمات المخزّنة';
    final List<Map<String, Object?>> wordRows = await db.rawQuery(
      '''
SELECT w.ayah_id, w.position, w.text, w.phonemes, w.rules
FROM words w
JOIN ayahs a ON a.id = w.ayah_id
WHERE a.surah_id = ?
ORDER BY w.ayah_id ASC, w.position ASC
''',
      <Object?>[surahId],
    );
    List<Map<String, Object?>> source = wordRows;
    if (wordRows.isEmpty) {
      openStage = 'بناء كلمات السورة (أول مرة)';
      final List<List<Object?>> input = <List<Object?>>[
        for (final Map<String, Object?> row in ayahRows) <Object?>[row['id'], row['text']],
      ];
      List<Map<String, Object?>> built;
      try {
        built = await Isolate.run(() => buildWordRows(input)).timeout(const Duration(seconds: 25));
      } catch (_) {
        openStage = 'بناء كلمات السورة (بديل)';
        built = buildWordRows(input);
      }
      source = built;
      unawaited(_persistWords(db, built));
    }
    openStage = 'تجميع الآيات';
    // what is drawn: the Madinah mushaf's own text (MadinaText), by position - also for word rows cached in the database by an older version
    final Map<int, List<String>> shown = <int, List<String>>{
      for (final Map<String, Object?> row in ayahRows) (row['id']! as int): splitAyahWordsForDisplay(row['text']! as String),
    };
    final Map<int, List<AyahWord>> byAyah = <int, List<AyahWord>>{};
    for (final Map<String, Object?> row in source) {
      final int ayahId = row['ayah_id'] as int;
      final int position = row['position'] as int;
      final List<String>? shownWords = shown[ayahId];
      byAyah.putIfAbsent(ayahId, () => <AyahWord>[]).add(
            AyahWord(
              position: position,
              text: (shownWords != null && position < shownWords.length) ? shownWords[position] : row['text'] as String,
              phonemes: row['phonemes'] as String,
              rules: parseRuleCodes(row['rules'] as String),
            ),
          );
    }
    final List<Ayah> result = ayahRows.map((Map<String, Object?> row) {
      final int id = row['id'] as int;
      return Ayah(
        id: id,
        surahId: row['surah_id'] as int,
        number: row['ayah_number'] as int,
        text: row['text'] as String,
        words: byAyah[id] ?? const <AyahWord>[],
      );
    }).toList();
    _ayahsWithWords[surahId] = result;
    return result;
  }

  Future<void> _persistWords(Database db, List<Map<String, Object?>> rows) async {
    try {
      final Batch batch = db.batch();
      for (final Map<String, Object?> row in rows) {
        batch.insert('words', row, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    } catch (_) {
      // best effort: the words are rebuilt next time
    }
  }

  /// ayah id -> mastery (0-100) for the given surah.
  Future<Map<int, int>> getMasteryByAyah(int surahId) async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
SELECT p.ayah_id, p.mastery
FROM memorization_progress p
JOIN ayahs a ON a.id = p.ayah_id
WHERE a.surah_id = ?
''',
      <Object?>[surahId],
    );
    final Map<int, int> result = <int, int>{};
    for (final Map<String, Object?> row in rows) {
      result[row['ayah_id'] as int] = row['mastery'] as int;
    }
    return result;
  }

  /// Mastery, attempts and last practice of one ayah ([AyahStanding.none] when it was never practised).
  Future<AyahStanding> getAyahStanding(int ayahId) async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.query(
      'memorization_progress',
      columns: <String>['mastery', 'attempts', 'last_practiced'],
      where: 'ayah_id = ?',
      whereArgs: <Object?>[ayahId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return AyahStanding.none;
    }
    final Object? last = rows.first['last_practiced'];
    return AyahStanding(
      mastery: (rows.first['mastery'] as num).toInt(),
      attempts: (rows.first['attempts'] as num).toInt(),
      lastPracticed: last is num ? DateTime.fromMillisecondsSinceEpoch(last.toInt()) : null,
    );
  }

  // ---------------------------------------------------------------- writes

  Future<void> recordAyahResult({
    required int ayahId,
    required int wordsChecked,
    required int wordsCorrect,
    required int tajweedChecked,
    required int tajweedPassed,
  }) async {
    final Database db = _requireDb();
    final double wordAccuracy =
        wordsChecked == 0 ? 0.0 : wordsCorrect / wordsChecked;
    final double tajweedAccuracy =
        tajweedChecked == 0 ? wordAccuracy : tajweedPassed / tajweedChecked;
    final int score =
        ((0.7 * wordAccuracy + 0.3 * tajweedAccuracy) * 100).round();
    final int now = DateTime.now().millisecondsSinceEpoch;

    await db.transaction((Transaction txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        'memorization_progress',
        where: 'ayah_id = ?',
        whereArgs: <Object?>[ayahId],
        limit: 1,
      );
      if (rows.isEmpty) {
        await txn.insert('memorization_progress', <String, Object?>{
          'ayah_id': ayahId,
          'mastery': math.max(0, math.min(100, score)).toInt(),
          'attempts': 1,
          'words_checked': wordsChecked,
          'words_correct': wordsCorrect,
          'tajweed_checked': tajweedChecked,
          'tajweed_passed': tajweedPassed,
          'last_practiced': now,
        });
        return;
      }
      final Map<String, Object?> row = rows.first;
      final int oldMastery = row['mastery'] as int;
      final int blended = ((oldMastery * 0.6) + (score * 0.4)).round();
      final int newMastery = math.max(0, math.min(100, blended)).toInt();
      await txn.update(
        'memorization_progress',
        <String, Object?>{
          'mastery': newMastery,
          'attempts': (row['attempts'] as int) + 1,
          'words_checked': (row['words_checked'] as int) + wordsChecked,
          'words_correct': (row['words_correct'] as int) + wordsCorrect,
          'tajweed_checked': (row['tajweed_checked'] as int) + tajweedChecked,
          'tajweed_passed': (row['tajweed_passed'] as int) + tajweedPassed,
          'last_practiced': now,
        },
        where: 'ayah_id = ?',
        whereArgs: <Object?>[ayahId],
      );
    });
  }

  Future<void> logMistake({
    required int ayahId,
    required int wordPosition,
    required String wordText,
    required String ruleType,
    required String message,
  }) async {
    final Database db = _requireDb();
    final DateTime now = DateTime.now();
    await db.insert('tajweed_mistakes', <String, Object?>{
      'ayah_id': ayahId,
      'word_position': wordPosition,
      'word_text': wordText,
      'rule_type': ruleType,
      'message': message,
      'created_at': now.millisecondsSinceEpoch,
      'created_at_iso': now.toIso8601String(),
    });
  }

  /// Every logged mistake, one row per (ayah, word, rule), in mushaf order (surah, ayah, word).
  Future<List<MistakeEntry>> getMistakeEntries() async {
    final Database db = _requireDb();
    final List<Map<String, Object?>> rows = await db.rawQuery('''
SELECT m.ayah_id AS ayah_id, a.surah_id AS surah_id, a.ayah_number AS ayah_number, m.word_position AS pos,
       m.word_text AS word_text, m.rule_type AS rule_type, COUNT(*) AS c, MAX(m.created_at) AS last_at
FROM tajweed_mistakes m
JOIN ayahs a ON a.id = m.ayah_id
GROUP BY m.ayah_id, m.word_position, m.rule_type
ORDER BY a.surah_id, a.ayah_number, m.word_position
''');
    return rows.map((Map<String, Object?> r) {
      return MistakeEntry(
        ayahId: (r['ayah_id'] as num).toInt(),
        surahId: (r['surah_id'] as num).toInt(),
        ayahNumber: (r['ayah_number'] as num).toInt(),
        wordPosition: (r['pos'] as num).toInt(),
        wordText: r['word_text'] as String,
        ruleType: r['rule_type'] as String,
        count: (r['c'] as num).toInt(),
        lastAt: DateTime.fromMillisecondsSinceEpoch((r['last_at'] as num).toInt()),
      );
    }).toList();
  }

  Future<void> clearMistakes() async {
    await _requireDb().delete('tajweed_mistakes');
  }

  // ----------------------------------------------------------------- stats

  Future<StatsSnapshot> getStats() async {
    final Database db = _requireDb();

    final List<Map<String, Object?>> totals = await db.rawQuery('''
SELECT
  COALESCE(SUM(CASE WHEN mastery >= $kMasteredThreshold THEN 1 ELSE 0 END), 0) AS mastered,
  COALESCE(SUM(attempts), 0) AS attempts,
  COALESCE(SUM(words_checked), 0) AS wc,
  COALESCE(SUM(words_correct), 0) AS wk,
  COALESCE(SUM(tajweed_checked), 0) AS tc,
  COALESCE(SUM(tajweed_passed), 0) AS tp
FROM memorization_progress
''');
    final Map<String, Object?> t = totals.first;

    final int totalAyahs =
        Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM ayahs')) ??
            0;
    final int totalMistakes = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM tajweed_mistakes'),
        ) ??
        0;

    final List<Map<String, Object?>> topRows = await db.rawQuery('''
SELECT rule_type, COUNT(*) AS c
FROM tajweed_mistakes
GROUP BY rule_type
ORDER BY c DESC
LIMIT 5
''');
    final List<Map<String, Object?>> recentRows = await db.rawQuery('''
SELECT m.word_text, m.rule_type, m.created_at, a.surah_id, a.ayah_number
FROM tajweed_mistakes m
JOIN ayahs a ON a.id = m.ayah_id
ORDER BY m.created_at DESC
LIMIT 8
''');

    return StatsSnapshot(
      masteredAyahs: (t['mastered'] as num).toInt(),
      totalAyahs: totalAyahs,
      attempts: (t['attempts'] as num).toInt(),
      wordsChecked: (t['wc'] as num).toInt(),
      wordsCorrect: (t['wk'] as num).toInt(),
      tajweedChecked: (t['tc'] as num).toInt(),
      tajweedPassed: (t['tp'] as num).toInt(),
      totalMistakes: totalMistakes,
      topMistakes: topRows.map((Map<String, Object?> row) {
        return MistakeSummary(
          ruleType: row['rule_type'] as String,
          count: (row['c'] as num).toInt(),
        );
      }).toList(),
      recentMistakes: recentRows.map((Map<String, Object?> row) {
        return MistakeRecord(
          wordText: row['word_text'] as String,
          ruleType: row['rule_type'] as String,
          surahId: row['surah_id'] as int,
          ayahNumber: row['ayah_number'] as int,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            (row['created_at'] as num).toInt(),
          ),
        );
      }).toList(),
    );
  }
}
