/// L0 conformance harness: parse every pinned statement and report by class.
///
/// Reads `.reference/inputs/` (fetched by `tool/fetch_reference.dart`), splits
/// each file with [splitSqlStatements], writes `conformance/statements.jsonl`,
/// and attempts the query class with `parseSql`. Writes
/// `conformance/l0.json` with per-statement results and totals by statement
/// class.
///
/// Run from the package root: `dart run tool/l0.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

const String _inputs = '.reference/inputs';
const String _manifest = '.reference/manifest.json';
const String _output = 'conformance';

Future<void> main() async {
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
        'class': kind.name,
        'result': 'skipped',
        'roundTrip': false,
        'ast': false,
        'errors': 0,
      };
      if (kind == SqlStatementClass.query) {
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
            result
              ..['result'] = 'partial'
              ..['roundTrip'] = roundTrip
              ..['errors'] = value.errors.length
              ..['message'] =
                  value.errors.isEmpty ? '' : value.errors.first.toString();
            totals[kind]!.partial++;
            if (!roundTrip) totals[kind]!.roundTripFailures++;
          case Failure<ParseError, SqlParsed>(:final furthest):
            result
              ..['result'] = 'failure'
              ..['message'] = furthest.toString();
            totals[kind]!.failure++;
        }
      } else {
        totals[kind]!.skipped++;
      }
      results.add(result);
    }
  }
  await statementsSink.close();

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

  final document = <String, Object?>{
    'reference': jsonDecode(await manifestFile.readAsString()),
    'generatedBy': 'tool/l0.dart',
    'dart': Platform.version,
    'byClass': {
      for (final kind in SqlStatementClass.values)
        kind.name: totals[kind]!.toJson(),
    },
    'checks': {
      'roundTripFailures': roundTripFailures,
      'successWithoutAst': successWithoutAst,
      'successWithErrors': successWithErrors,
    },
    'results': results,
  };
  await File(
    '$_output/l0.json',
  ).writeAsString('${const JsonEncoder.withIndent('  ').convert(document)}\n');

  stdout.writeln('class      total  success  partial  failure  skipped');
  for (final kind in SqlStatementClass.values) {
    final row = totals[kind]!;
    stdout.writeln(
      '${kind.name.padRight(10)} ${row.total.toString().padLeft(5)} '
      '${row.success.toString().padLeft(8)} '
      '${row.partial.toString().padLeft(8)} '
      '${row.failure.toString().padLeft(8)} '
      '${row.skipped.toString().padLeft(8)}',
    );
  }
  stdout.writeln(
    'checks: round-trip failures $roundTripFailures, '
    'success without AST $successWithoutAst, '
    'success with errors $successWithErrors',
  );
  if (roundTripFailures != 0 ||
      successWithoutAst != 0 ||
      successWithErrors != 0) {
    exitCode = 1;
  }
}

String _relativePath(String path, String root) =>
    path.substring(root.length + 1).replaceAll(Platform.pathSeparator, '/');

final class _Totals {
  int total = 0;
  int success = 0;
  int partial = 0;
  int failure = 0;
  int skipped = 0;
  int roundTripFailures = 0;

  Map<String, Object?> toJson() => {
    'total': total,
    'success': success,
    'partial': partial,
    'failure': failure,
    'skipped': skipped,
    'roundTripFailures': roundTripFailures,
  };
}
