import 'package:flutter_test/flutter_test.dart';
import 'package:rafiq_app/features/memorize_guide/memorize_flow.dart';

/// Runs the plan to the end answering every graded pass with [clean], and returns "kind chunk from-to rep/reps" per step.
List<String> run(MemorizeFlow f, bool Function(MemStep) clean) {
  final List<String> out = <String>[];
  int guard = 0;
  while (!f.finished && guard++ < 500) {
    final MemStep s = f.step;
    out.add('${s.kind.name} ${s.chunk} ${s.from}-${s.to} ${s.rep}/${s.reps}');
    f.completePass(clean: s.graded ? clean(s) : true);
  }
  return out;
}

void main() {
  test('split by ayahs per part: the last part takes the rest', () {
    expect(splitSizes(total: 7, perChunk: 2).join(','), '2,2,2,1');
    expect(splitSizes(total: 6, perChunk: 3).join(','), '3,3');
    expect(splitSizes(total: 2, perChunk: 5).join(','), '2');
  });

  test('split by number of parts: sizes differ by at most one, longer first', () {
    expect(splitSizes(total: 7, parts: 3).join(','), '3,2,2');
    expect(splitSizes(total: 3, parts: 9).join(','), '1,1,1');
    expect(buildChunks(4, 10, splitSizes(total: 7, parts: 3)).map((MemChunk c) => '${c.from}-${c.to}').join(' '), '4-6 7-8 9-10');
  });

  test('everything clean: learn xR, recall, then the growing chain', () {
    final MemorizeFlow f = MemorizeFlow(chunks: buildChunks(0, 5, <int>[2, 2, 2]), reps: 2);
    expect(run(f, (MemStep _) => true).join(' | '),
        'learn 0 0-1 1/2 | learn 0 0-1 2/2 | recall 0 0-1 1/1 | '
        'learn 1 2-3 1/2 | learn 1 2-3 2/2 | recall 1 2-3 1/1 | recallAll 1 0-3 1/1 | '
        'learn 2 4-5 1/2 | learn 2 4-5 2/2 | recall 2 4-5 1/1 | recallAll 2 0-5 1/1');
    expect(f.weakChunks.isEmpty, true);
    expect(f.recallFailures, 0);
  });

  test('a failed recall: two more visible readings, then on to the next step', () {
    final MemorizeFlow f = MemorizeFlow(chunks: buildChunks(0, 3, <int>[2, 2]), reps: 1);
    bool failedOnce = false;
    final List<String> steps = run(f, (MemStep s) {
      if (s.kind == StepKind.recall && s.chunk == 1 && !failedOnce) {
        failedOnce = true;
        return false;
      }
      return true;
    });
    expect(steps.join(' | '),
        'learn 0 0-1 1/1 | recall 0 0-1 1/1 | '
        'learn 1 2-3 1/1 | recall 1 2-3 1/1 | relearn 1 2-3 1/2 | relearn 1 2-3 2/2 | recallAll 1 0-3 1/1');
    expect(f.weakChunks.join(','), '1');
    expect(f.recallFailures, 1);
  });

  test('a failed chain test repeats the WHOLE visible text twice, then the plan ends', () {
    final MemorizeFlow f = MemorizeFlow(chunks: buildChunks(0, 3, <int>[2, 2]), reps: 1);
    final List<String> steps = run(f, (MemStep s) => s.kind != StepKind.recallAll);
    expect(steps.sublist(steps.length - 3).join(' | '), 'recallAll 1 0-3 1/1 | relearn 1 0-3 1/2 | relearn 1 0-3 2/2');
    expect(f.finished, true);
    expect(f.weakChunks.join(','), '1');
  });

  test('a single part has no chain test', () {
    final MemorizeFlow f = MemorizeFlow(chunks: buildChunks(0, 1, <int>[2]), reps: 3);
    expect(run(f, (MemStep _) => true).join(' | '), 'learn 0 0-1 1/3 | learn 0 0-1 2/3 | learn 0 0-1 3/3 | recall 0 0-1 1/1');
  });

  test('the text is visible only while learning', () {
    final MemorizeFlow f = MemorizeFlow(chunks: buildChunks(0, 1, <int>[1, 1]), reps: 1);
    expect(f.step.visible, true);
    f.completePass(clean: true);
    expect(f.step.visible, false);
  });
}
