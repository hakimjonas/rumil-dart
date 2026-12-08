/// The `CACHE`/`UNCACHE`/`CLEAR CACHE` statement grammar.
///
/// The rules follow the three pinned alternatives:
/// `CACHE LAZY? TABLE identifierReference (OPTIONS propertyList)? (AS? query)?`,
/// `UNCACHE TABLE (IF EXISTS)? identifierReference`, and `CLEAR CACHE`. The
/// `LAZY` modifier is outside this increment; the other three forms are
/// implemented.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The `CACHE`/`UNCACHE` subset.
final class SqlCacheGrammar {
  /// Builds the cache grammar on [grammar]'s name, options, and query parsers.
  SqlCacheGrammar(this.grammar);

  /// The statement grammar this cache subset is attached to.
  final SqlGrammar grammar;

  /// `CACHE TABLE ...`, `UNCACHE TABLE ...`, or `CLEAR CACHE`.
  late final SqlGreenParser statement = _cache | _uncache | _clearCache;

  /// `CACHE TABLE name [OPTIONS (...)] [(AS)? query]`.
  late final SqlGreenParser _cache = sqlNode(SqlSyn.cacheTable, [
    singlePart(_keyword('cache')),
    singlePart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalPart(grammar.ddl.optionsClause),
    optionalListPart(_asQuery),
    optionalPart(grammar.query),
  ]);

  /// `AS query`, so an `AS` with no query does not parse as an empty suffix.
  late final SqlGreenListParser _asQuery = greenSeq([
    singlePart(_keyword('as')),
    singlePart(grammar.query),
  ]);

  /// `UNCACHE TABLE [IF EXISTS] name`.
  late final SqlGreenParser _uncache = sqlNode(SqlSyn.uncacheTable, [
    singlePart(_keyword('uncache')),
    singlePart(_keyword('table')),
    optionalListPart(_ifExists),
    singlePart(grammar.ddl.objectName),
  ]);

  late final SqlGreenListParser _ifExists = greenSeq([
    singlePart(_keyword('if')),
    singlePart(_keyword('exists')),
  ]);

  /// `CLEAR CACHE`.
  late final SqlGreenParser _clearCache = sqlNode(SqlSyn.clearCache, [
    singlePart(_keyword('clear')),
    singlePart(_keyword('cache')),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
