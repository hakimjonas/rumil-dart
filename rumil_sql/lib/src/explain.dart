/// The `EXPLAIN` statement grammar.
///
/// The rule follows the pinned `explain` alternative:
/// `EXPLAIN (LOGICAL | FORMATTED | EXTENDED | CODEGEN | COST)?`
/// `(statement | setResetStatement)`. The wrapped statement is parsed with the
/// normal statement grammar; `EXPLAIN` only wraps it.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The `EXPLAIN` subset.
final class SqlExplainGrammar {
  /// Builds the EXPLAIN grammar on [grammar]'s statement parser.
  SqlExplainGrammar(this.grammar);

  /// The statement grammar this EXPLAIN subset is attached to.
  final SqlGrammar grammar;

  /// `EXPLAIN [mode] statement`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.explain, [
    singlePart(_keyword('explain')),
    optionalPart(_mode),
    singlePart(defer<ParseError, SqlGreen>(() => grammar.statement)),
  ]);

  late final SqlGreenParser _mode =
      _keyword('logical') |
      _keyword('formatted') |
      _keyword('extended') |
      _keyword('codegen') |
      _keyword('cost');

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
