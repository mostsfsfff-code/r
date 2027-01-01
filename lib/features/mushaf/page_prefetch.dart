import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/mushaf_pages.dart';
import '../../core/data/qcf_glyphs.dart';
import '../../core/database/models.dart';
import '../../core/database/database_providers.dart';

/// Gets the pages around [page] ready BEFORE the reader swipes to them, so that a fast swipe never meets a page that is
/// still loading: the text of each neighbour is read from the database (and kept). (The words need no measuring: their
/// widths come with the glyphs.)
/// Nearest pages first; the work stops by itself when [stillWanted] says the reader has moved far away.
Future<void> prefetchPagesAround(BuildContext context, int page, {int radius = 6, bool Function()? stillWanted}) async {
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
      // also registers the page's font now, long before the swipe: a font arriving mid-swipe re-lays out all the text
      for (final Ayah a in await container.read(pageAyahsProvider(p).future)) {
        MushafGlyphs.of(a.id);
      }
    } catch (_) {
      // Prefetching is only a head start: a failure here is simply not worth anything.
    }
  }
}
