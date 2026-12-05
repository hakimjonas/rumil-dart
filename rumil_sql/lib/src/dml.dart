/// DML grammar for the `INSERT` family.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The single-insert DML subset.
final class SqlDmlGrammar {
  /// Builds the DML grammar on [grammar]'s name, partition, and query parsers.
  SqlDmlGrammar(this.grammar);

  /// The statement grammar this DML subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// `[WITH ctes] INSERT INTO|OVERWRITE [TABLE] name [PARTITION (...)]`
  /// `[IF NOT EXISTS] [(BY NAME) | (column, ...)] (VALUES ... | query)`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.dml, [
    optionalPart(grammar.ctes),
    singlePart(_keyword('insert')),
    singlePart(_keyword('overwrite') | _keyword('into')),
    optionalPart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.ddl.partitionSpec),
    optionalListPart(_ifNotExists),
    optionalPart(byName | grammar.columnList),
    singlePart(grammar.query),
  ]);

  /// `BY NAME` on an `INSERT`.
  late final SqlGreenParser byName = sqlNode(SqlSyn.byName, [
    singlePart(_keyword('by')),
    singlePart(_keyword('name')),
  ]);

  late final SqlGreenListParser _ifNotExists = greenSeq([
    singlePart(_keyword('if')),
    singlePart(_keyword('not')),
    singlePart(_keyword('exists')),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
