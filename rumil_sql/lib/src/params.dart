/// Parser configuration flags that the pinned grammar reads from the query
/// context.
///
/// These are parser configuration, not SQL session settings: there is no
/// `SET` statement for them. The defaults are the pinned defaults, so the
/// normal `parseSql` entry point is unchanged.
library;

/// The parser flags and their pinned defaults.
final class SqlParserFlags {
  /// Whether `?` and `:name` are accepted everywhere a literal is supported.
  ///
  /// When false, the ungated `constant` forms still parse; only the
  /// `parameterMarker` uses in `integerValue` and `singleStringLit` reject.
  final bool parameterSubstitutionEnabled;

  /// Whether a double-quoted token is a quoted identifier.
  final bool doubleQuotedIdentifiers;

  /// Whether the ANSI non-reserved keyword list replaces Spark's list.
  final bool sqlStandardKeywordBehavior;

  /// Whether `IDENTIFIER('...')` is left as a legacy function call.
  final bool legacyIdentifierClauseOnly;

  /// Creates a flag set.
  const SqlParserFlags({
    this.parameterSubstitutionEnabled = true,
    this.doubleQuotedIdentifiers = false,
    this.sqlStandardKeywordBehavior = false,
    this.legacyIdentifierClauseOnly = false,
  });

  @override
  String toString() =>
      'SqlParserFlags(parameterSubstitutionEnabled: '
      '$parameterSubstitutionEnabled, doubleQuotedIdentifiers: '
      '$doubleQuotedIdentifiers, sqlStandardKeywordBehavior: '
      '$sqlStandardKeywordBehavior, legacyIdentifierClauseOnly: '
      '$legacyIdentifierClauseOnly)';
}
