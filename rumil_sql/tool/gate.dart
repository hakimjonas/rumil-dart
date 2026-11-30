/// Assert the rumil_sql merge gate from the generated conformance outputs.
///
/// Reads `conformance/out/l0.json`, `conformance/out/differential.json`, and
/// the committed `conformance/expected.json`. It fails closed when the outputs
/// were produced from a different pin, then checks the five merge gates.
///
/// Run after `tool/l0.dart` and `tool/differential.py`:
///
/// ```bash
/// dart run tool/gate.dart
/// dart run tool/gate.dart --json
/// ```
library;

import 'dart:convert';
import 'dart:io';

const String _defaultL0 = 'conformance/out/l0.json';
const String _defaultDifferential = 'conformance/out/differential.json';
const String _defaultExpected = 'conformance/expected.json';

/// One gated check.
final class GateCheck {
  /// Creates a check.
  const GateCheck({
    required this.name,
    required this.threshold,
    required this.current,
    required this.unit,
    required this.pass,
    required this.detail,
  });

  /// The gate name.
  final String name;

  /// The threshold as written.
  final String threshold;

  /// The measured value.
  final double current;

  /// `percent` or `count`.
  final String unit;

  /// Whether the measured value meets the threshold.
  final bool pass;

  /// The numerator and denominator or count detail.
  final String detail;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'name': name,
    'threshold': threshold,
    'current': current,
    'unit': unit,
    'pass': pass,
    'detail': detail,
  };
}

/// The full gate report.
final class GateReport {
  /// Creates a report.
  const GateReport({
    required this.pinMatches,
    required this.pinDetail,
    required this.gates,
    required this.ungated,
  });

  /// Whether all outputs match the committed pin.
  final bool pinMatches;

  /// The pin comparison detail.
  final String pinDetail;

  /// The five gated checks.
  final List<GateCheck> gates;

  /// Ungated measurements reported alongside.
  final Map<String, Object?> ungated;

  /// Whether the pin matches and every gate passes.
  bool get pass => pinMatches && gates.every((gate) => gate.pass);

  /// JSON form.
  Map<String, Object?> toJson() => {
    'pass': pass,
    'pin': {'matches': pinMatches, 'detail': pinDetail},
    'gates': [for (final gate in gates) gate.toJson()],
    'ungated': ungated,
  };
}

/// Exit code for [report]: 0 when the gate passes, 1 otherwise.
int gateExitCode(GateReport report) => report.pass ? 0 : 1;

/// Evaluate the gate from decoded JSON documents.
GateReport evaluateGate({
  required Map<String, Object?> l0,
  required Map<String, Object?> differential,
  required Map<String, Object?> expected,
}) {
  final expectedReference = _object(expected['reference']);
  final expectedStatements = _object(expected['statements']);
  final l0Reference = _object(l0['reference']);
  final l0Inputs = _object(l0Reference['inputs']);
  final l0Statements = _object(l0['statements']);
  final differentialReference = _object(differential['reference']);
  final differentialInputs = _object(differentialReference['inputs']);
  final differentialStatements = _object(differential['statements']);

  final pinProblems = <String>[];
  void checkPin(String name, Object? want, Object? l0Value, Object? diffValue) {
    if (want == null) {
      pinProblems.add('$name missing from expected.json');
      return;
    }
    if (l0Value != want || diffValue != want) {
      pinProblems.add(
        '$name: expected $want, l0 ${l0Value ?? 'missing'}, '
        'differential ${diffValue ?? 'missing'}',
      );
    }
  }

  checkPin(
    'commit',
    expectedReference['commit'],
    l0Reference['commit'],
    differentialReference['commit'],
  );
  checkPin(
    'inputs tree',
    expectedReference['inputsTreeSha256'],
    l0Inputs['treeSha256'],
    differentialInputs['treeSha256'],
  );
  checkPin(
    'statement count',
    expectedStatements['count'],
    l0Statements['count'],
    differentialStatements['count'],
  );
  checkPin(
    'statement sha256',
    expectedStatements['sha256'],
    l0Statements['sha256'],
    differentialStatements['sha256'],
  );

  final pinMatches = pinProblems.isEmpty;
  final pinDetail =
      pinMatches
          ? 'commit ${expectedReference['commit']}; '
              'statements ${expectedStatements['count']} / '
              '${expectedStatements['sha256']}'
          : pinProblems.join('; ');

  final query = _object(l0['queryClass']);
  final queryTotal = _int(query['total']);
  final querySuccess = _int(query['success']);
  final queryAcceptance = queryTotal == 0 ? 0.0 : querySuccess / queryTotal;

  final checks = _object(l0['checks']);
  final roundTripFailures = _int(checks['roundTripFailures']);
  final successWithoutAst = _int(checks['successWithoutAst']);
  final successWithErrors = _int(checks['successWithErrors']);

  final pairwise = _object(_object(differential['pairwise'])['query']);
  final sqlglot = _object(pairwise['ours_vs_sqlglot']);
  final sqlfluff = _object(pairwise['ours_vs_sqlfluff']);
  final sqlglotAgreement = _agreement(sqlglot);
  final sqlfluffAgreement = _agreement(sqlfluff);

  final select = _object(_object(l0['byClass'])['select']);
  final selectTotal = _int(select['total']);
  final selectSuccess = _int(select['success']);
  final selectAcceptance = selectTotal == 0 ? 0.0 : selectSuccess / selectTotal;

  final gates = <GateCheck>[
    GateCheck(
      name: 'Query-class acceptance',
      threshold: '>= 80.0%',
      current: queryAcceptance,
      unit: 'percent',
      pass: queryAcceptance >= 0.8,
      detail: '$querySuccess / $queryTotal',
    ),
    GateCheck(
      name: 'SQLFluff agreement (query)',
      threshold: '>= 80.0%',
      current: sqlfluffAgreement,
      unit: 'percent',
      pass: sqlfluffAgreement >= 0.8,
      detail:
          '${_int(sqlfluff['both_accept']) + _int(sqlfluff['both_reject'])} / '
          '${_int(sqlfluff['total'])}',
    ),
    GateCheck(
      name: 'Round-trip failures',
      threshold: '0',
      current: roundTripFailures.toDouble(),
      unit: 'count',
      pass: roundTripFailures == 0,
      detail: '$roundTripFailures failures',
    ),
    GateCheck(
      name: 'Success without AST',
      threshold: '0',
      current: successWithoutAst.toDouble(),
      unit: 'count',
      pass: successWithoutAst == 0,
      detail: '$successWithoutAst statements',
    ),
    GateCheck(
      name: 'Success with errors',
      threshold: '0',
      current: successWithErrors.toDouble(),
      unit: 'count',
      pass: successWithErrors == 0,
      detail: '$successWithErrors statements',
    ),
  ];

  return GateReport(
    pinMatches: pinMatches,
    pinDetail: pinDetail,
    gates: gates,
    ungated: {
      'sqlglotAgreement': sqlglotAgreement,
      'selectAcceptance': selectAcceptance,
      'selectSuccess': selectSuccess,
      'selectTotal': selectTotal,
    },
  );
}

double _agreement(Map<String, Object?> pair) {
  final total = _int(pair['total']);
  if (total == 0) return 0.0;
  return (_int(pair['both_accept']) + _int(pair['both_reject'])) / total;
}

Map<String, Object?> _object(Object? value) {
  if (value is Map) return value.cast<String, Object?>();
  return const <String, Object?>{};
}

int _int(Object? value) => value is num ? value.toInt() : 0;

Future<void> main(List<String> args) async {
  final asJson = args.contains('--json');
  final l0Path = _argument(args, '--l0', _defaultL0);
  final differentialPath = _argument(
    args,
    '--differential',
    _defaultDifferential,
  );
  final expectedPath = _argument(args, '--expected', _defaultExpected);

  final l0 = await _readJson(l0Path);
  final differential = await _readJson(differentialPath);
  final expected = await _readJson(expectedPath);
  if (l0 == null || differential == null || expected == null) {
    exitCode = 1;
    return;
  }

  final report = evaluateGate(
    l0: l0,
    differential: differential,
    expected: expected,
  );
  if (asJson) {
    stdout.writeln(jsonEncode(report.toJson()));
  } else {
    _printReport(report);
  }
  exitCode = gateExitCode(report);
}

String _argument(List<String> args, String name, String fallback) {
  final index = args.indexOf(name);
  if (index >= 0 && index + 1 < args.length) return args[index + 1];
  return fallback;
}

Future<Map<String, Object?>?> _readJson(String path) async {
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('missing $path');
    return null;
  }
  final decoded = jsonDecode(await file.readAsString());
  if (decoded is! Map) {
    stderr.writeln('$path is not a JSON object');
    return null;
  }
  return decoded.cast<String, Object?>();
}

void _printReport(GateReport report) {
  stdout.writeln(
    'Pin: ${report.pinMatches ? 'ok' : 'MISMATCH'} (${report.pinDetail})',
  );
  stdout.writeln('');
  stdout.writeln(
    'Gate                            Threshold   Current    Result',
  );
  for (final gate in report.gates) {
    stdout.writeln(
      '${gate.name.padRight(31)} ${gate.threshold.padRight(11)} '
      '${_format(gate).padRight(10)} ${gate.pass ? 'PASS' : 'FAIL'}',
    );
  }
  stdout.writeln('');
  final sqlglot = report.ungated['sqlglotAgreement']! as double;
  final select = report.ungated['selectAcceptance']! as double;
  stdout.writeln(
    'Ungated: SQLGlot agreement ${(sqlglot * 100).toStringAsFixed(1)}%, '
    'SELECT-only acceptance ${(select * 100).toStringAsFixed(1)}%',
  );
  stdout.writeln(report.pass ? 'GATE PASS' : 'GATE FAIL');
}

String _format(GateCheck gate) =>
    gate.unit == 'percent'
        ? '${(gate.current * 100).toStringAsFixed(1)}%'
        : gate.current.toInt().toString();
