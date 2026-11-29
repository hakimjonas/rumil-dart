/// Fetch the pinned Apache Spark reference used by the conformance harness.
///
/// Uses a blobless shallow clone of [sparkTag] with a sparse checkout, so the
/// download is limited to the two grammar files and the SQL test inputs. The
/// clone lives in `.reference/spark` (gitignored); the harness reads
/// `.reference/grammar/` and `.reference/inputs/`.
///
/// Writes `.reference/manifest.json` with the tag's commit SHA, a SHA-256 per
/// grammar file, and a digest of the input tree.
///
/// Run from the package root: `dart run tool/fetch_reference.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// The pinned Spark release tag.
const String sparkTag = 'v4.2.1';

/// The commit that [sparkTag] points at, resolved with
/// `git ls-remote https://github.com/apache/spark.git refs/tags/v4.2.1`.
const String sparkCommit = '617618396087429b5627a86ce933bb0f5d6645cb';

const String _grammarPath =
    'sql/api/src/main/antlr4/org/apache/spark/sql/catalyst/parser';
const String _inputsPath = 'sql/core/src/test/resources/sql-tests/inputs';
const List<String> _grammars = ['SqlBaseLexer.g4', 'SqlBaseParser.g4'];

Future<void> main() async {
  final reference = Directory('.reference');
  final clone = Directory('${reference.path}/spark');
  final grammars = Directory('${reference.path}/grammar');
  final inputs = Directory('${reference.path}/inputs');

  if (clone.existsSync()) await clone.delete(recursive: true);
  if (grammars.existsSync()) await grammars.delete(recursive: true);
  if (inputs.existsSync()) await inputs.delete(recursive: true);
  await grammars.create(recursive: true);
  await inputs.create(recursive: true);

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
    await File('${grammars.path}/$name').writeAsBytes(bytes);
    grammarHashes[name] = {
      'path': '$_grammarPath/$name',
      'bytes': bytes.length,
      'sha256': _sha256(bytes),
    };
    stdout.writeln('$name ${bytes.length} bytes ${_sha256(bytes)}');
  }

  final sourceInputs = Directory('${clone.path}/$_inputsPath');
  final topLevelEntries = sourceInputs.listSync().length;
  final topLevelSqlFiles =
      sourceInputs
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .length;
  final written = <String, Map<String, Object?>>{};
  await for (final entry in sourceInputs.list(recursive: true)) {
    if (entry is! File || !entry.path.endsWith('.sql')) continue;
    final relative = entry.path.substring(sourceInputs.path.length + 1);
    final bytes = await entry.readAsBytes();
    final destination = File('${inputs.path}/$relative');
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes(bytes);
    written[relative] = {'bytes': bytes.length, 'sha256': _sha256(bytes)};
  }
  final paths = written.keys.toList()..sort();
  final tree = StringBuffer();
  var totalBytes = 0;
  for (final path in paths) {
    final entry = written[path]!;
    totalBytes += entry['bytes']! as int;
    tree.writeln('$path\t${entry['sha256']}');
  }
  final treeDigest = _sha256(utf8.encode(tree.toString()));

  final manifest = <String, Object?>{
    'repository': 'apache/spark',
    'tag': sparkTag,
    'commit': sparkCommit,
    'grammar': grammarHashes,
    'inputs': {
      'path': _inputsPath,
      'topLevelEntries': topLevelEntries,
      'topLevelSqlFiles': topLevelSqlFiles,
      'files': written.length,
      'bytes': totalBytes,
      'treeSha256': treeDigest,
    },
  };
  await File(
    '${reference.path}/manifest.json',
  ).writeAsString('${const JsonEncoder.withIndent('  ').convert(manifest)}\n');
  stdout.writeln(
    'inputs: $topLevelEntries top-level entries ($topLevelSqlFiles .sql), '
    '${written.length} files, $totalBytes bytes, tree $treeDigest',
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
