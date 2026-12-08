/// The `COMMENT ON` statement grammar.
///
/// The rule follows the pinned `commentTable` and `commentNamespace`
/// alternatives:
/// `COMMENT ON TABLE identifierReference IS comment` and
/// `COMMENT ON (NAMESPACE | DATABASE | SCHEMA) identifierReference IS comment`,
/// where `comment` is a string literal or `NULL`. The pinned grammar has no
/// `COMMENT ON VIEW` or `COMMENT ON COLUMN` form.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The `COMMENT ON` subset.
final class SqlCommentGrammar {
  /// Builds the COMMENT grammar on [grammar]'s name parser.
  SqlCommentGrammar(this.grammar);

  /// The statement grammar this COMMENT subset is attached to.
  final SqlGrammar grammar;

  /// `COMMENT ON (TABLE | NAMESPACE | DATABASE | SCHEMA) name IS comment`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.comment, [
    singlePart(_keyword('comment')),
    singlePart(_keyword('on')),
    singlePart(_targetKind),
    singlePart(grammar.ddl.objectName),
    singlePart(_keyword('is')),
    singlePart(_commentValue),
  ]);

  late final SqlGreenParser _targetKind =
      _keyword('table') |
      _keyword('schema') |
      _keyword('database') |
      _keyword('namespace');

  /// The `comment` rule: a string literal or `NULL`.
  late final SqlGreenParser _commentValue = sqlNode(SqlSyn.commentValue, [
    singlePart(grammar.expressions.stringLitParser | _keyword('null')),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
