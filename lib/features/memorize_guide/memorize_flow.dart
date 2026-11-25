/// The plan and the state machine of "هيا نحفظ معاً". Pure Dart (no Flutter, no audio): the screen only asks it what to do
/// next and tells it how each pass went.
///
/// The portion is cut into parts (chunks of ayahs). For part k = 1..n:
///   1. learn  : the text is SHOWN and the reader recites it [reps] times;
///   2. recall : the text is HIDDEN and the reader recites part k from memory;
///   3. recallAll (only when k > 1): parts 1..k together, from memory.
/// A recall that is not clean sends the reader back to the visible text for [extraReps] more readings, and then the plan
/// simply goes on to what comes next (a weak part is remembered and reported at the end, never skipped silently).
library;

/// Ayahs [from]..[to], inclusive, as indexes into the surah's ayah list.
class MemChunk {
  const MemChunk(this.from, this.to);

  final int from;
  final int to;

  int get length => to - from + 1;
}

/// Sizes of the parts of [total] ayahs. Exactly one of [perChunk] (ayahs in each part; the last one takes what is left)
/// and [parts] (number of parts; sizes differ by at most one, the earlier parts being the longer) must be given.
List<int> splitSizes({required int total, int? perChunk, int? parts}) {
  assert((perChunk == null) != (parts == null), 'give perChunk or parts');
  if (total <= 0) {
    return const <int>[];
  }
  final List<int> sizes = <int>[];
  if (perChunk != null) {
    final int n = perChunk < 1 ? 1 : perChunk;
    int left = total;
    while (left > 0) {
      final int take = left < n ? left : n;
      sizes.add(take);
      left -= take;
    }
    return sizes;
  }
  int count = parts! < 1 ? 1 : parts;
  if (count > total) {
    count = total;
  }
  final int base = total ~/ count;
  final int extra = total % count;
  for (int i = 0; i < count; i++) {
    sizes.add(base + (i < extra ? 1 : 0));
  }
  return sizes;
}

/// The parts of the ayah range [from]..[to] (inclusive) for the given sizes.
List<MemChunk> buildChunks(int from, int to, List<int> sizes) {
  final List<MemChunk> out = <MemChunk>[];
  int at = from;
  for (final int s in sizes) {
    out.add(MemChunk(at, at + s - 1));
    at += s;
  }
  assert(out.isEmpty || out.last.to == to, 'sizes must cover the range exactly');
  return out;
}

enum StepKind {
  /// Text shown, reader recites it (counted, not graded).
  learn,

  /// Text hidden, one part from memory (graded).
  recall,

  /// Text hidden, parts 1..k together from memory (graded).
  recallAll,

  /// After a failed recall: text shown again for the extra readings.
  relearn,
}

class MemStep {
  const MemStep({required this.kind, required this.chunk, required this.from, required this.to, required this.rep, required this.reps});

  final StepKind kind;

  /// Index of the part being worked on (0-based).
  final int chunk;
  final int from;
  final int to;

  /// 1-based number of this reading and how many readings this step has (1 of 1 for the recall steps).
  final int rep;
  final int reps;

  bool get visible => kind == StepKind.learn || kind == StepKind.relearn;
  bool get graded => kind == StepKind.recall || kind == StepKind.recallAll;
}

class MemorizeFlow {
  MemorizeFlow({required this.chunks, required this.reps, this.extraReps = 2}) : assert(chunks.isNotEmpty && reps >= 1) {
    _step = _learn(0);
  }

  final List<MemChunk> chunks;
  final int reps;
  final int extraReps;

  late MemStep _step;
  bool _finished = false;

  /// What the reader fails to hold from memory, by part index.
  final Set<int> weakChunks = <int>{};
  int recallPasses = 0;
  int recallFailures = 0;

  /// After the extra readings of a failed recall: which step comes next.
  StepKind? _afterRelearn;
  int _afterRelearnChunk = 0;

  bool get finished => _finished;

  /// The step to run now (the last one stays readable after the plan finished).
  MemStep get step => _step;

  /// Index of the part the reader is on, for the progress strip.
  int get currentChunk => _step.chunk;

  MemStep _learn(int k) => MemStep(kind: StepKind.learn, chunk: k, from: chunks[k].from, to: chunks[k].to, rep: 1, reps: reps);

  MemStep _recall(int k) => MemStep(kind: StepKind.recall, chunk: k, from: chunks[k].from, to: chunks[k].to, rep: 1, reps: 1);

  MemStep _recallAll(int k) => MemStep(kind: StepKind.recallAll, chunk: k, from: chunks[0].from, to: chunks[k].to, rep: 1, reps: 1);

  MemStep _relearn(int k, {required bool all}) => MemStep(
        kind: StepKind.relearn,
        chunk: k,
        from: all ? chunks[0].from : chunks[k].from,
        to: chunks[k].to,
        rep: 1,
        reps: extraReps,
      );

  /// The reader finished one pass of the current step. [clean] only matters for the graded steps.
  void completePass({required bool clean}) {
    if (_finished) {
      return;
    }
    final MemStep s = _step;
    switch (s.kind) {
      case StepKind.learn:
        if (s.rep < s.reps) {
          _step = _next(s);
        } else {
          _step = _recall(s.chunk);
        }
      case StepKind.relearn:
        if (s.rep < s.reps) {
          _step = _next(s);
        } else {
          _resumeAfterRelearn(s.chunk);
        }
      case StepKind.recall:
        recallPasses++;
        if (clean) {
          _afterChunkRecall(s.chunk);
        } else {
          recallFailures++;
          weakChunks.add(s.chunk);
          _afterRelearn = s.chunk > 0 ? StepKind.recallAll : null;
          _afterRelearnChunk = s.chunk;
          _step = _relearn(s.chunk, all: false);
        }
      case StepKind.recallAll:
        recallPasses++;
        if (clean) {
          _advance(s.chunk);
        } else {
          recallFailures++;
          weakChunks.add(s.chunk);
          _afterRelearn = null;
          _afterRelearnChunk = s.chunk;
          _step = _relearn(s.chunk, all: true);
        }
    }
  }

  MemStep _next(MemStep s) => MemStep(kind: s.kind, chunk: s.chunk, from: s.from, to: s.to, rep: s.rep + 1, reps: s.reps);

  void _afterChunkRecall(int k) {
    if (k > 0) {
      _step = _recallAll(k);
    } else {
      _advance(k);
    }
  }

  void _resumeAfterRelearn(int k) {
    final StepKind? next = _afterRelearn;
    _afterRelearn = null;
    if (next == StepKind.recallAll) {
      _step = _recallAll(_afterRelearnChunk);
    } else {
      _advance(_afterRelearnChunk);
    }
  }

  void _advance(int k) {
    if (k + 1 >= chunks.length) {
      _finished = true;
    } else {
      _step = _learn(k + 1);
    }
  }
}
