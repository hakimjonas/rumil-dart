/// The `TRUNCATE TABLE` statement grammar.
///
/// The rule follows the pinned `truncateTable` alternative:
/// `TRUNCATE TABLE identifierReference partitionSpec?`. The table name reuses
/// the identifier-lite or multipart name rule and the partition spec reuses
/// the DDL rule.
library;

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The `TRUNCATE TABLE` subset.
final class SqlTruncateGrammar {
  /// Builds the TRUNCATE grammar on [grammar]'s name and partition parsers.
  SqlTruncateGrammar(this.grammar);

  /// The statement grammar this TRUNCATE subset is attached to.
  final SqlGrammar grammar;

  /// `TRUNCATE TABLE name [PARTITION (...)]`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.truncate, [
    singlePart(_keyword('truncate')),
    singlePart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.ddl.partitionSpec),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
