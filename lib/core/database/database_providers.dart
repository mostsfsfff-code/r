import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/mushaf/ayah_search.dart';
import '../data/mushaf_lines.dart';
import '../data/mushaf_pages.dart';
import 'models.dart';
import 'rafiq_database.dart';

final databaseProvider = FutureProvider<RafiqDatabase>((ref) async {
  final RafiqDatabase db = RafiqDatabase();
  await db.open();
  ref.onDispose(() {
    db.close();
  });
  return db;
});

final surahOverviewsProvider = FutureProvider.autoDispose<List<SurahOverview>>((ref) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getSurahOverviews();
});

final statsProvider = FutureProvider.autoDispose<StatsSnapshot>((ref) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getStats();
});

final mistakeEntriesProvider = FutureProvider.autoDispose<List<MistakeEntry>>((ref) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getMistakeEntries();
});

final surahAyahsProvider = FutureProvider.autoDispose.family<List<Ayah>, int>((ref, int surahId) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getAyahsWithWords(surahId);
});

final ayahStandingProvider = FutureProvider.autoDispose.family<AyahStanding, int>((ref, int ayahId) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getAyahStanding(ayahId);
});

final surahMasteryProvider = FutureProvider.autoDispose.family<Map<int, int>, int>((ref, int surahId) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getMasteryByAyah(surahId);
});

final surahTextsProvider = FutureProvider.autoDispose.family<List<Ayah>, int>((ref, int surahId) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getAyahTexts(surahId);
});

final allSurahsProvider = FutureProvider<List<Surah>>((ref) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return db.getSurahs();
});

final mushafPagesProvider = FutureProvider<MushafPages>((ref) => MushafPages.load());

/// The printed line breaks of the 604 pages (which words sit on which of the 15 lines).
final mushafLinesProvider = FutureProvider<MushafLines>((ref) => MushafLines.load());

/// The text of one mushaf page. Kept for the session (all 604 pages together are about 2 MB), so turning back to a page never reloads it.
final pageAyahsProvider = FutureProvider.family<List<Ayah>, int>((ref, int page) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  final MushafPages pages = await ref.watch(mushafPagesProvider.future);
  return db.getAyahRange(pages.startId(page), pages.endIdExclusive(page));
});

/// Normalised text of all 6 236 ayat, built once (about 2 MB of strings) and kept for the session.
final ayahSearchIndexProvider = FutureProvider<AyahSearchIndex>((ref) async {
  final RafiqDatabase db = await ref.watch(databaseProvider.future);
  return AyahSearchIndex(await db.getAllAyahTexts());
});
