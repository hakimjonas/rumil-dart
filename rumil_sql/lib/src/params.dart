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
  ///
  /// When true, the double-quoted token is not a string literal, so
  /// `SELECT "x"` is a column and `DATE "x"` rejects.
  final bool doubleQuotedIdentifiers;

  /// Whether `IDENTIFIER('...')` is left as a legacy function call.
  final bool legacyIdentifierClauseOnly;

  /// Whether all set operators share one precedence level
  /// (`legacy_setops_precedence_enabled`).
  final bool legacySetopsPrecedenceEnabled;

  /// Creates a flag set.
  const SqlParserFlags({
    this.parameterSubstitutionEnabled = true,
    this.doubleQuotedIdentifiers = false,
    this.legacyIdentifierClauseOnly = false,
    this.legacySetopsPrecedenceEnabled = false,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SqlParserFlags &&
          parameterSubstitutionEnabled == other.parameterSubstitutionEnabled &&
          doubleQuotedIdentifiers == other.doubleQuotedIdentifiers &&
          legacyIdentifierClauseOnly == other.legacyIdentifierClauseOnly &&
          legacySetopsPrecedenceEnabled == other.legacySetopsPrecedenceEnabled;

  @override
  int get hashCode => Object.hash(
    parameterSubstitutionEnabled,
    doubleQuotedIdentifiers,
    legacyIdentifierClauseOnly,
    legacySetopsPrecedenceEnabled,
  );

  @override
  String toString() =>
      'SqlParserFlags(parameterSubstitutionEnabled: '
      '$parameterSubstitutionEnabled, doubleQuotedIdentifiers: '
      '$doubleQuotedIdentifiers, legacyIdentifierClauseOnly: '
      '$legacyIdentifierClauseOnly, legacySetopsPrecedenceEnabled: '
      '$legacySetopsPrecedenceEnabled)';
}
