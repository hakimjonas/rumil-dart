/// The public parse entry point.
library;

import 'package:rumil/rumil.dart';

import 'ast.dart';
import 'lower.dart';
import 'params.dart';
import 'query.dart';
import 'tokens.dart';
import 'validation.dart';

/// One parsed statement: the green tree, plus the lowered AST when the parse
/// had no recoveries.
final class SqlParsed {
  /// Creates a parse result.
  SqlParsed({
    required this.source,
    required this.dialect,
    required this.green,
    required this.ast,
    this.ddl,
    this.dml,
    this.metadata,
  });

  /// The input that was parsed.
  final String source;

  /// The dialect the parse was requested for.
  final SqlDialect dialect;

  /// The lossless green tree. `GreenNodeOps.toSource(green) == source`
  /// holds for every `Success` and `Partial` result.
  final SqlGreen green;

  /// The lowered query, or null for a DDL, single-DML, or metadata statement
  /// or a `Partial` parse. The multi-insert lowers here as a query body: the
  /// splitter classes it with the WITH statements and its FROM and branches
  /// are query-level parts.
  ///
  /// The AST is a second pass over [green]; it is not produced alongside it.
  /// A partial tree can contain recovery markers and missing tokens, so its
  /// AST is not offered rather than offered half-built.
  final SqlQuery? ast;

  /// The lowered DDL statement, or null for a query or a `Partial` parse.
  final SqlDdl? ddl;

  /// The lowered DML statement, or null for a query or a `Partial` parse.
  final SqlDml? dml;

  /// The lowered metadata statement (`DESCRIBE`, `SHOW`, `SET`, `DECLARE`,
  /// `USE`, `EXPLAIN`, `TRUNCATE`, `RESET`, `REFRESH`, `CACHE`, `UNCACHE`,
  /// `CLEAR CACHE`, `REPAIR`, `EXECUTE IMMEDIATE`, or `ANALYZE`), or null for
  /// a query or a `Partial` parse.
  final SqlMetadata? metadata;

  /// A position-aware view over [green].
  late final SqlRed red = RedTree<SqlTok, SqlSyn>(green, source);

  /// Structural errors in [green]: missing tokens and skipped regions, with
  /// resolved locations.
  ///
  /// Empty for a `Success`. Uses [RedTree.validateWith], so a missing `)`
  /// reports as an end-of-input error at the placeholder's offset and a
  /// skipped region reports as a custom error naming the skipped text. The
  /// [SqlTok.error] leaf inside a skipped region is not reported as well,
  /// because the region's own error already names that text.
  late final List<ParseError> errors = red.validateWith((_) => false);
}

/// Parse one Spark SQL statement from [source].
///
/// Returns `Success` when the whole input parses, `Partial` when recovery
/// markers were recorded (the green tree is still lossless and [SqlParsed.ast]
/// is null), and `Failure` when no statement could be recognized.
///
/// [dialect] selects the grammar. `databricks` behaves as `spark` in this
/// increment; the value is recorded on the result for later divergence.
Result<ParseError, SqlParsed> parseSql(
  String source, {
  SqlDialect dialect = SqlDialect.spark,
  SqlParserFlags flags = const SqlParserFlags(),
}) {
  final unclosed = unclosedBlockCommentOffset(source);
  if (unclosed != null) {
    final location = Location(source, unclosed);
    return Failure<ParseError, SqlParsed>(
      () => [CustomError('unclosed block comment', location)],
      location,
    );
  }
  final hint = invalidHintOffset(source);
  if (hint != null) {
    final location = Location(source, hint);
    return Failure<ParseError, SqlParsed>(
      () => [CustomError('IDENTIFIER in a hint is not valid syntax', location)],
      location,
    );
  }
  final result = _grammarFor(dialect, flags).document.run(source);
  switch (result) {
    case Success<ParseError, SqlGreen>(:final value, :final consumed):
      return Success<ParseError, SqlParsed>(
        SqlParsed(
          source: source,
          dialect: dialect,
          green: value,
          ast: lowerDocument(value, dialect),
          ddl: lowerDdlDocument(value, dialect),
          dml: lowerDmlDocument(value, dialect),
          metadata: lowerMetadataDocument(value, dialect),
        ),
        consumed,
      );
    case Partial<ParseError, SqlGreen>(
      :final value,
      :final consumed,
      :final errorThunk,
    ):
      return Partial<ParseError, SqlParsed>(
        SqlParsed(source: source, dialect: dialect, green: value, ast: null),
        errorThunk,
        consumed,
      );
    case Failure<ParseError, SqlGreen>(:final errorThunk, :final furthest):
      return Failure<ParseError, SqlParsed>(errorThunk, furthest);
  }
}

final Map<(SqlDialect, SqlParserFlags), SqlGrammar> _grammars = {};

SqlGrammar _grammarFor(SqlDialect dialect, SqlParserFlags flags) => _grammars
    .putIfAbsent((dialect, flags), () => SqlGrammar(dialect, flags: flags));
