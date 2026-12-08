/// L0 conformance harness: parse every pinned statement and report by class.
///
/// Reads `.reference/inputs/` (fetched by `tool/fetch_reference.dart`), splits
/// each file with [splitSqlStatements], writes
/// `conformance/out/statements.jsonl`, and attempts the query class with
/// `parseSql`. Writes `conformance/out/l0.json` with per-statement results,
/// totals by statement class, the SELECT and WITH split, and the first
/// recovery boundary of every `Partial`.
///
/// `conformance/expected.json` is the small CI regression summary. Generate it
/// deliberately with `--write-expected`; CI compares it with `--check`.
///
/// Run from the package root:
///
/// ```bash
/// dart run tool/l0.dart                  # write conformance/out/
/// dart run tool/l0.dart --write-expected # update conformance/expected.json
/// dart run tool/l0.dart --check          # CI comparison
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

import 'partial_reason.dart';

const String _defaultReference = '.reference';
const String _defaultOut = 'conformance/out';
late String _inputs;
late String _manifest;
late String _output;
const String _expected = 'conformance/expected.json';

String _arg(List<String> args, String name, String fallback) {
  final prefix = '--$name=';
  for (final arg in args) {
    if (arg.startsWith(prefix)) return arg.substring(prefix.length);
  }
  return fallback;
}

final RegExp _boundaryPattern = RegExp(
  r'\b(from|where|group|having|order|limit|union|intersect|except|when|then'
  r'|else|end|join|on|using|window|qualify|lateral|pivot|unpivot|tablesample'
  r'|distribute|sort|cluster|offset|asc|desc)\b|[,);]',
  caseSensitive: false,
);

Future<void> main(List<String> args) async {
  final check = args.contains('--check');
  final writeExpected = args.contains('--write-expected');
  if (check && writeExpected) {
    stderr.writeln('use either --check or --write-expected, not both');
    exitCode = 2;
    return;
  }
  final reference = _arg(args, 'reference', _defaultReference);
  final out = _arg(args, 'out', _defaultOut);
  if ((check || writeExpected) &&
      (reference != _defaultReference || out != _defaultOut)) {
    stderr.writeln(
      '--check and --write-expected require the default reference and out',
    );
    exitCode = 2;
    return;
  }
  _inputs = '$reference/inputs';
  _manifest = '$reference/manifest.json';
  _output = out;

  final manifestFile = File(_manifest);
  if (!manifestFile.existsSync()) {
    stderr.writeln(
      'missing $_manifest; run `dart run tool/fetch_reference.dart` first',
    );
    exitCode = 2;
    return;
  }
  final inputs = Directory(_inputs);
  if (!inputs.existsSync()) {
    stderr.writeln(
      'missing $_inputs; run `dart run tool/fetch_reference.dart`',
    );
    exitCode = 2;
    return;
  }
  final manifest = jsonDecode(await manifestFile.readAsString());
  if (manifest is! Map<String, Object?>) {
    stderr.writeln('$_manifest is not a JSON object');
    exitCode = 2;
    return;
  }

  final files =
      inputs
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final output = Directory(_output);
  await output.create(recursive: true);
  final statementsSink = File('$_output/statements.jsonl').openWrite();
  final results = <Map<String, Object?>>[];
  final totals = <SqlStatementClass, _Totals>{
    for (final kind in SqlStatementClass.values) kind: _Totals(),
  };
  final partialBoundaries = <String, int>{};
  final partialReasonCounts = <String, int>{};
  final endOfInputConstructs = <String, int>{};
  final partialCauseCounts = <String, int>{};
  final endOfInputCauses = <String, int>{};
  final failureCauseCounts = <String, int>{};

  for (final file in files) {
    final relative = _relativePath(file.path, inputs.path);
    final statements = splitSqlStatements(await file.readAsString());
    for (final statement in statements) {
      final kind = classifyStatement(statement.text);
      statementsSink.writeln(
        jsonEncode({
          'file': relative,
          'index': statement.index,
          'text': statement.text,
        }),
      );
      totals[kind]!.total++;
      final result = <String, Object?>{
        'file': relative,
        'index': statement.index,
        'class': kind.label,
        'result': 'skipped',
        'roundTrip': false,
        'ast': false,
        'errors': 0,
      };
      if (kind.isQuery) {
        final parsed = parseSql(statement.text);
        switch (parsed) {
          case Success<ParseError, SqlParsed>(:final value):
            final roundTrip =
                GreenNodeOps.toSource(value.green) == statement.text;
            result
              ..['result'] = 'success'
              ..['roundTrip'] = roundTrip
              ..['ast'] = value.ast != null
              ..['errors'] = value.errors.length;
            totals[kind]!.success++;
            if (!roundTrip) totals[kind]!.roundTripFailures++;
          case Partial<ParseError, SqlParsed>(:final value):
            final roundTrip =
                GreenNodeOps.toSource(value.green) == statement.text;
            final boundary =
                value.errors.isEmpty
                    ? 'other'
                    : _partialBoundary(statement.text, value.errors.first);
            partialBoundaries.update(
              boundary,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
            final reason = labelPartial(value);
            partialReasonCounts.update(
              reason.label,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
            partialCauseCounts.update(
              reason.cause,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
            if (reason.endOfInput) {
              endOfInputConstructs.update(
                reason.construct,
                (count) => count + 1,
                ifAbsent: () => 1,
              );
              endOfInputCauses.update(
                reason.cause,
                (count) => count + 1,
                ifAbsent: () => 1,
              );
            }
            result
              ..['result'] = 'partial'
              ..['roundTrip'] = roundTrip
              ..['errors'] = value.errors.length
              ..['boundary'] = boundary
              ..['reason'] = reason.toJson()
              ..['message'] =
                  value.errors.isEmpty ? '' : value.errors.first.toString();
            totals[kind]!.partial++;
            if (!roundTrip) totals[kind]!.roundTripFailures++;
          case final Failure<ParseError, SqlParsed> failure:
            final failureReason = labelFailure(kind, failure);
            failureCauseCounts.update(
              failureReason.keyword,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
            result
              ..['result'] = 'failure'
              ..['message'] = failureReason.error
              ..['failureReason'] = failureReason.toJson();
            totals[kind]!.failure++;
        }
      } else {
        totals[kind]!.skipped++;
      }
      results.add(result);
    }
  }
  await statementsSink.close();

  final queryTotals = _Totals();
  for (final kind in SqlStatementClass.values) {
    if (!kind.isQuery) continue;
    queryTotals.add(totals[kind]!);
  }

  final roundTripFailures = totals.values.fold<int>(
    0,
    (sum, value) => sum + value.roundTripFailures,
  );
  final successWithoutAst =
      results
          .where((row) => row['result'] == 'success' && row['ast'] != true)
          .length;
  final successWithErrors =
      results
          .where((row) => row['result'] == 'success' && row['errors'] != 0)
          .length;
  final checks = <String, Object?>{
    'roundTripFailures': roundTripFailures,
    'successWithoutAst': successWithoutAst,
    'successWithErrors': successWithErrors,
  };

  final statementsBytes = await File('$_output/statements.jsonl').readAsBytes();
  final statementsHash = sha256.convert(statementsBytes).toString();
  final byClass = <String, Object?>{
    for (final kind in SqlStatementClass.values)
      kind.label: totals[kind]!.toJson(),
  };
  final boundarySummary = _topCounts(partialBoundaries, 10);
  final reasonSummary = _reasonSummary(
    partialReasonCounts,
    endOfInputConstructs,
  );
  final causeSummary = _causeSummary(partialCauseCounts);
  final endOfInputCauseSummary = _endOfInputCauseSummary(endOfInputCauses);
  final failureSummary = _failureSummary(failureCauseCounts);
  final inputsManifest = manifest['inputs'];
  final summary = <String, Object?>{
    'reference': {
      'repository': manifest['repository'],
      'tag': manifest['tag'],
      'commit': manifest['commit'],
      'inputsTreeSha256':
          inputsManifest is Map<String, Object?>
              ? inputsManifest['treeSha256']
              : null,
    },
    'statements': {'count': results.length, 'sha256': statementsHash},
    'byClass': byClass,
    'queryClass': queryTotals.toJson(),
    'checks': checks,
    'partialBoundaries': boundarySummary,
    'partialReasons': reasonSummary,
    'partialCauses': causeSummary,
    'endOfInputByCause': endOfInputCauseSummary,
    'failureCauses': failureSummary,
  };

  final document = <String, Object?>{
    'reference': manifest,
    'generatedBy': 'tool/l0.dart',
    'dart': Platform.version,
    'statements': summary['statements'],
    'byClass': byClass,
    'queryClass': queryTotals.toJson(),
    'checks': checks,
    'partialBoundaries': boundarySummary,
    'partialReasons': reasonSummary,
    'partialCauses': causeSummary,
    'endOfInputByCause': endOfInputCauseSummary,
    'failureCauses': failureSummary,
    'results': results,
  };
  await File(
    '$_output/l0.json',
  ).writeAsString('${const JsonEncoder.withIndent('  ').convert(document)}\n');

  _printTable(totals, queryTotals);
  stdout.writeln(
    'checks: round-trip failures $roundTripFailures, '
    'success without AST $successWithoutAst, '
    'success with errors $successWithErrors',
  );
  stdout.writeln('partial boundaries:');
  for (final entry in (boundarySummary['top']! as List<Object?>)) {
    final row = entry! as Map<String, Object?>;
    stdout.writeln(
      '  ${(row['boundary']! as String).padRight(16)} ${row['count']}',
    );
  }
  stdout.writeln('  ${'other'.padRight(16)} ${boundarySummary['other']}');
  stdout.writeln('partial reasons:');
  for (final entry in (reasonSummary['top']! as List<Object?>)) {
    final row = entry! as Map<String, Object?>;
    stdout.writeln(
      '  ${(row['label']! as String).padRight(40)} ${row['count']}',
    );
  }
  stdout.writeln('  ${'other'.padRight(40)} ${reasonSummary['other']}');
  stdout.writeln('end of input by construct:');
  for (final entry
      in (reasonSummary['endOfInputByConstruct']! as List<Object?>)) {
    final row = entry! as Map<String, Object?>;
    stdout.writeln(
      '  ${(row['construct']! as String).padRight(24)} ${row['count']}',
    );
  }
  stdout.writeln('partial causes:');
  for (final entry in (causeSummary['top']! as List<Object?>)) {
    final row = entry! as Map<String, Object?>;
    stdout.writeln(
      '  ${(row['cause']! as String).padRight(32)} ${row['count']}',
    );
  }
  stdout.writeln('  ${'other'.padRight(32)} ${causeSummary['other']}');
  stdout.writeln('end of input by cause:');
  for (final entry in (endOfInputCauseSummary['byCause']! as List<Object?>)) {
    final row = entry! as Map<String, Object?>;
    stdout.writeln(
      '  ${(row['cause']! as String).padRight(24)} ${row['count']}',
    );
  }
  stdout.writeln('failure causes:');
  for (final entry in (failureSummary['byKeyword']! as List<Object?>)) {
    final row = entry! as Map<String, Object?>;
    stdout.writeln(
      '  ${(row['keyword']! as String).padRight(16)} ${row['count']}',
    );
  }

  var failed =
      roundTripFailures != 0 ||
      successWithoutAst != 0 ||
      successWithErrors != 0;

  if (check) {
    final expectedFile = File(_expected);
    if (!expectedFile.existsSync()) {
      stderr.writeln('missing $_expected');
      exitCode = 2;
      return;
    }
    final expected = jsonDecode(await expectedFile.readAsString());
    final section = expected is Map<String, Object?> ? expected['l0'] : null;
    if (_sameJson(summary, section)) {
      stdout.writeln('summary matches $_expected (l0)');
    } else {
      stderr.writeln('summary differs from $_expected (l0)');
      _reportDifferences(summary, section);
      failed = true;
    }
  } else if (writeExpected) {
    await _writeExpected(summary);
    stdout.writeln('wrote $_expected (l0)');
  } else {
    stdout.writeln(
      'wrote $_output/l0.json; use --write-expected to update $_expected '
      'or --check to compare',
    );
  }

  if (failed) exitCode = 1;
}

Future<void> _writeExpected(Map<String, Object?> summary) async {
  final file = File(_expected);
  final document =
      file.existsSync()
          ? (jsonDecode(await file.readAsString()) as Map<String, Object?>)
          : <String, Object?>{};
  document['l0'] = summary;
  await file.writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(document)}\n',
  );
}

String _partialBoundary(String text, ParseError error) {
  if (error is EndOfInput) return 'end of input';
  final offset = error.location.offset.clamp(0, text.length);
  final match = _boundaryPattern.firstMatch(text.substring(offset));
  if (match != null) return match.group(0)!.toLowerCase();
  if (error is CustomError) return 'skipped region';
  if (error is Unexpected) return 'unexpected';
  return 'other';
}

Map<String, Object?> _topCounts(Map<String, int> counts, int limit) {
  final entries =
      counts.entries.toList()..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
  final total = entries.fold<int>(0, (sum, entry) => sum + entry.value);
  final top = entries.take(limit).toList();
  return {
    'total': total,
    'top': [
      for (final entry in top) {'boundary': entry.key, 'count': entry.value},
    ],
    'other': entries
        .skip(limit)
        .fold<int>(0, (sum, entry) => sum + entry.value),
  };
}

Map<String, Object?> _reasonSummary(
  Map<String, int> labels,
  Map<String, int> endOfInputConstructs,
) {
  final entries =
      labels.entries.toList()..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
  final endEntries =
      endOfInputConstructs.entries.toList()..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
  return {
    'total': entries.fold<int>(0, (sum, entry) => sum + entry.value),
    'top': [
      for (final entry in entries.take(15))
        {'label': entry.key, 'count': entry.value},
    ],
    'other': entries.skip(15).fold<int>(0, (sum, entry) => sum + entry.value),
    'endOfInputTotal': endEntries.fold<int>(
      0,
      (sum, entry) => sum + entry.value,
    ),
    'endOfInputByConstruct': [
      for (final entry in endEntries)
        {'construct': entry.key, 'count': entry.value},
    ],
  };
}

Map<String, Object?> _causeSummary(Map<String, int> counts) {
  final entries =
      counts.entries.toList()..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
  return {
    'total': entries.fold<int>(0, (sum, entry) => sum + entry.value),
    'top': [
      for (final entry in entries.take(15))
        {'cause': entry.key, 'count': entry.value},
    ],
    'other': entries.skip(15).fold<int>(0, (sum, entry) => sum + entry.value),
  };
}

Map<String, Object?> _endOfInputCauseSummary(Map<String, int> counts) {
  final entries =
      counts.entries.toList()..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
  return {
    'total': entries.fold<int>(0, (sum, entry) => sum + entry.value),
    'byCause': [
      for (final entry in entries) {'cause': entry.key, 'count': entry.value},
    ],
  };
}

Map<String, Object?> _failureSummary(Map<String, int> counts) {
  final entries =
      counts.entries.toList()..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
  return {
    'total': entries.fold<int>(0, (sum, entry) => sum + entry.value),
    'byKeyword': [
      for (final entry in entries) {'keyword': entry.key, 'count': entry.value},
    ],
  };
}

void _printTable(Map<SqlStatementClass, _Totals> totals, _Totals queryTotals) {
  stdout.writeln('class      total  success  partial  failure  skipped');
  for (final kind in SqlStatementClass.values) {
    _printRow(kind.label, totals[kind]!);
  }
  _printRow('query', queryTotals);
}

void _printRow(String label, _Totals row) {
  stdout.writeln(
    '${label.padRight(10)} ${row.total.toString().padLeft(5)} '
    '${row.success.toString().padLeft(8)} '
    '${row.partial.toString().padLeft(8)} '
    '${row.failure.toString().padLeft(8)} '
    '${row.skipped.toString().padLeft(8)}',
  );
}

String _relativePath(String path, String root) =>
    path.substring(root.length + 1).replaceAll(Platform.pathSeparator, '/');

bool _sameJson(Object? left, Object? right) {
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final key in left.keys) {
      if (!right.containsKey(key) || !_sameJson(left[key], right[key])) {
        return false;
      }
    }
    return true;
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (!_sameJson(left[i], right[i])) return false;
    }
    return true;
  }
  return left == right;
}

void _reportDifferences(Object? actual, Object? expected) {
  if (actual is! Map || expected is! Map) {
    stderr.writeln('  expected ${jsonEncode(expected)}');
    stderr.writeln('  actual   ${jsonEncode(actual)}');
    return;
  }
  final keys = <Object?>{...actual.keys, ...expected.keys};
  for (final key in keys) {
    if (!_sameJson(actual[key], expected[key])) {
      stderr.writeln('  $key:');
      stderr.writeln('    expected ${jsonEncode(expected[key])}');
      stderr.writeln('    actual   ${jsonEncode(actual[key])}');
    }
  }
}

final class _Totals {
  int total = 0;
  int success = 0;
  int partial = 0;
  int failure = 0;
  int skipped = 0;
  int roundTripFailures = 0;

  void add(_Totals other) {
    total += other.total;
    success += other.success;
    partial += other.partial;
    failure += other.failure;
    skipped += other.skipped;
    roundTripFailures += other.roundTripFailures;
  }

  Map<String, Object?> toJson() => {
    'total': total,
    'success': success,
    'partial': partial,
    'failure': failure,
    'skipped': skipped,
    'roundTripFailures': roundTripFailures,
  };
}
