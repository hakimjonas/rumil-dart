/// L0 oracle harness: label every pinned statement with Spark's own outcome.
///
/// Spark's `sql-tests/results/*.out` files record one block per executed
/// statement: the query text, its schema, and its output. A block whose output
/// is a `ParseException` was rejected by Spark's parser; every other block was
/// accepted (a schema and rows, an analyzed plan, or a later analysis error).
/// This tool aligns the blocks to the split statements, runs `parseSql` on
/// every labelled statement, and reports per-class acceptance parity, false
/// accepts, and false rejects.
///
/// Inputs are the outputs of `tool/fetch_reference.dart` and
/// `tool/l0.dart` (for `conformance/out/statements.jsonl`).
///
/// Run from the package root:
///
/// ```bash
/// dart run tool/oracle.dart
/// dart run tool/oracle.dart --json
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

const String _defaultReference = '.reference';
const String _defaultOut = 'conformance/out';
late String _inputs;
late String _results;
late String _analyzerResults;
late String _manifest;
late String _statements;
late String _output;
late String _perStatement;
late String _outDir;
const String _expected = 'conformance/expected.json';

String _arg(List<String> args, String name, String fallback) {
  final prefix = '--$name=';
  for (final arg in args) {
    if (arg.startsWith(prefix)) return arg.substring(prefix.length);
  }
  return fallback;
}

/// The parser exception class that marks a Spark parse rejection.
const String _parseException =
    'org.apache.spark.sql.catalyst.parser.ParseException';

/// The `objectType` Spark records when the parser rejects the inner SQL of an
/// `EXECUTE IMMEDIATE`.
final RegExp _executeImmediateObjectType = RegExp(
  r'"objectType"\s*:\s*"EXECUTE IMMEDIATE"',
);

/// One `-- !query` block from a results file.
final class ResultBlock {
  /// Creates a block.
  const ResultBlock({
    required this.query,
    required this.schema,
    required this.output,
    required this.analysis,
  });

  /// The SQL text Spark executed.
  final String query;

  /// The `-- !query schema` section, empty when absent.
  final String schema;

  /// The `-- !query output` section, empty when absent.
  final String output;

  /// The `-- !query analysis` section, empty when absent.
  final String analysis;

  /// Whether Spark's parser rejected the query.
  bool get rejected =>
      _firstLine(output).startsWith(_parseException) ||
      _firstLine(analysis).startsWith(_parseException);

  /// Whether the block is a `ParseException` raised while executing the inner
  /// SQL of an `EXECUTE IMMEDIATE`.
  ///
  /// The error's `objectType` names `EXECUTE IMMEDIATE`, which distinguishes
  /// an inner-execution rejection from a rejection of the outer statement.
  bool get innerExecutionReject {
    final text =
        _firstLine(output).startsWith(_parseException)
            ? output
            : _firstLine(analysis).startsWith(_parseException)
            ? analysis
            : '';
    return _executeImmediateObjectType.hasMatch(text);
  }

  /// The first non-empty output line, or the first analysis line.
  String get firstOutputLine {
    final line = _firstLine(output);
    return line.isEmpty ? _firstLine(analysis) : line;
  }
}

String _firstLine(String text) {
  for (final line in text.split('\n')) {
    if (line.trim().isNotEmpty) return line.trim();
  }
  return '';
}

/// Parses every `-- !query` block in [text].
///
/// Sections are named by the marker suffix: an empty suffix starts the query,
/// `schema`, `output`, and `analysis` start the other sections. Unknown
/// suffixes are ignored.
List<ResultBlock> parseResultBlocks(String text) {
  final blocks = <ResultBlock>[];
  var query = StringBuffer();
  var schema = StringBuffer();
  var output = StringBuffer();
  var analysis = StringBuffer();
  var section = '';
  var started = false;

  void flush() {
    if (!started) return;
    blocks.add(
      ResultBlock(
        query: query.toString().trim(),
        schema: schema.toString().trim(),
        output: output.toString().trim(),
        analysis: analysis.toString().trim(),
      ),
    );
    query = StringBuffer();
    schema = StringBuffer();
    output = StringBuffer();
    analysis = StringBuffer();
    section = '';
  }

  for (final line in text.split('\n')) {
    if (line.startsWith('-- !query')) {
      final suffix = line.substring('-- !query'.length).trim();
      if (suffix.isEmpty) {
        flush();
        started = true;
        section = '';
      } else {
        section = suffix;
      }
      continue;
    }
    if (!started) continue;
    if (section.isEmpty) {
      query.writeln(line);
    } else if (section == 'schema') {
      schema.writeln(line);
    } else if (section == 'output') {
      output.writeln(line);
    } else if (section == 'analysis') {
      analysis.writeln(line);
    }
  }
  flush();
  return blocks;
}

/// Removes comments outside quoted text and collapses whitespace.
///
/// Used only for alignment. The block text and the split statement are the same
/// SQL after comments are removed; Spark's writer drops comments from the
/// block's query text.
String normalizeSql(String source) {
  final withoutComments = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (char == "'" || char == '"' || char == '`') {
      final end = _quotedEnd(source, i, char);
      withoutComments.write(source.substring(i, end));
      i = end;
      continue;
    }
    if (char == '-' && i + 1 < source.length && source[i + 1] == '-') {
      final end = source.indexOf('\n', i);
      i = end == -1 ? source.length : end;
      continue;
    }
    if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end == -1 ? source.length : end + 2;
      continue;
    }
    withoutComments.write(char);
    i++;
  }
  var normalized =
      withoutComments.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  while (normalized.endsWith(';')) {
    normalized = normalized.substring(0, normalized.length - 1).trimRight();
  }
  return normalized;
}

int _quotedEnd(String source, int offset, String quote) {
  var i = offset + 1;
  while (i < source.length) {
    final char = source[i];
    if (char == '\\' && quote != '`') {
      i += 2;
      continue;
    }
    if (char == quote) {
      if (i + 1 < source.length && source[i + 1] == quote) {
        i += 2;
        continue;
      }
      return i + 1;
    }
    i++;
  }
  return source.length;
}

/// One statement from the split corpus.
final class CorpusStatement {
  /// Creates a statement.
  const CorpusStatement({
    required this.file,
    required this.index,
    required this.text,
    required this.kind,
  });

  /// Path relative to the inputs root.
  final String file;

  /// Zero-based index within the file.
  final int index;

  /// The statement text.
  final String text;

  /// The coarse class.
  final SqlStatementClass kind;
}

/// A result block matched to a statement.
final class Match {
  /// Creates a match.
  const Match(this.statement, this.block);

  /// The statement.
  final CorpusStatement statement;

  /// The Spark block.
  final ResultBlock block;
}

/// One unmatched block or statement with its reason.
final class Unmatched {
  /// Creates an unmatched entry.
  const Unmatched({
    required this.file,
    required this.index,
    required this.reason,
    required this.text,
  });

  /// Path relative to the inputs or results root.
  final String file;

  /// Block or statement index.
  final int index;

  /// Why the item was not aligned.
  final String reason;

  /// A short preview.
  final String text;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'file': file,
    'index': index,
    'reason': reason,
    'text': text,
  };
}

/// The result of aligning one file.
final class FileAlignment {
  /// Creates an alignment.
  FileAlignment({
    required this.matches,
    required this.unmatchedBlocks,
    required this.unmatchedStatements,
  });

  /// Matched pairs, in statement order.
  final List<Match> matches;

  /// Blocks with no statement.
  final List<Unmatched> unmatchedBlocks;

  /// Statements with no block.
  final List<Unmatched> unmatchedStatements;
}

/// Aligns the blocks of one file to its statements.
///
/// When the normalized texts are equal pairwise, the alignment is direct.
/// Otherwise a longest-common-subsequence match preserves order and reports
/// every unmatched item; it never guesses. Files larger than [lcsCap] cells
/// are reported unmatched instead of aligned.
FileAlignment alignFile(
  String file,
  List<ResultBlock> blocks,
  List<CorpusStatement> statements, {
  int lcsCap = 2000000,
}) {
  final matchList = <Match>[];
  final unmatchedBlocks = <Unmatched>[];
  final unmatchedStatements = <Unmatched>[];
  final blockKeys = [for (final block in blocks) normalizeSql(block.query)];
  final statementKeys = [
    for (final statement in statements) normalizeSql(statement.text),
  ];
  final direct =
      blocks.length == statements.length &&
      List.generate(
        blocks.length,
        (i) => blockKeys[i] == statementKeys[i],
      ).every((same) => same);
  if (direct) {
    for (var i = 0; i < blocks.length; i++) {
      matchList.add(Match(statements[i], blocks[i]));
    }
    return FileAlignment(
      matches: matchList,
      unmatchedBlocks: unmatchedBlocks,
      unmatchedStatements: unmatchedStatements,
    );
  }
  if (blocks.length * statements.length > lcsCap) {
    for (var i = 0; i < blocks.length; i++) {
      unmatchedBlocks.add(
        Unmatched(
          file: file,
          index: i,
          reason: 'alignment-too-large',
          text: _preview(blockKeys[i]),
        ),
      );
    }
    for (var i = 0; i < statements.length; i++) {
      unmatchedStatements.add(
        Unmatched(
          file: file,
          index: statements[i].index,
          reason: 'alignment-too-large',
          text: _preview(statementKeys[i]),
        ),
      );
    }
    return FileAlignment(
      matches: matchList,
      unmatchedBlocks: unmatchedBlocks,
      unmatchedStatements: unmatchedStatements,
    );
  }
  final table = List.generate(
    blocks.length + 1,
    (_) => List<int>.filled(statements.length + 1, 0),
  );
  for (var i = blocks.length - 1; i >= 0; i--) {
    for (var j = statements.length - 1; j >= 0; j--) {
      table[i][j] =
          blockKeys[i] == statementKeys[j]
              ? table[i + 1][j + 1] + 1
              : (table[i + 1][j] >= table[i][j + 1]
                  ? table[i + 1][j]
                  : table[i][j + 1]);
    }
  }
  var i = 0;
  var j = 0;
  while (i < blocks.length && j < statements.length) {
    if (blockKeys[i] == statementKeys[j]) {
      matchList.add(Match(statements[j], blocks[i]));
      i++;
      j++;
    } else if (table[i + 1][j] >= table[i][j + 1]) {
      unmatchedBlocks.add(
        Unmatched(
          file: file,
          index: i,
          reason: 'text-mismatch',
          text: _preview(blockKeys[i]),
        ),
      );
      i++;
    } else {
      unmatchedStatements.add(
        Unmatched(
          file: file,
          index: statements[j].index,
          reason: 'text-mismatch',
          text: _preview(statementKeys[j]),
        ),
      );
      j++;
    }
  }
  while (i < blocks.length) {
    unmatchedBlocks.add(
      Unmatched(
        file: file,
        index: i,
        reason: 'text-mismatch',
        text: _preview(blockKeys[i]),
      ),
    );
    i++;
  }
  while (j < statements.length) {
    unmatchedStatements.add(
      Unmatched(
        file: file,
        index: statements[j].index,
        reason: 'text-mismatch',
        text: _preview(statementKeys[j]),
      ),
    );
    j++;
  }
  return FileAlignment(
    matches: matchList,
    unmatchedBlocks: unmatchedBlocks,
    unmatchedStatements: unmatchedStatements,
  );
}

/// Whether [source] contains a bare `!` outside quotes and comments.
///
/// `!=` is one token and is not a bang. This is used only inside a
/// `spark.sql.legacy.bangEqualsNot=true` region, where every bare `!` is the
/// infix spelling; the exclusion-count assertion pins the five statements.
bool _containsBang(String source) {
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (char == "'" || char == '"' || char == '`') {
      i = _quotedEnd(source, i, char);
      continue;
    }
    if (char == '-' && i + 1 < source.length && source[i + 1] == '-') {
      final end = source.indexOf('\n', i);
      i = end == -1 ? source.length : end + 1;
      continue;
    }
    if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end == -1 ? source.length : end + 2;
      continue;
    }
    if (char == '!' && (i + 1 >= source.length || source[i + 1] != '=')) {
      return true;
    }
    i++;
  }
  return false;
}

/// Whether [source] contains `${` outside quotes, backticks, comments, and
/// dollar-quoted strings.
///
/// This is the pre-substitution Hive variable template. The splitter keeps the
/// statement text as written; Spark substitutes the parameter before parsing,
/// so the labelled corpus excludes these statements.
bool _containsTemplate(String source) {
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (char == "'" || char == '"' || char == '`') {
      i = _quotedEnd(source, i, char);
      continue;
    }
    if (char == '-' && i + 1 < source.length && source[i + 1] == '-') {
      final end = source.indexOf('\n', i);
      i = end == -1 ? source.length : end + 1;
      continue;
    }
    if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end == -1 ? source.length : end + 2;
      continue;
    }
    if (char == r'$') {
      final opener = RegExp(
        r'^\$(\$|[A-Za-z_][A-Za-z0-9_]*\$)',
      ).firstMatch(source.substring(i));
      if (opener != null) {
        final delimiter = opener.group(0)!;
        final close = source.indexOf(delimiter, i + delimiter.length);
        i = close == -1 ? source.length : close + delimiter.length;
        continue;
      }
      if (i + 1 < source.length && source[i + 1] == '{') return true;
    }
    i++;
  }
  return false;
}

bool _containsSingleCharacterPipe(String source) {
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (char == "'" || char == '"' || char == '`') {
      i = _quotedEnd(source, i, char);
      continue;
    }
    if (char == '-' && i + 1 < source.length && source[i + 1] == '-') {
      final end = source.indexOf('\n', i);
      i = end == -1 ? source.length : end + 1;
      continue;
    }
    if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end == -1 ? source.length : end + 2;
      continue;
    }
    if (char == '|' &&
        (i + 1 >= source.length ||
            (source[i + 1] != '|' && source[i + 1] != '>'))) {
      var j = i + 1;
      while (j < source.length) {
        if (source[j].trim().isEmpty) {
          j++;
          continue;
        }
        if (source[j] == '-' && j + 1 < source.length && source[j + 1] == '-') {
          final end = source.indexOf('\n', j);
          j = end == -1 ? source.length : end + 1;
          continue;
        }
        break;
      }
      final match = RegExp(r'[A-Za-z_][A-Za-z0-9_]*').matchAsPrefix(source, j);
      if (match != null &&
          operatorPipeStartWords.contains(match.group(0)!.toLowerCase())) {
        return true;
      }
    }
    i++;
  }
  return false;
}

String _preview(String text) =>
    text.length <= 200 ? text : '${text.substring(0, 200)}…';

/// One class's parity counts.
final class ClassParity {
  /// Creates a parity row.
  ClassParity(this.label);

  /// The class label.
  final String label;

  /// Labelled statements.
  int total = 0;

  /// Spark accepted.
  int sparkAccepted = 0;

  /// Spark rejected.
  int sparkRejected = 0;

  /// Both accepted.
  int trueAccept = 0;

  /// Both rejected.
  int trueReject = 0;

  /// We accepted, Spark rejected.
  int falseAccept = 0;

  /// We rejected, Spark accepted.
  int falseReject = 0;

  /// Acceptance parity: true decisions over all labelled statements.
  double get parity => total == 0 ? 0.0 : (trueAccept + trueReject) / total;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'total': total,
    'sparkAccepted': sparkAccepted,
    'sparkRejected': sparkRejected,
    'trueAccept': trueAccept,
    'trueReject': trueReject,
    'falseAccept': falseAccept,
    'falseReject': falseReject,
    'parity': parity,
  };
}

/// A labelled statement's outcome sample.
final class Sample {
  /// Creates a sample.
  const Sample({
    required this.file,
    required this.index,
    required this.kind,
    required this.statement,
    required this.sparkOutcome,
    required this.ours,
  });

  /// Input path.
  final String file;

  /// Statement index.
  final int index;

  /// Coarse class.
  final String kind;

  /// The statement text.
  final String statement;

  /// Spark's first output line.
  final String sparkOutcome;

  /// Our decision.
  final String ours;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'file': file,
    'index': index,
    'class': kind,
    'statement': _preview(statement),
    'spark': sparkOutcome,
    'ours': ours,
  };
}

/// The full oracle report.
final class OracleReport {
  /// Creates a report.
  const OracleReport({
    required this.reference,
    required this.statements,
    required this.blocks,
    required this.matches,
    required this.alignment,
    required this.byClass,
    required this.overall,
    required this.composition,
    required this.falseAccepts,
    required this.falseRejects,
    required this.analyzer,
  });

  /// Pin identifiers and artifact digests.
  final Map<String, Object?> reference;

  /// Statement count and SHA-256.
  final Map<String, Object?> statements;

  /// Block count.
  final int blocks;

  /// Matched count.
  final int matches;

  /// Alignment summary.
  final Map<String, Object?> alignment;

  /// Per-class parity.
  final Map<String, ClassParity> byClass;

  /// Overall parity.
  final ClassParity overall;

  /// Oracle outcome composition.
  final Map<String, Object?> composition;

  /// False-accept samples.
  final List<Sample> falseAccepts;

  /// False-reject samples.
  final List<Sample> falseRejects;

  /// Analyzer cross-check.
  final Map<String, Object?> analyzer;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'reference': reference,
    'statements': statements,
    'blocks': blocks,
    'matches': matches,
    'alignment': alignment,
    'byClass': {
      for (final entry in byClass.entries) entry.key: entry.value.toJson(),
    },
    'overall': overall.toJson(),
    'composition': composition,
    'falseAccepts': [for (final sample in falseAccepts) sample.toJson()],
    'falseRejects': [for (final sample in falseRejects) sample.toJson()],
    'analyzer': analyzer,
  };
}

Future<void> main(List<String> args) async {
  final asJson = args.contains('--json');
  final check = args.contains('--check');
  final writeExpected = args.contains('--write-expected');
  if (check && writeExpected) {
    stderr.writeln('use either --check or --write-expected, not both');
    exitCode = 2;
    return;
  }
  final referenceDir = _arg(args, 'reference', _defaultReference);
  final out = _arg(args, 'out', _defaultOut);
  if ((check || writeExpected) &&
      (referenceDir != _defaultReference || out != _defaultOut)) {
    stderr.writeln(
      '--check and --write-expected require the default reference and out',
    );
    exitCode = 2;
    return;
  }
  _inputs = '$referenceDir/inputs';
  _results = '$referenceDir/results';
  _analyzerResults = '$referenceDir/analyzer-results';
  _manifest = '$referenceDir/manifest.json';
  _statements = '$out/statements.jsonl';
  _output = '$out/oracle.json';
  _perStatement = '$out/oracle-statements.jsonl';
  _outDir = out;
  final report = await _run();
  if (report == null) {
    exitCode = 1;
    return;
  }
  final summary = report.toJson();
  if (check) {
    final expected = await _readExpected();
    if (expected == null) {
      exitCode = 1;
      return;
    }
    if (_sameJson(summary, expected['oracle'])) {
      stdout.writeln('summary matches $_expected (oracle)');
    } else {
      stderr.writeln('summary differs from $_expected (oracle)');
      exitCode = 1;
    }
  } else if (writeExpected) {
    final expected = await _readExpected() ?? <String, Object?>{};
    expected['oracle'] = summary;
    await File(_expected).writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(expected)}\n',
    );
    stdout.writeln('wrote $_expected (oracle)');
  }
  if (asJson) {
    stdout.writeln(jsonEncode(summary));
  } else if (!check && !writeExpected) {
    _printReport(report);
  }
}

Future<Map<String, Object?>?> _readExpected() async {
  final file = File(_expected);
  if (!file.existsSync()) {
    stderr.writeln('missing $_expected');
    return null;
  }
  final decoded = jsonDecode(await file.readAsString());
  return decoded is Map ? decoded.cast<String, Object?>() : null;
}

bool _sameJson(Object? left, Object? right) {
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final key in left.keys) {
      if (!right.containsKey(key) || !_sameJson(left[key], right[key])) {
        return false;
      }
    }
    return true;
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (!_sameJson(left[i], right[i])) return false;
    }
    return true;
  }
  return left == right;
}

Future<OracleReport?> _run() async {
  final manifestFile = File(_manifest);
  final statementFile = File(_statements);
  if (!manifestFile.existsSync()) {
    stderr.writeln(
      'missing $_manifest; run `dart run tool/fetch_reference.dart`',
    );
    return null;
  }
  if (!statementFile.existsSync()) {
    stderr.writeln('missing $_statements; run `dart run tool/l0.dart` first');
    return null;
  }
  final manifest =
      jsonDecode(await manifestFile.readAsString()) as Map<String, Object?>;

  final statements = <CorpusStatement>[];
  final byFile = <String, List<CorpusStatement>>{};
  final inputRoot = Directory(_inputs);
  final files =
      inputRoot
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final relative = _relative(file.path, inputRoot.path);
    final split = splitSqlStatements(await file.readAsString());
    for (final statement in split) {
      final corpus = CorpusStatement(
        file: relative,
        index: statement.index,
        text: statement.text,
        kind: classifyStatement(statement.text),
      );
      statements.add(corpus);
      byFile.putIfAbsent(relative, () => []).add(corpus);
    }
  }

  final fromDisk = <CorpusStatement>[];
  for (final line in (await statementFile.readAsString()).split('\n')) {
    if (line.isEmpty) continue;
    final row = jsonDecode(line) as Map<String, Object?>;
    final text = row['text']! as String;
    fromDisk.add(
      CorpusStatement(
        file: row['file']! as String,
        index: row['index']! as int,
        text: text,
        kind: classifyStatement(text),
      ),
    );
  }
  if (!_sameStatements(statements, fromDisk)) {
    stderr.writeln(
      '$_statements does not match the current split; run `dart run tool/l0.dart`',
    );
    return null;
  }
  final statementBytes = await statementFile.readAsBytes();

  final resultRoot = Directory(_results);
  final resultFiles =
      resultRoot
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.out'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final matches = <Match>[];
  final unmatchedBlocks = <Unmatched>[];
  final unmatchedStatements = <Unmatched>[];

  for (final file in resultFiles) {
    final relative = _relative(file.path, resultRoot.path);
    final inputName = relative.substring(0, relative.length - '.out'.length);
    final blocks = parseResultBlocks(await _readText(file));
    final fileStatements = byFile[inputName] ?? const <CorpusStatement>[];
    final inputPath = '$_inputs/$inputName';
    final inputExists = File(inputPath).existsSync();
    final inputText = inputExists ? await File(inputPath).readAsString() : '';
    String? reason;
    if (inputName.startsWith('scripting/')) {
      reason = 'scripting-harness';
    } else if (!inputExists) {
      reason = 'no-input';
    } else if (fileStatements.isEmpty && inputText.contains('--IMPORT')) {
      reason = 'config-variant';
    } else if (fileStatements.isEmpty) {
      reason = 'no-statements';
    }
    if (reason != null) {
      for (var i = 0; i < blocks.length; i++) {
        unmatchedBlocks.add(
          Unmatched(
            file: inputName,
            index: i,
            reason: reason,
            text: _preview(normalizeSql(blocks[i].query)),
          ),
        );
      }
      for (final statement in fileStatements) {
        unmatchedStatements.add(
          Unmatched(
            file: inputName,
            index: statement.index,
            reason: reason,
            text: _preview(normalizeSql(statement.text)),
          ),
        );
      }
      byFile.remove(inputName);
      continue;
    }
    final aligned = alignFile(inputName, blocks, fileStatements);
    matches.addAll(aligned.matches);
    unmatchedBlocks.addAll(aligned.unmatchedBlocks);
    unmatchedStatements.addAll(aligned.unmatchedStatements);
    byFile.remove(inputName);
  }

  for (final entry in byFile.entries) {
    for (final statement in entry.value) {
      unmatchedStatements.add(
        Unmatched(
          file: entry.key,
          index: statement.index,
          reason: entry.key == 'ignored.sql' ? 'ignored-input' : 'no-result',
          text: _preview(normalizeSql(statement.text)),
        ),
      );
    }
  }

  final byClass = <String, ClassParity>{
    for (final kind in SqlStatementClass.values)
      kind.label: ClassParity(kind.label),
  };
  final overall = ClassParity('overall');
  final falseAccepts = <Sample>[];
  final falseRejects = <Sample>[];
  final composition = <String, Object?>{
    'accepted': <String, int>{},
    'rejected': <String, int>{},
  };
  final perStatement = StringBuffer();
  final excludedConfigVariants = <Map<String, Object?>>[];
  final excludedLabels = <Map<String, Object?>>[];
  var singlePipeEnabled = true;
  var bangEqualsNot = false;
  var viewSchemaBindingEnabled = true;
  var pipeExclusions = 0;
  var bangExclusions = 0;
  var viewSchemaExclusions = 0;
  var innerExecutionExclusions = 0;
  var templateExclusions = 0;
  String? currentFile;

  for (final match in matches) {
    if (match.statement.file != currentFile) {
      currentFile = match.statement.file;
      singlePipeEnabled = true;
      bangEqualsNot = false;
      viewSchemaBindingEnabled = true;
    }
    final text = match.statement.text;
    final toggle = RegExp(
      r'set\s+spark\.sql\.parser\.singleCharacterPipeOperator\.enabled\s*=\s*(true|false)',
      caseSensitive: false,
    ).firstMatch(text);
    if (toggle != null) {
      singlePipeEnabled = toggle.group(1)!.toLowerCase() == 'true';
    } else if (!singlePipeEnabled && _containsSingleCharacterPipe(text)) {
      pipeExclusions++;
      excludedConfigVariants.add({
        'file': match.statement.file,
        'index': match.statement.index,
        'class': match.statement.kind.label,
        'statement': _preview(text),
        'reason': 'singleCharacterPipeOperator.enabled=false',
      });
      perStatement.writeln(
        jsonEncode({
          'file': match.statement.file,
          'index': match.statement.index,
          'class': match.statement.kind.label,
          'label': 'config-variant',
          'ours': 'excluded',
        }),
      );
      continue;
    }
    final bangToggle = RegExp(
      r'set\s+spark\.sql\.legacy\.bangEqualsNot\s*=\s*(true|false)',
      caseSensitive: false,
    ).firstMatch(text);
    if (bangToggle != null) {
      bangEqualsNot = bangToggle.group(1)!.toLowerCase() == 'true';
    } else if (bangEqualsNot && _containsBang(text)) {
      bangExclusions++;
      excludedConfigVariants.add({
        'file': match.statement.file,
        'index': match.statement.index,
        'class': match.statement.kind.label,
        'statement': _preview(text),
        'reason': 'bangEqualsNot=true',
      });
      perStatement.writeln(
        jsonEncode({
          'file': match.statement.file,
          'index': match.statement.index,
          'class': match.statement.kind.label,
          'label': 'config-variant',
          'ours': 'excluded',
        }),
      );
      continue;
    }
    final viewSchemaToggle = RegExp(
      r'set\s+spark\.sql\.legacy\.viewSchemaBindingMode\s*=\s*(true|false)',
      caseSensitive: false,
    ).firstMatch(text);
    if (viewSchemaToggle != null) {
      viewSchemaBindingEnabled =
          viewSchemaToggle.group(1)!.toLowerCase() == 'true';
    } else if (!viewSchemaBindingEnabled &&
        RegExp(r'\bwith\s+schema\b', caseSensitive: false).hasMatch(text)) {
      viewSchemaExclusions++;
      excludedConfigVariants.add({
        'file': match.statement.file,
        'index': match.statement.index,
        'class': match.statement.kind.label,
        'statement': _preview(text),
        'reason': 'viewSchemaBindingMode=false',
      });
      perStatement.writeln(
        jsonEncode({
          'file': match.statement.file,
          'index': match.statement.index,
          'class': match.statement.kind.label,
          'label': 'config-variant',
          'ours': 'excluded',
        }),
      );
      continue;
    }
    if (match.block.innerExecutionReject) {
      innerExecutionExclusions++;
      excludedLabels.add({
        'file': match.statement.file,
        'index': match.statement.index,
        'class': match.statement.kind.label,
        'statement': _preview(text),
        'reason': 'inner-execution',
      });
      perStatement.writeln(
        jsonEncode({
          'file': match.statement.file,
          'index': match.statement.index,
          'class': match.statement.kind.label,
          'label': 'excluded',
          'reason': 'inner-execution',
          'ours': 'excluded',
        }),
      );
      continue;
    }
    if (_containsTemplate(text)) {
      templateExclusions++;
      excludedLabels.add({
        'file': match.statement.file,
        'index': match.statement.index,
        'class': match.statement.kind.label,
        'statement': _preview(text),
        'reason': 'hive-template',
      });
      perStatement.writeln(
        jsonEncode({
          'file': match.statement.file,
          'index': match.statement.index,
          'class': match.statement.kind.label,
          'label': 'excluded',
          'reason': 'hive-template',
          'ours': 'excluded',
        }),
      );
      continue;
    }
    final label = match.block.rejected ? 'reject' : 'accept';
    final parsed = parseSql(match.statement.text);
    final ours = parsed is Success<ParseError, SqlParsed> ? 'accept' : 'reject';
    final row = byClass[match.statement.kind.label]!;
    row.total++;
    overall.total++;
    if (label == 'accept') {
      row.sparkAccepted++;
      overall.sparkAccepted++;
    } else {
      row.sparkRejected++;
      overall.sparkRejected++;
    }
    if (ours == 'accept' && label == 'accept') {
      row.trueAccept++;
      overall.trueAccept++;
    } else if (ours == 'reject' && label == 'reject') {
      row.trueReject++;
      overall.trueReject++;
    } else if (ours == 'accept') {
      row.falseAccept++;
      overall.falseAccept++;
    } else {
      row.falseReject++;
      overall.falseReject++;
    }
    final spark = match.block.firstOutputLine;
    final bucket = label == 'accept' ? _acceptBucket(spark) : _parseException;
    final bucketMap =
        composition[label == 'accept' ? 'accepted' : 'rejected']!
            as Map<String, int>;
    bucketMap.update(bucket, (count) => count + 1, ifAbsent: () => 1);
    perStatement.writeln(
      jsonEncode({
        'file': match.statement.file,
        'index': match.statement.index,
        'class': match.statement.kind.label,
        'label': label,
        'ours': ours,
      }),
    );
    if (ours == 'accept' && label == 'reject' && falseAccepts.length < 500) {
      falseAccepts.add(
        Sample(
          file: match.statement.file,
          index: match.statement.index,
          kind: match.statement.kind.label,
          statement: match.statement.text,
          sparkOutcome: spark,
          ours: ours,
        ),
      );
    }
    if (ours == 'reject' && label == 'accept' && falseRejects.length < 50) {
      final perClass = falseRejects.where(
        (sample) => sample.kind == match.statement.kind.label,
      );
      if (perClass.length < 8) {
        falseRejects.add(
          Sample(
            file: match.statement.file,
            index: match.statement.index,
            kind: match.statement.kind.label,
            statement: match.statement.text,
            sparkOutcome: spark,
            ours: ours,
          ),
        );
      }
    }
  }
  final exclusionCounts = <String, int>{
    'singleCharacterPipeOperator': pipeExclusions,
    'bangEqualsNot': bangExclusions,
    'viewSchemaBindingMode': viewSchemaExclusions,
    'innerExecution': innerExecutionExclusions,
    'preSubstitutionTemplate': templateExclusions,
  };
  final pinTag = manifest['tag'] as String? ?? 'v4.2.1';
  if (pinTag == 'v4.2.1') {
    if (pipeExclusions != 2) {
      stderr.writeln(
        'expected exactly 2 single-character-pipe config-region exclusions, '
        'found $pipeExclusions',
      );
      return null;
    }
    if (bangExclusions != 5) {
      stderr.writeln(
        'expected exactly 5 bangEqualsNot config-region exclusions, '
        'found $bangExclusions',
      );
      return null;
    }
    if (viewSchemaExclusions != 4) {
      stderr.writeln(
        'expected exactly 4 viewSchemaBindingMode config-region exclusions, '
        'found $viewSchemaExclusions',
      );
      return null;
    }
    if (innerExecutionExclusions != 9) {
      stderr.writeln(
        'expected exactly 9 inner-execution EXECUTE IMMEDIATE exclusions, '
        'found $innerExecutionExclusions',
      );
      return null;
    }
    if (templateExclusions != 1) {
      stderr.writeln(
        'expected exactly 1 pre-substitution Hive template exclusion, '
        'found $templateExclusions',
      );
      return null;
    }
  } else {
    stdout.writeln('exclusions: ${jsonEncode(exclusionCounts)}');
    final exclusionsFile = File('$_outDir/exclusions.json');
    if (exclusionsFile.existsSync()) {
      final previous = jsonDecode(await exclusionsFile.readAsString());
      if (!_sameJson(previous, exclusionCounts)) {
        stderr.writeln(
          'exclusion counts differ from the previous $_outDir run: '
          '${jsonEncode(previous)} vs ${jsonEncode(exclusionCounts)}',
        );
        return null;
      }
    } else {
      await Directory(_outDir).create(recursive: true);
      await exclusionsFile.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(exclusionCounts)}\n',
      );
    }
  }
  final analyzer = await _analyzerCrossCheck(resultFiles);

  final alignment = <String, Object?>{
    'matched': matches.length,
    'labelled': overall.total,
    'configVariants': {
      'total': excludedConfigVariants.length,
      'statements': excludedConfigVariants,
    },
    'labelExclusions': {
      'total': excludedLabels.length,
      'statements': excludedLabels,
    },
    'unmatchedBlocks': _reasonCounts(unmatchedBlocks),
    'unmatchedStatements': _reasonCounts(unmatchedStatements),
    'unmatchedBlockSamples': [
      for (final item in unmatchedBlocks.take(10)) item.toJson(),
    ],
    'unmatchedStatementSamples': [
      for (final item in unmatchedStatements.take(10)) item.toJson(),
    ],
  };

  final reference = <String, Object?>{
    'repository': manifest['repository'],
    'tag': manifest['tag'],
    'commit': manifest['commit'],
    'inputsTreeSha256': _digest(manifest, 'inputs'),
    'resultsTreeSha256': _digest(manifest, 'results'),
    'analyzerResultsTreeSha256': _digest(manifest, 'analyzerResults'),
    'parserSuitesTreeSha256': _digest(manifest, 'parserSuites'),
  };
  final report = OracleReport(
    reference: reference,
    statements: {
      'count': statements.length,
      'sha256': sha256.convert(statementBytes).toString(),
    },
    blocks: matches.length + unmatchedBlocks.length,
    matches: matches.length,
    alignment: alignment,
    byClass: byClass,
    overall: overall,
    composition: composition,
    falseAccepts: falseAccepts,
    falseRejects: falseRejects,
    analyzer: analyzer,
  );
  final document = <String, Object?>{
    ...report.toJson(),
    'generatedBy': 'tool/oracle.dart',
    'dart': Platform.version,
  };
  await Directory(_outDir).create(recursive: true);
  await File(
    _output,
  ).writeAsString('${const JsonEncoder.withIndent('  ').convert(document)}\n');
  await File(_perStatement).writeAsString(perStatement.toString());
  return report;
}

String _acceptBucket(String first) {
  if (first.contains('AnalysisException')) return 'analysis-exception';
  if (first.isEmpty) return 'data-or-empty';
  if (first.startsWith('org.apache.spark.') || first.startsWith('java.')) {
    return 'other-exception';
  }
  if (first.startsWith('==')) return 'plan';
  return 'data';
}

Map<String, Object?> _reasonCounts(List<Unmatched> items) {
  final counts = <String, int>{};
  for (final item in items) {
    counts.update(item.reason, (count) => count + 1, ifAbsent: () => 1);
  }
  return {
    'total': items.length,
    'byReason': {
      for (final entry
          in (counts.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value))))
        entry.key: entry.value,
    },
  };
}

Object? _digest(Map<String, Object?> manifest, String key) {
  final value = manifest[key];
  return value is Map<String, Object?> ? value['treeSha256'] : null;
}

bool _sameStatements(List<CorpusStatement> left, List<CorpusStatement> right) {
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i].file != right[i].file ||
        left[i].index != right[i].index ||
        left[i].text != right[i].text) {
      return false;
    }
  }
  return true;
}

Future<Map<String, Object?>> _analyzerCrossCheck(List<File> resultFiles) async {
  final root = Directory(_analyzerResults);
  if (!root.existsSync()) return const {'available': false};
  final files =
      root
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.out'))
          .toList();
  final resultNames = {
    for (final file in resultFiles)
      _relative(
        file.path,
        _results,
      ).substring(0, _relative(file.path, _results).length - '.out'.length),
  };
  var blocks = 0;
  var filesCompared = 0;
  var compared = 0;
  var agree = 0;
  final disagreements = <Map<String, Object?>>[];
  for (final file in files) {
    final relative = _relative(file.path, root.path);
    final name = relative.substring(0, relative.length - '.out'.length);
    if (!resultNames.contains(name)) continue;
    final analyzerBlocks = parseResultBlocks(await _readText(file));
    final resultBlocks = parseResultBlocks(
      await _readText(File('$_results/$relative')),
    );
    final pairs = _pairByText(
      [for (final block in analyzerBlocks) normalizeSql(block.query)],
      [for (final block in resultBlocks) normalizeSql(block.query)],
    );
    filesCompared++;
    blocks += pairs.length;
    for (final pair in pairs) {
      final analyzerRejected = analyzerBlocks[pair.$1].rejected;
      final resultRejected = resultBlocks[pair.$2].rejected;
      compared++;
      if (analyzerRejected == resultRejected) {
        agree++;
      } else if (disagreements.length < 10) {
        disagreements.add({
          'file': name,
          'resultsIndex': pair.$2,
          'analyzerIndex': pair.$1,
          'results': resultRejected ? 'reject' : 'accept',
          'analyzer': analyzerRejected ? 'reject' : 'accept',
          'query': _preview(normalizeSql(resultBlocks[pair.$2].query)),
        });
      }
    }
  }
  return {
    'available': true,
    'files': filesCompared,
    'blocks': blocks,
    'compared': compared,
    'agree': agree,
    'disagree': compared - agree,
    'disagreementSamples': disagreements,
  };
}

/// Pairs equal strings in order with a longest-common-subsequence match.
List<(int, int)> _pairByText(List<String> left, List<String> right) {
  final table = List.generate(
    left.length + 1,
    (_) => List<int>.filled(right.length + 1, 0),
  );
  for (var i = left.length - 1; i >= 0; i--) {
    for (var j = right.length - 1; j >= 0; j--) {
      table[i][j] =
          left[i] == right[j]
              ? table[i + 1][j + 1] + 1
              : (table[i + 1][j] >= table[i][j + 1]
                  ? table[i + 1][j]
                  : table[i][j + 1]);
    }
  }
  final pairs = <(int, int)>[];
  var i = 0;
  var j = 0;
  while (i < left.length && j < right.length) {
    if (left[i] == right[j]) {
      pairs.add((i, j));
      i++;
      j++;
    } else if (table[i + 1][j] >= table[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return pairs;
}

String _relative(String path, String root) =>
    path.substring(root.length + 1).replaceAll(Platform.pathSeparator, '/');

Future<String> _readText(File file) async =>
    utf8.decode(await file.readAsBytes(), allowMalformed: true);

void _printReport(OracleReport report) {
  final overall = report.overall;
  stdout.writeln(
    'alignment: ${report.matches} matched, '
    '${report.blocks - report.matches} unmatched blocks, '
    '${_count(report.alignment['unmatchedStatements'])} unmatched statements',
  );
  final unmatchedBlocks = report.alignment['unmatchedBlocks']! as Map;
  final unmatchedStatements = report.alignment['unmatchedStatements']! as Map;
  stdout.writeln(
    '  blocks by reason: ${jsonEncode(unmatchedBlocks['byReason'])}',
  );
  stdout.writeln(
    '  statements by reason: ${jsonEncode(unmatchedStatements['byReason'])}',
  );
  stdout.writeln('');
  stdout.writeln(
    'class      labelled  spark-acc  spark-rej  true-acc  true-rej  '
    'false-acc  false-rej  parity',
  );
  for (final parity in report.byClass.values) {
    _printParity(parity);
  }
  _printParity(overall);
  stdout.writeln('');
  stdout.writeln(
    'oracle: ${report.composition['accepted']} accepted, '
    '${report.composition['rejected']} rejected',
  );
  final analyzer = report.analyzer;
  if (analyzer['available'] == true) {
    stdout.writeln(
      'analyzer cross-check: ${analyzer['agree']} agree, '
      '${analyzer['disagree']} disagree of ${analyzer['compared']}',
    );
  }
  stdout.writeln(
    'GATE: ${overall.falseAccept == 0 && overall.falseReject == 0 ? 'PASS' : 'FAIL'}',
  );
}

int _count(Object? summary) {
  if (summary is Map && summary['total'] is int) {
    return summary['total']! as int;
  }
  return 0;
}

void _printParity(ClassParity row) {
  stdout.writeln(
    '${row.label.padRight(10)} ${row.total.toString().padLeft(8)} '
    '${row.sparkAccepted.toString().padLeft(10)} '
    '${row.sparkRejected.toString().padLeft(10)} '
    '${row.trueAccept.toString().padLeft(9)} '
    '${row.trueReject.toString().padLeft(9)} '
    '${row.falseAccept.toString().padLeft(10)} '
    '${row.falseReject.toString().padLeft(10)} '
    '${(row.parity * 100).toStringAsFixed(2)}%',
  );
}
