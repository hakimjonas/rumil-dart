/// Two-part labels for `Partial` parse results.
///
/// A `Partial` has a lossless green tree and at least one [ParseError]. The
/// label pairs the nearest enclosing construct in the tree with the expected
/// token or a construct-specific fallback. It is a diagnostic for the
/// conformance roadmap; it does not change parsing.
library;

import 'dart:math';

import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

/// One labelled `Partial` parse.
final class PartialReason {
  /// Creates a reason.
  const PartialReason({
    required this.cause,
    required this.construct,
    required this.expected,
    required this.endOfInput,
  });

  /// The feature or token that caused recovery.
  final String cause;

  /// The nearest enclosing construct, or `statement` when none matched.
  final String construct;

  /// The normalised expected token or construct-specific fallback.
  final String expected;

  /// Whether the first error is [EndOfInput].
  final bool endOfInput;

  /// The construct and expected label.
  String get label => '$construct: $expected';

  /// JSON form.
  Map<String, Object?> toJson() => {
    'cause': cause,
    'construct': construct,
    'expected': expected,
    'label': label,
    'endOfInput': endOfInput,
  };
}

/// One labelled `Failure` parse.
final class FailureReason {
  /// Creates a failure reason.
  const FailureReason({required this.keyword, required this.error});

  /// `CTE` for a WITH statement, otherwise the statement class.
  final String keyword;

  /// The first parse error text, shortened for storage.
  final String error;

  /// The combined label.
  String get label => '$keyword: $error';

  /// JSON form.
  Map<String, Object?> toJson() => {
    'keyword': keyword,
    'error': error,
    'label': label,
  };
}

/// Label [parsed], which must be a `Partial` result.
PartialReason labelPartial(SqlParsed parsed) {
  final error = parsed.errors.isEmpty ? null : parsed.errors.first;
  if (error == null) {
    return const PartialReason(
      cause: 'unknown',
      construct: 'unknown',
      expected: 'unknown',
      endOfInput: false,
    );
  }
  final source = parsed.source;
  final offset = error.location.offset.clamp(0, source.length);
  var construct = _nearestConstruct(parsed.red.nodeAt(offset));
  if (construct == null && offset > 0) {
    construct = _nearestConstruct(parsed.red.nodeAt(offset - 1));
  }
  construct ??= 'statement';

  final found = _foundText(error);
  final clause = _clauseFromFound(found);
  String? clauseExpected;
  if (clause != null) {
    construct = clause.construct;
    clauseExpected = clause.expected;
  } else if (construct == 'selectClause') {
    construct = 'selectItem';
  } else if (construct == 'functionCall' && _looksLikeCast(source, offset)) {
    construct = 'castExpr';
  }

  final fromError = _expectedFromError(error);
  final expected =
      clauseExpected ??
      (fromError.isNotEmpty
          ? fromError
          : _defaultExpected(construct, found, source, offset));
  return PartialReason(
    cause: _cause(source, offset, construct),
    construct: construct,
    expected: expected,
    endOfInput: error is EndOfInput,
  );
}

/// Label [failure] using the statement class and the first error text.
FailureReason labelFailure(
  SqlStatementClass kind,
  Failure<ParseError, SqlParsed> failure,
) {
  final keyword = kind == SqlStatementClass.withCte ? 'CTE' : kind.label;
  final error =
      failure.errors.isEmpty
          ? failure.furthest.toString()
          : failure.errors.first.toString();
  return FailureReason(keyword: keyword, error: _shorten(error));
}

const Set<SqlSyn> _constructKinds = {
  SqlSyn.selectClause,
  SqlSyn.selectItem,
  SqlSyn.fromClause,
  SqlSyn.relation,
  SqlSyn.whereClause,
  SqlSyn.groupByClause,
  SqlSyn.havingClause,
  SqlSyn.orderByClause,
  SqlSyn.limitClause,
  SqlSyn.functionCall,
  SqlSyn.windowSpec,
  SqlSyn.caseExpr,
  SqlSyn.castExpr,
};

String? _nearestConstruct(RedTree<SqlTok, SqlSyn>? node) {
  if (node == null) return null;
  final chain = <RedTree<SqlTok, SqlSyn>>[node, ...node.ancestors];
  for (final current in chain) {
    final green = current.green;
    if (green is GreenTree<SqlTok, SqlSyn> &&
        _constructKinds.contains(green.kind)) {
      return green.kind.name;
    }
  }
  return null;
}

String _foundText(ParseError error) => switch (error) {
  Unexpected(:final found) => found.trimLeft(),
  EndOfInput(:final expected) => expected,
  CustomError(:final message) => _stripUnexpectedPrefix(message),
};

String _stripUnexpectedPrefix(String message) {
  final trimmed = message.trimLeft();
  if (trimmed.toLowerCase().startsWith('unexpected')) {
    return trimmed.replaceFirst(
      RegExp(r'^unexpected:?\s*', caseSensitive: false),
      '',
    );
  }
  return trimmed;
}

String _expectedFromError(ParseError error) {
  switch (error) {
    case EndOfInput(:final expected):
      return _normalizeExpected(expected);
    case CustomError(:final message):
      if (message.trimLeft().toLowerCase().startsWith('unexpected')) return '';
      return _normalizeMessage(message);
    case Unexpected(:final expected):
      if (expected.isEmpty) return '';
      final items = expected.map(_normalizeExpected).toList()..sort();
      return items.join('|');
  }
}

({String construct, String? expected})? _clauseFromFound(String found) {
  final lower = found.trimLeft().toLowerCase();
  if (lower.startsWith('where')) {
    return (construct: 'whereClause', expected: null);
  }
  if (lower.startsWith('group')) {
    return (construct: 'groupByClause', expected: null);
  }
  if (lower.startsWith('having')) {
    return (construct: 'havingClause', expected: null);
  }
  if (lower.startsWith('order')) {
    return (construct: 'orderByClause', expected: null);
  }
  if (lower.startsWith('limit')) {
    return (construct: 'limitClause', expected: null);
  }
  if (_joinStart.hasMatch(lower)) {
    return (construct: 'fromClause', expected: null);
  }
  if (RegExp(r'^from\b').hasMatch(lower)) {
    return (construct: 'fromClause', expected: 'relation');
  }
  if (_setOperationStart.hasMatch(lower)) {
    return (construct: 'statement', expected: 'set operation');
  }
  return null;
}

final RegExp _joinStart = RegExp(
  r'^(join|left|right|full|cross|inner|natural|using|on)\b',
  caseSensitive: false,
);

final RegExp _setOperationStart = RegExp(
  r'^(union|intersect|except)\b',
  caseSensitive: false,
);

final RegExp _typedLiteralEnd = RegExp(
  r'\b(date|time|timestamp|timestamp_ntz|timestamp_ltz|interval)\s*$',
  caseSensitive: false,
);

final RegExp _castOpen = RegExp(r'\bcast\s*\(', caseSensitive: false);

bool _isTypedLiteralContext(String source, int offset) {
  final prefix = source.substring(0, offset.clamp(0, source.length));
  return _typedLiteralEnd.hasMatch(prefix);
}

bool _looksLikeCast(String source, int offset) {
  final prefix = source.substring(0, offset.clamp(0, source.length));
  final matches = _castOpen.allMatches(prefix).toList();
  if (matches.isEmpty) return false;
  final open = matches.last;
  return !prefix.substring(open.end).contains(')');
}

bool _isJoinText(String found) => _joinStart.hasMatch(found.trimLeft());

String _defaultExpected(
  String construct,
  String found,
  String source,
  int offset,
) => switch (construct) {
  'selectItem' || 'selectClause' =>
    _isTypedLiteralContext(source, offset) ? 'alias/end' : 'expression',
  'whereClause' ||
  'groupByClause' ||
  'havingClause' ||
  'orderByClause' ||
  'limitClause' ||
  'caseExpr' => 'expression',
  'fromClause' => _isJoinText(found) ? 'join criteria' : 'relation',
  'relation' => 'relation',
  'windowSpec' || 'castExpr' || 'functionCall' => ')',
  _ => 'expression',
};

String _cause(String source, int offset, String construct) {
  final backward = source.substring(max(0, offset - 40), offset).toLowerCase();
  final forward =
      source.substring(offset, min(source.length, offset + 24)).toLowerCase();
  final window = '$backward$forward';
  bool has(RegExp pattern) => pattern.hasMatch(window);
  bool hasForward(RegExp pattern) => pattern.hasMatch(forward);

  if (hasForward(RegExp(r'\['))) return 'subscript';
  if (hasForward(RegExp(r'>>|<<'))) return 'shift';
  if (has(RegExp(r'=>|->'))) return 'lambda';
  if (has(RegExp(r"(?:^|[\s(,])x'|(?:^|[\s(,])b'"))) {
    return 'hex/binary';
  }
  if (has(RegExp(r"'\s+'"))) return 'adjacent strings';
  // EXISTS and a parenthesized query are more specific than the inline table
  // that may surround them.
  if (has(RegExp(r'\bexists\b')) || has(RegExp(r'\(\s*(select|with)\b'))) {
    return 'subquery';
  }
  if (has(RegExp(r'\bvalues\s*\('))) return 'inline table';
  if (has(RegExp(r'\binterval\b'))) return 'interval';
  if (has(
    RegExp(r'''\b(date|time|timestamp|timestamp_ntz|timestamp_ltz)\s*['"]'''),
  )) {
    return 'typed literal';
  }
  if (has(RegExp(r'\bover\s*\([^)]*\b(rows|range)\b'))) {
    return 'window frame';
  }
  if (has(RegExp(r'\bfilter\s*\('))) return 'FILTER';
  if (has(RegExp(r'\bwithin\s+group\b'))) return 'WITHIN GROUP';
  if (has(RegExp(r'\bilike\b'))) return 'ILIKE';
  if (has(RegExp(r'\bextract\s*\('))) return 'EXTRACT';
  if (has(RegExp(r'\bcollate\b'))) return 'COLLATE';
  if (has(RegExp(r'\bpivot\b'))) return 'pivot';
  if (has(RegExp(r'\bunpivot\b'))) return 'unpivot';
  if (has(RegExp(r'\blateral\b'))) return 'lateral view';
  if (has(RegExp(r'\btablesample\b'))) return 'tablesample';
  if (has(RegExp(r'\bqualify\b'))) return 'qualify';
  if (has(RegExp(r'\bgrouping\s+sets\b'))) return 'grouping sets';
  if (has(RegExp(r'\bcase\b'))) return 'case';
  if (has(RegExp(r'\b(union|intersect|except|setminus)\b'))) {
    return 'set operation';
  }
  if (has(RegExp(r'\b(distribute|sort|cluster)\s+by\b'))) {
    return 'distribute/sort/cluster by';
  }
  if (has(RegExp(r'\b(join|left|right|full|cross|inner|natural)\b'))) {
    return 'join';
  }
  for (final name in const [
    'named_struct',
    'transform',
    'array',
    'map',
    'struct',
    'udf',
    'try_cast',
    'from_json',
    'to_json',
    'date_add',
    'date_sub',
  ]) {
    if (has(RegExp('\\b$name\\s*\\('))) return name;
  }
  if (has(RegExp(r'\bregexp_[a-z_]+\s*\('))) return 'regexp';
  if (hasForward(RegExp(r'^\s*\('))) {
    final name = RegExp(
      r'([A-Za-z_][A-Za-z0-9_]*)\s*$',
    ).firstMatch(backward)?.group(1);
    return name == null ? 'parenthesized' : 'function ${name.toLowerCase()}';
  }
  final token =
      RegExp(
        r'^\s*([A-Za-z_][A-Za-z0-9_]*)',
      ).firstMatch(forward)?.group(1)?.toLowerCase();
  if (token != null) {
    switch (token) {
      case 'where':
        return 'whereClause';
      case 'group':
        return 'groupByClause';
      case 'having':
        return 'havingClause';
      case 'order':
        return 'orderByClause';
      case 'limit':
        return 'limitClause';
      case 'from':
        return 'fromClause';
      case 'join' || 'using':
        return 'join';
      case 'union' || 'intersect' || 'except':
        return 'set operation';
      case 'over':
        return 'window';
      case 'nulls':
        return 'nulls ordering';
      case 'when':
        return 'case';
      case 'grouping':
        return 'grouping sets';
      case 'not' || 'like' || 'ilike' || 'is' || 'between' || 'in':
        return 'predicate';
      case 'distribute' || 'sort' || 'cluster':
        return 'distribute/sort/cluster by';
      case 'with':
        return 'CTE';
    }
  }
  return _fallbackCause(source, offset, construct);
}

String _fallbackCause(String source, int offset, String construct) {
  var i = offset.clamp(0, source.length);
  while (i < source.length) {
    final char = source[i];
    if (char.trim().isEmpty) {
      i++;
      continue;
    }
    if (source.startsWith('--', i)) {
      final end = source.indexOf('\n', i);
      i = end < 0 ? source.length : end + 1;
      continue;
    }
    if (source.startsWith('/*', i)) {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
      continue;
    }
    break;
  }
  if (i >= source.length) return 'unclosed $construct';
  final char = source[i];
  if (char == ')' || char == ']' || char == ',' || char == ';') {
    return 'unclosed $construct';
  }
  if (RegExp(r'[A-Za-z_]').hasMatch(char)) {
    final word =
        RegExp(
          r'^[A-Za-z_][A-Za-z0-9_]*',
        ).firstMatch(source.substring(i))!.group(0)!;
    return 'identifier ${word.toLowerCase()}';
  }
  if (RegExp(r'[0-9]').hasMatch(char)) return 'number';
  if (char == "'" || char == '"' || char == '`') return 'literal';
  return 'symbol $char';
}

String _shorten(String text) {
  final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return compact.length <= 120 ? compact : '${compact.substring(0, 120)}...';
}

String _normalizeExpected(String value) {
  final trimmed = value.trim();
  if (trimmed.startsWith('SqlTok.')) {
    final name = trimmed.substring('SqlTok.'.length);
    return _tokenText[name] ?? name;
  }
  return trimmed;
}

String _normalizeMessage(String message) {
  final lower = message.trim().toLowerCase();
  if (lower.startsWith('skipped')) return 'skipped region';
  if (lower.startsWith('unexpected')) {
    final rest = lower.replaceFirst(RegExp(r'^unexpected:?\s*'), '');
    final first = rest.split(RegExp(r'\s+')).first;
    return first.isEmpty ? 'unexpected' : 'unexpected $first';
  }
  if (lower.contains('alias')) return 'alias';
  if (lower.length > 40) return '${lower.substring(0, 40)}...';
  return lower;
}

const Map<String, String> _tokenText = {
  'lparen': '(',
  'rparen': ')',
  'comma': ',',
  'semicolon': ';',
  'identifier': 'identifier',
  'number': 'number',
  'string': 'string',
  'keyword': 'keyword',
  'eof': 'end of input',
};
