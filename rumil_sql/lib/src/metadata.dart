/// Metadata grammar for the `DESCRIBE`/`DESC` and `SHOW` family.
///
/// The rules follow the pinned `SqlBaseParser.g4` alternatives
/// `describeRelation`, `describeQuery`, `describeFunction`, `showTables`,
/// `showTableExtended`, `showTblProperties`, `showColumns`, `showViews`, and
/// `showCreateTable`. Names, partition specs, and queries reuse the existing
/// DDL and query parsers.
///
/// Two parse-time checks mirror Spark's `AstBuilder`, which rejects some
/// grammatically valid forms: `AS JSON` requires `EXTENDED` and no column
/// name, and a partition key without a value is rejected for a describe.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'tokens.dart';

/// The metadata statement subset.
final class SqlMetadataGrammar {
  /// Builds the metadata grammar on [grammar]'s expression, name, partition,
  /// and query parsers.
  SqlMetadataGrammar(this.grammar);

  /// The statement grammar this metadata subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// A `DESCRIBE`/`DESC` or `SHOW` statement.
  late final SqlGreenParser statement = sqlNode(SqlSyn.metadata, [
    singlePart(_describe | _show),
  ]);

  // ---- DESCRIBE / DESC ----

  /// The describe alternatives in precedence order.
  ///
  /// `FUNCTION` and `QUERY` are matched before a relation so the keyword is
  /// not read as the object name. The bare query is last: its leading
  /// `SELECT`, `WITH`, `VALUES`, or `FROM` is a name to the relation rule, so
  /// that rule refuses those words and lets the query rule take them.
  late final SqlGreenParser _describe =
      _describeFunction |
      _describeQueryWithKeyword |
      _describeNamespace |
      _describeRelation |
      _describeQuery;

  /// `DESCRIBE|DESC (SCHEMA|DATABASE|NAMESPACE) [EXTENDED] name`.
  late final SqlGreenParser _describeNamespace =
      sqlNode(SqlSyn.describeNamespace, [
        singlePart(_describeCommand),
        singlePart(_namespaceWord),
        optionalPart(_keyword('extended')),
        singlePart(grammar.ddl.objectName),
      ]);

  late final SqlGreenParser _namespaceWord =
      _keyword('schema') | _keyword('database') | _keyword('namespace');

  late final SqlGreenParser _describeCommand =
      _keyword('describe') | _keyword('desc');

  /// `DESCRIBE|DESC FUNCTION [EXTENDED] name`.
  late final SqlGreenParser _describeFunction =
      sqlNode(SqlSyn.describeFunction, [
        singlePart(_describeCommand),
        singlePart(_keyword('function')),
        optionalPart(_keyword('extended')),
        singlePart(_describeFunctionName),
      ]);

  /// `describeFuncName`: an identifier reference, a string literal, or an
  /// operator.
  late final SqlGreenParser _describeFunctionName = sqlNode(
    SqlSyn.describeFunctionName,
    [singlePart(grammar.ddl.objectName | stringToken() | _symbolOperator)],
  );

  /// `DESCRIBE|DESC QUERY query`.
  late final SqlGreenParser _describeQueryWithKeyword =
      sqlNode(SqlSyn.describeQuery, [
        singlePart(_describeCommand),
        singlePart(_keyword('query')),
        singlePart(grammar.query),
      ]);

  /// `DESCRIBE|DESC [TABLE] [EXTENDED|FORMATTED] name [PARTITION (...)]`
  /// `[column] [AS JSON]`, or `DESCRIBE|DESC [QUERY] query`.
  late final SqlGreenParser _describeRelation =
      sqlNode(SqlSyn.describeRelation, [
        singlePart(_describeCommand),
        optionalPart(_keyword('table')),
        optionalPart(_keyword('extended') | _keyword('formatted')),
        singlePart(_relationName),
        optionalPart(grammar.ddl.partitionSpec),
        optionalListPart(_describeTail),
      ]).flatMap(_validateDescribeRelation);

  /// A relation name that does not begin a query.
  ///
  /// `SELECT`, `WITH`, `VALUES`, and `FROM` are non-reserved words, so the
  /// name rule would consume them as an identifier. Spark's parser chooses
  /// the query alternative for those, and so does this rule.
  late final SqlGreenParser _relationName = _atQueryStarter.flatMap(
    (atQueryStarter) =>
        atQueryStarter
            ? failure<ParseError, SqlGreen>(
              CustomError('describe relation name', Location.zero),
            )
            : grammar.ddl.objectName,
  );

  late final Parser<ParseError, bool> _atQueryStarter =
      (_keyword('procedure') |
              _keyword('select') |
              _keyword('with') |
              _keyword('values') |
              _keyword('from'))
          .lookAhead
          .map((_) => true) |
      succeed<ParseError, bool>(false);

  /// The optional `[column] [AS JSON]` tail.
  ///
  /// `AS JSON` is tried first so the `AS` is not read as the column name.
  late final Parser<ParseError, List<SqlGreen>> _describeTail =
      singlePart(_describeAsJson) |
      greenSeq([singlePart(_describeColName), optionalPart(_describeAsJson)]);

  late final SqlGreenParser _describeAsJson = sqlNode(SqlSyn.describeAsJson, [
    singlePart(_keyword('as')),
    singlePart(_keyword('json')),
  ]);

  /// `describeColName`: one dotted column name.
  late final SqlGreenParser _describeColName = sqlNode(SqlSyn.describeColName, [
    singlePart(expressions.identifierNameParser),
    manyParts(pairParts(symbolToken('.'), expressions.identifierNameParser)),
  ]);

  /// `DESCRIBE|DESC [QUERY] query` without the `QUERY` keyword.
  late final SqlGreenParser _describeQuery = sqlNode(SqlSyn.describeQuery, [
    singlePart(_describeCommand),
    singlePart(grammar.query),
  ]);

  Parser<ParseError, SqlGreen> _validateDescribeRelation(SqlGreen green) {
    final children = childrenOf(green);
    final asJson = firstOfKind(children, SqlSyn.describeAsJson) != null;
    if (asJson && !hasKeyword(children, 'extended')) {
      return _rejected('DESCRIBE ... AS JSON requires EXTENDED');
    }
    if (asJson && firstOfKind(children, SqlSyn.describeColName) != null) {
      return _rejected('DESCRIBE column AS JSON is unsupported');
    }
    final partition = firstOfKind(children, SqlSyn.partitionSpec);
    if (partition != null) {
      for (final child in childrenOf(partition)) {
        if (syntaxKindOf(child) == SqlSyn.partitionValue &&
            !_hasEquals(child)) {
          return _rejected('partition value requires a value');
        }
      }
    }
    return succeed<ParseError, SqlGreen>(green);
  }

  bool _hasEquals(SqlGreen green) {
    for (final child in childrenOf(green)) {
      final token = significantToken(child);
      if (token != null && token.text == '=') return true;
    }
    return false;
  }

  Parser<ParseError, SqlGreen> _rejected(String reason) =>
      failure<ParseError, SqlGreen>(
        CustomError(reason, Location.zero),
      ).expect(reason);

  // ---- SHOW ----

  late final SqlGreenParser _show =
      _showCreateTable |
      _showTableExtended |
      _showTables |
      _showTblProperties |
      _showColumns |
      _showViews |
      _showCurrentNamespace |
      _showNamespaces |
      _showPartitions;

  late final SqlGreenParser _showCommand = _keyword('show');

  /// `SHOW (NAMESPACES|DATABASES|SCHEMAS) [(FROM|IN) name] [LIKE? '...']`.
  late final SqlGreenParser _showNamespaces = sqlNode(SqlSyn.showNamespaces, [
    singlePart(_showCommand),
    singlePart(_namespacesWord),
    optionalPart(_showNamespace),
    optionalPart(_showPattern),
  ]);

  late final SqlGreenParser _namespacesWord =
      _keyword('namespaces') | _keyword('databases') | _keyword('schemas');

  /// `SHOW CURRENT (SCHEMA|DATABASE|NAMESPACE)`.
  late final SqlGreenParser _showCurrentNamespace =
      sqlNode(SqlSyn.showCurrentNamespace, [
        singlePart(_showCommand),
        singlePart(_keyword('current')),
        singlePart(_namespaceWord),
      ]);

  /// `SHOW PARTITIONS name [PARTITION (...)]`.
  late final SqlGreenParser _showPartitions = sqlNode(SqlSyn.showPartitions, [
    singlePart(_showCommand),
    singlePart(_keyword('partitions')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.ddl.partitionSpec),
  ]);

  /// `SHOW TABLES [IN|FROM name] [LIKE? 'pattern']`.
  late final SqlGreenParser _showTables = sqlNode(SqlSyn.showTables, [
    singlePart(_showCommand),
    singlePart(_keyword('tables')),
    optionalPart(_showNamespace),
    optionalPart(_showPattern),
  ]);

  /// `SHOW TABLE EXTENDED [IN|FROM name] LIKE 'pattern' [PARTITION (...)]`.
  late final SqlGreenParser _showTableExtended =
      sqlNode(SqlSyn.showTableExtended, [
        singlePart(_showCommand),
        singlePart(_keyword('table')),
        singlePart(_keyword('extended')),
        optionalPart(_showNamespace),
        singlePart(_keyword('like')),
        singlePart(_showPattern),
        optionalPart(grammar.ddl.partitionSpec),
      ]);

  /// `SHOW TBLPROPERTIES name [(key)]`.
  late final SqlGreenParser _showTblProperties = sqlNode(
    SqlSyn.showTblProperties,
    [
      singlePart(_showCommand),
      singlePart(_keyword('tblproperties')),
      singlePart(_showName),
      optionalListPart(
        greenSeq([
          singlePart(symbolToken('(')),
          singlePart(_showTblPropertiesKey),
          singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
        ]),
      ),
    ],
  );

  late final SqlGreenParser _showTblPropertiesKey = sqlNode(
    SqlSyn.showTblPropertiesKey,
    [singlePart(_propertyKey | stringToken())],
  );

  late final SqlGreenParser _propertyKey = sqlNode(SqlSyn.propertyKey, [
    singlePart(identifierToken()),
    manyParts(pairParts(symbolToken('.'), identifierToken())),
  ]);

  /// `SHOW COLUMNS (FROM|IN) table [IN|FROM name]`.
  late final SqlGreenParser _showColumns = sqlNode(SqlSyn.showColumns, [
    singlePart(_showCommand),
    singlePart(_keyword('columns')),
    singlePart(_keyword('from') | _keyword('in')),
    singlePart(_showName),
    optionalPart(_showNamespace),
  ]);

  /// `SHOW CREATE TABLE name [AS SERDE]`.
  late final SqlGreenParser _showCreateTable = sqlNode(SqlSyn.showCreateTable, [
    singlePart(_showCommand),
    singlePart(_keyword('create')),
    singlePart(_keyword('table')),
    singlePart(_showName),
    optionalListPart(
      greenSeq([singlePart(_keyword('as')), singlePart(_keyword('serde'))]),
    ),
  ]);

  /// `SHOW VIEWS [IN|FROM name] [LIKE? 'pattern']`.
  late final SqlGreenParser _showViews = sqlNode(SqlSyn.showViews, [
    singlePart(_showCommand),
    singlePart(_keyword('views')),
    optionalPart(_showNamespace),
    optionalPart(_showPattern),
  ]);

  late final SqlGreenParser _showName = sqlNode(SqlSyn.showName, [
    singlePart(grammar.ddl.objectName),
  ]);

  late final SqlGreenParser _showNamespace = sqlNode(SqlSyn.showNamespace, [
    singlePart(_keyword('from') | _keyword('in')),
    singlePart(grammar.ddl.objectName),
  ]);

  /// `LIKE? 'pattern'`.
  late final SqlGreenParser _showPattern = sqlNode(SqlSyn.showPattern, [
    optionalPart(_keyword('like')),
    singlePart(stringToken()),
  ]);

  /// An operator accepted as a `describeFuncName`.
  ///
  /// A word operator such as `DIV` is a name and is handled by the object
  /// name rule. Longer symbols come first so `<=` is not read as `<` `=`.
  late final SqlGreenParser _symbolOperator =
      symbolToken('<=>') |
      symbolToken('>>>') |
      symbolToken('>>') |
      symbolToken('<<') |
      symbolToken('<=') |
      symbolToken('>=') |
      symbolToken('<>') |
      symbolToken('!=') |
      symbolToken('==') |
      symbolToken('=') |
      symbolToken('<') |
      symbolToken('>') |
      symbolToken('+') |
      symbolToken('-') |
      symbolToken('*') |
      symbolToken('/') |
      symbolToken('%') |
      symbolToken('&') |
      symbolToken('|') |
      symbolToken('^') |
      symbolToken('~') |
      symbolToken('!');

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
