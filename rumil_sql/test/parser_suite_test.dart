import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

import '../tool/parser_suite_cases.dart';

/// Whether [sql] is a clean `Success`.
bool accepts(String sql) => parseSql(sql) is Success<ParseError, SqlParsed>;

String label(ParserSuiteCase testCase) =>
    '${testCase.suite}:${testCase.line} '
    '${testCase.sql.replaceAll('\n', ' ').trim()}';

void main() {
  group('Spark parser-suite reject cases', () {
    for (final testCase in parserSuiteCases) {
      final reason = testCase.skipReason;
      if (reason != null) {
        test('skip ${label(testCase)}', () {}, skip: reason);
        continue;
      }
      if (testCase.knownFalseAccept) {
        test('known false accept ${label(testCase)}', () {
          expect(
            accepts(testCase.sql),
            isTrue,
            reason:
                'This case is a Spark parse rejection that rumil_sql accepts. '
                'It is recorded in the gap table; remove it from '
                'knownFalseAccept when the parser starts rejecting it.',
          );
        });
        continue;
      }
      test('reject ${label(testCase)}', () {
        expect(
          accepts(testCase.sql),
          isFalse,
          reason: 'Spark rejects this statement at parse time.',
        );
      });
    }
  });
}
