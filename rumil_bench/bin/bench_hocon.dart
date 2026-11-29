/// HOCON parser benchmarks.
///
/// Usage:
///   dart compile exe bin/bench_hocon.dart -o /tmp/bench_hocon_aot
///   /tmp/bench_hocon_aot aot      # 3000-field simple and dotted docs
///   dart run bin/bench_hocon.dart mixed --runs=6
///
/// The `aot` shapes are timed with medians of 15 runs after three warm-up
/// runs. The `mixed` shape is the 112 KB document used for JIT measurement;
/// each `--runs` number is the median of 15 runs after five warm-up runs.
library;

import 'package:rumil/rumil.dart' show Success;
import 'package:rumil_parsers/rumil_parsers.dart';

String simpleDoc(int n) => List.generate(n, (i) => 'f$i = $i').join('\n');

String dottedDoc(int n) => List.generate(n, (i) => 'f$i.sub$i = $i').join('\n');

String mixedDoc(int n) {
  final b = StringBuffer();
  for (var i = 0; i < n; i++) {
    b.writeln('f$i.sub$i = $i');
    b.writeln('g$i = { a.b.c = "v$i", list = [1, 2, 3], s = x y }');
    b.writeln('h$i = \${f$i.sub$i}');
  }
  return b.toString();
}

double _bench(String doc, {int warmUp = 3, int iterations = 15}) {
  for (var i = 0; i < warmUp; i++) {
    final r = parseHocon(doc);
    if (r is! Success) throw StateError('parse failed during warm-up: $r');
  }
  final times = <int>[];
  for (var i = 0; i < iterations; i++) {
    final sw = Stopwatch()..start();
    final r = parseHocon(doc);
    sw.stop();
    if (r is! Success) throw StateError('parse failed: $r');
    times.add(sw.elapsedMicroseconds);
  }
  times.sort();
  return times[iterations ~/ 2] / 1000;
}

void main(List<String> args) {
  final mode = args.isEmpty ? 'aot' : args.first;
  final runsArg = args.firstWhere(
    (a) => a.startsWith('--runs='),
    orElse: () => '--runs=1',
  );
  final runs = int.parse(runsArg.substring('--runs='.length));

  switch (mode) {
    case 'aot':
      final simple = simpleDoc(3000);
      final dotted = dottedDoc(3000);
      print('simple ${_bench(simple).toStringAsFixed(2)} ms');
      print('dotted ${_bench(dotted).toStringAsFixed(2)} ms');
    case 'mixed':
      final doc = mixedDoc(1200);
      print('input bytes: ${doc.length}');
      for (var i = 0; i < runs; i++) {
        print('mixed ${_bench(doc, warmUp: 5).toStringAsFixed(2)} ms');
      }
    default:
      throw ArgumentError('unknown mode: $mode (use aot or mixed)');
  }
}
