/// Statement forms that the pinned `statement` rule has but the main
/// subset grammars do not model with a dedicated AST.
///
/// The forms parse into a [SqlSyn.extraStatement] node and lower to
/// [SqlExtraStatement] with the leading keywords as the kind. The Hive
/// native commands are matched only to be rejected, matching Spark's
/// `#failNativeCommand`.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The extra statement subset.
final class SqlExtraGrammar {
  /// Builds the subset on [grammar].
  SqlExtraGrammar(this.grammar);

  /// The statement grammar this subset is attached to.
  final SqlGrammar grammar;

  /// The expression grammar shared with [grammar].
  SqlExpressions get expressions => grammar.expressions;

  /// One extra statement.
  late final SqlGreenParser statement = sqlNode(SqlSyn.metadata, [
    singlePart(
      _setCatalog |
          _analyzeTables |
          _alterExtras |
          _createMetricView |
          _cursors |
          _showExtras |
          _describeProcedure |
          _loadData |
          _manageResource |
          _dropIndex |
          _call |
          _pipelineDataset |
          _pipelineFlow |
          _failNative,
    ),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);

  SqlGreenParser _extra(
    List<Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>>> parts,
  ) => sqlNode(SqlSyn.extraStatement, parts);

  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> _kw(String word) =>
      singlePart(_keyword(word));

  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> _name() =>
      singlePart(grammar.ddl.objectName);

  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> _identifier() =>
      singlePart(expressions.simpleIdentifierParser);

  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> _string() =>
      singlePart(stringToken());

  // ---- SET CATALOG ----

  late final SqlGreenParser _setCatalog = _extra([
    _kw('set'),
    _kw('catalog'),
    _name(),
  ]);

  // ---- ANALYZE TABLES ----

  late final SqlGreenParser _analyzeTables = _extra([
    _kw('analyze'),
    _kw('tables'),
    optionalListPart(greenSeq([_kw('from') | _kw('in'), _name()])),
    _kw('compute'),
    _kw('statistics'),
    optionalListPart(greenSeq([_identifier()])),
  ]);

  // ---- ALTER TABLE remainder ----

  late final SqlGreenParser _alterExtras =
      _alterReplaceColumns |
      _alterDropPartitions |
      _alterRecoverPartitions |
      _alterClusterBy |
      _alterTableCollation |
      _alterAddConstraint |
      _alterDropConstraint;

  Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>> _alterTableHead() =>
      greenSeq([_kw('alter'), _kw('table'), _name()]);

  late final SqlGreenParser _alterReplaceColumns = _extra([
    _alterTableHead(),
    _kw('replace'),
    _kw('columns'),
    singlePart(symbolToken('(')),
    singlePart(grammar.ddl.qualifiedColTypeWithPositionList),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  late final SqlGreenParser _alterDropPartitions = _extra([
    _alterTableHead(),
    _kw('drop'),
    optionalListPart(greenSeq([_kw('if'), _kw('exists')])),
    singlePart(grammar.ddl.partitionSpec),
    manyParts(pairParts(symbolToken(','), grammar.ddl.partitionSpec)),
    optionalListPart(greenSeq([_kw('purge')])),
  ]);

  late final SqlGreenParser _alterRecoverPartitions = _extra([
    _alterTableHead(),
    _kw('recover'),
    _kw('partitions'),
  ]);

  late final SqlGreenParser _alterClusterBy = _extra([
    _alterTableHead(),
    _kw('cluster'),
    _kw('by'),
    singlePart(_clusterByNames | _noneKeyword),
  ]);

  late final SqlGreenParser _clusterByNames =
      sqlNode(SqlSyn.multipartIdentifierList, [
        singlePart(symbolToken('(')),
        singlePart(expressions.multipartIdentifierListParser),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]);

  late final SqlGreenParser _noneKeyword = _keyword('none');

  late final SqlGreenParser _alterTableCollation = _extra([
    _alterTableHead(),
    singlePart(grammar.ddl.collationSpec),
  ]);

  late final SqlGreenParser _alterAddConstraint = _extra([
    _alterTableHead(),
    _kw('add'),
    singlePart(grammar.ddl.tableConstraintDefinition),
  ]);

  late final SqlGreenParser _alterDropConstraint = _extra([
    _alterTableHead(),
    _kw('drop'),
    _kw('constraint'),
    optionalListPart(greenSeq([_kw('if'), _kw('exists')])),
    _identifier(),
    optionalListPart(greenSeq([_kw('restrict') | _kw('cascade')])),
  ]);

  // ---- CREATE METRIC VIEW ----

  late final SqlGreenParser _createMetricView = _extra([
    _kw('create'),
    optionalListPart(greenSeq([_kw('or'), _kw('replace')])),
    _kw('view'),
    optionalListPart(greenSeq([_kw('if'), _kw('not'), _kw('exists')])),
    _name(),
    manyParts(
      greenSeq([_kw('with'), _kw('metrics')]) |
          greenSeq([_kw('comment'), _string()]) |
          greenSeq([
            _kw('tblproperties'),
            singlePart(grammar.propertyListParser),
          ]),
    ),
    _kw('as'),
    singlePart(grammar.ddl.codeLiteral),
  ]);

  // ---- Cursors ----

  late final SqlGreenParser _cursors =
      _declareCursor | _openCursor | _fetchCursor | _closeCursor;

  late final SqlGreenParser _declareCursor = _extra([
    _kw('declare'),
    _identifier(),
    optionalListPart(greenSeq([_kw('asensitive') | _kw('insensitive')])),
    _kw('cursor'),
    _kw('for'),
    singlePart(grammar.query),
    optionalListPart(greenSeq([_kw('for'), _kw('read'), _kw('only')])),
  ]);

  late final SqlGreenParser _openCursor = _extra([
    _kw('open'),
    _name(),
    optionalListPart(
      greenSeq([
        _kw('using'),
        singlePart(symbolToken('(')),
        expressions.expressionListParser,
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
  ]);

  late final SqlGreenParser _fetchCursor = _extra([
    _kw('fetch'),
    optionalListPart(
      greenSeq([
            optionalListPart(greenSeq([_kw('next')])),
            _kw('from'),
          ]) |
          greenSeq([_kw('from')]),
    ),
    _name(),
    _kw('into'),
    singlePart(expressions.multipartIdentifierListParser),
  ]);

  late final SqlGreenParser _closeCursor = _extra([_kw('close'), _name()]);

  // ---- SHOW / DESCRIBE remainder ----

  late final SqlGreenParser _showExtras =
      _showFunctions |
      _showProcedures |
      _showCatalogs |
      _showCollations |
      _describeProcedure;

  late final SqlGreenParser _showFunctions = _extra([
    _kw('show'),
    _kw('functions'),
    optionalListPart(greenSeq([_kw('from') | _kw('in'), _name()])),
    optionalListPart(
      greenSeq([
        optionalListPart(greenSeq([_kw('like')])),
        singlePart(expressions.multipartIdentifierListParser | stringToken()),
      ]),
    ),
  ]);

  late final SqlGreenParser _showProcedures = _extra([
    _kw('show'),
    _kw('procedures'),
    optionalListPart(greenSeq([_kw('from') | _kw('in'), _name()])),
  ]);

  late final SqlGreenParser _showCatalogs = _extra([
    _kw('show'),
    _kw('catalogs'),
    optionalListPart(
      greenSeq([
        optionalListPart(greenSeq([_kw('like')])),
        _string(),
      ]),
    ),
  ]);

  late final SqlGreenParser _showCollations = _extra([
    _kw('show'),
    _kw('collations'),
    optionalListPart(
      greenSeq([
        optionalListPart(greenSeq([_kw('like')])),
        _string(),
      ]),
    ),
  ]);

  late final SqlGreenParser _describeProcedure = _extra([
    _kw('describe') | _kw('desc'),
    _kw('procedure'),
    _name(),
  ]);

  // ---- LOAD DATA ----

  late final SqlGreenParser _loadData = _extra([
    _kw('load'),
    _kw('data'),
    optionalListPart(greenSeq([_kw('local')])),
    _kw('inpath'),
    _string(),
    optionalListPart(greenSeq([_kw('overwrite')])),
    _kw('into'),
    _kw('table'),
    _name(),
    optionalListPart(greenSeq([singlePart(grammar.ddl.partitionSpec)])),
  ]);

  // ---- ADD / LIST resource ----

  late final SqlGreenParser _manageResource = _extra([
    _kw('add') | _kw('list'),
    _identifier(),
    singlePart(_resourceRest),
  ]);

  late final Parser<ParseError, SqlGreen> _resourceRest = satisfy(
    (char) => char != ';',
    'resource argument',
  ).many.capture.map((text) => GreenToken<SqlTok, SqlSyn>(SqlTok.string, text));

  // ---- DROP INDEX ----

  late final SqlGreenParser _dropIndex = _extra([
    _kw('drop'),
    _kw('index'),
    optionalListPart(greenSeq([_kw('if'), _kw('exists')])),
    _identifier(),
    _kw('on'),
    optionalListPart(greenSeq([_kw('table')])),
    _name(),
  ]);

  // ---- CALL ----

  late final SqlGreenParser _call = _extra([
    _kw('call'),
    _name(),
    singlePart(symbolToken('(')),
    optionalListPart(
      greenSeq([
        singlePart(
          defer<ParseError, SqlGreen>(() => expressions.functionArgumentParser),
        ),
        manyParts(
          pairParts(
            symbolToken(','),
            defer<ParseError, SqlGreen>(
              () => expressions.functionArgumentParser,
            ),
          ),
        ),
      ]),
    ),
    singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
  ]);

  // ---- Pipelines ----

  /// `MATERIALIZED VIEW`.
  late final SqlGreenParser materializedView = _extra([
    _kw('materialized'),
    _kw('view'),
  ]);

  /// `STREAMING TABLE`.
  late final SqlGreenParser streamingTable = _extra([
    _kw('streaming'),
    _kw('table'),
  ]);

  /// `CREATE (MATERIALIZED VIEW | STREAMING TABLE) [IF NOT EXISTS] name`.
  late final SqlGreenParser createPipelineDatasetHeader = _extra([
    _kw('create'),
    singlePart(materializedView | streamingTable),
    optionalListPart(greenSeq([_kw('if'), _kw('not'), _kw('exists')])),
    _name(),
  ]);

  /// `CREATE FLOW name [COMMENT '...'] AS`.
  late final SqlGreenParser createPipelineFlowHeader = _extra([
    _kw('create'),
    _kw('flow'),
    _name(),
    optionalListPart(greenSeq([singlePart(grammar.ddl.commentSpec)])),
    _kw('as'),
  ]);

  late final SqlGreenParser _pipelineDataset = _extra([
    singlePart(createPipelineDatasetHeader),
    optionalListPart(
      greenSeq([
        singlePart(symbolToken('(')),
        optionalListPart(greenSeq([singlePart(grammar.ddl.tableElementList)])),
        singlePart(expectToken(SqlTok.rparen, symbolToken(')'))),
      ]),
    ),
    optionalListPart(greenSeq([_kw('using'), _name()])),
    singlePart(grammar.ddl.createTableClauses),
    optionalListPart(
      greenSeq([
        optionalListPart(greenSeq([_kw('as')])),
        singlePart(grammar.query),
      ]),
    ),
  ]);

  late final SqlGreenParser _pipelineFlow = _extra([
    singlePart(createPipelineFlowHeader),
    singlePart(_insertOnly),
  ]);

  late final Parser<ParseError, SqlGreen> _insertOnly =
      (_keyword('insert').lookAhead.map((_) => true) | succeed(false)).flatMap(
        (isInsert) =>
            isInsert
                ? grammar.dml.statement
                : failure<ParseError, SqlGreen>(
                  CustomError('pipeline flow insert', Location.zero),
                ).expect('pipeline flow insert'),
      );

  // ---- Hive native commands: match the head, then reject ----

  late final SqlGreenParser _failNative = _hiveNative.flatMap(
    (_) => failure<ParseError, SqlGreen>(
      CustomError('unsupported Hive command', Location.zero),
    ).expect('unsupported Hive command'),
  );

  late final SqlGreenParser _hiveNative = _hiveBranches();

  SqlGreenParser _hiveBranches() {
    final heads = <List<Parser<ParseError, List<GreenNode<SqlTok, SqlSyn>>>>>[
      [_kw('create'), _kw('role')],
      [_kw('drop'), _kw('role')],
      [
        _kw('grant'),
        optionalListPart(greenSeq([_kw('role')])),
      ],
      [
        _kw('revoke'),
        optionalListPart(greenSeq([_kw('role')])),
      ],
      [_kw('show'), _kw('grant')],
      [
        _kw('show'),
        _kw('role'),
        optionalListPart(greenSeq([_kw('grant')])),
      ],
      [_kw('show'), _kw('principals')],
      [_kw('show'), _kw('roles')],
      [_kw('show'), _kw('current'), _kw('roles')],
      [_kw('export'), _kw('table')],
      [_kw('import'), _kw('table')],
      [_kw('show'), _kw('compactions')],
      [_kw('show'), _kw('create'), _kw('table')],
      [_kw('show'), _kw('transactions')],
      [_kw('show'), _kw('indexes')],
      [_kw('show'), _kw('locks')],
      [_kw('create'), _kw('index')],
      [_kw('drop'), _kw('index')],
      [_kw('alter'), _kw('index')],
      [_kw('lock'), _kw('table')],
      [_kw('lock'), _kw('database')],
      [_kw('unlock'), _kw('table')],
      [_kw('unlock'), _kw('database')],
      [_kw('create'), _kw('temporary'), _kw('macro')],
      [_kw('drop'), _kw('temporary'), _kw('macro')],
      for (final rest in const [
        ['not', 'clustered'],
        ['clustered', 'by'],
        ['not', 'sorted'],
        ['skewed', 'by'],
        ['not', 'skewed'],
        ['not', 'stored', 'as', 'directories'],
        ['set', 'skewed', 'location'],
        ['exchange', 'partition'],
        ['archive', 'partition'],
        ['unarchive', 'partition'],
        ['touch'],
        ['compact'],
        ['concatenate'],
        ['set', 'fileformat'],
        ['replace', 'columns'],
      ])
        [
          _kw('alter'),
          _kw('table'),
          _name(),
          optionalListPart(greenSeq([singlePart(grammar.ddl.partitionSpec)])),
          for (final word in rest) _kw(word),
        ],
      [_kw('start'), _kw('transaction')],
      [_kw('commit')],
      [_kw('rollback')],
      [_kw('dfs')],
    ];
    SqlGreenParser? choice;
    for (final head in heads) {
      final branch = _extra(head);
      choice = choice == null ? branch : choice | branch;
    }
    return choice!;
  }
}
