/// Spark SQL parsing built on Rumil.
///
/// Two outputs from one parse path: a lossless green concrete syntax tree
/// ([SqlGreen]) and a typed AST ([SqlQuery] for a query, [SqlDdl] for the DDL
/// subset, [SqlDml] for an insert, [SqlMetadata] for `DESCRIBE`, `SHOW`,
/// `SET`, `DECLARE`, `USE`, `EXPLAIN`, `TRUNCATE`, `RESET`, and `ANALYZE`)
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
export 'src/parse.dart' show SqlParsed, parseSql;
export 'src/split.dart'
    show SqlStatement, SqlStatementClass, classifyStatement, splitSqlStatements;
export 'src/tokens.dart' show SqlGreen, SqlRed, SqlSyn, SqlTok;
