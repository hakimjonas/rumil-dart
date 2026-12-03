/// Corpus measurements for SPIKE.md.
///
/// Run from the package root: `dart run tool/measure.dart`.
library;

import 'dart:io';

import 'package:rumil/rumil.dart';
import 'package:rumil_sql/rumil_sql.dart';
import 'package:rumil_sql/src/query.dart';

/// A green-tree census.
final class GreenCensus {
  /// Number of [GreenTree] nodes.
  int trees = 0;

  /// Number of [GreenToken] leaves.
  int tokens = 0;

  /// Number of [GreenMissing] placeholders.
  int missing = 0;

  /// Number of [GreenUnexpected] regions.
  int unexpected = 0;

  /// Total nodes.
  int get total => trees + tokens + missing + unexpected;
}

GreenCensus census(GreenNode<SqlTok, SqlSyn> node) {
  final result = GreenCensus();
  final stack = <GreenNode<SqlTok, SqlSyn>>[node];
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    switch (current) {
      case GreenTree<SqlTok, SqlSyn>(:final children):
        result.trees++;
        stack.addAll(children);
      case GreenToken<SqlTok, SqlSyn>():
        result.tokens++;
      case GreenMissing<SqlTok, SqlSyn>():
        result.missing++;
      case GreenUnexpected<SqlTok, SqlSyn>(:final children):
        result.unexpected++;
        stack.addAll(children);
    }
  }
  return result;
}

/// Count AST nodes reachable from a statement.
int astNodes(Object? value, [Set<Object>? seen]) {
  if (value == null) return 0;
  if (value is String || value is int || value is bool) return 1;
  if (value is List) {
    var total = 0;
    for (final item in value) {
      total += astNodes(item, seen);
    }
    return total;
  }
  if (value is SqlName) return value.parts.length;
  if (value is SqlType) {
    return 1 +
        value.parameters.length +
        astNodes(value.collation) +
        astNodes(value.elementType) +
        astNodes(value.keyType) +
        astNodes(value.valueType) +
        astNodes(value.fields) +
        (value.anySrid || value.srid != null ? 1 : 0);
  }
  if (value is SqlStructField) {
    return 1 +
        astNodes(value.type) +
        1 +
        (value.notNull ? 1 : 0) +
        (value.comment == null ? 0 : 1);
  }
  if (value is SqlWith) {
    return 1 + astNodes(value.ctes) + astNodes(value.body);
  }
  if (value is SqlCte) {
    return 1 +
        value.columns.length +
        astNodes(value.query) +
        (value.maxRecursionLevel == null ? 0 : 1);
  }
  if (value is SqlQuery) {
    return 1 +
        astNodes(value.body) +
        astNodes(value.orderBy) +
        astNodes(value.limit) +
        astNodes(value.offset);
  }
  if (value is SqlSelect) {
    return 1 +
        astNodes(value.items) +
        astNodes(value.from) +
        astNodes(value.where) +
        astNodes(value.groupBy) +
        astNodes(value.having);
  }
  if (value is SqlSetOperation) {
    return 1 + astNodes(value.left) + astNodes(value.right);
  }
  if (value is SqlPipe) {
    return 1 + astNodes(value.input) + astNodes(value.operator);
  }
  if (value is SqlPipeSelect) {
    return 1 + astNodes(value.items) + astNodes(value.groupBy);
  }
  if (value is SqlPipeWhere) return 1 + astNodes(value.condition);
  if (value is SqlPipeExtend) return 1 + astNodes(value.items);
  if (value is SqlPipeSet) return 1 + astNodes(value.assignments);
  if (value is SqlAssignment) {
    return 1 + astNodes(value.name) + astNodes(value.expression);
  }
  if (value is SqlPipeDrop) return 1 + astNodes(value.names);
  if (value is SqlPipeAlias) return 1;
  if (value is SqlPipeJoin) {
    return 1 +
        astNodes(value.right) +
        astNodes(value.criteria) +
        astNodes(value.nearest);
  }
  if (value is SqlPipeAggregate) {
    return 1 + astNodes(value.items) + astNodes(value.groupBy);
  }
  if (value is SqlGroupingExpression) {
    return 1 + astNodes(value.expression) + (value.alias == null ? 0 : 1);
  }
  if (value is SqlGroupingSetNode) return 1 + astNodes(value.expressions);
  if (value is SqlRollup) return 1 + astNodes(value.sets);
  if (value is SqlCube) return 1 + astNodes(value.sets);
  if (value is SqlGroupingSets) {
    return 1 + astNodes(value.elements) + astNodes(value.plain);
  }
  if (value is SqlPipeOrderBy) return 1 + astNodes(value.orderBy);
  if (value is SqlPipeLimit) {
    return 1 + astNodes(value.limit) + astNodes(value.offset);
  }
  if (value is SqlPipeOffset) return 1 + astNodes(value.offset);
  if (value is SqlTableQuery) return 1 + astNodes(value.name);
  if (value is SqlInlineTableQuery) {
    return 1 + astNodes(value.rows) + astNodes(value.alias);
  }
  if (value is SqlParenthesizedQuery) return 1 + astNodes(value.query);
  if (value is SqlExpressionItem) {
    return 1 + astNodes(value.expression);
  }
  if (value is SqlMultiAlias) {
    return 1 + astNodes(value.expression) + value.names.length;
  }
  if (value is SqlStarItem) return 1 + astNodes(value.excluded);
  if (value is SqlStar) return 1 + astNodes(value.excluded);
  if (value is SqlCollate) {
    return 1 + astNodes(value.operand) + astNodes(value.collation);
  }
  if (value is SqlRowConstructor) {
    return 1 + astNodes(value.items);
  }
  if (value is SqlSubscript) {
    return 1 + astNodes(value.operand) + astNodes(value.index);
  }
  if (value is SqlDereference) {
    return 1 + astNodes(value.base);
  }
  if (value is SqlSemiStructuredExtract) {
    return 1 + astNodes(value.operand) + 1 + (value.alias == null ? 0 : 1);
  }
  if (value is SqlTable) return 1;
  if (value is SqlSubquery) return 1 + astNodes(value.query);
  if (value is SqlInlineTable) return 1 + astNodes(value.rows);
  if (value is SqlTableFunction) return 1 + astNodes(value.arguments);
  if (value is SqlSortKey) return 1 + astNodes(value.expression);
  if (value is SqlFrom) return astNodes(value.relations);
  if (value is SqlJoin) {
    return 1 +
        astNodes(value.left) +
        astNodes(value.right) +
        astNodes(value.criteria) +
        astNodes(value.nearest);
  }
  if (value is SqlJoinCriteria) return 1 + astNodes(value.on);
  if (value is SqlNearestBy) {
    return 1 + value.k + astNodes(value.ranking);
  }
  if (value is SqlAliasedRelation) return 1 + astNodes(value.relation);
  if (value is SqlLateralRelation) return 1 + astNodes(value.relation);
  if (value is SqlPivotRelation) {
    return 1 + astNodes(value.base) + astNodes(value.pivot);
  }
  if (value is SqlUnpivotRelation) {
    return 1 + astNodes(value.base) + astNodes(value.unpivot);
  }
  if (value is SqlPivot) {
    return 1 +
        astNodes(value.aggregates) +
        astNodes(value.forColumns) +
        astNodes(value.values) +
        (value.alias == null ? 0 : 1);
  }
  if (value is SqlPivotValue) {
    return 1 + astNodes(value.expression) + (value.alias == null ? 0 : 1);
  }
  if (value is SqlUnpivot) {
    return 1 +
        (value.includeNulls == null ? 0 : 1) +
        astNodes(value.valueColumns) +
        1 +
        astNodes(value.columns) +
        (value.alias == null ? 0 : 1);
  }
  if (value is SqlUnpivotColumn) {
    return 1 + astNodes(value.columns) + (value.alias == null ? 0 : 1);
  }
  if (value is SqlPipePivot) return 1 + astNodes(value.pivot);
  if (value is SqlPipeUnpivot) return 1 + astNodes(value.unpivot);
  if (value is SqlLimitAll) return 1;
  if (value is SqlLimitExpression) return 1 + astNodes(value.expression);
  if (value is SqlOffset) return 1 + astNodes(value.expression);
  if (value is SqlWindowReference) return 1;
  if (value is SqlWindowDefinition) {
    return 1 +
        astNodes(value.partitionBy) +
        astNodes(value.orderBy) +
        astNodes(value.frame);
  }
  if (value is SqlWindowFrame) {
    return 1 + astNodes(value.start) + astNodes(value.end);
  }
  if (value is SqlPreceding) return 1 + astNodes(value.value);
  if (value is SqlFollowing) return 1 + astNodes(value.value);
  if (value is SqlUnboundedPreceding ||
      value is SqlUnboundedFollowing ||
      value is SqlCurrentRow) {
    return 1;
  }
  if (value is SqlNamedWindow) return 1 + astNodes(value.spec);
  if (value is SqlWhen) {
    return 1 + astNodes(value.condition) + astNodes(value.result);
  }
  if (value is SqlUnary) return 1 + astNodes(value.operand);
  if (value is SqlBinary) {
    return 1 + astNodes(value.left) + astNodes(value.right);
  }
  if (value is SqlIsNull) return 1 + astNodes(value.operand);
  if (value is SqlBetween) {
    return 1 +
        astNodes(value.operand) +
        astNodes(value.lower) +
        astNodes(value.upper);
  }
  if (value is SqlIn) {
    return 1 + astNodes(value.operand) + astNodes(value.values);
  }
  if (value is SqlLike) {
    return 1 +
        astNodes(value.operand) +
        astNodes(value.pattern) +
        (value.escape == null ? 0 : 1);
  }
  if (value is SqlQuantifiedLike) {
    return 1 + astNodes(value.operand) + astNodes(value.values);
  }
  if (value is SqlRlike) {
    return 1 + astNodes(value.operand) + astNodes(value.pattern);
  }
  if (value is SqlIsBoolean) return 1 + astNodes(value.operand);
  if (value is SqlIsDistinctFrom) {
    return 1 + astNodes(value.operand) + astNodes(value.right);
  }
  if (value is SqlExists) return 1 + astNodes(value.query);
  if (value is SqlInSubquery) {
    return 1 + astNodes(value.operand) + astNodes(value.query);
  }
  if (value is SqlScalarSubquery) return 1 + astNodes(value.query);
  if (value is SqlCase) {
    return 1 +
        astNodes(value.caseValue) +
        astNodes(value.branches) +
        astNodes(value.otherwise);
  }
  if (value is SqlCast) {
    return 1 + astNodes(value.operand) + astNodes(value.type);
  }
  if (value is SqlExtract) return 1 + astNodes(value.source);
  if (value is SqlTrim) {
    return 1 + astNodes(value.operand) + astNodes(value.trimString);
  }
  if (value is SqlSubstring) {
    return 1 + astNodes(value.str) + astNodes(value.pos) + astNodes(value.len);
  }
  if (value is SqlOverlay) {
    return 1 +
        astNodes(value.input) +
        astNodes(value.replace) +
        astNodes(value.pos) +
        astNodes(value.len);
  }
  if (value is SqlPosition) {
    return 1 + astNodes(value.substr) + astNodes(value.str);
  }
  if (value is SqlStruct) return 1 + astNodes(value.arguments);
  if (value is SqlStructFieldArgument) {
    return 1 + astNodes(value.expression);
  }
  if (value is SqlStructStarArgument) return 1 + astNodes(value.qualifier);
  if (value is SqlFunctionCall) {
    return 1 +
        astNodes(value.arguments) +
        astNodes(value.withinGroup) +
        astNodes(value.filter) +
        (value.nulls == SqlNullsOption.none ? 0 : 1) +
        astNodes(value.window);
  }
  if (value is SqlLambda) {
    return 1 + astNodes(value.parameters) + astNodes(value.body);
  }
  if (value is SqlNamedArgument) return 1 + astNodes(value.value);
  if (value is SqlTableArgument) {
    return 1 +
        astNodes(value.name) +
        astNodes(value.query) +
        (value.alias == null ? 0 : 1) +
        astNodes(value.partitionBy) +
        astNodes(value.orderBy) +
        (value.singlePartition ? 1 : 0);
  }
  if (value is SqlBinaryLiteral) return 1 + value.bytes.length;
  return 1;
}

void main() {
  final files =
      Directory('test/corpus')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final sources = [for (final f in files) f.readAsStringSync()];

  // Warm up the JIT with the whole corpus.
  for (var i = 0; i < 50; i++) {
    for (final source in sources) {
      parseSql(source);
    }
  }

  const reps = 200;
  final parseStopwatch = Stopwatch()..start();
  for (var i = 0; i < reps; i++) {
    for (final source in sources) {
      parseSql(source);
    }
  }
  parseStopwatch.stop();

  final grammar = SqlGrammar(SqlDialect.spark);
  for (var i = 0; i < 50; i++) {
    for (final source in sources) {
      grammar.document.run(source);
    }
  }
  final greenStopwatch = Stopwatch()..start();
  for (var i = 0; i < reps; i++) {
    for (final source in sources) {
      grammar.document.run(source);
    }
  }
  greenStopwatch.stop();

  // Per-file timing for one pass, after warm-up.
  final perFile = <String, int>{};
  for (var i = 0; i < sources.length; i++) {
    final stopwatch = Stopwatch()..start();
    for (var r = 0; r < 50; r++) {
      parseSql(sources[i]);
    }
    stopwatch.stop();
    perFile[files[i].path.split('/').last] = stopwatch.elapsedMicroseconds;
  }
  final sorted =
      perFile.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
  stdout.writeln(
    'per query (50 runs each): fastest ${sorted.first.key} '
    '${(sorted.first.value / 50).toStringAsFixed(1)}us, slowest '
    '${sorted.last.key} ${(sorted.last.value / 50).toStringAsFixed(1)}us',
  );

  final totalParses = reps * sources.length;
  final perQueryUs = parseStopwatch.elapsedMicroseconds / totalParses;
  final perGreenUs = greenStopwatch.elapsedMicroseconds / totalParses;
  stdout.writeln('corpus files: ${sources.length}');
  stdout.writeln('parses: $totalParses (${reps}x)');
  stdout.writeln(
    'parse+lower: total ${parseStopwatch.elapsedMicroseconds}us, '
    'per query ${perQueryUs.toStringAsFixed(1)}us',
  );
  stdout.writeln(
    'green only:  total ${greenStopwatch.elapsedMicroseconds}us, '
    'per query ${perGreenUs.toStringAsFixed(1)}us',
  );
  stdout.writeln(
    'lowering share: '
    '${((perQueryUs - perGreenUs) / perQueryUs * 100).toStringAsFixed(1)}%',
  );

  final single = Stopwatch()..start();
  parseSql(sources.first);
  single.stop();
  stdout.writeln(
    'first parse of ${files.first.path}: ${single.elapsedMicroseconds}us',
  );

  // Node census over the corpus.
  var trees = 0;
  var tokens = 0;
  var missing = 0;
  var unexpected = 0;
  var sourceChars = 0;
  var astTotal = 0;
  var lexemeTotal = 0;
  for (final source in sources) {
    final parsed = parseSql(source).valueOrNull!;
    final c = census(parsed.green);
    trees += c.trees;
    tokens += c.tokens;
    missing += c.missing;
    unexpected += c.unexpected;
    sourceChars += source.length;
    astTotal += astNodes(parsed.ast);
    lexemeTotal += _lexemeCount(parsed.green);
  }
  stdout.writeln(
    'green: $trees trees, $tokens tokens, $missing missing, $unexpected '
    'unexpected (${trees + tokens + missing + unexpected} nodes over '
    '$sourceChars chars)',
  );
  stdout.writeln('ast: $astTotal nodes');
  stdout.writeln('lexemes: $lexemeTotal');

  const representative =
      'SELECT col1 AS a, count(*) * 1.0 / sum(count(*)) OVER () AS ratio '
      'FROM wwa_data GROUP BY col1 ORDER BY a DESC';
  final parsed = parseSql(representative).valueOrNull!;
  final c = census(parsed.green);
  stdout.writeln('representative: $representative');
  stdout.writeln(
    '  chars ${representative.length}, green ${c.total} '
    '(${c.trees} trees, ${c.tokens} tokens), ast ${astNodes(parsed.ast)}',
  );
  final lexemes = _lexemeCount(parsed.green);
  stdout.writeln('  lexemes $lexemes');
}

int _lexemeCount(GreenNode<SqlTok, SqlSyn> node) {
  var count = 0;
  final stack = <GreenNode<SqlTok, SqlSyn>>[node];
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    if (current is GreenTree<SqlTok, SqlSyn> && current.kind == SqlSyn.token) {
      count++;
      continue;
    }
    if (current is GreenTree<SqlTok, SqlSyn>) stack.addAll(current.children);
  }
  return count;
}
