import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/tajweed/arabic_text.dart';
import 'mushaf_page_layout.dart';

/// Gets the pages around [page] ready BEFORE the reader swipes to them, so that a fast swipe never meets a page that is
/// still loading: the text of each neighbour is read from the database (and kept), and its words are measured in short
/// slices between frames (the first layout of a page is the expensive one; afterwards it is cached).
/// Nearest pages first; the work stops by itself when [stillWanted] says the reader has moved far away.
Future<void> prefetchPagesAround(BuildContext context, int page, {int radius = 3, bool Function()? stillWanted}) async {
  final ProviderContainer container = ProviderScope.containerOf(context, listen: false);
  // Not while the page is still sliding: the swipe and this work would share the same frames.
  await Future<void>.delayed(const Duration(milliseconds: 120));
  if (stillWanted != null && !stillWanted()) {
    return;
  }
  final List<int> order = <int>[
    for (int d = 1; d <= radius; d++) ...<int>[page + d, page - d],
  ].where((int p) => p >= 1 && p <= MushafPages.pageCount).toList();
  for (final int p in order) {
    if (stillWanted != null && !stillWanted()) {
      return;
    }
    try {
      final List<Ayah> ayahs = await container.read(pageAyahsProvider(p).future);
      final List<String> words = <String>[for (final Ayah a in ayahs) ...splitAyahWordsForDisplay(a.text)];
      await warmWordWidths(words);
    } catch (_) {
      // Prefetching is only a head start: a failure here is simply not worth anything.
    }
  }
}

/// Measures [words] for the page layout in slices that never hold the UI thread for more than ~2.5 ms: after each slice it waits
/// for the frame in progress to be drawn, so a swipe in progress keeps its 60 frames a second.
Future<void> warmWordWidths(Iterable<String> words) async {
  final Stopwatch sw = Stopwatch()..start();
  for (final String w in words) {
    measureMushafWord(w);
    if (sw.elapsedMicroseconds > 2500) {
      await WidgetsBinding.instance.endOfFrame;
      sw.reset();
    }
  }
}
