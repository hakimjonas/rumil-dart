/// The `RESET` statement grammar.
///
/// The rule follows the pinned `resetConfiguration` alternative:
/// `RESET .*?`. Spark's builder accepts a bare `RESET` or one configuration
/// key and rejects anything else, using the same key pattern as `SET`. The
/// body is the opaque text after the keyword, consumed as one raw span.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'lower.dart';
import 'query.dart';
import 'set.dart';
import 'tokens.dart';

/// The `RESET` subset.
final class SqlResetGrammar {
  /// Builds the RESET grammar on [grammar]'s raw-body helper.
  SqlResetGrammar(this.grammar);

  /// The statement grammar this RESET subset is attached to.
  final SqlGrammar grammar;

  /// `RESET [key]`.
  late final SqlGreenParser statement =
      sqlNode(SqlSyn.reset, [
        singlePart(_keyword('reset')),
        singlePart(configKey),
      ]) |
      sqlNode(SqlSyn.reset, [
        singlePart(_keyword('reset')),
        singlePart(_rawBody),
      ]).flatMap(_validate);

  /// `quotedIdentifier` in a RESET configuration key.
  late final SqlGreenParser configKey = doubleQuotedStringToken();

  late final SqlGreenParser _rawBody = sqlNode(SqlSyn.resetBody, [
    singlePart(_rawText),
  ]);

  late final Parser<ParseError, SqlGreen> _rawText = _rawRun.map(
    (text) => GreenToken<SqlTok, SqlSyn>(SqlTok.raw, text),
  );

  late final Parser<ParseError, String> _rawRun =
      satisfy((char) => char != ';', 'configuration character').many.capture;

  Parser<ParseError, SqlGreen> _validate(SqlGreen green) {
    final body = firstOfKind(childrenOf(green), SqlSyn.resetBody);
    if (body == null) return _rejected('missing RESET configuration');
    for (final child in childrenOf(body)) {
      final token = significantToken(child);
      if (token == null || token.kind != SqlTok.raw) continue;
      final reason = SqlSetGrammar.validateResetConfiguration(token.text);
      if (reason != null) return _rejected(reason);
      return succeed<ParseError, SqlGreen>(green);
    }
    return _rejected('missing RESET configuration');
  }

  Parser<ParseError, SqlGreen> _rejected(String reason) =>
      failure<ParseError, SqlGreen>(
        CustomError(reason, Location.zero),
      ).expect(reason);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
