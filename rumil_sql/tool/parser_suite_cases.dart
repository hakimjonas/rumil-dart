/// Reject cases transcribed from the pinned Spark parser suites.
///
/// Source: `sql/catalyst/src/test/scala/org/apache/spark/sql/catalyst/parser/`
/// at Spark v4.2.1 (commit 6176183). Only `parseException(...)` calls with a
/// literal argument are transcribed; cases whose SQL is computed in the suite
/// are reported as excluded. `ExpressionParserSuite` fragments are wrapped in
/// `SELECT` because the suite parses expressions, not statements.
///
/// A case is a Spark parse rejection. `knownFalseAccept` marks a case that
/// `parseSql` currently accepts; it is a recorded gap, not a passing gate.
library;

/// One transcribed parser-suite case.
final class ParserSuiteCase {
  /// Creates a case.
  const ParserSuiteCase({
    required this.suite,
    required this.line,
    required this.sql,
    this.knownFalseAccept = false,
    this.skipReason,
  });

  /// The Spark suite file name without `.scala`.
  final String suite;

  /// One-based line in the suite.
  final int line;

  /// The SQL text passed to the parser.
  final String sql;

  /// Whether `parseSql` currently accepts this Spark rejection.
  final bool knownFalseAccept;

  /// Why the case is not runnable as a statement, or null.
  final String? skipReason;
}

/// Every transcribed case, in suite and line order.
const List<ParserSuiteCase> parserSuiteCases = [
  ParserSuiteCase(
    suite: 'DDLParserSuite',
    line: 1762,
    sql: 'INSERT INTO TABLE t1 BY NAME (c1,c2) SELECT * FROM tmp_view',
  ),
  ParserSuiteCase(
    suite: 'DDLParserSuite',
    line: 3254,
    sql: 'CREATE TABLE my_tab(a INT, ',
  ),
  ParserSuiteCase(
    suite: 'DDLParserSuite',
    line: 3266,
    sql:
        'CREATE TABLE my_tab(a INT, b INT GENERATED ALWAYS AS ()) USING PARQUET',
  ),
  ParserSuiteCase(
    suite: 'DDLParserSuite',
    line: 3273,
    sql:
        'CREATE TABLE my_tab(a INT, b INT GENERATED ALWAYS AS a + 1) USING PARQUET',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 36,
    sql: 'select *\nfrom r\norder by q\ncluster by q',
  ),
  ParserSuiteCase(suite: 'ErrorParserSuite', line: 45, sql: 'USE Ɩpfel'),
  ParserSuiteCase(suite: 'ErrorParserSuite', line: 49, sql: 'USE 表1'),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 54,
    sql: 'USE https://www.spa.rk/bucket/pa-th.json?=&#%',
  ),
  ParserSuiteCase(suite: 'ErrorParserSuite', line: 61, sql: 'USE test-test'),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 67,
    sql: 'SET CATALOG test-test',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 72,
    sql: 'CREATE DATABASE IF NOT EXISTS my-database',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 76,
    sql: 'ALTER DATABASE my-database\nSET DBPROPERTIES (\'p1\'=\'v1\')',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 83,
    sql: 'DROP DATABASE my-database',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 87,
    sql: 'ALTER TABLE t\nCHANGE COLUMN\ntest-col TYPE BIGINT',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 96,
    sql: 'ALTER TABLE t\nDROP COLUMN\ntest-col, test',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 105,
    sql: 'CREATE TABLE test (attri-bute INT)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 109,
    sql: 'CREATE FUNCTION test-func as org.test.func',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 113,
    sql: 'DROP FUNCTION test-func as org.test.func',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 117,
    sql: 'SHOW FUNCTIONS LIKE test-func',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 121,
    sql:
        'CREATE TABLE IF NOT EXISTS mydb.page-view\nUSING parquet\nCOMMENT \'This is the staging page view table\'\nLOCATION \'/user/external/page_view\'\nTBLPROPERTIES (\'p1\'=\'v1\', \'p2\'=\'v2\')\nAS SELECT * FROM src',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 132,
    sql:
        'CREATE TABLE IF NOT EXISTS tab\nUSING test-provider\nAS SELECT * FROM src',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 140,
    sql: 'SHOW TABLES IN hyphen-database',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 144,
    sql: 'SHOW TABLE EXTENDED IN hyphen-db LIKE "str"',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 148,
    sql: 'DESC SCHEMA EXTENDED test-db',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 152,
    sql: 'ANALYZE TABLE test-table PARTITION (part1)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 156,
    sql: 'CREATE TABLE t(c1 struct<test-test INT, c2 INT>)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 160,
    sql: 'LOAD DATA INPATH "path" INTO TABLE my-tab',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 168,
    sql: 'SELECT * FROM table-with-hyphen',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 173,
    sql: 'SELECT a-b FROM table-with-hyphen',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 177,
    sql: 'SELECT a-b AS a-b FROM t',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 181,
    sql: 'SELECT a-b FROM table-hyphen WHERE a-b = 0',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 185,
    sql: 'SELECT (a - test_func(b-c)) FROM test-table',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 189,
    sql: 'WITH a-b AS (SELECT 1 FROM s) SELECT * FROM s;',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 193,
    sql: 'SELECT a, b\nFROM t1 JOIN t2\nUSING (a, b, at-tr)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 202,
    sql:
        'SELECT product, category, dense_rank()\nOVER (PARTITION BY category ORDER BY revenue DESC) as hyphen-rank\nFROM productRevenue',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 211,
    sql:
        'SELECT a, b\nFROM grammar-breaker\nWHERE a-b > 10\nGROUP BY fake-breaker\nORDER BY c',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 234,
    sql:
        'SELECT * FROM tab\nWINDOW hyphen-window AS\n  (PARTITION BY a, b ORDER BY c rows BETWEEN 1 PRECEDING AND 1 FOLLOWING)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 243,
    sql: 'SELECT * FROM tab\nWINDOW window_ref AS window-ref',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 251,
    sql:
        'SELECT tb.*\nFROM t-a INNER JOIN tb\nON ta.a = tb.a AND ta.tag = tb.tag',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 260,
    sql: 'FROM test-table\nSELECT a\nSELECT b',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 269,
    sql:
        'SELECT * FROM (\n  SELECT year, course, earnings FROM courseSales\n)\nPIVOT (\n  sum(earnings)\n  FOR test-test IN (\'dotNET\', \'Java\')\n);',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 286,
    sql: 'SELECT cast(1 as badtype)',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 292,
    sql: 'SELECT cast(\'a\' as CHAR)',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 297,
    sql: 'SELECT cast(\'a\' as Varchar)',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 302,
    sql: 'SELECT cast(\'a\' as Character)',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 310,
    sql: 'SELECT 1 ! IN (2)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 315,
    sql: 'SELECT \'a\' ! LIKE \'b\'',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 320,
    sql: 'SELECT 1 ! BETWEEN 1 AND 2',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 325,
    sql: 'SELECT 1 IS ! NULL',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 330,
    sql: 'CREATE TABLE IF ! EXISTS t(c1 INT)',
  ),
  ParserSuiteCase(
    suite: 'ErrorParserSuite',
    line: 335,
    sql: 'CREATE TABLE t(c1 INT ! NULL)',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 203,
    sql: 'SELECT a like \'pattern%\' escape \'##\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 212,
    sql: 'SELECT a like \'pattern%\' escape \'\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 224,
    sql: 'SELECT a not like \'pattern%\' escape \'"/\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 233,
    sql: 'SELECT a not like \'pattern%\' escape \'\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 330,
    sql: 'SELECT foo(a x)',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 463,
    sql: 'SELECT foo(*) over (partition by a order by b rows exp(b) preceding)',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 542,
    sql: 'SELECT timestamP_LTZ \'2016-33-11 20:54:00.000\'',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 558,
    sql: 'SELECT tImEstAmp_Ntz \'2016-33-11 20:54:00.000\'',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 574,
    sql: 'SELECT DAtE \'mar 11 2016\'',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 587,
    sql: 'SELECT timestamP \'2016-33-11 20:54:00.000\'',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 602,
    sql: 'SELECT timestamP \'2016-33-11 20:54:00.000\'',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 623,
    sql: 'SELECT Interval \'interval 1 yearsss 2 monthsss\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 640,
    sql: 'SELECT Interval \'interval 1 daysss 2 hoursss\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 653,
    sql: 'SELECT INTERVAL \'1 year 2 second\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 666,
    sql: 'SELECT Interval \'interval 3 monthsss 1 hoursss\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 690,
    sql: 'SELECT x\'A1OC\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 703,
    sql: 'SELECT GEO \'(10,-6)\'',
  ),
  ParserSuiteCase(suite: 'ExpressionParserSuite', line: 745, sql: 'SELECT .e3'),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 752,
    sql: 'SELECT 1000Y',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 767,
    sql: 'SELECT 40000S',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 782,
    sql: 'SELECT 78732472347982492793712334L',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 797,
    sql: 'SELECT -1.8E308D',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 809,
    sql: 'SELECT 1.8E308D',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 827,
    sql: 'SELECT 1.20E-38BD',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 901,
    sql: 'SELECT \'\'\'',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 1084,
    sql: 'SELECT interval \'10\' month to second',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 1122,
    sql: 'SELECT 1 - f(\'o\', o(bar)) hello * world',
  ),
  ParserSuiteCase(
    suite: 'ExpressionParserSuite',
    line: 1249,
    sql: 'SELECT time \'12-13.14\'',
    knownFalseAccept: true,
  ),
  ParserSuiteCase(
    suite: 'TableSchemaParserSuite',
    line: 80,
    sql: 'a',
    skipReason: 'table-schema fragment; not a SQL statement',
  ),
  ParserSuiteCase(
    suite: 'TableSchemaParserSuite',
    line: 84,
    sql: 'a INT b long',
    skipReason: 'table-schema fragment; not a SQL statement',
  ),
  ParserSuiteCase(
    suite: 'TableSchemaParserSuite',
    line: 88,
    sql: 'a INT,, b long',
    skipReason: 'table-schema fragment; not a SQL statement',
  ),
  ParserSuiteCase(
    suite: 'TableSchemaParserSuite',
    line: 92,
    sql: 'a INT, b long,,',
    skipReason: 'table-schema fragment; not a SQL statement',
  ),
  ParserSuiteCase(
    suite: 'TableSchemaParserSuite',
    line: 96,
    sql: 'a INT, b long, c int,',
    skipReason: 'table-schema fragment; not a SQL statement',
  ),
];
