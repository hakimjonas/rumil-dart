/// The `ANALYZE TABLE` statement grammar.
///
/// The rule follows the pinned `analyze` alternative:
/// `ANALYZE TABLE identifierReference partitionSpec? COMPUTE STATISTICS`
/// `(simpleIdentifier | FOR COLUMNS identifierSeq | FOR ALL COLUMNS)?`.
/// Spark's builder accepts only `NOSCAN` as the simple identifier; other
/// words there are a parse error. The `ANALYZE TABLES` alternative has no
/// corpus statement and stays out.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';

/// The `ANALYZE TABLE` subset.
final class SqlAnalyzeGrammar {
  /// Builds the ANALYZE grammar on [grammar]'s name, partition, and
  /// identifier parsers.
  SqlAnalyzeGrammar(this.grammar);

  /// The statement grammar this ANALYZE subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// `ANALYZE TABLE name [PARTITION (...)] COMPUTE STATISTICS [scope]`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.analyze, [
    singlePart(_keyword('analyze')),
    singlePart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.ddl.partitionSpec),
    singlePart(_keyword('compute')),
    singlePart(_keyword('statistics')),
    optionalPart(_scope),
  ]);

  late final SqlGreenParser _scope = _forAllColumns | _forColumns | _noscan;

  late final SqlGreenParser _forAllColumns = sqlNode(SqlSyn.analyzeScope, [
    singlePart(_keyword('for')),
    singlePart(_keyword('all')),
    singlePart(_keyword('columns')),
  ]);

  late final SqlGreenParser _forColumns = sqlNode(SqlSyn.analyzeScope, [
    singlePart(_keyword('for')),
    singlePart(_keyword('columns')),
    singlePart(expressions.identifierNameParser),
    manyParts(pairParts(symbolToken(','), expressions.identifierNameParser)),
  ]);

  /// The `simpleIdentifier` slot. Spark's builder accepts only `NOSCAN`.
  late final SqlGreenParser _noscan = sqlNode(SqlSyn.analyzeScope, [
    singlePart(identifierToken()),
  ]).flatMap((green) {
    final raw = firstTextOfKind(childrenOf(green), SqlTok.identifier);
    if (raw != null && raw.toLowerCase() == 'noscan') {
      return succeed<ParseError, SqlGreen>(green);
    }
    return failure<ParseError, SqlGreen>(
      CustomError('COMPUTE STATISTICS', Location.zero),
    ).expect('COMPUTE STATISTICS does not accept "${raw ?? ''}"');
  });

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
