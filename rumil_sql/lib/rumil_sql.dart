/// Spark SQL parsing built on Rumil.
///
/// Two outputs from one parse path: a lossless green concrete syntax tree
/// ([SqlGreen]) and a typed AST ([SqlQuery] for a query, including the
/// multi-insert query body, [SqlDdl] for the DDL
/// subset, [SqlDml] for an `INSERT`, `DELETE`, `UPDATE`, or `MERGE`,
/// [SqlMetadata] for `DESCRIBE`, `SHOW`,
/// `SET`, `DECLARE`, `USE`, `EXPLAIN`, `TRUNCATE`, `RESET`, `REFRESH`,
/// `CACHE`, `UNCACHE`, `CLEAR CACHE`, `REPAIR`, `EXECUTE IMMEDIATE`, `ANALYZE`,
/// and `COMMENT ON`)
/// lowered from it. One statement per input, from the subset documented in
/// `SPIKE.md`.
///
/// ```dart
/// import 'package:rumil_sql/rumil_sql.dart';
///
/// final result = parseSql('SELECT a, count(*) FROM t GROUP BY a');
/// ```
library;

export 'src/ast.dart';
export 'src/lexer.dart' show SqlToken, operatorPipeStartWords, tokenizeSql;
export 'src/params.dart' show SqlParserFlags;
export 'src/parse.dart' show SqlParsed, parseSql;
export 'src/split.dart'
    show SqlStatement, SqlStatementClass, classifyStatement, splitSqlStatements;
export 'src/tokens.dart' show SqlGreen, SqlRed, SqlSyn, SqlTok;
