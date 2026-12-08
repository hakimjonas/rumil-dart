/// Fetch the pinned Apache Spark reference used by the conformance harness.
///
/// Uses a blobless shallow clone of [sparkTag] with a sparse checkout, so the
/// download is limited to the grammar files, the SQL test inputs, the recorded
/// results, the analyzer results, and the parser suites. The clone lives in
/// `.reference/spark` (gitignored); the harness reads `.reference/grammar/`,
/// `.reference/inputs/`, `.reference/results/`, `.reference/analyzer-results/`,
/// and `.reference/parser-suites/`.
///
/// Writes `.reference/manifest.json` with the tag's commit SHA, a SHA-256 per
/// artifact, and a digest per tree.
///
/// Run from the package root: `dart run tool/fetch_reference.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// The default pinned Spark release tag.
const String defaultSparkTag = 'v4.2.1';

/// The default commit that [defaultSparkTag] points at, resolved with
/// `git ls-remote https://github.com/apache/spark.git refs/tags/v4.2.1`.
const String defaultSparkCommit = '617618396087429b5627a86ce933bb0f5d6645cb';

String _arg(List<String> args, String name, String fallback) {
  final prefix = '--$name=';
  for (final arg in args) {
    if (arg.startsWith(prefix)) return arg.substring(prefix.length);
  }
  return fallback;
}

const String _grammarPath =
    'sql/api/src/main/antlr4/org/apache/spark/sql/catalyst/parser';
const String _inputsPath = 'sql/core/src/test/resources/sql-tests/inputs';
const String _resultsPath = 'sql/core/src/test/resources/sql-tests/results';
const String _analyzerResultsPath =
    'sql/core/src/test/resources/sql-tests/analyzer-results';
const String _parserSuitePath =
    'sql/catalyst/src/test/scala/org/apache/spark/sql/catalyst/parser';
const List<String> _grammars = ['SqlBaseLexer.g4', 'SqlBaseParser.g4'];

Future<void> main(List<String> args) async {
  final sparkTag = _arg(args, 'tag', defaultSparkTag);
  final sparkCommit = _arg(args, 'commit', defaultSparkCommit);
  final out = _arg(args, 'out', '.reference');
  final reference = Directory(out);
  final clone = Directory('${reference.path}/spark');
  final roots = {
    'grammar': Directory('${reference.path}/grammar'),
    'inputs': Directory('${reference.path}/inputs'),
    'results': Directory('${reference.path}/results'),
    'analyzer-results': Directory('${reference.path}/analyzer-results'),
    'parser-suites': Directory('${reference.path}/parser-suites'),
  };

  if (clone.existsSync()) await clone.delete(recursive: true);
  for (final root in roots.values) {
    if (root.existsSync()) await root.delete(recursive: true);
    await root.create(recursive: true);
  }

  await _git([
    'clone',
    '--depth',
    '1',
    '--filter=blob:none',
    '--no-checkout',
    '--branch',
    sparkTag,
    'https://github.com/apache/spark.git',
    clone.path,
  ]);
  await _git([
    '-C',
    clone.path,
    'sparse-checkout',
    'set',
    '--no-cone',
    for (final name in _grammars) '$_grammarPath/$name',
    _inputsPath,
    _resultsPath,
    _analyzerResultsPath,
    _parserSuitePath,
  ]);
  await _git(['-C', clone.path, 'checkout', sparkTag]);

  final commit = (await _git(['-C', clone.path, 'rev-parse', 'HEAD'])).trim();
  if (commit != sparkCommit) {
    stderr.writeln('tag $sparkTag checks out $commit, expected $sparkCommit');
    exitCode = 1;
    return;
  }
  stdout.writeln('tag $sparkTag -> commit $commit');

  final grammarHashes = <String, Map<String, Object?>>{};
  for (final name in _grammars) {
    final source = File('${clone.path}/$_grammarPath/$name');
    final bytes = await source.readAsBytes();
    await File('${roots['grammar']!.path}/$name').writeAsBytes(bytes);
    grammarHashes[name] = {
      'path': '$_grammarPath/$name',
      'bytes': bytes.length,
      'sha256': _sha256(bytes),
    };
    stdout.writeln('$name ${bytes.length} bytes ${_sha256(bytes)}');
  }

  final inputs = await _copyTree(
    Directory('${clone.path}/$_inputsPath'),
    roots['inputs']!,
    (path) => path.endsWith('.sql'),
  );
  final results = await _copyTree(
    Directory('${clone.path}/$_resultsPath'),
    roots['results']!,
    (path) => path.endsWith('.out'),
  );
  final analyzerResults = await _copyTree(
    Directory('${clone.path}/$_analyzerResultsPath'),
    roots['analyzer-results']!,
    (path) => path.endsWith('.out'),
  );
  final parserSuites = await _copyTree(
    Directory('${clone.path}/$_parserSuitePath'),
    roots['parser-suites']!,
    (path) => path.endsWith('.scala'),
  );

  final manifest = <String, Object?>{
    'repository': 'apache/spark',
    'tag': sparkTag,
    'commit': sparkCommit,
    'grammar': grammarHashes,
    'inputs': {
      'path': _inputsPath,
      'topLevelEntries': _topLevelEntries(
        Directory('${clone.path}/$_inputsPath'),
      ),
      'topLevelSqlFiles': _topLevelSqlFiles(
        Directory('${clone.path}/$_inputsPath'),
      ),
      ...inputs.summary,
    },
    'results': {'path': _resultsPath, ...results.summary},
    'analyzerResults': {
      'path': _analyzerResultsPath,
      ...analyzerResults.summary,
    },
    'parserSuites': {'path': _parserSuitePath, ...parserSuites.summary},
    'artifacts': {
      'results': results.artifactsFull,
      'analyzerResults': analyzerResults.artifactsFull,
      'parserSuites': parserSuites.artifactsFull,
    },
  };
  await File(
    '${reference.path}/manifest.json',
  ).writeAsString('${const JsonEncoder.withIndent('  ').convert(manifest)}\n');

  stdout.writeln(
    'inputs: ${inputs.files} files, ${inputs.bytes} bytes, '
    'tree ${inputs.treeSha256}',
  );
  stdout.writeln(
    'results: ${results.files} files, ${results.bytes} bytes, '
    'tree ${results.treeSha256}',
  );
  stdout.writeln(
    'analyzer-results: ${analyzerResults.files} files, '
    '${analyzerResults.bytes} bytes, tree ${analyzerResults.treeSha256}',
  );
  stdout.writeln(
    'parser-suites: ${parserSuites.files} files, ${parserSuites.bytes} bytes, '
    'tree ${parserSuites.treeSha256}',
  );
  stdout.writeln('wrote ${reference.path}/manifest.json');
}

Future<String> _git(List<String> arguments) async {
  final result = await Process.run('git', arguments);
  if (result.exitCode != 0) {
    throw ProcessException(
      'git',
      arguments,
      '${result.stdout}${result.stderr}',
      result.exitCode,
    );
  }
  return result.stdout as String;
}

String _sha256(List<int> bytes) => sha256.convert(bytes).toString();

Future<_Copy> _copyTree(
  Directory source,
  Directory destination,
  bool Function(String path) include,
) async {
  final written = <String, Map<String, Object?>>{};
  if (source.existsSync()) {
    await for (final entry in source.list(recursive: true)) {
      if (entry is! File || !include(entry.path)) continue;
      final relative = entry.path
          .substring(source.path.length + 1)
          .replaceAll(Platform.pathSeparator, '/');
      final bytes = await entry.readAsBytes();
      final target = File('${destination.path}/$relative');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes);
      written[relative] = {'bytes': bytes.length, 'sha256': _sha256(bytes)};
    }
  }
  final paths = written.keys.toList()..sort();
  final tree = StringBuffer();
  var totalBytes = 0;
  for (final path in paths) {
    final entry = written[path]!;
    totalBytes += entry['bytes']! as int;
    tree.writeln('$path\t${entry['sha256']}');
  }
  return _Copy(
    files: written.length,
    bytes: totalBytes,
    treeSha256: _sha256(utf8.encode(tree.toString())),
    artifactsFull: written,
  );
}

final class _Copy {
  _Copy({
    required this.files,
    required this.bytes,
    required this.treeSha256,
    required this.artifactsFull,
  });

  final int files;
  final int bytes;
  final String treeSha256;
  final Map<String, Map<String, Object?>> artifactsFull;

  Map<String, Object?> get summary => {
    'files': files,
    'bytes': bytes,
    'treeSha256': treeSha256,
  };
}

int _topLevelEntries(Directory directory) =>
    directory.existsSync() ? directory.listSync().length : 0;

int _topLevelSqlFiles(Directory directory) =>
    !directory.existsSync()
        ? 0
        : directory
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.sql'))
            .length;
