/// Assert the rumil_sql merge gate from the Spark oracle.
///
/// Reads the generated conformance outputs (`l0.json`, `oracle.json`,
/// `grammar-matrix.json`), the committed `expected.json`, and the transcribed
/// parser-suite cases. Fails closed when the outputs were produced from a
/// different pin, then checks, per statement class:
///
/// * 100% acceptance parity against Spark's recorded parser outcome,
/// * zero false accepts,
/// * zero false rejects,
/// * 100% grammar coverage of the rules reachable from the class.
///
/// It also checks the transcribed parser-suite reject cases and the L0
/// structural invariants. The SQLGlot/SQLFluff differential is reported as a
/// secondary measurement when `differential.json` is present; it is not gated.
///
/// Run after `tool/l0.dart`, `tool/oracle.dart`, and
/// `tool/grammar_matrix.dart`:
///
/// ```bash
/// dart run tool/gate.dart
/// dart run tool/gate.dart --json
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

import 'parser_suite_cases.dart';

const String _defaultL0 = 'conformance/out/l0.json';
const String _defaultOracle = 'conformance/out/oracle.json';
const String _defaultGrammar = 'conformance/out/grammar-matrix.json';
const String _defaultDifferential = 'conformance/out/differential.json';
const String _defaultExpected = 'conformance/expected.json';

const List<String> classes = [
  'select',
  'with',
  'ddl',
  'dml',
  'set',
  'describe',
  'other',
];

/// One gated check.
final class GateCheck {
  /// Creates a check.
  const GateCheck({
    required this.group,
    required this.name,
    required this.threshold,
    required this.current,
    required this.unit,
    required this.pass,
    required this.detail,
  });

  /// The table group.
  final String group;

  /// The check name.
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
    'group': group,
    'name': name,
    'threshold': threshold,
    'current': current,
    'unit': unit,
    'pass': pass,
    'detail': detail,
  };
}

/// The result of running the transcribed parser-suite cases.
final class ParserSuiteOutcome {
  /// Creates an outcome.
  const ParserSuiteOutcome({
    required this.transcribed,
    required this.runnable,
    required this.skipped,
    required this.rejected,
    required this.knownFalseAccepts,
    required this.unexpectedAccepts,
  });

  /// Cases transcribed.
  final int transcribed;

  /// Cases runnable as statements.
  final int runnable;

  /// Cases skipped with a reason.
  final int skipped;

  /// Cases the parser rejects.
  final int rejected;

  /// Cases the parser accepts that are recorded as known gaps.
  final int knownFalseAccepts;

  /// Cases the parser accepts that are not recorded.
  final int unexpectedAccepts;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'transcribed': transcribed,
    'runnable': runnable,
    'skipped': skipped,
    'rejected': rejected,
    'knownFalseAccepts': knownFalseAccepts,
    'unexpectedAccepts': unexpectedAccepts,
  };
}

/// The full gate report.
final class GateReport {
  /// Creates a report.
  const GateReport({
    required this.pinMatches,
    required this.pinDetail,
    required this.gates,
    required this.parity,
    required this.grammar,
    required this.parserSuite,
    required this.differential,
  });

  /// Whether all outputs match the committed pin.
  final bool pinMatches;

  /// The pin comparison detail.
  final String pinDetail;

  /// Every gated check, in table order.
  final List<GateCheck> gates;

  /// Per-class parity rows for the printed table.
  final Map<String, Map<String, Object?>> parity;

  /// Per-class grammar coverage rows.
  final Map<String, Map<String, Object?>> grammar;

  /// Parser-suite outcome.
  final ParserSuiteOutcome parserSuite;

  /// Secondary differential agreement, when available.
  final Map<String, Object?>? differential;

  /// Whether the pin matches and every gate passes.
  bool get pass => pinMatches && gates.every((gate) => gate.pass);

  /// JSON form.
  Map<String, Object?> toJson() => {
    'pass': pass,
    'pin': {'matches': pinMatches, 'detail': pinDetail},
    'gates': [for (final gate in gates) gate.toJson()],
    'parity': parity,
    'grammar': grammar,
    'parserSuite': parserSuite.toJson(),
    'differential': differential,
  };
}

/// Exit code for [report]: 0 when the gate passes, 1 otherwise.
int gateExitCode(GateReport report) => report.pass ? 0 : 1;

/// Runs the transcribed parser-suite cases.
ParserSuiteOutcome runParserSuite() {
  var runnable = 0;
  var skipped = 0;
  var rejected = 0;
  var known = 0;
  var unexpected = 0;
  for (final testCase in parserSuiteCases) {
    if (testCase.skipReason != null) {
      skipped++;
      continue;
    }
    runnable++;
    final accepted = parseSql(testCase.sql) is Success<ParseError, SqlParsed>;
    if (!accepted) {
      rejected++;
    } else if (testCase.knownFalseAccept) {
      known++;
    } else {
      unexpected++;
    }
  }
  return ParserSuiteOutcome(
    transcribed: parserSuiteCases.length,
    runnable: runnable,
    skipped: skipped,
    rejected: rejected,
    knownFalseAccepts: known,
    unexpectedAccepts: unexpected,
  );
}

/// Evaluate the gate from decoded JSON documents.
GateReport evaluateGate({
  required Map<String, Object?> l0,
  required Map<String, Object?> oracle,
  required Map<String, Object?> grammar,
  required Map<String, Object?> expected,
  required ParserSuiteOutcome parserSuite,
  Map<String, Object?>? differential,
}) {
  final expectedL0 = _object(expected['l0']);
  final expectedOracle = _object(expected['oracle']);
  final expectedGrammar = _object(expected['grammar']);

  final pinProblems = <String>[];
  void checkPin(String name, Object? want, Object? actual) {
    if (want == null) {
      pinProblems.add('$name missing from expected.json');
      return;
    }
    if (actual != want) {
      pinProblems.add('$name: expected $want, got ${actual ?? 'missing'}');
    }
  }

  final l0Reference = _object(l0['reference']);
  final oracleReference = _object(oracle['reference']);
  final grammarReference = _object(grammar['reference']);
  final l0Statements = _object(l0['statements']);
  final oracleStatements = _object(oracle['statements']);
  checkPin(
    'commit',
    _object(expectedL0['reference'])['commit'],
    l0Reference['commit'],
  );
  checkPin(
    'commit (oracle)',
    _object(expectedOracle['reference'])['commit'],
    oracleReference['commit'],
  );
  checkPin(
    'inputs tree',
    _object(expectedL0['reference'])['inputsTreeSha256'],
    _object(l0Reference['inputs'])['treeSha256'],
  );
  checkPin(
    'inputs tree (oracle)',
    _object(expectedOracle['reference'])['inputsTreeSha256'],
    oracleReference['inputsTreeSha256'],
  );
  checkPin(
    'results tree',
    _object(expectedOracle['reference'])['resultsTreeSha256'],
    oracleReference['resultsTreeSha256'],
  );
  checkPin(
    'analyzer tree',
    _object(expectedOracle['reference'])['analyzerResultsTreeSha256'],
    oracleReference['analyzerResultsTreeSha256'],
  );
  checkPin(
    'parser suites tree',
    _object(expectedOracle['reference'])['parserSuitesTreeSha256'],
    oracleReference['parserSuitesTreeSha256'],
  );
  checkPin(
    'statement count',
    _object(expectedL0['statements'])['count'],
    l0Statements['count'],
  );
  checkPin(
    'statement sha256',
    _object(expectedL0['statements'])['sha256'],
    l0Statements['sha256'],
  );
  checkPin(
    'statement count (oracle)',
    _object(expectedOracle['statements'])['count'],
    oracleStatements['count'],
  );
  checkPin(
    'statement sha256 (oracle)',
    _object(expectedOracle['statements'])['sha256'],
    oracleStatements['sha256'],
  );
  checkPin(
    'parser grammar sha256',
    _object(expectedGrammar['reference'])['parserSha256'],
    grammarReference['parserSha256'],
  );
  checkPin(
    'lexer grammar sha256',
    _object(expectedGrammar['reference'])['lexerSha256'],
    grammarReference['lexerSha256'],
  );

  final pinMatches = pinProblems.isEmpty;
  final pinDetail =
      pinMatches
          ? 'commit ${_object(expectedL0['reference'])['commit']}; '
              'statements ${l0Statements['count']} / '
              '${l0Statements['sha256']}'
          : pinProblems.join('; ');

  final oracleByClass = _object(oracle['byClass']);
  final parity = <String, Map<String, Object?>>{};
  final gates = <GateCheck>[];

  for (final label in classes) {
    final row = _object(oracleByClass[label]);
    final total = _int(row['total']);
    final trueAccept = _int(row['trueAccept']);
    final trueReject = _int(row['trueReject']);
    final falseAccept = _int(row['falseAccept']);
    final falseReject = _int(row['falseReject']);
    final correct = trueAccept + trueReject;
    final ratio = total == 0 ? 0.0 : correct / total;
    parity[label] = {
      'total': total,
      'sparkAccepted': _int(row['sparkAccepted']),
      'sparkRejected': _int(row['sparkRejected']),
      'trueAccept': trueAccept,
      'trueReject': trueReject,
      'falseAccept': falseAccept,
      'falseReject': falseReject,
      'parity': ratio,
    };
    gates.add(
      GateCheck(
        group: 'Class parity',
        name: '$label acceptance parity',
        threshold: '100.0%',
        current: ratio,
        unit: 'percent',
        pass: total > 0 && correct == total,
        detail: '$correct / $total',
      ),
    );
    gates.add(
      GateCheck(
        group: 'Class parity',
        name: '$label false accepts',
        threshold: '0',
        current: falseAccept.toDouble(),
        unit: 'count',
        pass: falseAccept == 0,
        detail: '$falseAccept statements',
      ),
    );
    gates.add(
      GateCheck(
        group: 'Class parity',
        name: '$label false rejects',
        threshold: '0',
        current: falseReject.toDouble(),
        unit: 'count',
        pass: falseReject == 0,
        detail: '$falseReject statements',
      ),
    );
  }

  gates.add(
    GateCheck(
      group: 'Parser suites',
      name: 'Parser-suite false accepts',
      threshold: '0',
      current: parserSuite.knownFalseAccepts.toDouble(),
      unit: 'count',
      pass: parserSuite.knownFalseAccepts == 0,
      detail:
          '${parserSuite.knownFalseAccepts} known of '
          '${parserSuite.runnable} runnable',
    ),
  );
  gates.add(
    GateCheck(
      group: 'Parser suites',
      name: 'Parser-suite unexpected accepts',
      threshold: '0',
      current: parserSuite.unexpectedAccepts.toDouble(),
      unit: 'count',
      pass: parserSuite.unexpectedAccepts == 0,
      detail: '${parserSuite.unexpectedAccepts} unrecorded',
    ),
  );

  final grammarByClass = _object(_object(grammar['parser'])['byClass']);
  final grammarRows = <String, Map<String, Object?>>{};
  for (final label in classes) {
    final row = _object(grammarByClass[label]);
    final rules = _int(row['rules']);
    final tested = _int(row['tested']);
    final implemented = _int(row['implemented']);
    final partial = _int(row['partial']);
    final missing = _int(row['missing']);
    final covered = tested + implemented;
    final ratio = rules == 0 ? 0.0 : covered / rules;
    grammarRows[label] = {
      'rules': rules,
      'tested': tested,
      'implemented': implemented,
      'partial': partial,
      'missing': missing,
      'coverage': ratio,
    };
    gates.add(
      GateCheck(
        group: 'Grammar coverage',
        name: '$label grammar coverage',
        threshold: '100.0%',
        current: ratio,
        unit: 'percent',
        pass: rules > 0 && covered == rules,
        detail: '$covered / $rules rules',
      ),
    );
  }

  final parserRuleCount = _int(_object(grammar['parser'])['ruleCount']);
  final lexerRuleCount = _int(_object(grammar['lexer'])['nonFragmentCount']);
  gates.add(
    GateCheck(
      group: 'Grammar coverage',
      name: 'Parser rule count',
      threshold: '285',
      current: parserRuleCount.toDouble(),
      unit: 'count',
      pass: parserRuleCount == 285,
      detail: '$parserRuleCount rules',
    ),
  );
  gates.add(
    GateCheck(
      group: 'Grammar coverage',
      name: 'Lexer rule count',
      threshold: '482',
      current: lexerRuleCount.toDouble(),
      unit: 'count',
      pass: lexerRuleCount == 482,
      detail: '$lexerRuleCount rules',
    ),
  );

  final checks = _object(l0['checks']);
  final roundTripFailures = _int(checks['roundTripFailures']);
  final successWithoutAst = _int(checks['successWithoutAst']);
  final successWithErrors = _int(checks['successWithErrors']);
  gates.add(
    GateCheck(
      group: 'Structural',
      name: 'Round-trip failures',
      threshold: '0',
      current: roundTripFailures.toDouble(),
      unit: 'count',
      pass: roundTripFailures == 0,
      detail: '$roundTripFailures failures',
    ),
  );
  gates.add(
    GateCheck(
      group: 'Structural',
      name: 'Success without AST',
      threshold: '0',
      current: successWithoutAst.toDouble(),
      unit: 'count',
      pass: successWithoutAst == 0,
      detail: '$successWithoutAst statements',
    ),
  );
  gates.add(
    GateCheck(
      group: 'Structural',
      name: 'Success with errors',
      threshold: '0',
      current: successWithErrors.toDouble(),
      unit: 'count',
      pass: successWithErrors == 0,
      detail: '$successWithErrors statements',
    ),
  );

  Map<String, Object?>? differentialSummary;
  if (differential != null) {
    final pairwise = _object(_object(differential['pairwise'])['query']);
    final sqlglot = _object(pairwise['ours_vs_sqlglot']);
    final sqlfluff = _object(pairwise['ours_vs_sqlfluff']);
    differentialSummary = {
      'sqlglotAgreement': _agreement(sqlglot),
      'sqlfluffAgreement': _agreement(sqlfluff),
      'sqlglotGap': _int(sqlglot['left_only']) + _int(sqlglot['right_only']),
      'note': 'secondary cross-check; not gated',
    };
  }

  return GateReport(
    pinMatches: pinMatches,
    pinDetail: pinDetail,
    gates: gates,
    parity: parity,
    grammar: grammarRows,
    parserSuite: parserSuite,
    differential: differentialSummary,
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
  final oraclePath = _argument(args, '--oracle', _defaultOracle);
  final grammarPath = _argument(args, '--grammar', _defaultGrammar);
  final differentialPath = _argument(
    args,
    '--differential',
    _defaultDifferential,
  );
  final expectedPath = _argument(args, '--expected', _defaultExpected);

  final l0 = await _readJson(l0Path);
  final oracle = await _readJson(oraclePath);
  final grammar = await _readJson(grammarPath);
  final expected = await _readJson(expectedPath);
  if (l0 == null || oracle == null || grammar == null || expected == null) {
    exitCode = 1;
    return;
  }
  final differential =
      File(differentialPath).existsSync()
          ? await _readJson(differentialPath)
          : null;

  final report = evaluateGate(
    l0: l0,
    oracle: oracle,
    grammar: grammar,
    expected: expected,
    parserSuite: runParserSuite(),
    differential: differential,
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
  stdout.writeln('Class parity (Spark oracle, 100% required)');
  stdout.writeln(
    'Class      Labelled  Spark-acc  Spark-rej  True-acc  True-rej  '
    'False-acc  False-rej  Parity',
  );
  for (final entry in report.parity.entries) {
    final row = entry.value;
    stdout.writeln(
      '${entry.key.padRight(10)} '
      '${_int(row['total']).toString().padLeft(8)} '
      '${_int(row['sparkAccepted']).toString().padLeft(10)} '
      '${_int(row['sparkRejected']).toString().padLeft(10)} '
      '${_int(row['trueAccept']).toString().padLeft(9)} '
      '${_int(row['trueReject']).toString().padLeft(9)} '
      '${_int(row['falseAccept']).toString().padLeft(10)} '
      '${_int(row['falseReject']).toString().padLeft(10)} '
      '${_percent(row['parity']! as double)}',
    );
  }
  stdout.writeln('');
  stdout.writeln('Grammar coverage (rules reachable from the class)');
  stdout.writeln(
    'Class      Rules  Tested  Implemented  Partial  Missing  Coverage',
  );
  for (final entry in report.grammar.entries) {
    final row = entry.value;
    stdout.writeln(
      '${entry.key.padRight(10)} '
      '${_int(row['rules']).toString().padLeft(5)} '
      '${_int(row['tested']).toString().padLeft(7)} '
      '${_int(row['implemented']).toString().padLeft(12)} '
      '${_int(row['partial']).toString().padLeft(8)} '
      '${_int(row['missing']).toString().padLeft(7)} '
      '${_percent(row['coverage']! as double)}',
    );
  }
  stdout.writeln('');
  stdout.writeln(
    'Parser suites: ${report.parserSuite.transcribed} transcribed, '
    '${report.parserSuite.runnable} runnable, '
    '${report.parserSuite.skipped} skipped, '
    '${report.parserSuite.rejected} rejected, '
    '${report.parserSuite.knownFalseAccepts} known false accepts, '
    '${report.parserSuite.unexpectedAccepts} unexpected accepts',
  );
  final differential = report.differential;
  if (differential != null) {
    stdout.writeln(
      'Differential (secondary): SQLGlot '
      '${_percent(differential['sqlglotAgreement']! as double)}, '
      'SQLFluff ${_percent(differential['sqlfluffAgreement']! as double)}',
    );
  } else {
    stdout.writeln('Differential (secondary): not run');
  }
  stdout.writeln('');
  stdout.writeln(
    'Gate                            Threshold   Current    Result',
  );
  const groups = [
    'Class parity',
    'Parser suites',
    'Grammar coverage',
    'Structural',
  ];
  for (final group in groups) {
    final gates = report.gates.where((gate) => gate.group == group).toList();
    if (gates.isEmpty) continue;
    stdout.writeln('-- $group --');
    for (final gate in gates) {
      stdout.writeln(
        '${gate.name.padRight(31)} ${gate.threshold.padRight(11)} '
        '${_format(gate).padRight(10)} ${gate.pass ? 'PASS' : 'FAIL'}',
      );
    }
  }
  stdout.writeln('');
  stdout.writeln(report.pass ? 'GATE PASS' : 'GATE FAIL');
}

String _format(GateCheck gate) =>
    gate.unit == 'percent'
        ? _percent(gate.current)
        : gate.current.toInt().toString();

String _percent(double value) => '${(value * 100).toStringAsFixed(2)}%';
