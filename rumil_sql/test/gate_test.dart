import 'package:test/test.dart';

import '../tool/gate.dart';

const List<String> _classes = [
  'select',
  'with',
  'ddl',
  'dml',
  'set',
  'describe',
  'other',
];

Map<String, Object?> l0({
  int roundTripFailures = 0,
  int successWithoutAst = 0,
  int successWithErrors = 0,
  String commit = 'abc',
}) => {
  'reference': {
    'commit': commit,
    'inputs': {'treeSha256': 'inputs'},
  },
  'statements': {'count': 100, 'sha256': 'stmt'},
  'checks': {
    'roundTripFailures': roundTripFailures,
    'successWithoutAst': successWithoutAst,
    'successWithErrors': successWithErrors,
  },
};

Map<String, Object?> oracle({
  int falseAccept = 0,
  int falseReject = 0,
  int total = 10,
  String commit = 'abc',
}) => {
  'reference': {
    'commit': commit,
    'inputsTreeSha256': 'inputs',
    'resultsTreeSha256': 'results',
    'analyzerResultsTreeSha256': 'analyzer',
    'parserSuitesTreeSha256': 'suites',
  },
  'statements': {'count': 100, 'sha256': 'stmt'},
  'byClass': {
    for (final label in _classes)
      label: {
        'total': total,
        'sparkAccepted': total - 1,
        'sparkRejected': 1,
        'trueAccept': total - 1 - falseAccept,
        'trueReject': 1 - falseReject,
        'falseAccept': falseAccept,
        'falseReject': falseReject,
      },
  },
};

Map<String, Object?> grammar({
  int rules = 10,
  int tested = 8,
  int implemented = 2,
  int partial = 0,
  int missing = 0,
}) => {
  'reference': {'parserSha256': 'parser', 'lexerSha256': 'lexer'},
  'parser': {
    'ruleCount': 283,
    'byClass': {
      for (final label in _classes)
        label: {
          'rules': rules,
          'tested': tested,
          'implemented': implemented,
          'partial': partial,
          'missing': missing,
        },
    },
  },
  'lexer': {'ruleCount': 488, 'nonFragmentCount': 482},
};

Map<String, Object?> expected({String commit = 'abc'}) => {
  'l0': {
    'reference': {'commit': commit, 'inputsTreeSha256': 'inputs'},
    'statements': {'count': 100, 'sha256': 'stmt'},
  },
  'oracle': {
    'reference': {
      'commit': commit,
      'inputsTreeSha256': 'inputs',
      'resultsTreeSha256': 'results',
      'analyzerResultsTreeSha256': 'analyzer',
      'parserSuitesTreeSha256': 'suites',
    },
    'statements': {'count': 100, 'sha256': 'stmt'},
  },
  'grammar': {
    'reference': {'parserSha256': 'parser', 'lexerSha256': 'lexer'},
  },
};

const ParserSuiteOutcome passingSuite = ParserSuiteOutcome(
  transcribed: 10,
  runnable: 9,
  skipped: 1,
  rejected: 9,
  knownFalseAccepts: 0,
  unexpectedAccepts: 0,
);

GateReport evaluate({
  Map<String, Object?>? l0Document,
  Map<String, Object?>? oracleDocument,
  Map<String, Object?>? grammarDocument,
  Map<String, Object?>? expectedDocument,
  ParserSuiteOutcome parserSuite = passingSuite,
}) => evaluateGate(
  l0: l0Document ?? l0(),
  oracle: oracleDocument ?? oracle(),
  grammar: grammarDocument ?? grammar(),
  expected: expectedDocument ?? expected(),
  parserSuite: parserSuite,
);

void main() {
  test('passes on synthetic passing outputs', () {
    final report = evaluate();
    expect(report.pinMatches, isTrue);
    expect(report.gates.every((gate) => gate.pass), isTrue);
    expect(report.pass, isTrue);
    expect(gateExitCode(report), 0);
    expect(report.toJson()['pass'], isTrue);
  });

  test('fails on a false accept in a class', () {
    final report = evaluate(oracleDocument: oracle(falseAccept: 1));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
    expect(
      report.gates.where(
        (gate) => gate.name == 'select false accepts' && !gate.pass,
      ),
      isNotEmpty,
    );
  });

  test('fails on a false reject in a class', () {
    final report = evaluate(oracleDocument: oracle(falseReject: 1));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails when a class has no labelled statements', () {
    final report = evaluate(
      oracleDocument: {
        ...oracle(),
        'byClass': {
          ...(oracle()['byClass']! as Map<String, Object?>),
          'select': {
            'total': 0,
            'sparkAccepted': 0,
            'sparkRejected': 0,
            'trueAccept': 0,
            'trueReject': 0,
            'falseAccept': 0,
            'falseReject': 0,
          },
        },
      },
    );
    expect(report.pass, isFalse);
  });

  test('fails on a recorded parser-suite false accept', () {
    final report = evaluate(
      parserSuite: const ParserSuiteOutcome(
        transcribed: 10,
        runnable: 9,
        skipped: 1,
        rejected: 8,
        knownFalseAccepts: 1,
        unexpectedAccepts: 0,
      ),
    );
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails on an unexpected parser-suite accept', () {
    final report = evaluate(
      parserSuite: const ParserSuiteOutcome(
        transcribed: 10,
        runnable: 9,
        skipped: 1,
        rejected: 8,
        knownFalseAccepts: 0,
        unexpectedAccepts: 1,
      ),
    );
    expect(report.pass, isFalse);
  });

  test('fails when grammar coverage is below 100%', () {
    final report = evaluate(grammarDocument: grammar(missing: 1, tested: 7));
    expect(report.pass, isFalse);
    expect(
      report.gates.where(
        (gate) => gate.name == 'select grammar coverage' && !gate.pass,
      ),
      isNotEmpty,
    );
  });

  test('fails on a round-trip failure', () {
    final report = evaluate(l0Document: l0(roundTripFailures: 1));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails when a Success has no AST', () {
    final report = evaluate(l0Document: l0(successWithoutAst: 1));
    expect(report.pass, isFalse);
  });

  test('fails when a Success has errors', () {
    final report = evaluate(l0Document: l0(successWithErrors: 1));
    expect(report.pass, isFalse);
  });

  test('fails closed when the pin differs', () {
    final report = evaluate(expectedDocument: expected(commit: 'def'));
    expect(report.pinMatches, isFalse);
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails closed when the statement summary is missing', () {
    final report = evaluate(oracleDocument: {...oracle(), 'statements': null});
    expect(report.pinMatches, isFalse);
    expect(report.pass, isFalse);
  });

  test('fails when the pinned rule count changes', () {
    final report = evaluate(
      grammarDocument: {
        ...grammar(),
        'parser': {
          ...(grammar()['parser']! as Map<String, Object?>),
          'ruleCount': 300,
        },
      },
    );
    expect(report.pass, isFalse);
  });
}
