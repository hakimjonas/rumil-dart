/// The `REFRESH` statement grammar.
///
/// The rules follow the three pinned alternatives:
/// `REFRESH TABLE identifierReference`, `REFRESH FUNCTION identifierReference`,
/// and `REFRESH (stringLit | .*?)`. The resource form is opaque text after the
/// keyword, consumed as one raw span up to the statement terminator, the same
/// way `RESET .*?` is handled.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The `REFRESH` subset.
final class SqlRefreshGrammar {
  /// Builds the REFRESH grammar on [grammar]'s name parser.
  SqlRefreshGrammar(this.grammar);

  /// The statement grammar this REFRESH subset is attached to.
  final SqlGrammar grammar;

  /// `REFRESH TABLE name`, `REFRESH FUNCTION name`, or `REFRESH <resource>`.
  late final SqlGreenParser statement =
      _refreshTable | _refreshFunction | _refreshResource;

  late final SqlGreenParser _refreshTable = sqlNode(SqlSyn.refresh, [
    singlePart(_keyword('refresh')),
    singlePart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
  ]);

  late final SqlGreenParser _refreshFunction = sqlNode(SqlSyn.refresh, [
    singlePart(_keyword('refresh')),
    singlePart(_keyword('function')),
    singlePart(grammar.ddl.objectName),
  ]);

  /// `REFRESH (stringLit | .*?)`: the remainder of the statement.
  ///
  /// The raw run is character-based and starts after the keyword, so a string
  /// literal keeps its quotes; the lowering trims the surrounding trivia.
  late final SqlGreenParser _refreshResource = sqlNode(SqlSyn.refresh, [
    singlePart(_keyword('refresh')),
    singlePart(_resource),
  ]);

  late final SqlGreenParser _resource = sqlNode(SqlSyn.refreshResource, [
    singlePart(_rawText),
  ]);

  late final Parser<ParseError, SqlGreen> _rawText = _rawRun.map(
    (text) => GreenToken<SqlTok, SqlSyn>(SqlTok.raw, text),
  );

  late final Parser<ParseError, String> _rawRun =
      satisfy((char) => char != ';', 'refresh resource character').many.capture;

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
