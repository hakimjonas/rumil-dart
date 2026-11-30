import 'package:test/test.dart';

import '../tool/gate.dart';

Map<String, Object?> l0({
  int querySuccess = 90,
  int roundTripFailures = 0,
  int successWithoutAst = 0,
  int successWithErrors = 0,
  String commit = 'abc',
}) => {
  'reference': {
    'commit': commit,
    'inputs': {'treeSha256': 'tree'},
  },
  'statements': {'count': 100, 'sha256': 'stmt'},
  'queryClass': {'total': 100, 'success': querySuccess},
  'byClass': {
    'select': {'total': 100, 'success': querySuccess},
  },
  'checks': {
    'roundTripFailures': roundTripFailures,
    'successWithoutAst': successWithoutAst,
    'successWithErrors': successWithErrors,
  },
};

Map<String, Object?> differential({
  int bothAccept = 80,
  int bothReject = 10,
  String commit = 'abc',
}) => {
  'reference': {
    'commit': commit,
    'inputs': {'treeSha256': 'tree'},
  },
  'statements': {'count': 100, 'sha256': 'stmt'},
  'pairwise': {
    'query': {
      'ours_vs_sqlglot': {
        'total': 100,
        'both_accept': bothAccept,
        'both_reject': bothReject,
      },
      'ours_vs_sqlfluff': {
        'total': 100,
        'both_accept': bothAccept,
        'both_reject': bothReject,
      },
    },
  },
};

Map<String, Object?> expected({String commit = 'abc'}) => {
  'reference': {'commit': commit, 'inputsTreeSha256': 'tree'},
  'statements': {'count': 100, 'sha256': 'stmt'},
};

GateReport evaluate({
  Map<String, Object?>? l0Document,
  Map<String, Object?>? differentialDocument,
  Map<String, Object?>? expectedDocument,
}) => evaluateGate(
  l0: l0Document ?? l0(),
  differential: differentialDocument ?? differential(),
  expected: expectedDocument ?? expected(),
);

void main() {
  test('passes on synthetic passing outputs', () {
    final report = evaluate();
    expect(report.pinMatches, isTrue);
    expect(report.gates, hasLength(5));
    expect(report.gates.every((gate) => gate.pass), isTrue);
    expect(report.pass, isTrue);
    expect(gateExitCode(report), 0);
    expect(report.toJson()['pass'], isTrue);
  });

  test('fails when query acceptance is below 80%', () {
    final report = evaluate(l0Document: l0(querySuccess: 79));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails when SQLFluff agreement is below 80%', () {
    final report = evaluate(
      differentialDocument: differential(bothAccept: 70, bothReject: 9),
    );
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails on a round-trip failure', () {
    final report = evaluate(l0Document: l0(roundTripFailures: 1));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails when a Success has no AST', () {
    final report = evaluate(l0Document: l0(successWithoutAst: 1));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails when a Success has errors', () {
    final report = evaluate(l0Document: l0(successWithErrors: 1));
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails closed when the pin differs', () {
    final report = evaluate(expectedDocument: expected(commit: 'def'));
    expect(report.pinMatches, isFalse);
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });

  test('fails closed when differential has no statement summary', () {
    final report = evaluate(
      differentialDocument: {
        'reference': {
          'commit': 'abc',
          'inputs': {'treeSha256': 'tree'},
        },
        'pairwise': {
          'query': {
            'ours_vs_sqlglot': {
              'total': 100,
              'both_accept': 80,
              'both_reject': 10,
            },
            'ours_vs_sqlfluff': {
              'total': 100,
              'both_accept': 80,
              'both_reject': 10,
            },
          },
        },
      },
    );
    expect(report.pinMatches, isFalse);
    expect(report.pass, isFalse);
    expect(gateExitCode(report), 1);
  });
}
