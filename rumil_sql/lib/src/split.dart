/// Statement splitting and coarse classification for SQL scripts.
///
/// The conformance harness must show every tool the same statement text, so
/// the splitter is shared: `.reference` inputs are split once into
/// `statements.jsonl`, and the Dart and Python runners read that file.
///
/// The splitter tracks the lexical contexts in which `;` is not a separator:
/// single- and double-quoted strings (with `''`, `""`, and backslash
/// escapes), raw strings, backtick identifiers (with ``` `` ```), dollar
/// quoting (`$$...$$` and `$tag$...$tag$`), line comments, and block
/// comments. A segment that contains only whitespace and comments is not a
/// statement.
library;

/// The coarse statement class used by the conformance tables.
enum SqlStatementClass {
  /// `SELECT`.
  select,

  /// `WITH`. Reported separately from `SELECT`; both form the query class.
  withCte,

  /// `CREATE`, `ALTER`, or `DROP`.
  ddl,

  /// `INSERT`, `UPDATE`, `DELETE`, or `MERGE`.
  dml,

  /// `SET`.
  set,

  /// `DESCRIBE` or `SHOW`.
  describe,

  /// Any other leading keyword.
  other;

  /// Whether this class is in the query class used by the coverage gate.
  bool get isQuery => this == select || this == withCte;

  /// The name used in JSON output. `withCte` is written as `with`.
  String get label => this == withCte ? 'with' : name;
}

/// One statement and its position in the source file.
final class SqlStatement {
  /// Creates a statement.
  const SqlStatement(this.index, this.text);

  /// Zero-based index within the source file, counting only non-empty
  /// statements.
  final int index;

  /// The statement text, including leading comments and trailing whitespace
  /// up to the separating semicolon (which is excluded).
  final String text;
}

/// Split [source] into statements at top-level semicolons.
List<SqlStatement> splitSqlStatements(String source) {
  final statements = <SqlStatement>[];
  var start = 0;
  var index = 0;
  var sawCode = false;
  var offset = 0;
  while (offset < source.length) {
    final char = source[offset];
    if (char == '-' && _peek(source, offset + 1) == '-') {
      offset = _skipLineComment(source, offset);
      continue;
    }
    if (char == '/' && _peek(source, offset + 1) == '*') {
      offset = _skipBlockComment(source, offset);
      continue;
    }
    if (char == "'" || char == '"') {
      sawCode = true;
      offset = _skipQuoted(source, offset, char);
      continue;
    }
    if (char == '`') {
      sawCode = true;
      offset = _skipBacktick(source, offset);
      continue;
    }
    if (char == r'$') {
      final end = _dollarQuotedEnd(source, offset);
      if (end != null) {
        sawCode = true;
        offset = end;
        continue;
      }
    }
    if (char == ';') {
      if (sawCode) {
        statements.add(SqlStatement(index++, source.substring(start, offset)));
      }
      start = offset + 1;
      sawCode = false;
      offset++;
      continue;
    }
    if (!_isWhitespace(char)) sawCode = true;
    offset++;
  }
  if (sawCode) statements.add(SqlStatement(index, source.substring(start)));
  return statements;
}

/// Classify [text] by its first keyword, skipping leading comments.
SqlStatementClass classifyStatement(String text) {
  final start = _skipTrivia(text, 0);
  var end = start;
  while (end < text.length && _isWordChar(text[end])) {
    end++;
  }
  if (end == start) {
    if (start < text.length && text[start] == '(') {
      final inner = classifyStatement(text.substring(start + 1));
      return inner.isQuery ? inner : SqlStatementClass.other;
    }
    return SqlStatementClass.other;
  }
  final first = text.substring(start, end).toUpperCase();
  if (first == 'WITH') return _classifyWith(text, start);
  return switch (first) {
    'SELECT' || 'TABLE' || 'VALUES' => SqlStatementClass.select,
    'CREATE' || 'ALTER' || 'DROP' => SqlStatementClass.ddl,
    'INSERT' || 'UPDATE' || 'DELETE' || 'MERGE' => SqlStatementClass.dml,
    'SET' => SqlStatementClass.set,
    'DESCRIBE' || 'SHOW' => SqlStatementClass.describe,
    _ => SqlStatementClass.other,
  };
}

/// Classifies a statement that starts with `WITH`.
///
/// The CTE list is skipped, then the first keyword of the main statement
/// decides: `WITH ... INSERT`/`UPDATE`/`DELETE`/`MERGE` is DML; a query after
/// the CTEs stays `with`.
SqlStatementClass _classifyWith(String text, int start) {
  var i = _skipTrivia(text, start + 4);
  final recursive = _readWord(text, i);
  if (recursive.word.toLowerCase() == 'recursive') {
    i = _skipTrivia(text, recursive.end);
  }
  while (true) {
    i = _skipTrivia(text, i);
    if (i >= text.length) return SqlStatementClass.withCte;
    final name = _readWord(text, i);
    if (name.end == i) return SqlStatementClass.withCte;
    i = _skipTrivia(text, name.end);
    if (i < text.length && text[i] == '(') {
      i = _skipBalanced(text, i);
      i = _skipTrivia(text, i);
    }
    // Skip `MAX RECURSION LEVEL <integer>` and an optional `AS`.
    while (i < text.length && text[i] != '(') {
      final word = _readWord(text, i);
      if (word.end > i) {
        i = _skipTrivia(text, word.end);
      } else {
        i++;
      }
    }
    if (i >= text.length) return SqlStatementClass.withCte;
    i = _skipBalanced(text, i);
    i = _skipTrivia(text, i);
    if (i < text.length && text[i] == ',') {
      i = _skipTrivia(text, i + 1);
      continue;
    }
    break;
  }
  i = _skipTrivia(text, i);
  final main = _readWord(text, i).word.toUpperCase();
  return switch (main) {
    'INSERT' || 'UPDATE' || 'DELETE' || 'MERGE' => SqlStatementClass.dml,
    _ => SqlStatementClass.withCte,
  };
}

final class _Word {
  const _Word(this.word, this.end);
  final String word;
  final int end;
}

_Word _readWord(String text, int offset) {
  var end = offset;
  while (end < text.length && _isWordChar(text[end])) {
    end++;
  }
  return _Word(text.substring(offset, end), end);
}

int _skipBalanced(String text, int offset) {
  var depth = 0;
  var i = offset;
  while (i < text.length) {
    final char = text[i];
    if (char == "'" || char == '"' || char == '`') {
      i = _skipQuoted(text, i, char);
      continue;
    }
    if (char == '-' && _peek(text, i + 1) == '-') {
      i = _skipLineComment(text, i);
      continue;
    }
    if (char == '/' && _peek(text, i + 1) == '*') {
      i = _skipBlockComment(text, i);
      continue;
    }
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
      if (depth == 0) return i + 1;
    }
    i++;
  }
  return text.length;
}

String? _peek(String source, int offset) =>
    offset < source.length ? source[offset] : null;

bool _isWhitespace(String char) => char.trim().isEmpty;

bool _isWordChar(String char) {
  final code = char.codeUnitAt(0);
  return code == 0x5F ||
      (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A) ||
      code > 0x7F;
}

int _skipLineComment(String source, int offset) {
  var i = offset + 2;
  while (i < source.length) {
    if (source[i] == '\\' && _peek(source, i + 1) == '\n') {
      i += 2;
      continue;
    }
    if (source[i] == '\n' || source[i] == '\r') return i + 1;
    i++;
  }
  return source.length;
}

int _skipBlockComment(String source, int offset) {
  final end = source.indexOf('*/', offset + 2);
  return end == -1 ? source.length : end + 2;
}

/// Skips a nested block comment for classification.
///
/// Statement splitting keeps the flat scan above so the statement SHA does
/// not move; classification only needs the first keyword after the comment.
int _skipNestedBlockComment(String source, int offset) {
  var i = offset + 2;
  var depth = 1;
  while (i < source.length && depth > 0) {
    if (source[i] == '/' && _peek(source, i + 1) == '*') {
      depth++;
      i += 2;
    } else if (source[i] == '*' && _peek(source, i + 1) == '/') {
      depth--;
      i += 2;
    } else {
      i++;
    }
  }
  return i;
}

int _skipQuoted(String source, int offset, String quote) {
  var i = offset + 1;
  while (i < source.length) {
    final char = source[i];
    if (char == '\\') {
      i += 2;
      continue;
    }
    if (char == quote) {
      if (_peek(source, i + 1) == quote) {
        i += 2;
        continue;
      }
      return i + 1;
    }
    i++;
  }
  return source.length;
}

int _skipBacktick(String source, int offset) {
  var i = offset + 1;
  while (i < source.length) {
    if (source[i] == '`') {
      if (_peek(source, i + 1) == '`') {
        i += 2;
        continue;
      }
      return i + 1;
    }
    i++;
  }
  return source.length;
}

/// The offset just past a dollar-quoted string starting at [offset], or null
/// when the text there is not a closed dollar-quoted string.
int? _dollarQuotedEnd(String source, int offset) {
  final opener = RegExp(
    r'^\$(\$|[A-Za-z_][A-Za-z0-9_]*\$)',
  ).firstMatch(source.substring(offset));
  if (opener == null) return null;
  final delimiter = opener.group(0)!;
  final close = source.indexOf(delimiter, offset + delimiter.length);
  return close == -1 ? null : close + delimiter.length;
}

int _skipTrivia(String source, int offset) {
  var i = offset;
  while (i < source.length) {
    if (_isWhitespace(source[i])) {
      i++;
      continue;
    }
    if (source[i] == '-' && _peek(source, i + 1) == '-') {
      i = _skipLineComment(source, i);
      continue;
    }
    if (source[i] == '/' && _peek(source, i + 1) == '*') {
      i = _skipNestedBlockComment(source, i);
      continue;
    }
    return i;
  }
  return i;
}
