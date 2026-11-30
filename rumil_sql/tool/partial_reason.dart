/// Two-part labels for `Partial` parse results.
///
/// A `Partial` has a lossless green tree and at least one [ParseError]. The
/// label pairs the nearest enclosing construct in the tree with the expected
/// token or a construct-specific fallback. It is a diagnostic for the
/// conformance roadmap; it does not change parsing.
library;

import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

/// One labelled `Partial` parse.
final class PartialReason {
  /// Creates a reason.
  const PartialReason({
    required this.construct,
    required this.expected,
    required this.endOfInput,
  });

  /// The nearest enclosing construct, or `statement` when none matched.
  final String construct;

  /// The normalised expected token or construct-specific fallback.
  final String expected;

  /// Whether the first error is [EndOfInput].
  final bool endOfInput;

  /// The combined label, `construct: expected`.
  String get label => '$construct: $expected';

  /// JSON form.
  Map<String, Object?> toJson() => {
    'construct': construct,
    'expected': expected,
    'label': label,
    'endOfInput': endOfInput,
  };
}

/// Label [parsed], which must be a `Partial` result.
PartialReason labelPartial(SqlParsed parsed) {
  final error = parsed.errors.isEmpty ? null : parsed.errors.first;
  if (error == null) {
    return const PartialReason(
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
    construct: construct,
    expected: expected,
    endOfInput: error is EndOfInput,
  );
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
