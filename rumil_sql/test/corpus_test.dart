import 'dart:io';

import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:test/test.dart';

/// Every corpus query, sorted by file name.
List<File> corpusFiles() {
  final directory = Directory('test/corpus');
  if (!directory.existsSync()) return const [];
  final files =
      directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return files;
}

void main() {
  final files = corpusFiles();

  test('the corpus has at least 30 queries', () {
    expect(Directory('test/corpus').existsSync(), isTrue);
    expect(files.length, greaterThanOrEqualTo(30));
  });

  group('corpus', () {
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      test(name, () {
        final source = file.readAsStringSync();
        final result = parseSql(source);
        expect(
          result,
          isA<Success<ParseError, SqlParsed>>(),
          reason: '$result',
        );
        final parsed = result.valueOrNull!;
        expect(GreenNodeOps.toSource(parsed.green), source);
        expect(parsed.errors, isEmpty);
        expect(
          parsed.ast != null ||
              parsed.ddl != null ||
              parsed.dml != null ||
              parsed.metadata != null,
          isTrue,
        );
        if (parsed.ddl != null ||
            parsed.dml != null ||
            parsed.metadata != null) {
          return;
        }
        final body = parsed.ast!.body;
        if (body is SqlSelect) {
          expect(body.items, isNotEmpty);
        } else {
          expect(
            body,
            anyOf(
              isA<SqlSetOperation>(),
              isA<SqlPipe>(),
              isA<SqlWith>(),
              isA<SqlTransform>(),
              isA<SqlFromStatement>(),
              isA<SqlMultiInsert>(),
              isA<SqlInlineTableQuery>(),
            ),
          );
        }
        expect(
          source.startsWith('-- Source: '),
          isTrue,
          reason: 'corpus files must carry source attribution',
        );
      });
    }
  });
}
