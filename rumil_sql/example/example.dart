import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';

void main() {
  const source =
      'SELECT col1 AS a, count(*) * 1.0 / sum(count(*)) OVER () AS ratio\n'
      'FROM wwa_data\n'
      'WHERE col1 > 0\n'
      'GROUP BY col1\n'
      'HAVING count(*) > 1\n'
      'ORDER BY a DESC\n'
      'LIMIT 10;';

  final result = parseSql(source);
  switch (result) {
    case Success<ParseError, SqlParsed>(:final value):
      print('round-trip: ${GreenNodeOps.toSource(value.green) == source}');
      print('ast: ${value.ast}');
      print('errors: ${value.errors.length}');
    case Partial<ParseError, SqlParsed>(:final value):
      // The tree is still lossless; only the AST is withheld.
      print('partial: ${GreenNodeOps.toSource(value.green) == source}');
      for (final error in value.errors) {
        print('  $error');
      }
    case Failure<ParseError, SqlParsed>(:final errors):
      print('failure: $errors');
  }

  // A recovered parse keeps the structure around the gap.
  final broken = parseSql('SELECT , a FROM t').valueOrNull!;
  print('recovered: ${broken.errors}');
  print('red offsets: ${broken.red.descendants.map((n) => n.offset).take(5)}');

  // The lexer is available on its own; keywords are contextual, so bare
  // words come back as identifiers.
  print(tokenizeSql('SELECT 1 -- note').valueOrNull);
}
