/// Lowering from the green tree to the typed AST.
///
/// The green tree is the source of truth: this file walks it and builds
/// [SqlQuery]. It contains no grammar of its own, so a node that does not
/// have the shape the parser produces lowers to null instead of being
/// reinterpreted.
///
/// Lowering is only meaningful on a `Success` tree. Callers pass one; a tree
/// with recovery markers can still be walked, but a missing child lowers to
/// null and the enclosing node is dropped.
library;

import 'package:rumil/rumil.dart';

import 'ast.dart';
import 'lexer.dart';
import 'tokens.dart';
import 'validation.dart';

/// The syntax kinds that lower to a [SqlExpression].
const Set<SqlSyn> expressionKinds = {
  SqlSyn.numberLiteral,
  SqlSyn.stringLiteral,
  SqlSyn.nullLiteral,
  SqlSyn.booleanLiteral,
  SqlSyn.parameterMarker,
  SqlSyn.namedParameterMarker,
  SqlSyn.typedLiteral,
  SqlSyn.intervalLiteral,
  SqlSyn.qualifiedName,
  SqlSyn.starExpr,
  SqlSyn.parenExpr,
  SqlSyn.rowConstructor,
  SqlSyn.unaryExpr,
  SqlSyn.binaryExpr,
  SqlSyn.isNullExpr,
  SqlSyn.betweenExpr,
  SqlSyn.inExpr,
  SqlSyn.likeExpr,
  SqlSyn.quantifiedLikeExpr,
  SqlSyn.rlikeExpr,
  SqlSyn.isBooleanExpr,
  SqlSyn.isDistinctExpr,
  SqlSyn.existsExpr,
  SqlSyn.inSubquery,
  SqlSyn.scalarSubquery,
  SqlSyn.caseExpr,
  SqlSyn.castExpr,
  SqlSyn.extractExpr,
  SqlSyn.trimExpr,
  SqlSyn.substringExpr,
  SqlSyn.overlayExpr,
  SqlSyn.positionExpr,
  SqlSyn.structExpr,
  SqlSyn.tableArgument,
  SqlSyn.collateExpr,
  SqlSyn.subscript,
  SqlSyn.dereference,
  SqlSyn.semiStructuredExtract,
  SqlSyn.lambda,
  SqlSyn.functionCall,
  SqlSyn.identifierLiteCall,
};

/// The syntax-node kind of [green], or null for leaves.
SqlSyn? syntaxKindOf(SqlGreen green) =>
    green is GreenTree<SqlTok, SqlSyn> ? green.kind : null;

/// The children of [green], or an empty list for leaves.
List<SqlGreen> childrenOf(SqlGreen green) =>
    green is GreenTree<SqlTok, SqlSyn> ? green.children : const [];

/// The first child of [nodes] whose syntax kind is [kind], or null.
SqlGreen? firstOfKind(List<SqlGreen> nodes, SqlSyn kind) {
  for (final node in nodes) {
    if (syntaxKindOf(node) == kind) return node;
  }
  return null;
}

/// Whether [nodes] contains a lexeme whose significant token is [word].
bool hasKeyword(List<SqlGreen> nodes, String word) {
  for (final node in nodes) {
    if (isKeyword(node, word)) return true;
  }
  return false;
}

/// The text of the first token of [kind] in [nodes], or null.
String? firstTextOfKind(List<SqlGreen> nodes, SqlTok kind) {
  for (final node in nodes) {
    final token = significantToken(node);
    if (token != null && token.kind == kind) return token.text;
  }
  return null;
}

/// Lower one document to a query, or null if the tree does not contain a
/// well-formed query.
///
/// The multi-insert is a query body: the splitter classes it with the WITH
/// statements, and its FROM clause and branches are query-level parts.
SqlQuery? lowerDocument(SqlGreen document, SqlDialect dialect) {
  final multiInsert = firstOfKind(childrenOf(document), SqlSyn.multiInsert);
  if (multiInsert != null) {
    final body = _lowerMultiInsert(multiInsert, dialect);
    return body == null ? null : SqlQuery(body: body, dialect: dialect);
  }
  final query = firstOfKind(childrenOf(document), SqlSyn.query);
  return query == null ? null : lowerQuery(query, dialect);
}

/// Lower a DDL statement from [document], or null when it is a query.
SqlDdl? lowerDdlDocument(SqlGreen document, SqlDialect dialect) {
  final ddl = firstOfKind(childrenOf(document), SqlSyn.ddl);
  return ddl == null ? null : _lowerDdlNode(ddl, dialect);
}

SqlDdl? _lowerDdlNode(SqlGreen ddl, SqlDialect dialect) {
  for (final child in childrenOf(ddl)) {
    final kind = syntaxKindOf(child);
    if (kind == SqlSyn.createTable ||
        kind == SqlSyn.createIndex ||
        kind == SqlSyn.createTableLike ||
        kind == SqlSyn.createView ||
        kind == SqlSyn.createTempView ||
        kind == SqlSyn.createSchema ||
        kind == SqlSyn.drop ||
        kind == SqlSyn.createFunction ||
        kind == SqlSyn.alterTable ||
        kind == SqlSyn.alterView ||
        kind == SqlSyn.alterSchema) {
      return lowerDdl(child, dialect);
    }
  }
  return null;
}

/// Lower a DML statement from [document], or null when it is not DML.
SqlDml? lowerDmlDocument(SqlGreen document, SqlDialect dialect) {
  for (final child in childrenOf(document)) {
    final statement = _lowerDmlStatement(child, dialect);
    if (statement != null) return statement;
  }
  return null;
}

SqlDml? _lowerDmlStatement(SqlGreen node, SqlDialect dialect) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.dml:
      return _lowerInsert(node, dialect);
    case SqlSyn.insertDirectory:
      return _lowerInsertDirectory(node, dialect);
    case SqlSyn.deleteFromTable:
      return _lowerDelete(node, dialect);
    case SqlSyn.updateTable:
      return _lowerUpdate(node, dialect);
    case SqlSyn.mergeIntoTable:
      return _lowerMerge(node, dialect);
    default:
      return null;
  }
}

/// Lower a metadata statement from [document], or null when it is not one.
///
/// The metadata bucket holds the `DESCRIBE`/`SHOW` family, the `SET` family,
/// `DECLARE`, `USE`, and `EXPLAIN`.
SqlMetadata? lowerMetadataDocument(SqlGreen document, SqlDialect dialect) {
  final metadata = firstOfKind(childrenOf(document), SqlSyn.metadata);
  if (metadata != null) {
    final lowered = _lowerMetadataWrapper(metadata, dialect);
    if (lowered != null) return lowered;
  }
  final set = firstOfKind(childrenOf(document), SqlSyn.setStatement);
  if (set != null) return _lowerSet(set, dialect);
  final declare = firstOfKind(childrenOf(document), SqlSyn.declare);
  if (declare != null) return _lowerDeclare(declare, dialect);
  final use = firstOfKind(childrenOf(document), SqlSyn.use);
  if (use != null) return _lowerUse(use, dialect);
  final explain = firstOfKind(childrenOf(document), SqlSyn.explain);
  if (explain != null) return _lowerExplain(explain, dialect);
  final truncate = firstOfKind(childrenOf(document), SqlSyn.truncate);
  if (truncate != null) return _lowerTruncate(truncate, dialect);
  final reset = firstOfKind(childrenOf(document), SqlSyn.reset);
  if (reset != null) return _lowerReset(reset);
  final refresh = firstOfKind(childrenOf(document), SqlSyn.refresh);
  if (refresh != null) return _lowerRefresh(refresh, dialect);
  final cache = firstOfKind(childrenOf(document), SqlSyn.cacheTable);
  if (cache != null) return _lowerCache(cache, dialect);
  final uncache = firstOfKind(childrenOf(document), SqlSyn.uncacheTable);
  if (uncache != null) return _lowerUncache(uncache, dialect);
  final clearCache = firstOfKind(childrenOf(document), SqlSyn.clearCache);
  if (clearCache != null) return _lowerClearCache(clearCache);
  final repair = firstOfKind(childrenOf(document), SqlSyn.repair);
  if (repair != null) return _lowerRepair(repair, dialect);
  final executeImmediate = firstOfKind(
    childrenOf(document),
    SqlSyn.executeImmediate,
  );
  if (executeImmediate != null) {
    return _lowerExecuteImmediate(executeImmediate, dialect);
  }
  final analyze = firstOfKind(childrenOf(document), SqlSyn.analyze);
  if (analyze != null) return _lowerAnalyze(analyze, dialect);
  final comment = firstOfKind(childrenOf(document), SqlSyn.comment);
  if (comment != null) return _lowerComment(comment, dialect);
  return null;
}

SqlMetadata? _lowerMetadataWrapper(SqlGreen metadata, SqlDialect dialect) {
  for (final child in childrenOf(metadata)) {
    switch (syntaxKindOf(child)) {
      case SqlSyn.describeRelation:
      case SqlSyn.describeQuery:
      case SqlSyn.describeFunction:
        return _lowerDescribe(child, dialect);
      case SqlSyn.describeNamespace:
        return _lowerDescribeNamespace(child, dialect);
      case SqlSyn.showTables:
      case SqlSyn.showColumns:
      case SqlSyn.showCreateTable:
      case SqlSyn.showViews:
      case SqlSyn.showTableExtended:
      case SqlSyn.showTblProperties:
        return _lowerShow(child, dialect);
      case SqlSyn.showCurrentNamespace:
        return _lowerShowCurrentNamespace(child);
      case SqlSyn.showNamespaces:
        return _lowerShow(child, dialect);
      case SqlSyn.extraStatement:
        return _lowerExtraStatement(child);
      case SqlSyn.showPartitions:
        return _lowerShowPartitions(child, dialect);
      default:
        continue;
    }
  }
  return null;
}

/// Lower one wrapped statement of an `EXPLAIN`, or null when the kind is not
/// a statement node.
SqlParsedStatement? _lowerStatementNode(SqlGreen node, SqlDialect dialect) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.ddl:
      return _lowerDdlNode(node, dialect);
    case SqlSyn.dml:
      return _lowerInsert(node, dialect);
    case SqlSyn.insertDirectory:
      return _lowerInsertDirectory(node, dialect);
    case SqlSyn.multiInsert:
      final body = _lowerMultiInsert(node, dialect);
      return body == null ? null : SqlQuery(body: body, dialect: dialect);
    case SqlSyn.deleteFromTable:
    case SqlSyn.updateTable:
    case SqlSyn.mergeIntoTable:
      return _lowerDmlStatement(node, dialect);
    case SqlSyn.query:
      return lowerQuery(node, dialect);
    case SqlSyn.metadata:
      return _lowerMetadataWrapper(node, dialect);
    case SqlSyn.setStatement:
      return _lowerSet(node, dialect);
    case SqlSyn.declare:
      return _lowerDeclare(node, dialect);
    case SqlSyn.use:
      return _lowerUse(node, dialect);
    case SqlSyn.explain:
      return _lowerExplain(node, dialect);
    case SqlSyn.truncate:
      return _lowerTruncate(node, dialect);
    case SqlSyn.reset:
      return _lowerReset(node);
    case SqlSyn.refresh:
      return _lowerRefresh(node, dialect);
    case SqlSyn.cacheTable:
      return _lowerCache(node, dialect);
    case SqlSyn.uncacheTable:
      return _lowerUncache(node, dialect);
    case SqlSyn.clearCache:
      return _lowerClearCache(node);
    case SqlSyn.repair:
      return _lowerRepair(node, dialect);
    case SqlSyn.executeImmediate:
      return _lowerExecuteImmediate(node, dialect);
    case SqlSyn.analyze:
      return _lowerAnalyze(node, dialect);
    case SqlSyn.comment:
      return _lowerComment(node, dialect);
    default:
      return null;
  }
}

SqlExplain? _lowerExplain(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final mode =
      hasKeyword(children, 'logical')
          ? SqlExplainMode.logical
          : hasKeyword(children, 'formatted')
          ? SqlExplainMode.formatted
          : hasKeyword(children, 'extended')
          ? SqlExplainMode.extended
          : hasKeyword(children, 'codegen')
          ? SqlExplainMode.codegen
          : hasKeyword(children, 'cost')
          ? SqlExplainMode.cost
          : SqlExplainMode.simple;
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == null || kind == SqlSyn.token) continue;
    final statement = _lowerStatementNode(child, dialect);
    if (statement != null) return SqlExplain(mode, statement);
  }
  return null;
}

SqlUse? _lowerUse(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final kind =
      hasKeyword(children, 'schema')
          ? SqlUseKind.schema
          : hasKeyword(children, 'database')
          ? SqlUseKind.database
          : hasKeyword(children, 'namespace')
          ? SqlUseKind.namespace
          : SqlUseKind.none;
  return SqlUse(kind, name);
}

SqlTruncate? _lowerTruncate(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
  final partition =
      partitionNode == null
          ? null
          : _lowerPartitionSpec(partitionNode, dialect);
  if (partitionNode != null && partition == null) return null;
  return SqlTruncate(name, partition: partition);
}

SqlReset? _lowerReset(SqlGreen node) {
  final body = firstOfKind(childrenOf(node), SqlSyn.resetBody);
  if (body == null) {
    final raw = firstTextOfKind(childrenOf(node), SqlTok.string);
    return raw == null ? null : SqlReset(key: decodeStringLiteral(raw));
  }
  final raw = firstTextOfKind(childrenOf(body), SqlTok.raw) ?? '';
  final text = raw.trim().replaceAll(RegExp(r';+$'), '');
  return SqlReset(key: text.isEmpty ? null : text);
}

SqlRefresh? _lowerRefresh(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'table')) {
    final name = _lowerAlterObjectName(children, dialect);
    return name == null ? null : SqlRefresh(SqlRefreshKind.table, name: name);
  }
  if (hasKeyword(children, 'function')) {
    final name = _lowerAlterObjectName(children, dialect);
    return name == null
        ? null
        : SqlRefresh(SqlRefreshKind.function, name: name);
  }
  final body = firstOfKind(children, SqlSyn.refreshResource);
  if (body == null) return null;
  final raw = firstTextOfKind(childrenOf(body), SqlTok.raw);
  if (raw == null) return null;
  return SqlRefresh(SqlRefreshKind.resource, resource: raw.trim());
}

SqlCache? _lowerCache(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final optionsNode = firstOfKind(children, SqlSyn.optionsClause);
  final listNode =
      optionsNode == null
          ? null
          : firstOfKind(childrenOf(optionsNode), SqlSyn.propertyList);
  final options =
      listNode == null
          ? const <SqlSerdeProperty>[]
          : _lowerProperties(listNode);
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (queryNode != null && query == null) return null;
  return SqlCache(name, options: options, query: query);
}

SqlUncache? _lowerUncache(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  return SqlUncache(name, ifExists: hasKeyword(children, 'if'));
}

SqlClearCache? _lowerClearCache(SqlGreen _) => const SqlClearCache();

SqlRepair? _lowerRepair(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final action =
      hasKeyword(children, 'add')
          ? SqlRepairAction.add
          : hasKeyword(children, 'drop')
          ? SqlRepairAction.drop
          : hasKeyword(children, 'sync')
          ? SqlRepairAction.sync
          : null;
  return SqlRepair(name, msck: hasKeyword(children, 'msck'), action: action);
}

SqlExecuteImmediate? _lowerExecuteImmediate(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final query = _lowerFirstExpression(children, dialect);
  if (query == null) return null;
  final into = <SqlName>[];
  final intoNode = firstOfKind(children, SqlSyn.executeImmediateInto);
  if (intoNode != null) {
    for (final child in childrenOf(intoNode)) {
      if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
      final name = _lowerName(child);
      if (name == null) return null;
      into.add(name);
    }
  }
  final arguments = <SqlExecuteImmediateArgument>[];
  final usingNode = firstOfKind(children, SqlSyn.executeImmediateUsing);
  if (usingNode != null) {
    final usingArguments = firstOfKind(
      childrenOf(usingNode),
      SqlSyn.executeImmediateArguments,
    );
    if (usingArguments == null) return null;
    for (final child in childrenOf(usingArguments)) {
      if (syntaxKindOf(child) != SqlSyn.namedExpression) continue;
      final namedChildren = childrenOf(child);
      final expression = _lowerFirstExpression(namedChildren, dialect);
      if (expression == null) return null;
      arguments.add(
        SqlExecuteImmediateArgument(
          expression,
          alias: _lowerAliasNode(namedChildren),
        ),
      );
    }
  }
  return SqlExecuteImmediate(query, into: into, arguments: arguments);
}

SqlAnalyze? _lowerAnalyze(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
  final partition =
      partitionNode == null
          ? null
          : _lowerPartitionSpec(partitionNode, dialect);
  if (partitionNode != null && partition == null) return null;
  final scopeNode = firstOfKind(children, SqlSyn.analyzeScope);
  if (scopeNode == null) {
    return SqlAnalyze(name, partition: partition);
  }
  final scopeChildren = childrenOf(scopeNode);
  if (hasKeyword(scopeChildren, 'all')) {
    return SqlAnalyze(
      name,
      partition: partition,
      scope: SqlAnalyzeScope.allColumns,
    );
  }
  if (hasKeyword(scopeChildren, 'columns')) {
    final columns = <String>[];
    for (final child in scopeChildren) {
      if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
      final column = _lowerIdentifierName(child);
      if (column == null) return null;
      columns.add(column);
    }
    if (columns.isEmpty) return null;
    return SqlAnalyze(
      name,
      partition: partition,
      scope: SqlAnalyzeScope.columns,
      columns: columns,
    );
  }
  return SqlAnalyze(name, partition: partition, noscan: true);
}

SqlComment? _lowerComment(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final kind =
      hasKeyword(children, 'table')
          ? SqlCommentKind.table
          : hasKeyword(children, 'schema')
          ? SqlCommentKind.schema
          : hasKeyword(children, 'database')
          ? SqlCommentKind.database
          : SqlCommentKind.namespace;
  final valueNode = firstOfKind(children, SqlSyn.commentValue);
  if (valueNode == null) return null;
  final valueChildren = childrenOf(valueNode);
  final literalNode = firstOfKind(valueChildren, SqlSyn.stringLiteral);
  if (literalNode != null) {
    final lowered = _lowerStringLiteral(childrenOf(literalNode));
    if (lowered is SqlString) {
      return SqlComment(kind, name, comment: lowered.value);
    }
    if (lowered is SqlStringLit) {
      final buffer = StringBuffer();
      for (final part in lowered.parts) {
        if (part is! SqlString) return null;
        buffer.write(part.value);
      }
      return SqlComment(kind, name, comment: buffer.toString());
    }
    return null;
  }
  for (final child in valueChildren) {
    if (isKeyword(child, 'null')) {
      return SqlComment(kind, name);
    }
    final token = significantToken(child);
    if (token != null && token.kind == SqlTok.string) {
      return SqlComment(kind, name, comment: decodeStringLiteral(token.text));
    }
  }
  return null;
}

SqlDeclare? _lowerDeclare(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final names = <SqlName>[];
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind != SqlSyn.qualifiedName && kind != SqlSyn.identifierLiteName) {
      continue;
    }
    final name = _lowerAlterObjectName(<SqlGreen>[child], dialect);
    if (name == null) return null;
    names.add(name);
  }
  if (names.isEmpty) return null;
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  final type = typeNode == null ? null : _lowerType(typeNode);
  if (typeNode != null && type == null) return null;
  final defaultNode = firstOfKind(children, SqlSyn.declareDefault);
  SqlExpression? initializer;
  if (defaultNode != null) {
    final defaultChildren = childrenOf(defaultNode);
    if (defaultChildren.isEmpty) return null;
    initializer = lowerExpression(defaultChildren.last, dialect);
    if (initializer == null) return null;
  }
  return SqlDeclare(
    orReplace: hasKeyword(children, 'or') && hasKeyword(children, 'replace'),
    variable: hasKeyword(children, 'variable') || hasKeyword(children, 'var'),
    names: names,
    type: type,
    initializer: initializer,
  );
}

SqlSet? _lowerSet(SqlGreen node, SqlDialect dialect) {
  for (final child in childrenOf(node)) {
    switch (syntaxKindOf(child)) {
      case SqlSyn.setConfig:
        return _lowerSetConfig(child);
      case SqlSyn.setVariable:
        return _lowerSetVariable(child, dialect);
      case SqlSyn.setPath:
        return _lowerSetPath(child, dialect);
      case SqlSyn.setTimeZone:
        return _lowerSetTimeZone(child, dialect);
      default:
        continue;
    }
  }
  return null;
}

SqlSet? _lowerSetConfig(SqlGreen node) {
  final body = firstOfKind(childrenOf(node), SqlSyn.setConfigBody);
  if (body == null) return null;
  final raw = firstTextOfKind(childrenOf(body), SqlTok.raw);
  if (raw == null) {
    final keyRaw = firstTextOfKind(childrenOf(body), SqlTok.string);
    if (keyRaw == null) return null;
    final valueRaw = firstTextOfKind(childrenOf(body), SqlTok.identifier);
    return SqlSet(
      kind: SqlSetKind.config,
      key: decodeStringLiteral(keyRaw),
      value: valueRaw == null ? null : decodeIdentifier(valueRaw),
    );
  }
  final text = raw.trim().replaceAll(RegExp(r';+$'), '');
  if (text.isEmpty) return const SqlSet(kind: SqlSetKind.config, all: true);
  if (text == '-v') {
    return const SqlSet(kind: SqlSetKind.config, verbose: true);
  }
  final equals = text.indexOf('=');
  if (equals < 0) {
    return SqlSet(kind: SqlSetKind.config, key: text);
  }
  return SqlSet(
    kind: SqlSetKind.config,
    key: text.substring(0, equals).trim(),
    value: text.substring(equals + 1).trim(),
  );
}

SqlSet? _lowerSetVariable(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final listNode = firstOfKind(children, SqlSyn.setAssignmentList);
  if (listNode != null) {
    final assignments = <SqlSetAssignment>[];
    for (final child in childrenOf(listNode)) {
      if (syntaxKindOf(child) != SqlSyn.setAssignment) continue;
      final assignmentChildren = childrenOf(child);
      final name = _lowerAlterObjectName(assignmentChildren, dialect);
      final valueNode =
          assignmentChildren.isEmpty ? null : assignmentChildren.last;
      final value =
          valueNode == null ? null : lowerExpression(valueNode, dialect);
      if (name == null || value == null) return null;
      assignments.add(SqlSetAssignment(name, value));
    }
    if (assignments.isEmpty) return null;
    return SqlSet(kind: SqlSetKind.variable, assignments: assignments);
  }
  final targetsNode = firstOfKind(children, SqlSyn.setVariableTargets);
  final queryNode = firstOfKind(children, SqlSyn.query);
  if (targetsNode == null || queryNode == null) return null;
  final targets = <SqlName>[];
  for (final child in childrenOf(targetsNode)) {
    final kind = syntaxKindOf(child);
    if (kind != SqlSyn.qualifiedName &&
        kind != SqlSyn.identifierLiteName &&
        kind != SqlSyn.identifierName) {
      continue;
    }
    SqlName? name;
    if (kind == SqlSyn.identifierName) {
      final part = _lowerIdentifierName(child);
      name = part == null ? null : SqlName([part]);
    } else {
      name = _lowerAlterObjectName(<SqlGreen>[child], dialect);
    }
    if (name == null) return null;
    targets.add(name);
  }
  final query = lowerQuery(queryNode, dialect);
  if (query == null) return null;
  return SqlSet(kind: SqlSetKind.variable, targets: targets, query: query);
}

SqlSet? _lowerSetPath(SqlGreen node, SqlDialect dialect) {
  final elements = <SqlSetPathElement>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) != SqlSyn.setPathElement) continue;
    final innerChildren = childrenOf(child);
    if (innerChildren.isEmpty) return null;
    final inner = innerChildren.first;
    final special = _pathSpecialOf(inner);
    if (special != null) {
      elements.add(SqlSetPathElement.special(special));
      continue;
    }
    final schema = _lowerAlterObjectName(innerChildren, dialect);
    if (schema == null) return null;
    elements.add(SqlSetPathElement.schema(schema));
  }
  if (elements.isEmpty) return null;
  return SqlSet(kind: SqlSetKind.path, path: elements);
}

String? _pathSpecialOf(SqlGreen green) {
  for (final word in const [
    'default_path',
    'system_path',
    'path',
    'current_database',
    'current_schema',
  ]) {
    if (isKeyword(green, word)) return word.toUpperCase();
  }
  return null;
}

SqlSet? _lowerSetTimeZone(SqlGreen node, SqlDialect dialect) {
  for (final child in childrenOf(node)) {
    if (isKeyword(child, 'local')) {
      return const SqlSet(kind: SqlSetKind.timeZone, timeZone: 'LOCAL');
    }
    switch (syntaxKindOf(child)) {
      case SqlSyn.intervalLiteral:
        return SqlSet(
          kind: SqlSetKind.timeZone,
          timeZone: GreenNodeOps.toSource(child).trim(),
          timeZoneIsInterval: true,
        );
      case SqlSyn.stringLiteral:
        final lowered = _lowerStringLiteral(childrenOf(child));
        if (lowered is! SqlString) return null;
        return SqlSet(kind: SqlSetKind.timeZone, timeZone: lowered.value);
      default:
        continue;
    }
  }
  return null;
}

SqlDescribeCommand _describeCommandOf(List<SqlGreen> children) =>
    hasKeyword(children, 'desc')
        ? SqlDescribeCommand.desc
        : SqlDescribeCommand.describe;

SqlDescribe? _lowerDescribe(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final command = _describeCommandOf(children);
  switch (syntaxKindOf(node)) {
    case SqlSyn.describeRelation:
      final name = _lowerAlterObjectName(children, dialect);
      if (name == null) return null;
      final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
      final partition =
          partitionNode == null
              ? null
              : _lowerPartitionSpec(partitionNode, dialect);
      if (partitionNode != null && partition == null) return null;
      final columnNode = firstOfKind(children, SqlSyn.describeColName);
      final column = columnNode == null ? null : _lowerName(columnNode);
      if (columnNode != null && column == null) return null;
      return SqlDescribe(
        command: command,
        kind: SqlDescribeKind.relation,
        table: hasKeyword(children, 'table'),
        extended: hasKeyword(children, 'extended'),
        formatted: hasKeyword(children, 'formatted'),
        name: name,
        partition: partition,
        column: column,
        asJson: firstOfKind(children, SqlSyn.describeAsJson) != null,
      );
    case SqlSyn.describeQuery:
      final queryNode = firstOfKind(children, SqlSyn.query);
      final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
      if (query == null) return null;
      return SqlDescribe(
        command: command,
        kind: SqlDescribeKind.query,
        query: query,
      );
    case SqlSyn.describeFunction:
      final nameNode = firstOfKind(children, SqlSyn.describeFunctionName);
      if (nameNode == null) return null;
      SqlName? name;
      String? functionName;
      for (final child in childrenOf(nameNode)) {
        final kind = syntaxKindOf(child);
        if (kind == SqlSyn.qualifiedName) {
          name = _lowerName(child);
        } else if (kind == SqlSyn.identifierLiteName) {
          name = _lowerIdentifierLiteNameNode(child, dialect);
        } else {
          final raw = significantText(child);
          if (raw != null) {
            functionName =
                child is GreenTree<SqlTok, SqlSyn> &&
                        significantToken(child)?.kind == SqlTok.string
                    ? decodeStringLiteral(raw)
                    : canonicalOperator(raw);
          }
        }
      }
      if (name == null && functionName == null) return null;
      return SqlDescribe(
        command: command,
        kind: SqlDescribeKind.function,
        extended: hasKeyword(children, 'extended'),
        name: name,
        functionName: functionName,
      );
    default:
      return null;
  }
}

SqlExtraStatement? _lowerExtraStatement(SqlGreen node) {
  final words = <String>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) == SqlSyn.extraStatement) {
      final nested = _lowerExtraStatement(child);
      if (nested != null) return nested;
    }
    final token = significantToken(child);
    if (token == null || token.kind != SqlTok.keyword) break;
    words.add(token.text.toUpperCase());
  }
  if (words.isEmpty) return null;
  return SqlExtraStatement(words.join(' '));
}

SqlShow? _lowerShow(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final kind = switch (syntaxKindOf(node)) {
    SqlSyn.showTables => SqlShowKind.tables,
    SqlSyn.showColumns => SqlShowKind.columns,
    SqlSyn.showCreateTable => SqlShowKind.createTable,
    SqlSyn.showViews => SqlShowKind.views,
    SqlSyn.showTableExtended => SqlShowKind.tableExtended,
    SqlSyn.showTblProperties => SqlShowKind.tblProperties,
    SqlSyn.showNamespaces => _lowerShowNamespacesKind(children),
    _ => null,
  };
  if (kind == null) return null;
  final nameNode = firstOfKind(children, SqlSyn.showName);
  final name =
      nameNode == null
          ? null
          : _lowerAlterObjectName(childrenOf(nameNode), dialect);
  final namespaceNode = firstOfKind(children, SqlSyn.showNamespace);
  final namespace =
      namespaceNode == null
          ? null
          : _lowerAlterObjectName(childrenOf(namespaceNode), dialect);
  final patternNode = firstOfKind(children, SqlSyn.showPattern);
  final patternRaw =
      patternNode == null
          ? null
          : firstTextOfKind(childrenOf(patternNode), SqlTok.string);
  final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
  final partition =
      partitionNode == null
          ? null
          : _lowerPartitionSpec(partitionNode, dialect);
  final keyNode = firstOfKind(children, SqlSyn.showTblPropertiesKey);
  final key = keyNode == null ? null : _lowerShowKey(keyNode);
  return SqlShow(
    kind: kind,
    name: name,
    namespace: namespace,
    pattern: patternRaw == null ? null : decodeStringLiteral(patternRaw),
    partition: partition,
    key: key,
    asSerde: hasKeyword(children, 'serde'),
  );
}

/// The written `NAMESPACES`, `DATABASES`, or `SCHEMAS` after `SHOW`.
SqlShowKind _lowerShowNamespacesKind(List<SqlGreen> children) {
  var seenShow = false;
  for (final child in children) {
    final token = significantToken(child);
    if (token == null || token.kind != SqlTok.keyword) continue;
    if (!seenShow) {
      seenShow = true;
      continue;
    }
    return switch (token.text.toLowerCase()) {
      'databases' => SqlShowKind.databases,
      'schemas' => SqlShowKind.schemas,
      _ => SqlShowKind.namespaces,
    };
  }
  return SqlShowKind.namespaces;
}

String? _lowerShowKey(SqlGreen node) {
  for (final child in childrenOf(node)) {
    final token = significantToken(child);
    if (token != null && token.kind == SqlTok.string) {
      return decodeStringLiteral(token.text);
    }
    if (syntaxKindOf(child) == SqlSyn.propertyKey) {
      final parts = <String>[];
      for (final part in childrenOf(child)) {
        final partToken = significantToken(part);
        if (partToken != null) parts.add(decodeIdentifier(partToken.text));
      }
      if (parts.isNotEmpty) return parts.join('.');
    }
  }
  return null;
}

String _namespaceWordOf(List<SqlGreen> children) =>
    hasKeyword(children, 'schema')
        ? 'SCHEMA'
        : hasKeyword(children, 'database')
        ? 'DATABASE'
        : 'NAMESPACE';

SqlDescribeNamespace? _lowerDescribeNamespace(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  return SqlDescribeNamespace(
    _describeCommandOf(children),
    _namespaceWordOf(children),
    name,
    extended: hasKeyword(children, 'extended'),
  );
}

SqlShowCurrentNamespace? _lowerShowCurrentNamespace(SqlGreen node) =>
    SqlShowCurrentNamespace(_namespaceWordOf(childrenOf(node)));

SqlShowPartitions? _lowerShowPartitions(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
  final partition =
      partitionNode == null
          ? null
          : _lowerPartitionSpec(partitionNode, dialect);
  if (partitionNode != null && partition == null) return null;
  return SqlShowPartitions(name, partition: partition);
}

SqlInsert? _lowerInsert(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final target = _lowerAlterObjectName(children, dialect);
  if (target == null) return null;
  if (!hasKeyword(children, 'into') && !hasKeyword(children, 'overwrite')) {
    return null;
  }
  final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
  final partition =
      partitionNode == null
          ? null
          : _lowerPartitionSpec(partitionNode, dialect);
  if (partitionNode != null && partition == null) return null;
  final columnsNode = firstOfKind(children, SqlSyn.columnList);
  final columns =
      columnsNode == null ? const <String>[] : _lowerColumnNames(columnsNode);
  final ctesNode = firstOfKind(children, SqlSyn.ctes);
  final ctes = ctesNode == null ? null : _lowerCtes(ctesNode, dialect);
  if (ctesNode != null && ctes == null) return null;
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (query == null) return null;
  final replaceNode = firstOfKind(children, SqlSyn.insertReplace);
  final replace =
      replaceNode == null ? null : _lowerInsertReplace(replaceNode, dialect);
  if (replaceNode != null && replace == null) return null;
  final aliasNode = firstOfKind(children, SqlSyn.tableAlias);
  final targetAlias =
      aliasNode == null ? null : _lowerTableAliasNode(aliasNode);
  if (aliasNode != null && targetAlias == null) return null;
  final optionsNode = firstOfKind(children, SqlSyn.relationOptions);
  final optionsList =
      optionsNode == null
          ? null
          : firstOfKind(childrenOf(optionsNode), SqlSyn.propertyList);
  return SqlInsert(
    target,
    query,
    overwrite: hasKeyword(children, 'overwrite'),
    partition: partition,
    columns: columns,
    ifNotExists: hasKeyword(children, 'if'),
    byName: firstOfKind(children, SqlSyn.byName) != null,
    ctes: ctes?.ctes ?? const [],
    ctesRecursive: ctes?.recursive ?? false,
    withSchemaEvolution: firstOfKind(children, SqlSyn.schemaEvolution) != null,
    options: optionsList == null ? const [] : _lowerProperties(optionsList),
    targetAlias: targetAlias,
    replace: replace,
  );
}

SqlInsertReplace? _lowerInsertReplace(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final conditionNode = firstOfKind(children, SqlSyn.insertReplaceCondition);
  if (conditionNode != null) {
    final conditionChildren = childrenOf(conditionNode);
    final condition = _lowerFirstExpression(conditionChildren, dialect);
    if (condition == null) return null;
    return SqlInsertReplaceCondition(
      condition,
      on: conditionChildren.any((child) => isKeyword(child, 'on')),
    );
  }
  final usingNode = firstOfKind(children, SqlSyn.insertReplaceUsing);
  if (usingNode == null) return null;
  final columnsNode = firstOfKind(childrenOf(usingNode), SqlSyn.columnList);
  if (columnsNode == null) return null;
  final columns = <SqlName>[];
  for (final child in childrenOf(columnsNode)) {
    if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
    final name = _lowerIdentifierName(child);
    if (name == null) return null;
    columns.add(SqlName([name]));
  }
  return columns.isEmpty ? null : SqlInsertReplaceUsing(columns);
}

SqlInsertDirectory? _lowerInsertDirectory(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (query == null) return null;
  final ctesNode = firstOfKind(children, SqlSyn.ctes);
  final ctes = ctesNode == null ? null : _lowerCtes(ctesNode, dialect);
  if (ctesNode != null && ctes == null) return null;
  final pathText = firstTextOfKind(children, SqlTok.string);
  final formatNode = firstOfKind(children, SqlSyn.createFileFormat);
  final fileFormat =
      formatNode == null ? null : _lowerCreateFileFormat(formatNode);
  if (formatNode != null && fileFormat == null) return null;
  final providerNode = firstOfKind(children, SqlSyn.tableProvider);
  final providerNameNode =
      providerNode == null
          ? null
          : firstOfKind(childrenOf(providerNode), SqlSyn.qualifiedName);
  final tableProvider =
      providerNameNode == null ? null : _lowerName(providerNameNode);
  if (providerNode != null && tableProvider == null) return null;
  final optionsNode = firstOfKind(children, SqlSyn.optionsValues);
  final optionsList =
      optionsNode == null
          ? null
          : firstOfKind(childrenOf(optionsNode), SqlSyn.propertyList);
  SqlRowFormat? rowFormat;
  for (final child in children) {
    final format = _rowFormatOrNull(child);
    if (format != null) {
      rowFormat = format;
      break;
    }
  }
  return SqlInsertDirectory(
    query,
    local: hasKeyword(children, 'local'),
    path: pathText == null ? null : decodeStringLiteral(pathText),
    rowFormat: rowFormat,
    fileFormat: fileFormat,
    tableProvider: tableProvider,
    options: optionsList == null ? const [] : _lowerProperties(optionsList),
    ctes: ctes?.ctes ?? const [],
    ctesRecursive: ctes?.recursive ?? false,
  );
}

SqlCreateFileFormat? _lowerCreateFileFormat(SqlGreen node) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'by')) {
    final handlerNode = firstOfKind(children, SqlSyn.storageHandler);
    if (handlerNode == null) return null;
    final handlerChildren = childrenOf(handlerNode);
    final raw = firstTextOfKind(handlerChildren, SqlTok.string);
    if (raw == null) return null;
    final propsNode = firstOfKind(handlerChildren, SqlSyn.propertyList);
    return SqlStoredByHandler(
      SqlStorageHandler(
        decodeStringLiteral(raw),
        properties: propsNode == null ? const [] : _lowerProperties(propsNode),
      ),
    );
  }
  final formatNode = firstOfKind(children, SqlSyn.fileFormat);
  final format = formatNode == null ? null : _lowerFileFormat(formatNode);
  return format == null ? null : SqlStoredAsFormat(format);
}

SqlFileFormat? _lowerFileFormat(SqlGreen node) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'inputformat')) {
    final raw = <String>[];
    for (final child in children) {
      final token = significantToken(child);
      if (token != null && token.kind == SqlTok.string) raw.add(token.text);
    }
    if (raw.length < 2) return null;
    return SqlInputOutputFormat(
      decodeStringLiteral(raw[0]),
      decodeStringLiteral(raw[1]),
    );
  }
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  return name == null ? null : SqlGenericFileFormat(name);
}

SqlMultiInsert? _lowerMultiInsert(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final from = _lowerFrom(children, dialect);
  if (from == null) return null;
  final ctesNode = firstOfKind(children, SqlSyn.ctes);
  final ctes = ctesNode == null ? null : _lowerCtes(ctesNode, dialect);
  if (ctesNode != null && ctes == null) return null;
  final branches = <SqlMultiInsertBranch>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.multiInsertBody) continue;
    final branch = _lowerMultiInsertBranch(child, dialect);
    if (branch == null) return null;
    branches.add(branch);
  }
  if (branches.isEmpty) return null;
  return SqlMultiInsert(
    from,
    branches,
    ctes: ctes?.ctes ?? const [],
    ctesRecursive: ctes?.recursive ?? false,
  );
}

SqlMultiInsertBranch? _lowerMultiInsertBranch(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final target = _lowerAlterObjectName(children, dialect);
  if (target == null) return null;
  final partitionNode = firstOfKind(children, SqlSyn.partitionSpec);
  final partition =
      partitionNode == null
          ? null
          : _lowerPartitionSpec(partitionNode, dialect);
  if (partitionNode != null && partition == null) return null;
  final columnsNode = firstOfKind(children, SqlSyn.columnList);
  final columns =
      columnsNode == null ? const <String>[] : _lowerColumnNames(columnsNode);
  SqlGreen? bodyNode;
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == SqlSyn.fromSelectBody || kind == SqlSyn.fromTransformBody) {
      bodyNode = child;
      break;
    }
  }
  if (bodyNode == null) return null;
  final body =
      syntaxKindOf(bodyNode) == SqlSyn.fromSelectBody
          ? _lowerFromSelectBody(bodyNode, dialect)
          : _lowerFromTransformBody(bodyNode, dialect);
  if (body == null) return null;
  return SqlMultiInsertBranch(
    target,
    body,
    partition: partition,
    columns: columns,
  );
}

SqlDelete? _lowerDelete(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final target = _lowerAlterObjectName(children, dialect);
  if (target == null) return null;
  return SqlDelete(
    target,
    alias: _lowerTableAlias(children),
    where: _lowerClauseExpression(children, SqlSyn.whereClause, dialect),
  );
}

SqlUpdate? _lowerUpdate(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final target = _lowerAlterObjectName(children, dialect);
  if (target == null) return null;
  final listNode = firstOfKind(children, SqlSyn.assignmentList);
  final assignments =
      listNode == null ? null : _lowerAssignments(listNode, dialect);
  if (assignments == null) return null;
  return SqlUpdate(
    target,
    assignments,
    alias: _lowerTableAlias(children),
    where: _lowerClauseExpression(children, SqlSyn.whereClause, dialect),
  );
}

/// Lower one `assignmentList`, or null when an entry does not lower.
List<SqlAssignment>? _lowerAssignments(SqlGreen node, SqlDialect dialect) {
  final assignments = <SqlAssignment>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) != SqlSyn.assignment) continue;
    final children = childrenOf(child);
    final name = _lowerAlterObjectName(children, dialect);
    if (name == null) return null;
    if (children.isEmpty) return null;
    // The grammar is `name = expression`, so the value is the last child.
    final value = lowerExpression(children.last, dialect);
    if (value == null) return null;
    assignments.add(SqlAssignment(name, value));
  }
  return assignments;
}

SqlMerge? _lowerMerge(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final target = _lowerAlterObjectName(children, dialect);
  if (target == null) return null;
  final sourceNode = firstOfKind(children, SqlSyn.mergeSource);
  if (sourceNode == null) return null;
  final source = _lowerMergeSource(sourceNode, dialect);
  if (source == null) return null;
  final onNode = firstOfKind(children, SqlSyn.mergeOn);
  if (onNode == null) return null;
  final condition = _lowerFirstExpression(childrenOf(onNode), dialect);
  if (condition == null) return null;
  SqlTableAlias? targetAlias;
  SqlTableAlias? sourceAlias;
  var afterSource = false;
  final actions = <SqlMergeAction>[];
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == SqlSyn.mergeSource) {
      afterSource = true;
      continue;
    }
    if (kind == SqlSyn.tableAlias) {
      final alias = _lowerTableAliasNode(child);
      if (alias == null) return null;
      if (afterSource) {
        sourceAlias = alias;
      } else {
        targetAlias = alias;
      }
      continue;
    }
    if (kind == SqlSyn.mergeMatchedClause ||
        kind == SqlSyn.mergeNotMatchedClause ||
        kind == SqlSyn.mergeNotMatchedBySourceClause) {
      final action = _lowerMergeAction(child, dialect);
      if (action == null) return null;
      actions.add(action);
    }
  }
  return SqlMerge(
    target,
    source,
    condition,
    actions,
    targetAlias: targetAlias,
    sourceAlias: sourceAlias,
  );
}

SqlMergeSource? _lowerMergeSource(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final queryNode = firstOfKind(children, SqlSyn.query);
  if (queryNode != null) {
    final query = lowerQuery(queryNode, dialect);
    return query == null ? null : SqlMergeQuerySource(query);
  }
  final name = _lowerAlterObjectName(children, dialect);
  return name == null ? null : SqlMergeTableSource(name);
}

SqlMergeAction? _lowerMergeAction(SqlGreen clause, SqlDialect dialect) {
  final children = childrenOf(clause);
  final condition = _lowerFirstExpression(children, dialect);
  final actionNode = firstOfKind(children, SqlSyn.mergeAction);
  if (actionNode == null) return null;
  final bySource = syntaxKindOf(clause) == SqlSyn.mergeNotMatchedBySourceClause;
  final actionChildren = childrenOf(actionNode);
  final assignmentsNode = firstOfKind(actionChildren, SqlSyn.assignmentList);
  if (assignmentsNode != null) {
    final assignments = _lowerAssignments(assignmentsNode, dialect);
    if (assignments == null) return null;
    return bySource
        ? SqlMergeUpdateSetBySource(assignments, condition: condition)
        : SqlMergeUpdateSet(assignments, condition: condition);
  }
  if (hasKeyword(actionChildren, 'insert')) {
    final columnsNode = firstOfKind(actionChildren, SqlSyn.mergeInsertColumns);
    if (columnsNode == null) return SqlMergeInsertStar(condition: condition);
    final columns = <SqlName>[];
    for (final child in childrenOf(columnsNode)) {
      final kind = syntaxKindOf(child);
      if (kind != SqlSyn.qualifiedName && kind != SqlSyn.identifierLiteName) {
        continue;
      }
      final name =
          kind == SqlSyn.qualifiedName
              ? _lowerName(child)
              : _lowerIdentifierLiteNameNode(child, dialect);
      if (name == null) return null;
      columns.add(name);
    }
    final values = <SqlExpression>[];
    var sawValues = false;
    for (final child in actionChildren) {
      if (isKeyword(child, 'values')) {
        sawValues = true;
        continue;
      }
      if (!sawValues) continue;
      final value = lowerExpression(child, dialect);
      if (value != null) values.add(value);
    }
    return SqlMergeInsertValues(columns, values, condition: condition);
  }
  if (hasKeyword(actionChildren, 'delete')) {
    return bySource
        ? SqlMergeDeleteBySource(condition: condition)
        : SqlMergeDelete(condition: condition);
  }
  if (hasKeyword(actionChildren, 'update')) {
    return SqlMergeUpdateStar(condition: condition);
  }
  return null;
}

/// Lower one `CREATE TABLE` or `CREATE VIEW` node.
SqlDdl? lowerDdl(SqlGreen node, SqlDialect dialect) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.createTable:
      return _lowerCreateTable(node, dialect);
    case SqlSyn.createIndex:
      return _lowerCreateIndex(node, dialect);
    case SqlSyn.createTableLike:
      return _lowerCreateTableLike(node, dialect);
    case SqlSyn.createView:
      return _lowerCreateView(node, dialect);
    case SqlSyn.createTempView:
      return _lowerCreateTempView(node, dialect);
    case SqlSyn.createSchema:
      return _lowerCreateSchema(node, dialect);
    case SqlSyn.drop:
      return _lowerDrop(node, dialect);
    case SqlSyn.createFunction:
      return _lowerCreateFunction(node, dialect);
    case SqlSyn.alterTable:
      return _lowerAlterTable(node, dialect);
    case SqlSyn.alterView:
      return _lowerAlterView(node, dialect);
    case SqlSyn.alterSchema:
      return _lowerAlterSchema(node, dialect);
    default:
      return null;
  }
}

SqlCreateTable? _lowerCreateTable(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final clausesNode = firstOfKind(children, SqlSyn.createTableClauses);
  final clauses =
      clausesNode == null
          ? children
          : [...children, ...childrenOf(clausesNode)];
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final liteNode = firstOfKind(children, SqlSyn.identifierLiteName);
  final name =
      nameNode != null
          ? _lowerName(nameNode)
          : liteNode != null
          ? _lowerIdentifierLiteNameNode(liteNode, dialect)
          : null;
  if (name == null) return null;
  final columns = <SqlColumnDefinition>[];
  final constraints = <SqlConstraint>[];
  final elementsNode = firstOfKind(children, SqlSyn.tableElementList);
  if (elementsNode != null) {
    for (final element in childrenOf(elementsNode)) {
      if (syntaxKindOf(element) != SqlSyn.tableElement) continue;
      for (final child in childrenOf(element)) {
        final kind = syntaxKindOf(child);
        if (kind == SqlSyn.colType) {
          final column = _lowerTableColumn(child, dialect);
          if (column == null) return null;
          columns.add(column);
        } else if (kind == SqlSyn.tableConstraintDefinition) {
          final constraint = _lowerConstraint(child, dialect);
          if (constraint == null) return null;
          constraints.add(constraint);
        }
      }
    }
  } else {
    final columnsNode = firstOfKind(children, SqlSyn.colTypeList);
    if (columnsNode != null) {
      for (final child in childrenOf(columnsNode)) {
        if (syntaxKindOf(child) != SqlSyn.colType) continue;
        final column = _lowerTableColumn(child, dialect);
        if (column == null) return null;
        columns.add(column);
      }
    }
  }
  final providerNode = firstOfKind(children, SqlSyn.tableProvider);
  final providerNameNode =
      providerNode == null
          ? null
          : firstOfKind(childrenOf(providerNode), SqlSyn.qualifiedName);
  final provider =
      providerNameNode == null ? null : _lowerName(providerNameNode);
  final commentNode = firstOfKind(clauses, SqlSyn.commentSpec);
  final commentRaw =
      commentNode == null
          ? null
          : firstTextOfKind(childrenOf(commentNode), SqlTok.string);
  final collationNode = firstOfKind(clauses, SqlSyn.collationSpec);
  final collation =
      collationNode == null ? null : _lowerCollationName(collationNode);
  if (collationNode != null && collation == null) return null;
  final locationNode = firstOfKind(clauses, SqlSyn.locationSpec);
  final locationRaw =
      locationNode == null
          ? null
          : firstTextOfKind(childrenOf(locationNode), SqlTok.string);
  final propertiesNode = firstOfKind(clauses, SqlSyn.propertyList);
  final tblPropertiesNode = firstOfKind(clauses, SqlSyn.tblProperties);
  final tableProperties =
      tblPropertiesNode == null
          ? propertiesNode
          : firstOfKind(childrenOf(tblPropertiesNode), SqlSyn.propertyList);
  SqlGreen? optionsList;
  SqlGreen? expressionOptionsList;
  for (final child in clauses) {
    if (syntaxKindOf(child) != SqlSyn.optionsClause) continue;
    final propertyList = firstOfKind(childrenOf(child), SqlSyn.propertyList);
    if (propertyList != null) {
      optionsList ??= propertyList;
      continue;
    }
    final expressionList = firstOfKind(
      childrenOf(child),
      SqlSyn.expressionPropertyList,
    );
    if (expressionList != null) expressionOptionsList ??= expressionList;
  }
  final partitionNode = firstOfKind(clauses, SqlSyn.partitionBy);
  final partitionBy = <SqlPartitionField>[];
  if (partitionNode != null) {
    for (final child in childrenOf(partitionNode)) {
      final kind = syntaxKindOf(child);
      if (kind != SqlSyn.partitionColumn && kind != SqlSyn.partitionTransform) {
        continue;
      }
      final field = _lowerPartitionField(child, dialect);
      if (field == null) return null;
      partitionBy.add(field);
    }
  }
  final bucketNode = firstOfKind(clauses, SqlSyn.bucketSpec);
  final bucketSpec = bucketNode == null ? null : _lowerBucketSpec(bucketNode);
  if (bucketNode != null && bucketSpec == null) return null;
  final skewNode = firstOfKind(clauses, SqlSyn.skewSpec);
  final skew = skewNode == null ? null : _lowerSkewSpec(skewNode, dialect);
  if (skewNode != null && skew == null) return null;
  final clusterByNode = firstOfKind(clauses, SqlSyn.clusterBySpec);
  final clusterBy =
      clusterByNode == null
          ? const <SqlName>[]
          : _lowerClusterBySpec(clusterByNode);
  final formatNode = firstOfKind(clauses, SqlSyn.createFileFormat);
  final fileFormat =
      formatNode == null ? null : _lowerCreateFileFormat(formatNode);
  if (formatNode != null && fileFormat == null) return null;
  SqlRowFormat? rowFormat;
  for (final child in clauses) {
    final format = _rowFormatOrNull(child);
    if (format != null) {
      rowFormat = format;
      break;
    }
  }
  final expressionOptions = <SqlExpressionProperty>[];
  if (expressionOptionsList != null) {
    for (final child in childrenOf(expressionOptionsList)) {
      if (syntaxKindOf(child) != SqlSyn.expressionProperty) continue;
      final property = _lowerExpressionProperty(child, dialect);
      if (property == null) return null;
      expressionOptions.add(property);
    }
  }
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (queryNode != null && query == null) return null;
  return SqlCreateTable(
    name,
    ifNotExists: hasKeyword(children, 'if'),
    replace: hasKeyword(children, 'replace'),
    columns: columns,
    provider: provider,
    comment: commentRaw == null ? null : decodeStringLiteral(commentRaw),
    location: locationRaw == null ? null : decodeStringLiteral(locationRaw),
    collation: collation,
    properties:
        tableProperties == null ? const [] : _lowerProperties(tableProperties),
    options: optionsList == null ? const [] : _lowerProperties(optionsList),
    partitionBy: partitionBy,
    bucketSpec: bucketSpec,
    query: query,
    temporary:
        hasKeyword(children, 'temporary') || hasKeyword(children, 'temp'),
    external: hasKeyword(children, 'external'),
    constraints: constraints,
    skew: skew,
    clusterBy: clusterBy,
    rowFormat: rowFormat,
    fileFormat: fileFormat,
    expressionOptions: expressionOptions,
  );
}

SqlConstraint? _lowerConstraint(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  final characteristics = <String>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.constraintCharacteristic) continue;
    final words = <String>[];
    void walk(SqlGreen green) {
      final token = significantToken(green);
      if (token != null && token.kind == SqlTok.keyword) {
        words.add(token.text.toUpperCase());
      }
      if (green is GreenTree<SqlTok, SqlSyn> && green.kind != SqlSyn.token) {
        for (final nested in green.children) {
          walk(nested);
        }
      }
    }

    walk(child);
    characteristics.add(words.join(' '));
  }
  final leaf = _constraintLeaf(node);
  if (leaf == null) return null;
  switch (syntaxKindOf(leaf)) {
    case SqlSyn.checkConstraint:
      final check = _lowerFirstExpression(childrenOf(leaf), dialect);
      if (check == null) return null;
      return SqlConstraint(
        name: name,
        kind: SqlConstraintKind.check,
        check: check,
        characteristics: characteristics,
      );
    case SqlSyn.uniqueSpec:
      return SqlConstraint(
        name: name,
        kind:
            hasKeyword(childrenOf(leaf), 'primary')
                ? SqlConstraintKind.primaryKey
                : SqlConstraintKind.unique,
        characteristics: characteristics,
      );
    case SqlSyn.uniqueConstraint:
      final spec = firstOfKind(childrenOf(leaf), SqlSyn.uniqueSpec);
      final columns = _lowerConstraintColumns(leaf);
      if (spec == null || columns == null) return null;
      return SqlConstraint(
        name: name,
        kind:
            hasKeyword(childrenOf(spec), 'primary')
                ? SqlConstraintKind.primaryKey
                : SqlConstraintKind.unique,
        columns: columns,
        characteristics: characteristics,
      );
    case SqlSyn.referenceSpec:
      final table = _lowerAlterObjectName(childrenOf(leaf), dialect);
      final columns = _lowerConstraintColumns(leaf);
      if (table == null || columns == null) return null;
      return SqlConstraint(
        name: name,
        kind: SqlConstraintKind.references,
        referencedTable: table,
        referencedColumns: columns,
        characteristics: characteristics,
      );
    case SqlSyn.foreignKeyConstraint:
      final columns = _lowerConstraintColumns(leaf);
      final referenceNode = firstOfKind(childrenOf(leaf), SqlSyn.referenceSpec);
      final table =
          referenceNode == null
              ? null
              : _lowerAlterObjectName(childrenOf(referenceNode), dialect);
      final referencedColumns =
          referenceNode == null ? null : _lowerConstraintColumns(referenceNode);
      if (columns == null || table == null || referencedColumns == null) {
        return null;
      }
      return SqlConstraint(
        name: name,
        kind: SqlConstraintKind.foreignKey,
        columns: columns,
        referencedTable: table,
        referencedColumns: referencedColumns,
        characteristics: characteristics,
      );
    default:
      return null;
  }
}

SqlGreen? _constraintLeaf(SqlGreen node) {
  const leafKinds = {
    SqlSyn.checkConstraint,
    SqlSyn.uniqueSpec,
    SqlSyn.uniqueConstraint,
    SqlSyn.referenceSpec,
    SqlSyn.foreignKeyConstraint,
  };
  final kind = syntaxKindOf(node);
  if (kind != null && leafKinds.contains(kind)) return node;
  for (final child in childrenOf(node)) {
    final found = _constraintLeaf(child);
    if (found != null) return found;
  }
  return null;
}

List<SqlName>? _lowerConstraintColumns(SqlGreen node) {
  final list = firstOfKind(childrenOf(node), SqlSyn.columnList);
  if (list == null) return const <SqlName>[];
  final names = <SqlName>[];
  for (final child in childrenOf(list)) {
    if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
    final name = _lowerIdentifierName(child);
    if (name == null) return null;
    names.add(SqlName([name]));
  }
  return names;
}

SqlSkewSpec? _lowerSkewSpec(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final columnsNode = firstOfKind(children, SqlSyn.columnList);
  if (columnsNode == null) return null;
  final columns = <SqlName>[];
  for (final child in childrenOf(columnsNode)) {
    if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
    final name = _lowerIdentifierName(child);
    if (name == null) return null;
    columns.add(SqlName([name]));
  }
  final nestedNode = firstOfKind(children, SqlSyn.nestedConstantList);
  final flatNode = firstOfKind(children, SqlSyn.constantList);
  final listNode = nestedNode ?? flatNode;
  if (listNode == null) return null;
  final values = <SqlExpression>[];
  final lists =
      nestedNode != null ? childrenOf(nestedNode) : <SqlGreen>[listNode];
  for (final list in lists) {
    if (syntaxKindOf(list) != SqlSyn.constantList) continue;
    for (final child in childrenOf(list)) {
      final value = lowerExpression(child, dialect);
      if (value != null) values.add(value);
    }
  }
  return SqlSkewSpec(
    columns,
    values,
    nested: nestedNode != null,
    storedAsDirectories: hasKeyword(children, 'directories'),
  );
}

List<SqlName> _lowerClusterBySpec(SqlGreen node) {
  final names = <SqlName>[];
  final list = firstOfKind(childrenOf(node), SqlSyn.multipartIdentifierList);
  if (list == null) return names;
  for (final child in childrenOf(list)) {
    if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
    final name = _lowerName(child);
    if (name != null) names.add(name);
  }
  return names;
}

SqlExpressionProperty? _lowerExpressionProperty(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final keyNode = firstOfKind(children, SqlSyn.propertyKey);
  String? key;
  if (keyNode != null) {
    final parts = <String>[];
    for (final child in childrenOf(keyNode)) {
      if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
      final part = _lowerIdentifierName(child);
      if (part == null) return null;
      parts.add(part);
    }
    key = parts.join('.');
  } else {
    final raw = firstTextOfKind(children, SqlTok.string);
    if (raw != null) key = decodeStringLiteral(raw);
  }
  if (key == null) return null;
  final value = _lowerFirstExpression(children, dialect);
  return SqlExpressionProperty(
    key,
    value: value,
    hasEquals: firstTextOfKind(children, SqlTok.eq) != null,
  );
}

SqlCreateIndex? _lowerCreateIndex(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  if (name == null) return null;
  final table = _lowerAlterObjectName(children, dialect);
  if (table == null) return null;
  String? using;
  for (var i = 0; i < children.length; i++) {
    if (!isKeyword(children[i], 'using')) continue;
    for (var j = i + 1; j < children.length; j++) {
      if (syntaxKindOf(children[j]) != SqlSyn.identifierName) continue;
      using = _lowerIdentifierName(children[j]);
      break;
    }
    break;
  }
  final columns = <SqlIndexColumn>[];
  final list = firstOfKind(children, SqlSyn.multipartIdentifierPropertyList);
  if (list != null) {
    for (final item in childrenOf(list)) {
      if (syntaxKindOf(item) != SqlSyn.multipartIdentifierProperty) continue;
      final nameNode = firstOfKind(childrenOf(item), SqlSyn.qualifiedName);
      final columnName = nameNode == null ? null : _lowerName(nameNode);
      if (columnName == null) return null;
      final optionsNode = firstOfKind(childrenOf(item), SqlSyn.propertyList);
      columns.add(
        SqlIndexColumn(
          columnName,
          options:
              optionsNode == null ? const [] : _lowerProperties(optionsNode),
        ),
      );
    }
  }
  final optionsNode = firstOfKind(children, SqlSyn.propertyList);
  return SqlCreateIndex(
    name,
    table,
    ifNotExists: hasKeyword(children, 'if'),
    using: using,
    columns: columns,
    options: optionsNode == null ? const [] : _lowerProperties(optionsNode),
  );
}

SqlCreateTableLike? _lowerCreateTableLike(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final names = <SqlName>[];
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == SqlSyn.qualifiedName) {
      final name = _lowerName(child);
      if (name == null) return null;
      names.add(name);
    } else if (kind == SqlSyn.identifierLiteName) {
      final name = _lowerIdentifierLiteNameNode(child, dialect);
      if (name == null) return null;
      names.add(name);
    }
  }
  if (names.length < 2) return null;
  final providerNode = firstOfKind(children, SqlSyn.tableProvider);
  final providerNameNode =
      providerNode == null
          ? null
          : firstOfKind(childrenOf(providerNode), SqlSyn.qualifiedName);
  final provider =
      providerNameNode == null ? null : _lowerName(providerNameNode);
  final locationNode = firstOfKind(children, SqlSyn.locationSpec);
  final locationRaw =
      locationNode == null
          ? null
          : firstTextOfKind(childrenOf(locationNode), SqlTok.string);
  final tblNode = firstOfKind(children, SqlSyn.tblProperties);
  final propertiesList =
      tblNode == null
          ? null
          : firstOfKind(childrenOf(tblNode), SqlSyn.propertyList);
  return SqlCreateTableLike(
    names[0],
    names[1],
    ifNotExists: hasKeyword(children, 'if'),
    provider: provider,
    location: locationRaw == null ? null : decodeStringLiteral(locationRaw),
    properties:
        propertiesList == null ? const [] : _lowerProperties(propertiesList),
  );
}

SqlCreateTempView? _lowerCreateTempView(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final columnsNode = firstOfKind(children, SqlSyn.colTypeList);
  final columns = <SqlColumnDefinition>[];
  if (columnsNode != null) {
    for (final child in childrenOf(columnsNode)) {
      if (syntaxKindOf(child) != SqlSyn.colType) continue;
      final column = _lowerTableColumn(child, dialect);
      if (column == null) return null;
      columns.add(column);
    }
  }
  final providerNode = firstOfKind(children, SqlSyn.tableProvider);
  final providerNameNode =
      providerNode == null
          ? null
          : firstOfKind(childrenOf(providerNode), SqlSyn.qualifiedName);
  final provider =
      providerNameNode == null ? null : _lowerName(providerNameNode);
  if (provider == null) return null;
  final optionsNode = firstOfKind(children, SqlSyn.optionsClause);
  final optionsList =
      optionsNode == null
          ? null
          : firstOfKind(childrenOf(optionsNode), SqlSyn.propertyList);
  return SqlCreateTempView(
    name,
    provider,
    orReplace: hasKeyword(children, 'or') && hasKeyword(children, 'replace'),
    global: hasKeyword(children, 'global'),
    columns: columns,
    options: optionsList == null ? const [] : _lowerProperties(optionsList),
  );
}

SqlPartitionField? _lowerPartitionField(SqlGreen node, SqlDialect dialect) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.partitionColumn:
      final typeNode = firstOfKind(childrenOf(node), SqlSyn.colType);
      final column = typeNode == null ? null : _lowerTableColumn(typeNode);
      return column == null
          ? null
          : SqlPartitionColumn(column.name, column.type);
    case SqlSyn.partitionTransform:
      final applyNode = firstOfKind(childrenOf(node), SqlSyn.applyTransform);
      if (applyNode != null) {
        final nameNode = firstOfKind(
          childrenOf(applyNode),
          SqlSyn.identifierName,
        );
        final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
        if (name == null) return null;
        final arguments = <SqlExpression>[];
        for (final child in childrenOf(applyNode)) {
          if (syntaxKindOf(child) != SqlSyn.transformArgument) continue;
          final argument = _lowerFirstExpression(childrenOf(child), dialect);
          if (argument == null) return null;
          arguments.add(argument);
        }
        return SqlPartitionTransform(name, arguments);
      }
      final nameNode = firstOfKind(childrenOf(node), SqlSyn.qualifiedName);
      final name = nameNode == null ? null : _lowerName(nameNode);
      return name == null ? null : SqlPartitionTransform(name.joined);
    default:
      return null;
  }
}

SqlBucketSpec? _lowerBucketSpec(SqlGreen node) {
  final children = childrenOf(node);
  final columns = <String>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
    final name = _lowerIdentifierName(child);
    if (name == null) return null;
    columns.add(name);
  }
  final sortedBy = <SqlBucketSort>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.bucketSort) continue;
    final sortChildren = childrenOf(child);
    final nameNode = firstOfKind(sortChildren, SqlSyn.identifierName);
    final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
    if (name == null) return null;
    final direction =
        hasKeyword(sortChildren, 'asc')
            ? SqlSortDirection.ascending
            : hasKeyword(sortChildren, 'desc')
            ? SqlSortDirection.descending
            : SqlSortDirection.unspecified;
    sortedBy.add(SqlBucketSort(name, direction));
  }
  final bucketsNode = firstOfKind(children, SqlSyn.integerValue);
  final (buckets, bucketsParameter) =
      bucketsNode == null ? (null, null) : _lowerIntegerValue(bucketsNode);
  if (buckets == null && bucketsParameter == null) return null;
  return SqlBucketSpec(
    columns,
    sortedBy: sortedBy,
    buckets: buckets,
    bucketsParameter: bucketsParameter,
  );
}

(int?, SqlParameterMarker?) _lowerIntegerValue(SqlGreen node) {
  final parameterNode =
      firstOfKind(childrenOf(node), SqlSyn.parameterMarker) ??
      firstOfKind(childrenOf(node), SqlSyn.namedParameterMarker);
  if (parameterNode != null) {
    final parameter = lowerExpression(parameterNode, SqlDialect.spark);
    return (null, parameter is SqlParameterMarker ? parameter : null);
  }
  final text = firstTextOfKind(childrenOf(node), SqlTok.number);
  return (text == null ? null : int.tryParse(text), null);
}

SqlCreateFunction? _lowerCreateFunction(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final liteNode = firstOfKind(children, SqlSyn.identifierLiteName);
  final name =
      nameNode != null
          ? _lowerName(nameNode)
          : liteNode != null
          ? _lowerIdentifierLiteNameNode(liteNode, dialect)
          : null;
  if (name == null) return null;
  final classNameRaw = firstTextOfKind(children, SqlTok.string);
  final className =
      classNameRaw == null ? null : decodeStringLiteral(classNameRaw);
  final resources = <SqlFunctionResource>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.functionResource) continue;
    final resourceChildren = childrenOf(child);
    final kindRaw = firstTextOfKind(resourceChildren, SqlTok.identifier);
    final pathRaw = firstTextOfKind(resourceChildren, SqlTok.string);
    if (kindRaw == null || pathRaw == null) return null;
    resources.add(
      SqlFunctionResource(
        decodeIdentifier(kindRaw),
        decodeStringLiteral(pathRaw),
      ),
    );
  }
  final parameters = <SqlFunctionParameter>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.functionParameter) continue;
    final parameter = _lowerFunctionParameter(child, dialect);
    if (parameter == null) return null;
    parameters.add(parameter);
  }
  final returnsNode = firstOfKind(children, SqlSyn.functionReturns);
  final returns =
      returnsNode == null ? null : _lowerFunctionReturns(returnsNode, dialect);
  if (returnsNode != null && returns == null) return null;
  final characteristics = <SqlRoutineCharacteristic>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.routineCharacteristic) continue;
    final characteristic = _lowerRoutineCharacteristic(child);
    if (characteristic == null) return null;
    characteristics.add(characteristic);
  }
  final returnIndex = children.indexWhere(
    (child) => isKeyword(child, 'return'),
  );
  SqlFunctionBody? body;
  if (returnIndex >= 0 && returnIndex + 1 < children.length) {
    final bodyNode = children[returnIndex + 1];
    if (syntaxKindOf(bodyNode) == SqlSyn.query) {
      final query = lowerQuery(bodyNode, dialect);
      if (query == null) return null;
      body = SqlFunctionQueryBody(query);
    } else {
      final expression = lowerExpression(bodyNode, dialect);
      if (expression == null) return null;
      body = SqlFunctionExpressionBody(expression);
    }
  }
  if (className == null && body == null) return null;
  return SqlCreateFunction(
    name,
    orReplace: hasKeyword(children, 'or') && hasKeyword(children, 'replace'),
    temporary:
        hasKeyword(children, 'temporary') || hasKeyword(children, 'temp'),
    ifNotExists: hasKeyword(children, 'if'),
    className: className,
    resources: resources,
    parameters: parameters,
    returns: returns,
    characteristics: characteristics,
    body: body,
  );
}

SqlFunctionParameter? _lowerFunctionParameter(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  final type = typeNode == null ? null : _lowerType(typeNode);
  if (name == null || type == null) return null;
  var notNull = false;
  SqlExpression? defaultExpression;
  String? comment;
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.functionParameterOption) continue;
    final optionChildren = childrenOf(child);
    if (hasKeyword(optionChildren, 'not')) notNull = true;
    if (hasKeyword(optionChildren, 'default')) {
      defaultExpression = _lowerFirstExpression(optionChildren, dialect);
      if (defaultExpression == null) return null;
    }
    if (hasKeyword(optionChildren, 'comment')) {
      final raw = firstTextOfKind(optionChildren, SqlTok.string);
      if (raw == null) return null;
      comment = decodeStringLiteral(raw);
    }
  }
  return SqlFunctionParameter(
    name,
    type,
    notNull: notNull,
    defaultExpression: defaultExpression,
    comment: comment,
  );
}

SqlFunctionReturn? _lowerFunctionReturns(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final tableNode = firstOfKind(children, SqlSyn.functionTableReturns);
  if (tableNode != null) {
    final columnsNode = firstOfKind(childrenOf(tableNode), SqlSyn.colTypeList);
    final columns = <SqlColumnDefinition>[];
    if (columnsNode != null) {
      for (final child in childrenOf(columnsNode)) {
        if (syntaxKindOf(child) != SqlSyn.colType) continue;
        final column = _lowerTableColumn(child, dialect);
        if (column == null) return null;
        columns.add(column);
      }
    }
    return SqlFunctionTableReturn(columns, inferred: columnsNode == null);
  }
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  final type = typeNode == null ? null : _lowerType(typeNode);
  return type == null ? null : SqlFunctionTypeReturn(type);
}

SqlRoutineCharacteristic? _lowerRoutineCharacteristic(SqlGreen node) {
  final children = childrenOf(node);
  final stringRaw = firstTextOfKind(children, SqlTok.string);
  if (hasKeyword(children, 'language')) {
    return SqlRoutineCharacteristic(
      SqlRoutineCharacteristicKind.language,
      hasKeyword(children, 'sql') ? 'SQL' : 'IDENTIFIER',
    );
  }
  if (hasKeyword(children, 'specific')) {
    final nameNode = firstOfKind(children, SqlSyn.identifierName);
    final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
    return name == null
        ? null
        : SqlRoutineCharacteristic(SqlRoutineCharacteristicKind.specific, name);
  }
  if (hasKeyword(children, 'deterministic')) {
    return SqlRoutineCharacteristic(
      hasKeyword(children, 'not')
          ? SqlRoutineCharacteristicKind.notDeterministic
          : SqlRoutineCharacteristicKind.deterministic,
    );
  }
  if (hasKeyword(children, 'contains')) {
    return const SqlRoutineCharacteristic(
      SqlRoutineCharacteristicKind.containsSql,
    );
  }
  if (hasKeyword(children, 'reads')) {
    return const SqlRoutineCharacteristic(
      SqlRoutineCharacteristicKind.readsSqlData,
    );
  }
  if (hasKeyword(children, 'modifies')) {
    return const SqlRoutineCharacteristic(
      SqlRoutineCharacteristicKind.modifiesSqlData,
    );
  }
  if (hasKeyword(children, 'no')) {
    return const SqlRoutineCharacteristic(SqlRoutineCharacteristicKind.noSql);
  }
  if (hasKeyword(children, 'called')) {
    return const SqlRoutineCharacteristic(
      SqlRoutineCharacteristicKind.calledOnNullInput,
    );
  }
  if (hasKeyword(children, 'returns')) {
    return const SqlRoutineCharacteristic(
      SqlRoutineCharacteristicKind.returnsNullOnNullInput,
    );
  }
  if (hasKeyword(children, 'security')) {
    return SqlRoutineCharacteristic(
      hasKeyword(children, 'invoker')
          ? SqlRoutineCharacteristicKind.securityInvoker
          : SqlRoutineCharacteristicKind.securityDefiner,
    );
  }
  if (hasKeyword(children, 'comment')) {
    return stringRaw == null
        ? null
        : SqlRoutineCharacteristic(
          SqlRoutineCharacteristicKind.comment,
          decodeStringLiteral(stringRaw),
        );
  }
  final collationNode = firstOfKind(children, SqlSyn.collationSpec);
  if (collationNode != null) {
    final nameNode = firstOfKind(
      childrenOf(collationNode),
      SqlSyn.identifierName,
    );
    final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
    return name == null
        ? null
        : SqlRoutineCharacteristic(
          SqlRoutineCharacteristicKind.collation,
          name,
        );
  }
  return null;
}

SqlAlterTable? _lowerAlterTable(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  SqlGreen? body;
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == null) continue;
    if (_alterTableBodyKinds.contains(kind)) {
      body = child;
      break;
    }
  }
  if (body == null) return null;
  final bodyChildren = childrenOf(body);
  final SqlAlterTableOperation operation;
  switch (syntaxKindOf(body)) {
    case SqlSyn.alterRenameTable:
      final newName = _lowerAlterObjectName(bodyChildren, dialect);
      if (newName == null) return null;
      operation = SqlAlterRenameTable(newName);
    case SqlSyn.alterRenameColumn:
      final names = _lowerAlterNames(bodyChildren, dialect);
      if (names.length != 2) return null;
      operation = SqlAlterRenameColumn(names.first, names.last);
    case SqlSyn.alterColumnActions:
      final actions = <SqlAlterColumnAction>[];
      final actionNodes = bodyChildren.where(
        (child) => syntaxKindOf(child) == SqlSyn.alterColumnAction,
      );
      if (actionNodes.isEmpty) {
        final hive = _lowerAlterChangeType(bodyChildren, dialect);
        if (hive == null) return null;
        actions.add(hive);
      } else {
        for (final actionNode in actionNodes) {
          final action = _lowerAlterColumnAction(actionNode, dialect);
          if (action == null) return null;
          actions.add(action);
        }
      }
      operation = SqlAlterColumnActions(actions);
    case SqlSyn.alterAddColumns:
      final columns = <SqlAlterColumnDefinition>[];
      for (final child in bodyChildren) {
        if (syntaxKindOf(child) != SqlSyn.alterColumnDefinition) continue;
        final column = _lowerAlterColumnDefinition(child, dialect);
        if (column == null) return null;
        columns.add(column);
      }
      if (columns.isEmpty) return null;
      operation = SqlAlterAddColumns(columns);
    case SqlSyn.alterDropColumns:
      final names = _lowerAlterNames(bodyChildren, dialect);
      if (names.isEmpty) return null;
      operation = SqlAlterDropColumns(
        names,
        ifExists: hasKeyword(bodyChildren, 'if'),
      );
    case SqlSyn.alterAddPartition:
      final partitions = <SqlPartitionSpecLocation>[];
      for (final child in bodyChildren) {
        if (syntaxKindOf(child) != SqlSyn.partitionSpecLocation) continue;
        final partition = _lowerPartitionSpecLocation(child, dialect);
        if (partition == null) return null;
        partitions.add(partition);
      }
      if (partitions.isEmpty) return null;
      operation = SqlAlterAddPartition(partitions);
    case SqlSyn.alterRenamePartition:
      final specs = <SqlPartitionSpec>[];
      for (final child in bodyChildren) {
        if (syntaxKindOf(child) != SqlSyn.partitionSpec) continue;
        final spec = _lowerPartitionSpec(child, dialect);
        if (spec == null) return null;
        specs.add(spec);
      }
      if (specs.length != 2) return null;
      operation = SqlAlterRenamePartition(specs.first, specs.last);
    case SqlSyn.alterSetProperties:
      operation = SqlAlterSetProperties(_lowerAlterProperties(bodyChildren));
    case SqlSyn.alterUnsetProperties:
      operation = SqlAlterUnsetProperties(
        _lowerAlterProperties(bodyChildren),
        ifExists: hasKeyword(bodyChildren, 'if'),
      );
    case SqlSyn.alterSetLocation:
      final location = _lowerAlterLocation(bodyChildren);
      if (location == null) return null;
      final partitionNode = firstOfKind(bodyChildren, SqlSyn.partitionSpec);
      final partition =
          partitionNode == null
              ? null
              : _lowerPartitionSpec(partitionNode, dialect);
      if (partitionNode != null && partition == null) return null;
      operation = SqlAlterSetLocation(location, partition: partition);
    case SqlSyn.alterSetSerde:
      final serdeRaw = firstTextOfKind(bodyChildren, SqlTok.string);
      operation = SqlAlterSetSerde(
        serde: serdeRaw == null ? null : decodeStringLiteral(serdeRaw),
        properties: _lowerAlterProperties(bodyChildren),
      );
    default:
      return null;
  }
  return SqlAlterTable(name, operation);
}

const Set<SqlSyn> _alterTableBodyKinds = {
  SqlSyn.alterRenameTable,
  SqlSyn.alterRenameColumn,
  SqlSyn.alterColumnActions,
  SqlSyn.alterAddColumns,
  SqlSyn.alterDropColumns,
  SqlSyn.alterAddPartition,
  SqlSyn.alterRenamePartition,
  SqlSyn.alterSetProperties,
  SqlSyn.alterUnsetProperties,
  SqlSyn.alterSetLocation,
  SqlSyn.alterSetSerde,
};

SqlName? _lowerAlterObjectName(List<SqlGreen> children, SqlDialect dialect) {
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final liteNode = firstOfKind(children, SqlSyn.identifierLiteName);
  if (nameNode != null) return _lowerName(nameNode);
  if (liteNode != null) {
    return _lowerIdentifierLiteNameNode(liteNode, dialect);
  }
  return null;
}

List<SqlName> _lowerAlterNames(List<SqlGreen> children, SqlDialect dialect) {
  final names = <SqlName>[];
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == SqlSyn.qualifiedName) {
      final name = _lowerName(child);
      if (name == null) return const [];
      names.add(name);
    } else if (kind == SqlSyn.identifierLiteName) {
      final name = _lowerIdentifierLiteNameNode(child, dialect);
      if (name == null) return const [];
      names.add(name);
    }
  }
  return names;
}

SqlAlterColumnAction? _lowerAlterColumnAction(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final valueNode = firstOfKind(children, SqlSyn.alterColumnActionValue);
  if (valueNode == null) return null;
  final valueChildren = childrenOf(valueNode);
  final typeNode = firstOfKind(valueChildren, SqlSyn.typeName);
  final commentNode = firstOfKind(valueChildren, SqlSyn.commentSpec);
  final positionNode = firstOfKind(valueChildren, SqlSyn.columnPosition);
  final hasNull = hasKeyword(valueChildren, 'null');
  final defaultNode = firstOfKind(valueChildren, SqlSyn.columnDefault);
  final hasDefault =
      defaultNode != null || hasKeyword(valueChildren, 'default');
  final defaultExpression =
      defaultNode == null
          ? null
          : _lowerFirstExpression(childrenOf(defaultNode), dialect);
  return SqlAlterColumnAction(
    name,
    type: typeNode == null ? null : _lowerType(typeNode),
    comment: commentNode == null ? null : _lowerAlterComment(commentNode),
    position: positionNode == null ? null : _lowerColumnPosition(positionNode),
    nullAction:
        hasNull
            ? hasKeyword(valueChildren, 'set') &&
                    hasKeyword(valueChildren, 'not')
                ? SqlAlterNullAction.setNotNull
                : SqlAlterNullAction.dropNotNull
            : null,
    defaultExpression:
        hasDefault && hasKeyword(valueChildren, 'set')
            ? defaultExpression
            : null,
    dropDefault: hasDefault && hasKeyword(valueChildren, 'drop'),
  );
}

SqlAlterColumnAction? _lowerAlterChangeType(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final name = _lowerAlterObjectName(children, dialect);
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  if (name == null || typeNode == null) return null;
  final positionNode = firstOfKind(children, SqlSyn.columnPosition);
  return SqlAlterColumnAction(
    name,
    type: _lowerType(typeNode),
    position: positionNode == null ? null : _lowerColumnPosition(positionNode),
  );
}

SqlAlterColumnDefinition? _lowerAlterColumnDefinition(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  if (name == null || typeNode == null) return null;
  final type = _lowerType(typeNode);
  if (type == null) return null;
  final commentNode = firstOfKind(children, SqlSyn.commentSpec);
  final positionNode = firstOfKind(children, SqlSyn.columnPosition);
  final defaultNode = firstOfKind(children, SqlSyn.alterColumnDefault);
  SqlExpression? defaultExpression;
  if (defaultNode != null) {
    defaultExpression = _lowerFirstExpression(childrenOf(defaultNode), dialect);
    if (defaultExpression == null) return null;
  }
  return SqlAlterColumnDefinition(
    name,
    type,
    notNull: firstOfKind(children, SqlSyn.alterColumnOption) != null,
    defaultExpression: defaultExpression,
    comment: commentNode == null ? null : _lowerAlterComment(commentNode),
    position: positionNode == null ? null : _lowerColumnPosition(positionNode),
  );
}

String? _lowerAlterComment(SqlGreen node) {
  final raw = firstTextOfKind(childrenOf(node), SqlTok.string);
  return raw == null ? null : decodeStringLiteral(raw);
}

SqlColumnPosition? _lowerColumnPosition(SqlGreen node) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'first')) {
    return const SqlColumnPosition(SqlColumnPositionKind.first);
  }
  final afterNode = firstOfKind(children, SqlSyn.identifierName);
  final after = afterNode == null ? null : _lowerIdentifierName(afterNode);
  return after == null
      ? null
      : SqlColumnPosition(SqlColumnPositionKind.after, after: SqlName([after]));
}

SqlPartitionSpec? _lowerPartitionSpec(SqlGreen node, SqlDialect dialect) {
  final values = <SqlPartitionValue>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) != SqlSyn.partitionValue) continue;
    final valueChildren = childrenOf(child);
    final nameNode = firstOfKind(valueChildren, SqlSyn.identifierName);
    final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
    if (name == null) return null;
    final isDefault = hasKeyword(valueChildren, 'default');
    final expression =
        isDefault ? null : _lowerFirstExpression(valueChildren, dialect);
    values.add(
      SqlPartitionValue(
        SqlName([name]),
        value: expression,
        isDefault: isDefault,
      ),
    );
  }
  return values.isEmpty ? null : SqlPartitionSpec(values);
}

SqlPartitionSpecLocation? _lowerPartitionSpecLocation(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final specNode = firstOfKind(children, SqlSyn.partitionSpec);
  if (specNode == null) return null;
  final spec = _lowerPartitionSpec(specNode, dialect);
  if (spec == null) return null;
  final locationNode = firstOfKind(children, SqlSyn.locationSpec);
  final locationRaw =
      locationNode == null
          ? null
          : firstTextOfKind(childrenOf(locationNode), SqlTok.string);
  return SqlPartitionSpecLocation(
    spec,
    location: locationRaw == null ? null : decodeStringLiteral(locationRaw),
  );
}

List<SqlSerdeProperty> _lowerAlterProperties(List<SqlGreen> children) {
  final list = firstOfKind(children, SqlSyn.propertyList);
  return list == null ? const [] : _lowerProperties(list);
}

String? _lowerAlterLocation(List<SqlGreen> children) {
  final locationNode = firstOfKind(children, SqlSyn.locationSpec);
  if (locationNode == null) return null;
  final raw = firstTextOfKind(childrenOf(locationNode), SqlTok.string);
  return raw == null ? null : decodeStringLiteral(raw);
}

SqlAlterView? _lowerAlterView(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  SqlGreen? body;
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == null) continue;
    if (kind == SqlSyn.alterViewQuery ||
        kind == SqlSyn.alterViewSchema ||
        kind == SqlSyn.alterSetProperties ||
        kind == SqlSyn.alterUnsetProperties) {
      body = child;
      break;
    }
  }
  if (body == null) return null;
  final bodyChildren = childrenOf(body);
  final SqlAlterViewOperation operation;
  switch (syntaxKindOf(body)) {
    case SqlSyn.alterViewQuery:
      final queryNode = firstOfKind(bodyChildren, SqlSyn.query);
      final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
      if (query == null) return null;
      operation = SqlAlterViewQuery(query);
    case SqlSyn.alterViewSchema:
      final bindingNode = firstOfKind(bodyChildren, SqlSyn.schemaBinding);
      final mode = bindingNode == null ? null : _lowerSchemaMode(bindingNode);
      if (mode == null) return null;
      operation = SqlAlterViewSchema(mode);
    case SqlSyn.alterSetProperties:
      operation = SqlAlterViewSetProperties(
        _lowerAlterProperties(bodyChildren),
      );
    case SqlSyn.alterUnsetProperties:
      operation = SqlAlterViewUnsetProperties(
        _lowerAlterProperties(bodyChildren),
        ifExists: hasKeyword(bodyChildren, 'if'),
      );
    default:
      return null;
  }
  return SqlAlterView(name, operation);
}

SqlNamespaceKind? _lowerNamespaceKind(List<SqlGreen> children) {
  if (hasKeyword(children, 'schema')) return SqlNamespaceKind.schema;
  if (hasKeyword(children, 'database')) return SqlNamespaceKind.database;
  if (hasKeyword(children, 'namespace')) return SqlNamespaceKind.namespace;
  return null;
}

SqlCreateSchema? _lowerCreateSchema(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final namespaceKind = _lowerNamespaceKind(children);
  if (namespaceKind == null) return null;
  final commentNode = firstOfKind(children, SqlSyn.commentSpec);
  final commentRaw =
      commentNode == null
          ? null
          : firstTextOfKind(childrenOf(commentNode), SqlTok.string);
  final locationNode = firstOfKind(children, SqlSyn.locationSpec);
  final locationRaw =
      locationNode == null
          ? null
          : firstTextOfKind(childrenOf(locationNode), SqlTok.string);
  final collationNode = firstOfKind(children, SqlSyn.collationSpec);
  final collation =
      collationNode == null ? null : _lowerCollationName(collationNode);
  if (collationNode != null && collation == null) return null;
  final properties = <SqlSerdeProperty>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.namespaceProperties) continue;
    final list = firstOfKind(childrenOf(child), SqlSyn.propertyList);
    if (list != null) properties.addAll(_lowerProperties(list));
  }
  return SqlCreateSchema(
    name,
    namespaceKind,
    ifNotExists: hasKeyword(children, 'if'),
    comment: commentRaw == null ? null : decodeStringLiteral(commentRaw),
    location: locationRaw == null ? null : decodeStringLiteral(locationRaw),
    collation: collation,
    properties: properties,
  );
}

SqlAlterSchema? _lowerAlterSchema(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final name = _lowerAlterObjectName(children, dialect);
  if (name == null) return null;
  final namespaceKind = _lowerNamespaceKind(children);
  if (namespaceKind == null) return null;
  SqlGreen? body;
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == null) continue;
    if (kind == SqlSyn.alterSetProperties ||
        kind == SqlSyn.alterUnsetProperties ||
        kind == SqlSyn.alterSetLocation ||
        kind == SqlSyn.alterSetCollation) {
      body = child;
      break;
    }
  }
  if (body == null) return null;
  final bodyChildren = childrenOf(body);
  switch (syntaxKindOf(body)) {
    case SqlSyn.alterSetProperties:
      return SqlAlterSchema(
        name,
        SqlAlterSchemaKind.setProperties,
        namespaceKind: namespaceKind,
        properties: _lowerAlterProperties(bodyChildren),
        ifExists: hasKeyword(bodyChildren, 'if'),
      );
    case SqlSyn.alterUnsetProperties:
      return SqlAlterSchema(
        name,
        SqlAlterSchemaKind.unsetProperties,
        namespaceKind: namespaceKind,
        properties: _lowerAlterProperties(bodyChildren),
        ifExists: hasKeyword(bodyChildren, 'if'),
      );
    case SqlSyn.alterSetLocation:
      final location = _lowerAlterLocation(bodyChildren);
      if (location == null) return null;
      return SqlAlterSchema(
        name,
        SqlAlterSchemaKind.setLocation,
        namespaceKind: namespaceKind,
        location: location,
      );
    case SqlSyn.alterSetCollation:
      final collationNode = firstOfKind(bodyChildren, SqlSyn.collationSpec);
      final collation =
          collationNode == null ? null : _lowerCollationName(collationNode);
      if (collation == null) return null;
      return SqlAlterSchema(
        name,
        SqlAlterSchemaKind.setCollation,
        namespaceKind: namespaceKind,
        collation: collation,
      );
    default:
      return null;
  }
}

String? _lowerCollationName(SqlGreen node) {
  final nameNode = firstOfKind(childrenOf(node), SqlSyn.identifierName);
  return nameNode == null ? null : _lowerIdentifierName(nameNode);
}

SqlDrop? _lowerDrop(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final liteNode = firstOfKind(children, SqlSyn.identifierLiteName);
  final name =
      nameNode != null
          ? _lowerName(nameNode)
          : liteNode != null
          ? _lowerIdentifierLiteNameNode(liteNode, dialect)
          : null;
  if (name == null) return null;
  final kind =
      hasKeyword(children, 'table')
          ? SqlDropKind.table
          : hasKeyword(children, 'view')
          ? SqlDropKind.view
          : hasKeyword(children, 'function')
          ? SqlDropKind.function
          : hasKeyword(children, 'schema')
          ? SqlDropKind.schema
          : hasKeyword(children, 'database')
          ? SqlDropKind.database
          : hasKeyword(children, 'namespace')
          ? SqlDropKind.namespace
          : hasKeyword(children, 'variable') || hasKeyword(children, 'var')
          ? SqlDropKind.variable
          : null;
  if (kind == null) return null;
  final behavior =
      hasKeyword(children, 'cascade')
          ? SqlDropBehavior.cascade
          : hasKeyword(children, 'restrict')
          ? SqlDropBehavior.restrict
          : null;
  return SqlDrop(
    kind,
    name,
    ifExists: hasKeyword(children, 'if'),
    purge: hasKeyword(children, 'purge'),
    temporary:
        hasKeyword(children, 'temporary') || hasKeyword(children, 'temp'),
    behavior: behavior,
  );
}

SqlCreateView? _lowerCreateView(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final liteNode = firstOfKind(children, SqlSyn.identifierLiteName);
  final name =
      nameNode != null
          ? _lowerName(nameNode)
          : liteNode != null
          ? _lowerIdentifierLiteNameNode(liteNode, dialect)
          : null;
  if (name == null) return null;
  final columns = <SqlViewColumn>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.viewColumn) continue;
    final columnChildren = childrenOf(child);
    final columnNameNode = firstOfKind(columnChildren, SqlSyn.identifierName);
    final columnName =
        columnNameNode == null ? null : _lowerIdentifierName(columnNameNode);
    if (columnName == null) return null;
    final columnCommentNode = firstOfKind(columnChildren, SqlSyn.commentSpec);
    final columnCommentRaw =
        columnCommentNode == null
            ? null
            : firstTextOfKind(childrenOf(columnCommentNode), SqlTok.string);
    columns.add(
      SqlViewColumn(
        columnName,
        comment:
            columnCommentRaw == null
                ? null
                : decodeStringLiteral(columnCommentRaw),
      ),
    );
  }
  final commentNode = firstOfKind(children, SqlSyn.commentSpec);
  final commentRaw =
      commentNode == null
          ? null
          : firstTextOfKind(childrenOf(commentNode), SqlTok.string);
  final schemaNode = firstOfKind(children, SqlSyn.schemaBinding);
  final schemaMode = schemaNode == null ? null : _lowerSchemaMode(schemaNode);
  final collationNode = firstOfKind(children, SqlSyn.collationSpec);
  final collationNameNode =
      collationNode == null
          ? null
          : firstOfKind(childrenOf(collationNode), SqlSyn.identifierName);
  final collation =
      collationNameNode == null
          ? null
          : _lowerIdentifierName(collationNameNode);
  final tblPropertiesNode = firstOfKind(children, SqlSyn.tblProperties);
  final propertiesList =
      tblPropertiesNode == null
          ? null
          : firstOfKind(childrenOf(tblPropertiesNode), SqlSyn.propertyList);
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (query == null) return null;
  return SqlCreateView(
    name,
    query,
    orReplace: hasKeyword(children, 'or') && hasKeyword(children, 'replace'),
    global: hasKeyword(children, 'global'),
    temporary:
        hasKeyword(children, 'temporary') || hasKeyword(children, 'temp'),
    ifNotExists: hasKeyword(children, 'if'),
    columns: columns,
    comment: commentRaw == null ? null : decodeStringLiteral(commentRaw),
    schemaMode: schemaMode,
    collation: collation,
    properties:
        propertiesList == null ? const [] : _lowerProperties(propertiesList),
  );
}

SqlSchemaMode? _lowerSchemaMode(SqlGreen node) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'binding')) return SqlSchemaMode.binding;
  if (hasKeyword(children, 'compensation')) {
    return SqlSchemaMode.compensation;
  }
  if (hasKeyword(children, 'evolution')) {
    return hasKeyword(children, 'type')
        ? SqlSchemaMode.typeEvolution
        : SqlSchemaMode.evolution;
  }
  return null;
}

SqlColumnDefinition? _lowerTableColumn(SqlGreen node, [SqlDialect? dialect]) {
  final column = _lowerTransformColumn(node);
  if (column == null) return null;
  final defaultNode = firstOfKind(childrenOf(node), SqlSyn.columnDefault);
  final defaultExpression =
      defaultNode == null || dialect == null
          ? null
          : _lowerFirstExpression(childrenOf(defaultNode), dialect);
  if (defaultNode != null && defaultExpression == null) return null;
  final generatedNode = firstOfKind(childrenOf(node), SqlSyn.generatedColumn);
  final identityNode = firstOfKind(childrenOf(node), SqlSyn.identityColumn);
  final generation =
      generatedNode != null
          ? _lowerGeneratedColumn(generatedNode, dialect)
          : identityNode != null
          ? _lowerIdentityColumn(identityNode)
          : null;
  if ((generatedNode != null || identityNode != null) && generation == null) {
    return null;
  }
  final constraints = <SqlConstraint>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) != SqlSyn.columnConstraintDefinition) continue;
    final constraint =
        dialect == null ? null : _lowerConstraint(child, dialect);
    if (constraint == null) return null;
    constraints.add(constraint);
  }
  return SqlColumnDefinition(
    column.name,
    column.type,
    notNull: column.notNull,
    comment: column.comment,
    defaultExpression: defaultExpression,
    generation: generation,
    constraints: constraints,
  );
}

SqlGeneration? _lowerGeneratedColumn(SqlGreen node, SqlDialect? dialect) {
  if (dialect == null) return null;
  final expression = _lowerFirstExpression(childrenOf(node), dialect);
  return expression == null ? null : SqlGeneratedColumn(expression);
}

SqlGeneration? _lowerIdentityColumn(SqlGreen node) {
  final children = childrenOf(node);
  final spec = firstOfKind(children, SqlSyn.identityColSpec);
  final options = <SqlSequenceOption>[];
  if (spec != null) {
    for (final child in childrenOf(spec)) {
      if (syntaxKindOf(child) != SqlSyn.sequenceGeneratorOption) continue;
      final optionChildren = childrenOf(child);
      final valueNode = firstOfKind(
        optionChildren,
        SqlSyn.sequenceGeneratorStartOrStep,
      );
      if (valueNode == null) return null;
      options.add(
        SqlSequenceOption(
          hasKeyword(optionChildren, 'start')
              ? SqlSequenceOptionKind.startWith
              : SqlSequenceOptionKind.incrementBy,
          GreenNodeOps.toSource(valueNode).trim(),
        ),
      );
    }
  }
  return SqlIdentityColumn(
    always: hasKeyword(children, 'always'),
    byDefault: hasKeyword(children, 'default'),
    options: options,
  );
}

/// Lower a `query` node: a body plus the query-level organization.
SqlQuery? lowerQuery(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  SqlGreen? bodyNode;
  for (final child in children) {
    final kind = syntaxKindOf(child);
    if (kind == SqlSyn.ctes || kind == SqlSyn.queryOrganization) continue;
    bodyNode = child;
    break;
  }
  final body = bodyNode == null ? null : _lowerQueryBody(bodyNode, dialect);
  if (body == null) return null;
  final ctesNode = firstOfKind(children, SqlSyn.ctes);
  final ctes = ctesNode == null ? null : _lowerCtes(ctesNode, dialect);
  if (ctesNode != null && ctes == null) return null;
  final fullBody =
      ctes == null ? body : SqlWith(ctes.ctes, body, recursive: ctes.recursive);
  final organization = firstOfKind(children, SqlSyn.queryOrganization);
  final organizationChildren =
      organization == null ? const <SqlGreen>[] : childrenOf(organization);
  return SqlQuery(
    body: fullBody,
    dialect: dialect,
    orderBy: _lowerSortKeys(organizationChildren, dialect),
    clusterBy: _lowerClauseExpressions(
      organizationChildren,
      SqlSyn.clusterByClause,
      dialect,
    ),
    distributeBy: _lowerClauseExpressions(
      organizationChildren,
      SqlSyn.distributeByClause,
      dialect,
    ),
    sortBy: _lowerSortKeysOf(
      organizationChildren,
      SqlSyn.sortByClause,
      dialect,
    ),
    limit: _lowerLimit(organizationChildren, dialect),
    offset: _lowerOffset(organizationChildren, dialect),
  );
}

({List<SqlCte> ctes, bool recursive})? _lowerCtes(
  SqlGreen node,
  SqlDialect dialect,
) {
  final ctes = <SqlCte>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) != SqlSyn.namedQuery) continue;
    final cte = _lowerCte(child, dialect);
    if (cte == null) return null;
    ctes.add(cte);
  }
  if (ctes.isEmpty) return null;
  return (ctes: ctes, recursive: hasKeyword(childrenOf(node), 'recursive'));
}

SqlCte? _lowerCte(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (name == null || query == null) return null;
  final maxText = firstTextOfKind(children, SqlTok.number);
  final maxRecursion = maxText == null ? null : int.tryParse(maxText);
  if (maxText != null && maxRecursion == null) return null;
  return SqlCte(
    name,
    query,
    columns: _lowerColumnNames(firstOfKind(children, SqlSyn.columnList)),
    maxRecursionLevel: maxRecursion,
  );
}

SqlQueryBody? _lowerQueryBody(SqlGreen node, SqlDialect dialect) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.statement:
      return _lowerSelectBody(node, dialect);
    case SqlSyn.transform:
      return _lowerTransformBody(node, dialect);
    case SqlSyn.fromStatement:
      return _lowerFromStatement(node, dialect);
    case SqlSyn.setOperation:
      return _lowerSetOperation(node, dialect);
    case SqlSyn.tableQuery:
      final name = firstOfKind(childrenOf(node), SqlSyn.qualifiedName);
      final lowered = name == null ? null : _lowerName(name);
      return lowered == null ? null : SqlTableQuery(lowered);
    case SqlSyn.inlineTable:
      final table = _lowerInlineTable(node, dialect);
      return table == null
          ? null
          : SqlInlineTableQuery(table.rows, table.alias, table.columnAliases);
    case SqlSyn.parenQuery:
      final query = firstOfKind(childrenOf(node), SqlSyn.query);
      final lowered = query == null ? null : lowerQuery(query, dialect);
      return lowered == null ? null : SqlParenthesizedQuery(lowered);
    case SqlSyn.pipe:
      final children = childrenOf(node);
      final inputNode = children.isEmpty ? null : children.first;
      final input =
          inputNode == null ? null : _lowerQueryBody(inputNode, dialect);
      final right = children.length < 3 ? null : children.last;
      final operator =
          right == null ? null : _lowerPipeOperator(right, dialect);
      return input == null || operator == null
          ? null
          : SqlPipe(input, operator);
    case SqlSyn.pipeSetOperation:
      return _lowerPipeSetOperation(node, dialect);
    default:
      return null;
  }
}

SqlSetOperation? _lowerSetOperation(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final bodies = <SqlGreen>[];
  SqlSetOperationKind? kind;
  for (final child in children) {
    final childKind = syntaxKindOf(child);
    if (childKind == SqlSyn.statement ||
        childKind == SqlSyn.transform ||
        childKind == SqlSyn.fromStatement ||
        childKind == SqlSyn.setOperation ||
        childKind == SqlSyn.tableQuery ||
        childKind == SqlSyn.inlineTable ||
        childKind == SqlSyn.parenQuery ||
        childKind == SqlSyn.pipe ||
        childKind == SqlSyn.pipeSetOperation) {
      bodies.add(child);
      continue;
    }
    final text = significantText(child)?.toLowerCase();
    kind ??= switch (text) {
      'union' => SqlSetOperationKind.union,
      'intersect' => SqlSetOperationKind.intersect,
      'except' || 'minus' => SqlSetOperationKind.except,
      _ => null,
    };
  }
  if (bodies.length < 2 || kind == null) return null;
  final left = _lowerQueryBody(bodies[0], dialect);
  final right = _lowerQueryBody(bodies[1], dialect);
  if (left == null || right == null) return null;
  return SqlSetOperation(kind, left, right, all: hasKeyword(children, 'all'));
}

SqlQueryBody? _lowerPipeSetOperation(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final bodies = <SqlGreen>[];
  SqlSetOperationKind? kind;
  for (final child in children) {
    final childKind = syntaxKindOf(child);
    if (childKind == SqlSyn.statement ||
        childKind == SqlSyn.transform ||
        childKind == SqlSyn.fromStatement ||
        childKind == SqlSyn.setOperation ||
        childKind == SqlSyn.tableQuery ||
        childKind == SqlSyn.inlineTable ||
        childKind == SqlSyn.parenQuery ||
        childKind == SqlSyn.pipe ||
        childKind == SqlSyn.pipeSetOperation) {
      bodies.add(child);
      continue;
    }
    final text = significantText(child)?.toLowerCase();
    kind ??= switch (text) {
      'union' => SqlSetOperationKind.union,
      'intersect' => SqlSetOperationKind.intersect,
      'except' || 'minus' => SqlSetOperationKind.except,
      _ => null,
    };
  }
  if (bodies.length < 2 || kind == null) return null;
  final left = _lowerQueryBody(bodies[0], dialect);
  final right = _lowerQueryBody(bodies[1], dialect);
  if (left == null || right == null) return null;
  return SqlSetOperation(kind, left, right, all: hasKeyword(children, 'all'));
}

SqlPipeOperator? _lowerPipeOperator(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  switch (syntaxKindOf(node)) {
    case SqlSyn.pipeSelect:
      final select = firstOfKind(children, SqlSyn.selectClause);
      if (select == null) return null;
      final groupBy = firstOfKind(children, SqlSyn.groupByClause);
      return SqlPipeSelect(
        _lowerQuantifier(select),
        _lowerSelectItems(select, dialect),
        groupBy:
            groupBy == null ? const [] : lowerGroupingClause(groupBy, dialect),
        windows: _lowerNamedWindows(children, dialect),
      );
    case SqlSyn.pipeExtend:
      return SqlPipeExtend(_lowerSelectItemChildren(children, dialect));
    case SqlSyn.pipeSet:
      final assignments = <SqlAssignment>[];
      for (final child in children) {
        if (syntaxKindOf(child) != SqlSyn.pipeAssignment) continue;
        final assignment = _lowerAssignment(child, dialect);
        if (assignment == null) return null;
        assignments.add(assignment);
      }
      return SqlPipeSet(assignments);
    case SqlSyn.pipeDrop:
      final names = <SqlName>[];
      final listNode = firstOfKind(children, SqlSyn.multipartIdentifierList);
      final nameChildren = listNode == null ? children : childrenOf(listNode);
      for (final child in nameChildren) {
        if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
        final name = _lowerName(child);
        if (name == null) return null;
        names.add(name);
      }
      return SqlPipeDrop(names);
    case SqlSyn.pipeAlias:
      final nested = firstOfKind(children, SqlSyn.pipeAlias);
      if (nested != null) {
        final text = firstTextOfKind(childrenOf(nested), SqlTok.string);
        return text == null
            ? null
            : SqlPipeAlias(decodeIdentifier(decodeStringLiteral(text)));
      }
      final alias = firstTextOfKind(children, SqlTok.identifier);
      return alias == null ? null : SqlPipeAlias(decodeIdentifier(alias));
    case SqlSyn.whereClause:
      final condition = _lowerFirstExpression(children, dialect);
      return condition == null ? null : SqlPipeWhere(condition);
    case SqlSyn.join:
      return _lowerPipeJoin(node, dialect);
    case SqlSyn.queryOrganization:
      final orderBy = _lowerSortKeys(children, dialect);
      final clusterBy = _lowerClauseExpressions(
        children,
        SqlSyn.clusterByClause,
        dialect,
      );
      final distributeBy = _lowerClauseExpressions(
        children,
        SqlSyn.distributeByClause,
        dialect,
      );
      final sortBy = _lowerSortKeysOf(children, SqlSyn.sortByClause, dialect);
      final limit = _lowerLimit(children, dialect);
      final offset = _lowerOffset(children, dialect);
      if (orderBy.isNotEmpty) return SqlPipeOrderBy(orderBy);
      if (clusterBy.isNotEmpty) return SqlPipeClusterBy(clusterBy);
      if (sortBy.isNotEmpty) {
        return SqlPipeSortBy(sortBy, distributeBy: distributeBy);
      }
      if (distributeBy.isNotEmpty) return SqlPipeDistributeBy(distributeBy);
      if (limit != null) return SqlPipeLimit(limit, offset: offset);
      return offset == null ? null : SqlPipeOffset(offset);
    case SqlSyn.pipeAggregate:
      final items = _lowerSelectItemChildren(children, dialect);
      final groupBy = firstOfKind(children, SqlSyn.groupByClause);
      return SqlPipeAggregate(
        items,
        groupBy:
            groupBy == null ? const [] : lowerGroupingClause(groupBy, dialect),
      );
    case SqlSyn.pivotClause:
      final pivot = _lowerPivot(node, dialect);
      return pivot == null ? null : SqlPipePivot(pivot);
    case SqlSyn.unpivotClause:
      final unpivot = _lowerUnpivot(node, dialect);
      return unpivot == null ? null : SqlPipeUnpivot(unpivot);
    case SqlSyn.sample:
      final sample = _lowerSample(node, dialect);
      return sample == null ? null : SqlPipeSample(sample);
    default:
      return null;
  }
}

SqlAssignment? _lowerAssignment(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final name = nameNode == null ? null : _lowerName(nameNode);
  final expression =
      children.isEmpty ? null : lowerExpression(children.last, dialect);
  return name == null || expression == null
      ? null
      : SqlAssignment(name, expression);
}

SqlPipeJoin? _lowerPipeJoin(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final rightNode = firstOfKind(children, SqlSyn.relationPrimary);
  if (rightNode == null) return null;
  final right = _lowerRelationPrimary(rightNode, dialect);
  if (right == null) return null;
  var kind = SqlJoinKind.inner;
  final type = firstOfKind(children, SqlSyn.joinType);
  if (type != null) {
    final typeChildren = childrenOf(type);
    if (hasKeyword(typeChildren, 'cross')) {
      kind = SqlJoinKind.cross;
    } else if (hasKeyword(typeChildren, 'semi')) {
      kind = SqlJoinKind.semi;
    } else if (hasKeyword(typeChildren, 'anti')) {
      kind = SqlJoinKind.anti;
    } else if (hasKeyword(typeChildren, 'left')) {
      kind = SqlJoinKind.left;
    } else if (hasKeyword(typeChildren, 'right')) {
      kind = SqlJoinKind.right;
    } else if (hasKeyword(typeChildren, 'full')) {
      kind = SqlJoinKind.full;
    }
  }
  final criteriaNode = firstOfKind(children, SqlSyn.joinCriteria);
  final criteria =
      criteriaNode == null ? null : _lowerJoinCriteria(criteriaNode, dialect);
  if (criteriaNode != null && criteria == null) return null;
  final nearestNode = firstOfKind(children, SqlSyn.nearestByClause);
  final nearest =
      nearestNode == null ? null : _lowerNearestBy(nearestNode, dialect);
  if (nearestNode != null && nearest == null) return null;
  return SqlPipeJoin(
    kind,
    right,
    natural: hasKeyword(children, 'natural'),
    lateral: hasKeyword(children, 'lateral'),
    criteria: criteria,
    nearest: nearest,
  );
}

List<SqlSelectItem> _lowerSelectItemChildren(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final items = <SqlSelectItem>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.selectItem) continue;
    final item = _lowerSelectItem(child, dialect);
    if (item != null) items.add(item);
  }
  return items;
}

SqlTransform? _lowerTransformBody(SqlGreen node, SqlDialect dialect) {
  final clauses = childrenOf(node);
  final clause = firstOfKind(clauses, SqlSyn.transformClause);
  if (clause == null) return null;
  return _lowerTransformClause(
    clause,
    dialect,
    from: _lowerFrom(clauses, dialect),
    where: _lowerClauseExpression(clauses, SqlSyn.whereClause, dialect),
    groupBy: _lowerGroupBy(clauses, dialect),
    having: _lowerClauseExpression(clauses, SqlSyn.havingClause, dialect),
    windows: _lowerNamedWindows(clauses, dialect),
    lateralViews: _lowerLateralViews(clauses, dialect),
  );
}

SqlFromStatement? _lowerFromStatement(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final from = _lowerFrom(children, dialect);
  if (from == null) return null;
  final bodies = <SqlFromStatementBody>[];
  for (final child in children) {
    switch (syntaxKindOf(child)) {
      case SqlSyn.fromSelectBody:
        final body = _lowerFromSelectBody(child, dialect);
        if (body == null) return null;
        bodies.add(body);
      case SqlSyn.fromTransformBody:
        final body = _lowerFromTransformBody(child, dialect);
        if (body == null) return null;
        bodies.add(body);
      default:
        continue;
    }
  }
  return SqlFromStatement(
    from,
    lateralViews: _lowerLateralViews(children, dialect),
    bodies: bodies,
  );
}

SqlFromSelectBody? _lowerFromSelectBody(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final select = firstOfKind(children, SqlSyn.selectClause);
  if (select == null) return null;
  final body = SqlSelect(
    quantifier: _lowerQuantifier(select),
    items: _lowerSelectItems(select, dialect),
    where: _lowerClauseExpression(children, SqlSyn.whereClause, dialect),
    groupBy: _lowerGroupBy(children, dialect),
    having: _lowerClauseExpression(children, SqlSyn.havingClause, dialect),
    windows: _lowerNamedWindows(children, dialect),
    lateralViews: _lowerLateralViews(children, dialect),
    qualify: _lowerClauseExpression(children, SqlSyn.qualifyClause, dialect),
  );
  final organization = firstOfKind(children, SqlSyn.queryOrganization);
  final organizationChildren =
      organization == null ? const <SqlGreen>[] : childrenOf(organization);
  return SqlFromSelectBody(
    body,
    orderBy: _lowerSortKeys(organizationChildren, dialect),
    clusterBy: _lowerClauseExpressions(
      organizationChildren,
      SqlSyn.clusterByClause,
      dialect,
    ),
    distributeBy: _lowerClauseExpressions(
      organizationChildren,
      SqlSyn.distributeByClause,
      dialect,
    ),
    sortBy: _lowerSortKeysOf(
      organizationChildren,
      SqlSyn.sortByClause,
      dialect,
    ),
    limit: _lowerLimit(organizationChildren, dialect),
    offset: _lowerOffset(organizationChildren, dialect),
  );
}

SqlFromTransformBody? _lowerFromTransformBody(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final clause = firstOfKind(children, SqlSyn.transformClause);
  if (clause == null) return null;
  final transform = _lowerTransformClause(
    clause,
    dialect,
    where: _lowerClauseExpression(children, SqlSyn.whereClause, dialect),
  );
  if (transform == null) return null;
  final organization = firstOfKind(children, SqlSyn.queryOrganization);
  final organizationChildren =
      organization == null ? const <SqlGreen>[] : childrenOf(organization);
  return SqlFromTransformBody(
    transform,
    orderBy: _lowerSortKeys(organizationChildren, dialect),
    clusterBy: _lowerClauseExpressions(
      organizationChildren,
      SqlSyn.clusterByClause,
      dialect,
    ),
    distributeBy: _lowerClauseExpressions(
      organizationChildren,
      SqlSyn.distributeByClause,
      dialect,
    ),
    sortBy: _lowerSortKeysOf(
      organizationChildren,
      SqlSyn.sortByClause,
      dialect,
    ),
    limit: _lowerLimit(organizationChildren, dialect),
    offset: _lowerOffset(organizationChildren, dialect),
  );
}

/// Lower a transform clause with the body clauses supplied by the caller.
///
/// The ordinary transform query specification supplies FROM, GROUP BY, HAVING,
/// WINDOW, and lateral views; the FROM-statement transform body supplies only
/// the WHERE clause because the FROM is at the statement level.
SqlTransform? _lowerTransformClause(
  SqlGreen clause,
  SqlDialect dialect, {
  SqlFrom? from,
  SqlExpression? where,
  List<SqlGrouping> groupBy = const [],
  SqlExpression? having,
  List<SqlNamedWindow> windows = const [],
  List<SqlLateralView> lateralViews = const [],
}) {
  final children = childrenOf(clause);
  final head = firstOfKind(children, SqlSyn.transformHead);
  final kind = head == null ? null : _lowerTransformKind(head);
  final expressionsNode =
      head == null
          ? null
          : firstOfKind(childrenOf(head), SqlSyn.transformExpressions);
  final expressions =
      expressionsNode == null
          ? null
          : _lowerExpressions(childrenOf(expressionsNode), dialect);
  final usingNode = firstOfKind(children, SqlSyn.transformUsing);
  final script =
      usingNode == null
          ? null
          : firstTextOfKind(childrenOf(usingNode), SqlTok.string);
  if (kind == null ||
      expressions == null ||
      expressions.isEmpty ||
      script == null) {
    return null;
  }
  final usingIndex = children.indexOf(usingNode!);
  final inputRowFormat = _rowFormatBefore(children, usingIndex);
  final outputRowFormat = _rowFormatAfter(children, usingIndex);
  final outputNode = firstOfKind(children, SqlSyn.transformOutput);
  final output = outputNode == null ? null : _lowerTransformOutput(outputNode);
  if (outputNode != null && output == null) return null;
  final writer = firstOfKind(children, SqlSyn.transformRecordWriter);
  final reader = firstOfKind(children, SqlSyn.transformRecordReader);
  return SqlTransform(
    kind: kind,
    expressions: expressions,
    script: decodeStringLiteral(script),
    inputRowFormat: inputRowFormat,
    recordWriter: writer == null ? null : _firstStringValue(writer),
    output: output,
    outputRowFormat: outputRowFormat,
    recordReader: reader == null ? null : _firstStringValue(reader),
    from: from,
    where: where,
    groupBy: groupBy,
    having: having,
    windows: windows,
    lateralViews: lateralViews,
  );
}

/// Lower the `LATERAL VIEW` clauses, in source order.
List<SqlLateralView> _lowerLateralViews(
  List<SqlGreen> clauses,
  SqlDialect dialect,
) {
  final views = <SqlLateralView>[];
  for (final clause in clauses) {
    if (syntaxKindOf(clause) != SqlSyn.lateralView) continue;
    final view = _lowerLateralView(clause, dialect);
    if (view == null) return const [];
    views.add(view);
  }
  return views;
}

SqlLateralView? _lowerLateralView(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final generatorNode = firstOfKind(children, SqlSyn.functionCall);
  final generator =
      generatorNode == null ? null : lowerExpression(generatorNode, dialect);
  if (generator == null) return null;
  final names = <String>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
    final name = _lowerIdentifierName(child);
    if (name == null) return null;
    names.add(name);
  }
  if (names.isEmpty) return null;
  return SqlLateralView(
    outer: hasKeyword(children, 'outer'),
    generator: generator,
    tableAlias: names.first,
    columns: names.skip(1).toList(growable: false),
  );
}

SqlTransformKind? _lowerTransformKind(SqlGreen head) {
  for (final child in childrenOf(head)) {
    final token = significantToken(child);
    if (token == null || token.kind != SqlTok.keyword) continue;
    switch (token.text.toLowerCase()) {
      case 'transform':
        return SqlTransformKind.transform;
      case 'map':
        return SqlTransformKind.map;
      case 'reduce':
        return SqlTransformKind.reduce;
    }
  }
  return null;
}

/// The first `ROW FORMAT` before the `USING` clause.
SqlRowFormat? _rowFormatBefore(List<SqlGreen> children, int usingIndex) {
  for (var index = 0; index < usingIndex; index++) {
    final format = _rowFormatOrNull(children[index]);
    if (format != null) return format;
  }
  return null;
}

/// The first `ROW FORMAT` after the `USING` clause.
SqlRowFormat? _rowFormatAfter(List<SqlGreen> children, int usingIndex) {
  for (var index = usingIndex + 1; index < children.length; index++) {
    final format = _rowFormatOrNull(children[index]);
    if (format != null) return format;
  }
  return null;
}

SqlRowFormat? _rowFormatOrNull(SqlGreen node) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.rowFormatSerde:
      return _lowerRowFormatSerde(node);
    case SqlSyn.rowFormatDelimited:
      return _lowerRowFormatDelimited(node);
    default:
      return null;
  }
}

SqlSerdeRowFormat? _lowerRowFormatSerde(SqlGreen node) {
  final children = childrenOf(node);
  final raw = firstTextOfKind(children, SqlTok.string);
  if (raw == null) return null;
  final propertiesNode = firstOfKind(children, SqlSyn.propertyList);
  return SqlSerdeRowFormat(
    decodeStringLiteral(raw),
    properties:
        propertiesNode == null ? const [] : _lowerProperties(propertiesNode),
  );
}

List<SqlSerdeProperty> _lowerProperties(SqlGreen node) {
  final properties = <SqlSerdeProperty>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) != SqlSyn.property) continue;
    final property = _lowerProperty(child);
    if (property == null) return const [];
    properties.add(property);
  }
  return properties;
}

SqlSerdeProperty? _lowerProperty(SqlGreen node) {
  final children = childrenOf(node);
  String? key;
  String? value;
  SqlParameterMarker? valueParameter;
  var hasEquals = false;
  var keySeen = false;
  for (final child in children) {
    if (!keySeen && syntaxKindOf(child) == SqlSyn.propertyKey) {
      key = _propertyKeyText(child);
      keySeen = true;
      continue;
    }
    final kind = syntaxKindOf(child);
    if (keySeen && kind == SqlSyn.stringLiteral) {
      final lowered = _lowerStringLiteral(childrenOf(child));
      if (lowered is SqlString) {
        value = lowered.value;
      } else if (lowered is SqlStringLit) {
        final strings = <String>[];
        for (final part in lowered.parts) {
          if (part is SqlString) {
            strings.add(part.value);
          } else if (part is SqlParameterMarker) {
            valueParameter ??= part;
          }
        }
        if (strings.isNotEmpty) value = strings.join();
      } else if (lowered is SqlParameterMarker) {
        valueParameter = lowered;
      } else {
        return null;
      }
      continue;
    }
    if (keySeen &&
        (kind == SqlSyn.parameterMarker ||
            kind == SqlSyn.namedParameterMarker)) {
      final marker = lowerExpression(child, SqlDialect.spark);
      if (marker is! SqlParameterMarker) return null;
      valueParameter = marker;
      continue;
    }
    final token = significantToken(child);
    if (token == null) continue;
    if (!keySeen) {
      key =
          token.kind == SqlTok.string
              ? decodeStringLiteral(token.text)
              : decodeIdentifier(token.text);
      keySeen = true;
      continue;
    }
    if (token.kind == SqlTok.eq) {
      hasEquals = true;
      continue;
    }
    value =
        token.kind == SqlTok.string
            ? decodeStringLiteral(token.text)
            : token.text;
  }
  return key == null
      ? null
      : SqlSerdeProperty(
        key,
        value: value,
        hasEquals: hasEquals,
        valueParameter: valueParameter,
      );
}

String? _propertyKeyText(SqlGreen node) {
  final parts = <String>[];
  for (final child in childrenOf(node)) {
    final token = significantToken(child);
    if (token == null || token.kind != SqlTok.identifier) continue;
    parts.add(decodeIdentifier(token.text));
  }
  return parts.isEmpty ? null : parts.join('.');
}

SqlDelimitedRowFormat _lowerRowFormatDelimited(SqlGreen node) {
  String? fields;
  String? escaped;
  String? collectionItems;
  String? keys;
  String? lines;
  String? nullValue;
  for (final option in childrenOf(node)) {
    if (syntaxKindOf(option) != SqlSyn.rowFormatOption) continue;
    final children = childrenOf(option);
    final first = children.isEmpty ? null : significantToken(children.first);
    final word = first?.text.toLowerCase();
    final values = <String>[];
    for (final child in children) {
      final token = significantToken(child);
      if (token == null || token.kind != SqlTok.string) continue;
      values.add(decodeStringLiteral(token.text));
    }
    if (values.isEmpty) continue;
    switch (word) {
      case 'fields':
        fields = values.first;
        if (values.length > 1) escaped = values[1];
      case 'collection':
        collectionItems = values.first;
      case 'map':
        keys = values.first;
      case 'lines':
        lines = values.first;
      case 'null':
        nullValue = values.first;
    }
  }
  return SqlDelimitedRowFormat(
    fieldsTerminatedBy: fields,
    escapedBy: escaped,
    collectionItemsTerminatedBy: collectionItems,
    keysTerminatedBy: keys,
    linesSeparatedBy: lines,
    nullDefinedAs: nullValue,
  );
}

SqlTransformOutput? _lowerTransformOutput(SqlGreen node) {
  final children = childrenOf(node);
  final parenthesized = children.any(
    (child) => significantToken(child)?.kind == SqlTok.lparen,
  );
  final identifiers = firstOfKind(children, SqlSyn.identifierSeq);
  if (identifiers != null) {
    final names = <String>[];
    for (final child in childrenOf(identifiers)) {
      if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
      final name = _lowerIdentifierName(child);
      if (name == null) return null;
      names.add(name);
    }
    return names.isEmpty
        ? null
        : SqlTransformIdentifiers(names, parenthesized: parenthesized);
  }
  final columnsNode = firstOfKind(children, SqlSyn.colTypeList);
  if (columnsNode == null) return null;
  final columns = <SqlTransformColumn>[];
  for (final child in childrenOf(columnsNode)) {
    if (syntaxKindOf(child) != SqlSyn.colType) continue;
    final column = _lowerTransformColumn(child);
    if (column == null) return null;
    columns.add(column);
  }
  return columns.isEmpty
      ? null
      : SqlTransformColumns(columns, parenthesized: parenthesized);
}

SqlTransformColumn? _lowerTransformColumn(SqlGreen node) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  final type = typeNode == null ? null : _lowerType(typeNode);
  if (name == null || type == null) return null;
  final commentNode = firstOfKind(children, SqlSyn.commentSpec);
  final commentText =
      commentNode == null
          ? null
          : firstTextOfKind(childrenOf(commentNode), SqlTok.string);
  return SqlTransformColumn(
    name,
    type,
    notNull:
        hasKeyword(children, 'not') ||
        firstTextOfKind(children, SqlTok.bang) != null,
    comment: commentText == null ? null : decodeStringLiteral(commentText),
  );
}

String? _firstStringValue(SqlGreen node) {
  final raw = firstTextOfKind(childrenOf(node), SqlTok.string);
  return raw == null ? null : decodeStringLiteral(raw);
}

SqlSelect? _lowerSelectBody(SqlGreen statement, SqlDialect dialect) {
  final clauses = childrenOf(statement);
  final select = firstOfKind(clauses, SqlSyn.selectClause);
  if (select == null) return null;
  return SqlSelect(
    quantifier: _lowerQuantifier(select),
    items: _lowerSelectItems(select, dialect),
    from: _lowerFrom(clauses, dialect),
    where: _lowerClauseExpression(clauses, SqlSyn.whereClause, dialect),
    groupBy: _lowerGroupBy(clauses, dialect),
    having: _lowerClauseExpression(clauses, SqlSyn.havingClause, dialect),
    windows: _lowerNamedWindows(clauses, dialect),
    lateralViews: _lowerLateralViews(clauses, dialect),
    qualify: _lowerClauseExpression(clauses, SqlSyn.qualifyClause, dialect),
  );
}

SqlQuantifier _lowerQuantifier(SqlGreen selectClause) {
  final children = childrenOf(selectClause);
  if (hasKeyword(children, 'distinct')) return SqlQuantifier.distinct;
  if (hasKeyword(children, 'all')) return SqlQuantifier.all;
  return SqlQuantifier.none;
}

SqlLimit? _lowerLimit(List<SqlGreen> clauses, SqlDialect dialect) {
  final clause = firstOfKind(clauses, SqlSyn.limitClause);
  if (clause == null) return null;
  final children = childrenOf(clause);
  if (hasKeyword(children, 'all')) return const SqlLimitAll();
  final expression = _lowerFirstExpression(children, dialect);
  return expression == null ? null : SqlLimitExpression(expression);
}

SqlOffset? _lowerOffset(List<SqlGreen> clauses, SqlDialect dialect) {
  final clause = firstOfKind(clauses, SqlSyn.offsetClause);
  if (clause == null) return null;
  final expression = _lowerFirstExpression(childrenOf(clause), dialect);
  return expression == null ? null : SqlOffset(expression);
}

List<SqlSelectItem> _lowerSelectItems(
  SqlGreen selectClause,
  SqlDialect dialect,
) {
  final items = <SqlSelectItem>[];
  for (final child in childrenOf(selectClause)) {
    if (syntaxKindOf(child) != SqlSyn.selectItem) continue;
    final item = _lowerSelectItem(child, dialect);
    if (item != null) items.add(item);
  }
  return items;
}

SqlSelectItem? _lowerSelectItem(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final star = firstOfKind(children, SqlSyn.starExpr);
  if (star != null) {
    final qualifier = _lowerStarQualifier(star);
    return SqlStarItem(qualifier, _lowerExcluded(star));
  }
  final expression = _lowerFirstExpression(children, dialect);
  if (expression == null) return null;
  final aliasList = firstOfKind(children, SqlSyn.aliasList);
  if (aliasList != null) {
    final names = <String>[];
    for (final child in childrenOf(aliasList)) {
      if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
      final name = _lowerIdentifierName(child);
      if (name == null) return null;
      names.add(name);
    }
    return names.isEmpty
        ? null
        : SqlExpressionItem(SqlMultiAlias(expression, names));
  }
  return SqlExpressionItem(expression, _lowerAlias(children));
}

SqlName? _lowerStarQualifier(SqlGreen star) {
  final name = firstOfKind(childrenOf(star), SqlSyn.qualifiedName);
  return name == null ? null : _lowerName(name);
}

List<SqlName> _lowerExcluded(SqlGreen star) {
  final clause = firstOfKind(childrenOf(star), SqlSyn.exceptClause);
  if (clause == null) return const [];
  final names = <SqlName>[];
  for (final child in childrenOf(clause)) {
    if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
    final name = _lowerName(child);
    if (name != null) names.add(name);
  }
  return names;
}

SqlName? _lowerName(SqlGreen node) {
  final parts = <String>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) == SqlSyn.identifierName) {
      final name = _lowerIdentifierName(child);
      if (name != null) parts.add(name);
      continue;
    }
    final token = significantToken(child);
    if (token != null && token.kind == SqlTok.identifier) {
      parts.add(decodeIdentifier(token.text));
    }
  }
  return parts.isEmpty ? null : SqlName(parts);
}

String? _lowerAlias(List<SqlGreen> children) => _lowerAliasNode(children);

SqlFrom? _lowerFrom(List<SqlGreen> clauses, SqlDialect dialect) {
  final from = firstOfKind(clauses, SqlSyn.fromClause);
  if (from == null) return null;
  final list = firstOfKind(childrenOf(from), SqlSyn.relationList);
  if (list == null) return null;
  final relations = <SqlRelation>[];
  for (final child in childrenOf(list)) {
    if (syntaxKindOf(child) != SqlSyn.relation) continue;
    final relation = _lowerRelation(child, dialect);
    if (relation == null) return null;
    relations.add(relation);
  }
  return relations.isEmpty ? null : SqlFrom(relations);
}

SqlRelation? _lowerRelation(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final primary = firstOfKind(children, SqlSyn.relationPrimary);
  if (primary == null) return null;
  final primaryRelation = _lowerRelationPrimary(primary, dialect);
  if (primaryRelation == null) return null;
  var relation = primaryRelation;
  if (hasKeyword(children, 'lateral')) {
    relation = SqlLateralRelation(relation);
  }
  for (final child in children) {
    switch (syntaxKindOf(child)) {
      case SqlSyn.join:
        final joined = _lowerJoin(child, relation, dialect);
        if (joined == null) return null;
        relation = joined;
      case SqlSyn.pivotClause:
        final pivot = _lowerPivot(child, dialect);
        if (pivot == null) return null;
        relation = SqlPivotRelation(relation, pivot);
      case SqlSyn.unpivotClause:
        final unpivot = _lowerUnpivot(child, dialect);
        if (unpivot == null) return null;
        relation = SqlUnpivotRelation(relation, unpivot);
      default:
        break;
    }
  }
  return relation;
}

SqlRelation? _lowerRelationPrimary(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  SqlRelation? base;
  final stream = firstOfKind(children, SqlSyn.streamRelation);
  final changelog = firstOfKind(children, SqlSyn.changelogRelation);
  final inline = firstOfKind(children, SqlSyn.inlineTable);
  final function = firstOfKind(children, SqlSyn.tableFunction);
  final query = firstOfKind(children, SqlSyn.query);
  final nested = firstOfKind(children, SqlSyn.relation);
  final name = firstOfKind(children, SqlSyn.qualifiedName);
  if (stream != null) {
    base = _lowerStreamRelation(stream, dialect);
  } else if (changelog != null) {
    base = _lowerChangelogRelation(changelog, dialect);
  } else if (inline != null) {
    base = _lowerInlineTable(inline, dialect);
  } else if (function != null) {
    base = _lowerTableFunctionRelation(function, dialect);
  } else if (query != null) {
    final subquery = lowerQuery(query, dialect);
    base =
        subquery == null
            ? null
            : SqlSubquery(subquery, _lowerTableAlias(children));
  } else if (nested != null) {
    final relation = _lowerRelation(nested, dialect);
    if (relation != null) {
      final alias = _lowerTableAlias(children);
      base = alias == null ? relation : SqlAliasedRelation(relation, alias);
    }
  } else if (name != null) {
    final lowered = _lowerName(name);
    final temporalNode = firstOfKind(children, SqlSyn.temporalClause);
    final optionsNode = firstOfKind(children, SqlSyn.relationOptions);
    final temporal =
        temporalNode == null
            ? null
            : _lowerTemporalClause(temporalNode, dialect);
    if (temporalNode != null && temporal == null) return null;
    final options =
        optionsNode == null ? null : _lowerRelationOptions(optionsNode);
    if (optionsNode != null && options == null) return null;
    base =
        lowered == null
            ? null
            : SqlTable(
              lowered,
              alias: _lowerTableAlias(children),
              temporal: temporal,
              options: options,
            );
  }
  if (base == null) return null;
  final sampleNode = firstOfKind(children, SqlSyn.sample);
  if (sampleNode != null) {
    final sample = _lowerSample(sampleNode, dialect);
    if (sample == null) return null;
    base = SqlSampledRelation(base, sample);
  }
  final watermarkNode = firstOfKind(children, SqlSyn.watermarkClause);
  if (watermarkNode != null) {
    final watermark = _lowerWatermarkClause(watermarkNode, dialect);
    if (watermark == null) return null;
    base = SqlWatermarkedRelation(base, watermark);
  }
  return base;
}

SqlRelation? _lowerStreamRelation(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final parenthesized = children.any(
    (child) => significantToken(child)?.kind == SqlTok.lparen,
  );
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final callNode = firstOfKind(children, SqlSyn.tableFunctionCall);
  final wrapper = firstOfKind(children, SqlSyn.tableFunction);
  SqlRelation? source;
  if (nameNode != null) {
    final name = _lowerName(nameNode);
    if (name == null) return null;
    source = SqlTable(name, alias: _lowerTableAlias(children));
  } else if (callNode != null) {
    final call = _lowerTableFunctionCall(callNode, dialect);
    if (call == null) return null;
    source = SqlTableFunction(
      call.name,
      call.arguments,
      _lowerTableAlias(children),
    );
  } else if (wrapper != null) {
    final nestedCall = firstOfKind(
      childrenOf(wrapper),
      SqlSyn.tableFunctionCall,
    );
    if (nestedCall == null) return null;
    final call = _lowerTableFunctionCall(nestedCall, dialect);
    if (call == null) return null;
    source = SqlTableFunction(
      call.name,
      call.arguments,
      _lowerTableAlias(childrenOf(wrapper)),
    );
  } else {
    return null;
  }
  final changesNode = firstOfKind(children, SqlSyn.streamChangesClause);
  final changes =
      changesNode == null
          ? null
          : _lowerStreamChangesClause(changesNode, dialect);
  if (changesNode != null && changes == null) return null;
  final optionsNode = firstOfKind(children, SqlSyn.relationOptions);
  final options =
      optionsNode == null ? null : _lowerRelationOptions(optionsNode);
  if (optionsNode != null && options == null) return null;
  final wrapperChildren =
      wrapper == null ? const <SqlGreen>[] : childrenOf(wrapper);
  final identifiedNode =
      firstOfKind(children, SqlSyn.identifiedByClause) ??
      firstOfKind(wrapperChildren, SqlSyn.identifiedByClause);
  final identifiedBy =
      identifiedNode == null ? null : _lowerIdentifiedByClause(identifiedNode);
  if (identifiedNode != null && identifiedBy == null) return null;
  final watermarkNode =
      firstOfKind(children, SqlSyn.watermarkClause) ??
      firstOfKind(wrapperChildren, SqlSyn.watermarkClause);
  final watermark =
      watermarkNode == null
          ? null
          : _lowerWatermarkClause(watermarkNode, dialect);
  if (watermarkNode != null && watermark == null) return null;
  return SqlStreamRelation(
    source,
    parenthesized: parenthesized,
    changes: changes,
    options: options,
    identifiedBy: identifiedBy,
    watermark: watermark,
  );
}

SqlRelation? _lowerChangelogRelation(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final changesNode = firstOfKind(children, SqlSyn.changesClause);
  if (nameNode == null || changesNode == null) return null;
  final name = _lowerName(nameNode);
  if (name == null) return null;
  final changes = _lowerChangesClause(changesNode, dialect);
  if (changes == null) return null;
  final optionsNode = firstOfKind(children, SqlSyn.relationOptions);
  final options =
      optionsNode == null ? null : _lowerRelationOptions(optionsNode);
  if (optionsNode != null && options == null) return null;
  return SqlChangelogRelation(
    SqlTable(name, alias: _lowerTableAlias(children), options: options),
    changes,
  );
}

SqlTemporalClause? _lowerTemporalClause(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final kind = _temporalKindOf(children);
  if (kind == null) return null;
  final hasFor = hasKeyword(children, 'for');
  final versionNode = firstOfKind(children, SqlSyn.version);
  if (versionNode != null) {
    final version = _lowerVersion(versionNode);
    if (version == null) return null;
    return SqlTemporalClause(kind, forClause: hasFor, version: version);
  }
  final timestamp = _lowerFirstExpression(children, dialect);
  if (timestamp == null) return null;
  return SqlTemporalClause(kind, forClause: hasFor, timestamp: timestamp);
}

SqlVersion? _lowerVersion(SqlGreen node) {
  final number = firstTextOfKind(childrenOf(node), SqlTok.number);
  if (number != null) return SqlVersion(number, integer: true);
  SqlParameterMarker? parameter;
  final raws = <String>[];
  void collect(SqlGreen green) {
    if (green is GreenToken<SqlTok, SqlSyn>) {
      if (green.kind == SqlTok.string) raws.add(green.text);
      return;
    }
    if (green is GreenTree<SqlTok, SqlSyn>) {
      if (green.kind == SqlSyn.parameterMarker ||
          green.kind == SqlSyn.namedParameterMarker) {
        final lowered = lowerExpression(green, SqlDialect.spark);
        if (lowered is SqlParameterMarker) parameter = lowered;
        return;
      }
      for (final child in green.children) {
        collect(child);
      }
    }
  }

  collect(node);
  if (parameter != null) return SqlVersion.parameter(parameter!);
  if (raws.isEmpty) return null;
  return SqlVersion(raws.map(decodeStringLiteral).join(), integer: false);
}

SqlTemporalKind? _temporalKindOf(List<SqlGreen> children) {
  if (hasKeyword(children, 'system_version')) {
    return SqlTemporalKind.systemVersion;
  }
  if (hasKeyword(children, 'version')) return SqlTemporalKind.version;
  if (hasKeyword(children, 'system_time')) return SqlTemporalKind.systemTime;
  if (hasKeyword(children, 'timestamp')) return SqlTemporalKind.timestamp;
  return null;
}

SqlChangesClause? _lowerChangesClause(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final toIndex = children.indexWhere((child) => isKeyword(child, 'to'));
  final startChildren = toIndex == -1 ? children : children.sublist(0, toIndex);
  final endChildren =
      toIndex == -1 ? const <SqlGreen>[] : children.sublist(toIndex + 1);
  final start = _lowerChangesBound(startChildren, dialect);
  if (start == null) return null;
  final end =
      endChildren.isEmpty ? null : _lowerChangesBound(endChildren, dialect);
  if (endChildren.isNotEmpty && end == null) return null;
  return SqlChangesClause(start: start, end: end);
}

SqlChangesBound? _lowerChangesBound(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final kind = _temporalKindOf(children);
  if (kind == null) return null;
  final versionNode = firstOfKind(children, SqlSyn.version);
  final version = versionNode == null ? null : _lowerVersion(versionNode);
  final timestamp =
      versionNode == null ? _lowerFirstExpression(children, dialect) : null;
  if (version == null && timestamp == null) return null;
  final boundary =
      hasKeyword(children, 'inclusive')
          ? SqlChangesBoundary.inclusive
          : hasKeyword(children, 'exclusive')
          ? SqlChangesBoundary.exclusive
          : null;
  return SqlChangesBound(
    kind: kind,
    version: version,
    timestamp: timestamp,
    boundary: boundary,
  );
}

SqlStreamChangesClause? _lowerStreamChangesClause(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  if (!hasKeyword(children, 'from')) return const SqlStreamChangesClause();
  final start = _lowerChangesBound(children, dialect);
  return start == null ? null : SqlStreamChangesClause(start: start);
}

SqlWatermarkClause? _lowerWatermarkClause(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final namedNode = firstOfKind(children, SqlSyn.namedExpression);
  final column =
      namedNode == null
          ? null
          : _lowerFirstExpression(childrenOf(namedNode), dialect);
  SqlGreen? delayNode;
  for (final child in children) {
    if (syntaxKindOf(child) == SqlSyn.intervalLiteral) {
      delayNode = child;
      break;
    }
  }
  final delay = delayNode == null ? null : lowerExpression(delayNode, dialect);
  if (column == null || delay == null) return null;
  return SqlWatermarkClause(column, delay);
}

SqlIdentifiedByClause? _lowerIdentifiedByClause(SqlGreen node) {
  final nameNode = firstOfKind(childrenOf(node), SqlSyn.identifierName);
  if (nameNode == null) return null;
  final name = _lowerIdentifierName(nameNode);
  return name == null ? null : SqlIdentifiedByClause(name);
}

SqlRelationOptions? _lowerRelationOptions(SqlGreen node) {
  final list = firstOfKind(childrenOf(node), SqlSyn.propertyList);
  return list == null ? null : SqlRelationOptions(_lowerProperties(list));
}

SqlRelation? _lowerTableFunctionRelation(SqlGreen node, SqlDialect dialect) {
  final function = _lowerTableFunction(node, dialect);
  if (function == null) return null;
  SqlRelation relation = function;
  final identifiedNode = firstOfKind(
    childrenOf(node),
    SqlSyn.identifiedByClause,
  );
  if (identifiedNode != null) {
    final identified = _lowerIdentifiedByClause(identifiedNode);
    if (identified == null) return null;
    relation = SqlIdentifiedByRelation(relation, identified);
  }
  final watermarkNode = firstOfKind(childrenOf(node), SqlSyn.watermarkClause);
  if (watermarkNode != null) {
    final watermark = _lowerWatermarkClause(watermarkNode, dialect);
    if (watermark == null) return null;
    relation = SqlWatermarkedRelation(relation, watermark);
  }
  return relation;
}

SqlSample? _lowerSample(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final methodNode =
      firstOfKind(children, SqlSyn.samplePercent) ??
      firstOfKind(children, SqlSyn.sampleRows) ??
      firstOfKind(children, SqlSyn.sampleBucket) ??
      firstOfKind(children, SqlSyn.sampleBytes);
  if (methodNode == null) return null;
  final method = _lowerSampleMethod(methodNode, dialect);
  if (method == null) return null;
  final repeatable = firstOfKind(children, SqlSyn.sampleRepeatable);
  final seedNode =
      repeatable == null
          ? null
          : firstOfKind(childrenOf(repeatable), SqlSyn.integerValue);
  final (seed, seedParameter) =
      seedNode == null ? (null, null) : _lowerIntegerValue(seedNode);
  if (repeatable != null && seed == null && seedParameter == null) return null;
  final type =
      hasKeyword(children, 'system')
          ? SqlSampleType.system
          : hasKeyword(children, 'bernoulli')
          ? SqlSampleType.bernoulli
          : null;
  return SqlSample(
    method,
    type: type,
    seed: seed,
    seedParameter: seedParameter,
  );
}

SqlSampleMethod? _lowerSampleMethod(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  switch (syntaxKindOf(node)) {
    case SqlSyn.samplePercent:
      final text = firstTextOfKind(children, SqlTok.number);
      final value = text == null ? null : double.tryParse(text);
      if (value == null) return null;
      final negative = children.any(
        (child) => significantToken(child)?.kind == SqlTok.minus,
      );
      return SqlSamplePercent(
        negative ? -value : value,
        decimal: text!.contains('.'),
      );
    case SqlSyn.sampleRows:
      final rows = _lowerFirstExpression(children, dialect);
      return rows == null ? null : SqlSampleRows(rows);
    case SqlSyn.sampleBucket:
      final values = <(int?, SqlParameterMarker?)>[];
      for (final child in children) {
        if (syntaxKindOf(child) != SqlSyn.integerValue) continue;
        values.add(_lowerIntegerValue(child));
      }
      if (values.length < 2) return null;
      final (numerator, numeratorParameter) = values[0];
      final (denominator, denominatorParameter) = values[1];
      if ((numerator == null && numeratorParameter == null) ||
          (denominator == null && denominatorParameter == null)) {
        return null;
      }
      final onNode = firstOfKind(children, SqlSyn.sampleOn);
      final on = onNode == null ? null : _lowerSampleOn(onNode);
      if (onNode != null && on == null) return null;
      return SqlSampleBucket(
        numerator,
        denominator,
        on: on,
        numeratorParameter: numeratorParameter,
        denominatorParameter: denominatorParameter,
      );
    case SqlSyn.sampleBytes:
      final bytes = _lowerFirstExpression(children, dialect);
      return bytes == null ? null : SqlSampleBytes(bytes);
    default:
      return null;
  }
}

SqlSampleOn? _lowerSampleOn(SqlGreen node) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final name = nameNode == null ? null : _lowerName(nameNode);
  if (name == null) return null;
  return SqlSampleOn(
    name,
    function: children.any(
      (child) => significantToken(child)?.kind == SqlTok.lparen,
    ),
  );
}

SqlJoin? _lowerJoin(SqlGreen node, SqlRelation left, SqlDialect dialect) {
  final children = childrenOf(node);
  final rightNode = firstOfKind(children, SqlSyn.relationPrimary);
  if (rightNode == null) return null;
  final right = _lowerRelationPrimary(rightNode, dialect);
  if (right == null) return null;

  var kind = SqlJoinKind.inner;
  final type = firstOfKind(children, SqlSyn.joinType);
  if (type != null) {
    final typeChildren = childrenOf(type);
    if (hasKeyword(typeChildren, 'cross')) {
      kind = SqlJoinKind.cross;
    } else if (hasKeyword(typeChildren, 'semi')) {
      kind = SqlJoinKind.semi;
    } else if (hasKeyword(typeChildren, 'anti')) {
      kind = SqlJoinKind.anti;
    } else if (hasKeyword(typeChildren, 'left')) {
      kind = SqlJoinKind.left;
    } else if (hasKeyword(typeChildren, 'right')) {
      kind = SqlJoinKind.right;
    } else if (hasKeyword(typeChildren, 'full')) {
      kind = SqlJoinKind.full;
    }
  }

  final criteriaNode = firstOfKind(children, SqlSyn.joinCriteria);
  final criteria =
      criteriaNode == null ? null : _lowerJoinCriteria(criteriaNode, dialect);
  if (criteriaNode != null && criteria == null) return null;
  final nearestNode = firstOfKind(children, SqlSyn.nearestByClause);
  final nearest =
      nearestNode == null ? null : _lowerNearestBy(nearestNode, dialect);
  if (nearestNode != null && nearest == null) return null;
  return SqlJoin(
    kind,
    left,
    right,
    criteria: criteria,
    nearest: nearest,
    natural: hasKeyword(children, 'natural'),
    lateral: hasKeyword(children, 'lateral'),
  );
}

SqlJoinCriteria? _lowerJoinCriteria(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'on')) {
    final expression = _lowerFirstExpression(children, dialect);
    return expression == null ? null : SqlJoinCriteria.on(expression);
  }
  if (hasKeyword(children, 'using')) {
    return SqlJoinCriteria.using(
      _lowerColumnNames(firstOfKind(children, SqlSyn.columnList)),
    );
  }
  return null;
}

SqlNearestBy? _lowerNearestBy(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final countText = firstTextOfKind(children, SqlTok.number);
  final k = countText == null ? 1 : int.tryParse(countText);
  final ranking = _lowerFirstExpression(children, dialect);
  if (k == null || ranking == null) return null;
  return SqlNearestBy(
    approximate: hasKeyword(children, 'approx'),
    k: k,
    distance: hasKeyword(children, 'distance'),
    ranking: ranking,
  );
}

SqlInlineTable? _lowerInlineTable(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final rows = <List<SqlExpression>>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.inlineRow) continue;
    final row = <SqlExpression>[];
    for (final item in childrenOf(child)) {
      final expression =
          syntaxKindOf(item) == SqlSyn.namedExpression
              ? _lowerFirstExpression(childrenOf(item), dialect)
              : lowerExpression(item, dialect);
      if (expression != null) row.add(expression);
    }
    rows.add(row);
  }
  return SqlInlineTable(
    rows,
    _lowerTableAlias(children),
    _lowerInlineTableColumnAliases(children),
  );
}

List<String> _lowerInlineTableColumnAliases(List<SqlGreen> children) {
  final node = firstOfKind(children, SqlSyn.inlineTableAlias);
  if (node == null) return const [];
  return _lowerColumnNames(firstOfKind(childrenOf(node), SqlSyn.columnList));
}

SqlTableFunction? _lowerTableFunction(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final callNode =
      syntaxKindOf(node) == SqlSyn.tableFunctionCall
          ? node
          : firstOfKind(children, SqlSyn.tableFunctionCall);
  if (callNode == null) return null;
  final call = _lowerTableFunctionCall(callNode, dialect);
  if (call == null) return null;
  return SqlTableFunction(
    call.name,
    call.arguments,
    _lowerTableAlias(children),
  );
}

SqlTableFunction? _lowerTableFunctionCall(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final liteNode = firstOfKind(children, SqlSyn.identifierLiteName);
  final name =
      nameNode != null
          ? _lowerName(nameNode)
          : liteNode != null
          ? _lowerIdentifierLiteNameNode(liteNode, dialect)
          : null;
  if (name == null) return null;
  final args = firstOfKind(children, SqlSyn.functionArgs);
  return SqlTableFunction(
    name,
    args == null ? const [] : _lowerArguments(childrenOf(args), dialect),
  );
}

SqlTableAlias? _lowerTableAlias(List<SqlGreen> children) {
  final alias = firstOfKind(children, SqlSyn.tableAlias);
  return alias == null ? null : _lowerTableAliasNode(alias);
}

SqlTableAlias? _lowerTableAliasNode(SqlGreen alias) {
  final aliasChildren = childrenOf(alias);
  final nameNode = firstOfKind(aliasChildren, SqlSyn.identifierName);
  final name =
      nameNode != null
          ? _lowerIdentifierName(nameNode)
          : firstTextOfKind(aliasChildren, SqlTok.identifier);
  if (name == null) return null;
  return SqlTableAlias(
    decodeIdentifier(name),
    _lowerColumnNames(firstOfKind(aliasChildren, SqlSyn.columnList)),
  );
}

List<String> _lowerColumnNames(SqlGreen? node) {
  if (node == null) return const [];
  final names = <String>[];
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) == SqlSyn.identifierName) {
      final name = _lowerIdentifierName(child);
      if (name != null) names.add(name);
      continue;
    }
    final token = significantToken(child);
    if (token != null && token.kind == SqlTok.identifier) {
      names.add(decodeIdentifier(token.text));
    }
  }
  return names;
}

SqlExpression? _lowerClauseExpression(
  List<SqlGreen> clauses,
  SqlSyn kind,
  SqlDialect dialect,
) {
  final clause = firstOfKind(clauses, kind);
  if (clause == null) return null;
  return _lowerFirstExpression(childrenOf(clause), dialect);
}

List<SqlGrouping> _lowerGroupBy(List<SqlGreen> clauses, SqlDialect dialect) {
  final clause = firstOfKind(clauses, SqlSyn.groupByClause);
  return clause == null ? const [] : lowerGroupingClause(clause, dialect);
}

/// Lower a `groupByClause` to its grouping items.
///
/// A suffix rewrites the plain list: `WITH ROLLUP`/`WITH CUBE` become one set
/// per expression, and a suffix `GROUPING SETS` keeps the plain expressions
/// separate from its sets.
List<SqlGrouping> lowerGroupingClause(SqlGreen clause, SqlDialect dialect) {
  final items = <SqlGrouping>[];
  final expressions = <SqlExpression>[];
  SqlGreen? suffix;
  for (final child in childrenOf(clause)) {
    switch (syntaxKindOf(child)) {
      case SqlSyn.groupingExpression:
        final grouping = _lowerGroupingExpression(child, dialect);
        if (grouping != null) {
          items.add(grouping);
          expressions.add(grouping.expression);
        }
      case SqlSyn.groupingAnalytics:
        final grouping = _lowerGroupingAnalytics(child, dialect);
        if (grouping != null) items.add(grouping);
      case SqlSyn.groupingSuffix:
        suffix = child;
      default:
        break;
    }
  }
  if (suffix == null) return items;
  final nested = firstOfKind(childrenOf(suffix), SqlSyn.groupingAnalytics);
  if (nested != null) {
    final grouping = _lowerGroupingAnalytics(nested, dialect);
    if (grouping is SqlGroupingSets) {
      return [SqlGroupingSets(grouping.elements, plain: expressions)];
    }
    return items;
  }
  final words = <String>{};
  for (final child in childrenOf(suffix)) {
    final token = significantToken(child);
    if (token != null && token.kind == SqlTok.keyword) {
      words.add(token.text.toLowerCase());
    }
  }
  final sets = [
    for (final expression in expressions) SqlGroupingSetNode([expression]),
  ];
  return [words.contains('cube') ? SqlCube(sets) : SqlRollup(sets)];
}

SqlGroupingExpression? _lowerGroupingExpression(
  SqlGreen node,
  SqlDialect dialect,
) {
  final children = childrenOf(node);
  final expression = _lowerFirstExpression(children, dialect);
  return expression == null
      ? null
      : SqlGroupingExpression(expression, _lowerAlias(children));
}

SqlGrouping? _lowerGroupingAnalytics(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final words = <String>{};
  for (final child in children) {
    final token = significantToken(child);
    if (token != null && token.kind == SqlTok.keyword) {
      words.add(token.text.toLowerCase());
    }
  }
  if (words.contains('rollup') || words.contains('cube')) {
    final sets = <SqlGroupingSetNode>[];
    for (final child in children) {
      if (syntaxKindOf(child) != SqlSyn.groupingSet) continue;
      sets.add(_lowerGroupingSet(child, dialect));
    }
    return words.contains('cube') ? SqlCube(sets) : SqlRollup(sets);
  }
  if (words.contains('grouping') && words.contains('sets')) {
    final elements = <SqlGrouping>[];
    for (final child in children) {
      if (syntaxKindOf(child) != SqlSyn.groupingElement) continue;
      final element = _lowerGroupingElement(child, dialect);
      if (element != null) elements.add(element);
    }
    return SqlGroupingSets(elements);
  }
  return null;
}

SqlGrouping? _lowerGroupingElement(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final analytics = firstOfKind(children, SqlSyn.groupingAnalytics);
  if (analytics != null) return _lowerGroupingAnalytics(analytics, dialect);
  final set = firstOfKind(children, SqlSyn.groupingSet);
  return set == null ? null : _lowerGroupingSet(set, dialect);
}

SqlGroupingSetNode _lowerGroupingSet(SqlGreen node, SqlDialect dialect) =>
    SqlGroupingSetNode(_lowerExpressions(childrenOf(node), dialect));

List<SqlSortKey> _lowerSortKeys(List<SqlGreen> clauses, SqlDialect dialect) =>
    _lowerSortKeysOf(clauses, SqlSyn.orderByClause, dialect);

List<SqlSortKey> _lowerSortKeysOf(
  List<SqlGreen> clauses,
  SqlSyn kind,
  SqlDialect dialect,
) {
  final clause = firstOfKind(clauses, kind);
  if (clause == null) return const [];
  final keys = <SqlSortKey>[];
  for (final child in childrenOf(clause)) {
    if (syntaxKindOf(child) != SqlSyn.sortItem) continue;
    final key = _lowerSortKey(child, dialect);
    if (key != null) keys.add(key);
  }
  return keys;
}

List<SqlExpression> _lowerClauseExpressions(
  List<SqlGreen> clauses,
  SqlSyn kind,
  SqlDialect dialect,
) {
  final clause = firstOfKind(clauses, kind);
  return clause == null
      ? const []
      : _lowerExpressions(childrenOf(clause), dialect);
}

SqlSortKey? _lowerSortKey(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final expression = _lowerFirstExpression(children, dialect);
  if (expression == null) return null;
  final direction =
      hasKeyword(children, 'desc')
          ? SqlSortDirection.descending
          : hasKeyword(children, 'asc')
          ? SqlSortDirection.ascending
          : SqlSortDirection.unspecified;
  final nullsNode = firstOfKind(children, SqlSyn.nullsOrdering);
  final nulls =
      nullsNode == null
          ? null
          : hasKeyword(childrenOf(nullsNode), 'first')
          ? SqlNullsOrdering.first
          : SqlNullsOrdering.last;
  return SqlSortKey(expression, direction, nulls);
}

List<SqlExpression> _lowerExpressions(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final result = <SqlExpression>[];
  for (final child in children) {
    final expression = lowerExpression(child, dialect);
    if (expression != null) result.add(expression);
  }
  return result;
}

/// Lower a function-call or table-function argument list, keeping named
/// arguments in source order.
List<SqlExpression> _lowerArguments(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final result = <SqlExpression>[];
  for (final child in children) {
    if (syntaxKindOf(child) == SqlSyn.namedArgument) {
      final argument = _lowerNamedArgument(child, dialect);
      if (argument != null) result.add(argument);
    } else {
      final expression = lowerExpression(child, dialect);
      if (expression != null) result.add(expression);
    }
  }
  return result;
}

SqlNamedArgument? _lowerNamedArgument(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  final tableNode = firstOfKind(children, SqlSyn.tableArgument);
  if (tableNode != null) {
    final value =
        _lowerNamedTableArgumentAsCall(tableNode) ??
        _lowerTableArgument(childrenOf(tableNode), dialect);
    return name == null || value == null ? null : SqlNamedArgument(name, value);
  }
  final value = _lowerFirstExpression(children, dialect);
  return name == null || value == null ? null : SqlNamedArgument(name, value);
}

/// The pre-existing `key => TABLE(v)` shape: the value was an ordinary
/// `TABLE(v)` function call. The plain name form keeps that AST; the query,
/// alias, and partitioning forms lower as [SqlTableArgument].
SqlExpression? _lowerNamedTableArgumentAsCall(SqlGreen node) {
  final children = childrenOf(node);
  if (firstOfKind(children, SqlSyn.query) != null) return null;
  if (firstOfKind(children, SqlSyn.tableArgumentPartitioning) != null) {
    return null;
  }
  if (_lowerAlias(children) != null) return null;
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final name = nameNode == null ? null : _lowerName(nameNode);
  if (name == null) return null;
  final keyword = firstTextOfKind(children, SqlTok.keyword) ?? 'TABLE';
  return SqlFunctionCall(SqlName([keyword]), arguments: [SqlColumn(name)]);
}

SqlLambda? _lowerLambda(List<SqlGreen> children, SqlDialect dialect) {
  final parameters = <String>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.identifierName) continue;
    final parameter = _lowerIdentifierName(child);
    if (parameter == null) return null;
    parameters.add(parameter);
  }
  final body = _lowerFirstExpression(children, dialect);
  return parameters.isEmpty || body == null
      ? null
      : SqlLambda(parameters, body);
}

SqlExpression? _lowerFirstExpression(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  for (final child in children) {
    final expression = lowerExpression(child, dialect);
    if (expression != null) return expression;
  }
  return null;
}

/// `(item, item, ...)`; the aliases on the items are dropped.
SqlExpression? _lowerRowConstructor(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final items = <SqlExpression>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.namedExpression) continue;
    final expression = _lowerFirstExpression(childrenOf(child), dialect);
    if (expression == null) return null;
    items.add(expression);
  }
  return items.length < 2 ? null : SqlRowConstructor(items);
}

/// One `expression [AS? alias]` node, as a select item.
SqlSelectItem? _lowerNamedExpression(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final expression = _lowerFirstExpression(children, dialect);
  return expression == null
      ? null
      : SqlExpressionItem(expression, _lowerAlias(children));
}

SqlPivot? _lowerPivot(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final aggregates = <SqlSelectItem>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.namedExpression) continue;
    final item = _lowerNamedExpression(child, dialect);
    if (item == null) return null;
    aggregates.add(item);
  }
  final columnNode = firstOfKind(children, SqlSyn.pivotColumn);
  final forColumns = <SqlName>[];
  if (columnNode != null) {
    for (final child in childrenOf(columnNode)) {
      if (syntaxKindOf(child) != SqlSyn.qualifiedName) continue;
      final name = _lowerName(child);
      if (name == null) return null;
      forColumns.add(name);
    }
  }
  final values = <SqlPivotValue>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.pivotValue) continue;
    final valueChildren = childrenOf(child);
    final expression = _lowerFirstExpression(valueChildren, dialect);
    if (expression == null) return null;
    values.add(SqlPivotValue(expression, _lowerAlias(valueChildren)));
  }
  if (aggregates.isEmpty || forColumns.isEmpty || values.isEmpty) return null;
  return SqlPivot(
    aggregates,
    forColumns,
    values,
    alias: _lowerAliasNode(children),
  );
}

SqlUnpivot? _lowerUnpivot(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  bool? includeNulls;
  final nullNode = firstOfKind(children, SqlSyn.unpivotNullClause);
  if (nullNode != null) {
    includeNulls = hasKeyword(childrenOf(nullNode), 'include');
  }
  final single = firstOfKind(children, SqlSyn.unpivotSingleValueColumnClause);
  final multi = firstOfKind(children, SqlSyn.unpivotMultiValueColumnClause);
  final alias = _lowerAliasNode(children);
  if (single != null) {
    final singleChildren = childrenOf(single);
    final valueNode = firstOfKind(singleChildren, SqlSyn.unpivotValueColumn);
    final nameNode = firstOfKind(singleChildren, SqlSyn.unpivotNameColumn);
    final value =
        valueNode == null ? null : _lowerIdentifierNameNode(valueNode);
    final name = nameNode == null ? null : _lowerIdentifierNameNode(nameNode);
    if (value == null || name == null) return null;
    final columns = <SqlUnpivotColumn>[];
    for (final child in singleChildren) {
      if (syntaxKindOf(child) != SqlSyn.unpivotColumnAndAlias) continue;
      final entryChildren = childrenOf(child);
      final columnNode = firstOfKind(entryChildren, SqlSyn.unpivotColumn);
      final column = columnNode == null ? null : _lowerNameNode(columnNode);
      if (column == null) return null;
      columns.add(SqlUnpivotColumn([column], _lowerAliasNode(entryChildren)));
    }
    if (columns.isEmpty) return null;
    return SqlUnpivot(
      includeNulls,
      [
        SqlName([value]),
      ],
      name,
      columns,
      alias: alias,
    );
  }
  if (multi != null) {
    final multiChildren = childrenOf(multi);
    final valueColumns = <SqlName>[];
    for (final child in multiChildren) {
      if (syntaxKindOf(child) != SqlSyn.unpivotValueColumn) continue;
      final name = _lowerIdentifierNameNode(child);
      if (name == null) return null;
      valueColumns.add(SqlName([name]));
    }
    final nameNode = firstOfKind(multiChildren, SqlSyn.unpivotNameColumn);
    final nameColumn =
        nameNode == null ? null : _lowerIdentifierNameNode(nameNode);
    if (valueColumns.isEmpty || nameColumn == null) return null;
    final columns = <SqlUnpivotColumn>[];
    for (final child in multiChildren) {
      if (syntaxKindOf(child) != SqlSyn.unpivotColumnSet) continue;
      final setChildren = childrenOf(child);
      final names = <SqlName>[];
      for (final sub in setChildren) {
        if (syntaxKindOf(sub) != SqlSyn.unpivotColumn) continue;
        final column = _lowerNameNode(sub);
        if (column == null) return null;
        names.add(column);
      }
      if (names.isEmpty) return null;
      columns.add(SqlUnpivotColumn(names, _lowerAliasNode(setChildren)));
    }
    if (columns.isEmpty) return null;
    return SqlUnpivot(
      includeNulls,
      valueColumns,
      nameColumn,
      columns,
      alias: alias,
    );
  }
  return null;
}

/// The decoded name of an `identifierName` child, or null.
String? _lowerIdentifierNameNode(SqlGreen node) {
  final nameNode = firstOfKind(childrenOf(node), SqlSyn.identifierName);
  return nameNode == null ? null : _lowerIdentifierName(nameNode);
}

/// The dotted name of an `unpivotColumn` or `pivotColumn` entry, or null.
SqlName? _lowerNameNode(SqlGreen node) {
  final nameNode = firstOfKind(childrenOf(node), SqlSyn.qualifiedName);
  return nameNode == null ? null : _lowerName(nameNode);
}

/// The decoded alias of an `alias` child, using the identifier-lite name when
/// present.
String? _lowerAliasNode(List<SqlGreen> children) {
  final alias = firstOfKind(children, SqlSyn.alias);
  if (alias == null) return null;
  final aliasChildren = childrenOf(alias);
  final nameNode = firstOfKind(aliasChildren, SqlSyn.identifierName);
  if (nameNode != null) return _lowerIdentifierName(nameNode);
  final text = firstTextOfKind(aliasChildren, SqlTok.identifier);
  return text == null ? null : decodeIdentifier(text);
}

/// Lower one green node to an expression, or null if it is not one.
SqlExpression? lowerExpression(SqlGreen green, SqlDialect dialect) {
  final kind = syntaxKindOf(green);
  if (kind == null || !expressionKinds.contains(kind)) return null;
  final children = childrenOf(green);
  switch (kind) {
    case SqlSyn.numberLiteral:
      final text = firstTextOfKind(children, SqlTok.number);
      return text == null ? null : SqlNumber(text);
    case SqlSyn.stringLiteral:
      return _lowerStringLiteral(children);
    case SqlSyn.nullLiteral:
      return const SqlNull();
    case SqlSyn.parameterMarker:
      return const SqlParameterMarker.positional();
    case SqlSyn.namedParameterMarker:
      return _lowerNamedParameterMarker(green);
    case SqlSyn.booleanLiteral:
      final text = firstTextOfKind(children, SqlTok.keyword);
      return text == null ? null : SqlBoolean(text.toLowerCase() == 'true');
    case SqlSyn.typedLiteral:
      return _lowerTypedLiteral(green);
    case SqlSyn.intervalLiteral:
      return _lowerInterval(green);
    case SqlSyn.qualifiedName:
      final name = _lowerName(green);
      return name == null ? null : SqlColumn(name);
    case SqlSyn.starExpr:
      return SqlStar(_lowerStarQualifier(green), _lowerExcluded(green));
    case SqlSyn.parenExpr:
      return _lowerFirstExpression(children, dialect);
    case SqlSyn.rowConstructor:
      return _lowerRowConstructor(children, dialect);
    case SqlSyn.unaryExpr:
      final operator =
          children.isEmpty ? null : significantText(children.first);
      final operand = _lowerFirstExpression(children, dialect);
      return operator == null || operand == null
          ? null
          : SqlUnary(canonicalOperator(operator), operand);
    case SqlSyn.binaryExpr:
      return _lowerBinary(children, dialect);
    case SqlSyn.isNullExpr:
      final operand = _lowerFirstExpression(children, dialect);
      return operand == null
          ? null
          : SqlIsNull(operand, negated: hasKeyword(children, 'not'));
    case SqlSyn.isBooleanExpr:
      final operand = _lowerFirstExpression(children, dialect);
      final value = _booleanValueOf(children);
      return operand == null || value == null
          ? null
          : SqlIsBoolean(operand, value, negated: hasKeyword(children, 'not'));
    case SqlSyn.isDistinctExpr:
      final expressions = _lowerExpressions(children, dialect);
      if (expressions.length < 2) return null;
      return SqlIsDistinctFrom(
        expressions[0],
        expressions[1],
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.betweenExpr:
      final bounds = _lowerExpressions(children, dialect);
      if (bounds.length < 3) return null;
      return SqlBetween(
        bounds[0],
        bounds[1],
        bounds[2],
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.inExpr:
      final values = _lowerExpressions(children, dialect);
      if (values.isEmpty) return null;
      return SqlIn(
        values.first,
        values.sublist(1),
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.existsExpr:
      final queryNode = firstOfKind(children, SqlSyn.query);
      final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
      return query == null ? null : SqlExists(query);
    case SqlSyn.inSubquery:
      final operand = _lowerFirstExpression(children, dialect);
      final queryNode = firstOfKind(children, SqlSyn.query);
      final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
      if (operand == null || query == null) return null;
      return SqlInSubquery(
        operand,
        query,
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.scalarSubquery:
      final queryNode = firstOfKind(children, SqlSyn.query);
      final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
      return query == null ? null : SqlScalarSubquery(query);
    case SqlSyn.likeExpr:
      final expressions = _lowerExpressions(children, dialect);
      if (expressions.length < 2) return null;
      final escapeText = firstTextOfKind(children, SqlTok.string);
      return SqlLike(
        expressions[0],
        expressions[1],
        caseInsensitive: hasKeyword(children, 'ilike'),
        escape: escapeText == null ? null : decodeStringLiteral(escapeText),
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.quantifiedLikeExpr:
      final expressions = _lowerExpressions(children, dialect);
      if (expressions.isEmpty) return null;
      final quantifier =
          hasKeyword(children, 'any')
              ? SqlQuantifier.any
              : hasKeyword(children, 'some')
              ? SqlQuantifier.some
              : SqlQuantifier.all;
      return SqlQuantifiedLike(
        expressions[0],
        quantifier,
        expressions.sublist(1),
        caseInsensitive: hasKeyword(children, 'ilike'),
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.rlikeExpr:
      final expressions = _lowerExpressions(children, dialect);
      if (expressions.length < 2) return null;
      return SqlRlike(
        expressions[0],
        expressions[1],
        negated: hasKeyword(children, 'not'),
      );
    case SqlSyn.caseExpr:
      return _lowerCase(children, dialect);
    case SqlSyn.castExpr:
      return _lowerCast(children, dialect);
    case SqlSyn.extractExpr:
      final field = firstTextOfKind(children, SqlTok.identifier);
      final source = _lowerFirstExpression(children, dialect);
      if (field == null || source == null) return null;
      return SqlExtract(decodeIdentifier(field), source);
    case SqlSyn.trimExpr:
      return _lowerTrim(children, dialect);
    case SqlSyn.substringExpr:
      return _lowerSubstring(children, dialect);
    case SqlSyn.overlayExpr:
      return _lowerOverlay(children, dialect);
    case SqlSyn.positionExpr:
      return _lowerPosition(children, dialect);
    case SqlSyn.structExpr:
      return _lowerStruct(children, dialect);
    case SqlSyn.collateExpr:
      final operand = _lowerFirstExpression(children, dialect);
      final name = children.isEmpty ? null : children.last;
      final collation =
          name != null && syntaxKindOf(name) == SqlSyn.qualifiedName
              ? _lowerName(name)
              : null;
      return operand == null || collation == null
          ? null
          : SqlCollate(operand, collation);
    case SqlSyn.subscript:
      final operands = _lowerExpressions(children, dialect);
      return operands.length < 2
          ? null
          : SqlSubscript(operands[0], operands[1]);
    case SqlSyn.dereference:
      return _lowerDereference(children, dialect);
    case SqlSyn.semiStructuredExtract:
      return _lowerSemiStructuredExtract(children, dialect);
    case SqlSyn.functionCall:
      return _lowerFunctionCall(children, dialect);
    case SqlSyn.identifierLiteCall:
      return _lowerIdentifierLiteCall(children, dialect);
    case SqlSyn.tableArgument:
      return _lowerTableArgument(children, dialect);
    case SqlSyn.lambda:
      return _lowerLambda(children, dialect);
    default:
      return null;
  }
}

SqlExpression? _lowerBinary(List<SqlGreen> children, SqlDialect dialect) {
  if (children.length < 3) return null;
  final left = lowerExpression(children[0], dialect);
  final right = lowerExpression(children[2], dialect);
  final operator = significantText(children[1]);
  if (left == null || right == null || operator == null) return null;
  return SqlBinary(canonicalOperator(operator), left, right);
}

SqlBooleanValue? _booleanValueOf(List<SqlGreen> children) {
  for (final child in children) {
    switch (significantText(child)?.toLowerCase()) {
      case 'true':
        return SqlBooleanValue.trueValue;
      case 'false':
        return SqlBooleanValue.falseValue;
      case 'unknown':
        return SqlBooleanValue.unknown;
    }
  }
  return null;
}

SqlExpression? _lowerCase(List<SqlGreen> children, SqlDialect dialect) {
  final branches = <SqlWhen>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.whenClause) continue;
    final parts = _lowerExpressions(childrenOf(child), dialect);
    if (parts.length >= 2) branches.add(SqlWhen(parts[0], parts[1]));
  }
  final elseClause = firstOfKind(children, SqlSyn.elseClause);
  final otherwise =
      elseClause == null
          ? null
          : _lowerFirstExpression(childrenOf(elseClause), dialect);
  final caseValue = _lowerFirstExpression(children, dialect);
  return SqlCase(branches, otherwise, caseValue);
}

SqlExpression? _lowerCast(List<SqlGreen> children, SqlDialect dialect) {
  final operand = _lowerFirstExpression(children, dialect);
  final typeName = firstOfKind(children, SqlSyn.typeName);
  if (operand == null || typeName == null) return null;
  final type = _lowerType(typeName);
  if (type == null) return null;
  final keyword = firstTextOfKind(children, SqlTok.keyword)?.toLowerCase();
  return SqlCast(operand, type, tryCast: keyword == 'try_cast');
}

SqlExpression? _lowerTrim(List<SqlGreen> children, SqlDialect dialect) {
  final parts = _lowerExpressions(children, dialect);
  if (parts.isEmpty) return null;
  final option =
      hasKeyword(children, 'leading')
          ? SqlTrimOption.leading
          : hasKeyword(children, 'trailing')
          ? SqlTrimOption.trailing
          : SqlTrimOption.both;
  return SqlTrim(
    parts.last,
    trimString: parts.length > 1 ? parts.first : null,
    option: option,
  );
}

SqlExpression? _lowerSubstring(List<SqlGreen> children, SqlDialect dialect) {
  final parts = _lowerExpressions(children, dialect);
  if (parts.length < 2) return null;
  return SqlSubstring(parts[0], parts[1], parts.length > 2 ? parts[2] : null);
}

SqlExpression? _lowerOverlay(List<SqlGreen> children, SqlDialect dialect) {
  final parts = _lowerExpressions(children, dialect);
  if (parts.length < 3) return null;
  return SqlOverlay(
    parts[0],
    parts[1],
    parts[2],
    parts.length > 3 ? parts[3] : null,
  );
}

SqlExpression? _lowerPosition(List<SqlGreen> children, SqlDialect dialect) {
  final parts = _lowerExpressions(children, dialect);
  if (parts.length < 2) return null;
  return SqlPosition(parts[0], parts[1]);
}

SqlExpression? _lowerStruct(List<SqlGreen> children, SqlDialect dialect) {
  final arguments = <SqlStructArgument>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.structArgument) continue;
    final argumentChildren = childrenOf(child);
    final star = firstOfKind(argumentChildren, SqlSyn.starExpr);
    if (star != null) {
      arguments.add(SqlStructStarArgument(_lowerStarQualifier(star)));
      continue;
    }
    final named = firstOfKind(argumentChildren, SqlSyn.namedExpression);
    final namedChildren = named == null ? argumentChildren : childrenOf(named);
    final expression = _lowerFirstExpression(namedChildren, dialect);
    if (expression == null) return null;
    arguments.add(
      SqlStructFieldArgument(expression, _lowerAlias(namedChildren)),
    );
  }
  return SqlStruct(arguments);
}

/// `base.field`.
///
/// A column base merges into the column's dotted name, matching Spark's
/// `UnresolvedAttribute(parts :+ field)` branch, so `(st).z` and `st.z` share
/// one AST shape. Any other base produces [SqlDereference], matching
/// `UnresolvedExtractValue(base, Literal(field))`.
SqlExpression? _lowerDereference(List<SqlGreen> children, SqlDialect dialect) {
  final baseNode = children.isEmpty ? null : children.first;
  final base = baseNode == null ? null : lowerExpression(baseNode, dialect);
  final fieldNode = firstOfKind(children, SqlSyn.identifierName);
  final field = fieldNode == null ? null : _lowerIdentifierName(fieldNode);
  if (base == null || field == null) return null;
  if (base is SqlColumn) {
    return SqlColumn(SqlName([...base.name.parts, field]));
  }
  return SqlDereference(base, field);
}

/// `operand:path`.
///
/// The canonical path is the concatenation of the path's significant tokens,
/// prefixed with `$` and a dot for a name first part, or with `$` alone when
/// the first part is a bracket, matching Spark's builder.
SqlExpression? _lowerSemiStructuredExtract(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final operand = _lowerFirstExpression(children, dialect);
  final pathNode = firstOfKind(children, SqlSyn.semiStructuredPath);
  if (operand == null || pathNode == null) return null;
  final tokens = _significantTokens(pathNode);
  if (tokens.isEmpty) return null;
  final text = tokens.map((token) => token.text).join();
  final canonical =
      tokens.first.kind == SqlTok.lbracket ? '\$$text' : '\$.$text';
  return SqlSemiStructuredExtract(operand, canonical, _lastPathName(tokens));
}

/// The significant tokens of [node], in order.
List<GreenToken<SqlTok, SqlSyn>> _significantTokens(SqlGreen node) {
  final tokens = <GreenToken<SqlTok, SqlSyn>>[];
  void walk(SqlGreen current) {
    if (current is GreenToken<SqlTok, SqlSyn>) {
      tokens.add(current);
      return;
    }
    if (current is! GreenTree<SqlTok, SqlSyn>) return;
    if (current.kind == SqlSyn.token) {
      final token = significantToken(current);
      if (token != null) tokens.add(token);
      return;
    }
    for (final child in current.children) {
      walk(child);
    }
  }

  walk(node);
  return tokens;
}

/// The last named path element, decoded, or null when none has a name.
String? _lastPathName(List<GreenToken<SqlTok, SqlSyn>> tokens) {
  for (var i = tokens.length - 1; i >= 0; i--) {
    final token = tokens[i];
    if (token.kind == SqlTok.identifier) {
      return decodeIdentifier(token.text);
    }
    if (token.kind == SqlTok.string) {
      return decodeStringLiteral(token.text);
    }
  }
  return null;
}

SqlParameterMarker? _lowerNamedParameterMarker(SqlGreen node) {
  final nameNode = firstOfKind(childrenOf(node), SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  return name == null ? null : SqlParameterMarker.named(name);
}

SqlExpression? _lowerStringLiteral(List<SqlGreen> children) {
  final parts = <Object>[];
  void walk(SqlGreen green) {
    final kind = syntaxKindOf(green);
    if (kind == SqlSyn.parameterMarker) {
      parts.add(const SqlParameterMarker.positional());
      return;
    }
    if (kind == SqlSyn.namedParameterMarker) {
      final marker = _lowerNamedParameterMarker(green);
      if (marker != null) parts.add(marker);
      return;
    }
    final token = significantToken(green);
    if (token != null && token.kind == SqlTok.string) {
      parts.add(token.text);
      return;
    }
    if (green is GreenTree<SqlTok, SqlSyn>) {
      for (final child in green.children) {
        walk(child);
      }
    }
  }

  for (final child in children) {
    walk(child);
  }
  if (!parts.any((part) => part is SqlParameterMarker)) {
    final raws = parts.whereType<String>().toList();
    if (raws.isEmpty) return null;
    return SqlString(raws.join(), raws.map(decodeStringLiteral).join());
  }
  final result = <SqlExpression>[];
  final buffer = <String>[];
  void flush() {
    if (buffer.isEmpty) return;
    result.add(
      SqlString(buffer.join(), buffer.map(decodeStringLiteral).join()),
    );
    buffer.clear();
  }

  for (final part in parts) {
    if (part is String) {
      buffer.add(part);
    } else if (part is SqlParameterMarker) {
      flush();
      result.add(part);
    }
  }
  flush();
  return result.isEmpty ? null : SqlStringLit(result);
}

SqlExpression? _lowerTypedLiteral(SqlGreen node) {
  final children = childrenOf(node);
  final keyword = firstTextOfKind(children, SqlTok.keyword);
  if (keyword == null) return null;
  final kind = switch (keyword.toLowerCase()) {
    'date' => SqlTypedLiteralKind.date,
    'time' => SqlTypedLiteralKind.time,
    'timestamp' => SqlTypedLiteralKind.timestamp,
    'timestamp_ltz' => SqlTypedLiteralKind.timestampLtz,
    'timestamp_ntz' => SqlTypedLiteralKind.timestampNtz,
    'interval' => SqlTypedLiteralKind.interval,
    _ => null,
  };
  final string = _firstStringDeep(node);
  if (string == null) return null;
  final value = decodeStringLiteral(string);
  if (keyword.toLowerCase() == 'x') {
    return SqlBinaryLiteral(
      binaryLiteralBytes(value),
      GreenNodeOps.toSource(node).trimLeft(),
    );
  }
  if (kind == null) return null;
  return SqlTypedLiteral(kind, GreenNodeOps.toSource(node).trimLeft(), value);
}

SqlExpression? _lowerInterval(SqlGreen node) {
  final children = childrenOf(node);
  final raw = GreenNodeOps.toSource(node).trimLeft();
  final multi = firstOfKind(children, SqlSyn.intervalMulti);
  if (multi != null) {
    final parts = <SqlIntervalPart>[];
    for (final partNode in childrenOf(multi)) {
      if (syntaxKindOf(partNode) != SqlSyn.intervalPart) continue;
      final partChildren = childrenOf(partNode);
      final valueNode = firstOfKind(partChildren, SqlSyn.intervalValue);
      final unit = firstTextOfKind(partChildren, SqlTok.keyword);
      if (valueNode == null || unit == null) return null;
      final (value, parameter) = _intervalValueParts(valueNode);
      if (value == null && parameter == null) return null;
      parts.add(
        SqlIntervalPart(
          value ?? '',
          unit.toUpperCase(),
          valueParameter: parameter,
        ),
      );
    }
    return parts.isEmpty ? null : SqlIntervalMulti(parts, raw);
  }
  final range = firstOfKind(children, SqlSyn.intervalRange);
  if (range != null) {
    final rangeChildren = childrenOf(range);
    final valueNode = firstOfKind(rangeChildren, SqlSyn.intervalValue);
    final units = <String>[];
    var sawTo = false;
    for (final child in rangeChildren) {
      final token = significantToken(child);
      if (token == null || token.kind != SqlTok.keyword) continue;
      if (token.text.toLowerCase() == 'to') {
        sawTo = true;
        continue;
      }
      units.add(token.text.toUpperCase());
    }
    if (valueNode == null || !sawTo || units.length < 2) return null;
    final (value, parameter) = _intervalValueParts(valueNode);
    if (value == null && parameter == null) return null;
    return SqlIntervalRange(
      value ?? '',
      units[0],
      units[1],
      raw,
      valueParameter: parameter,
    );
  }
  return null;
}

(String?, SqlParameterMarker?) _intervalValueParts(SqlGreen node) {
  final buffer = StringBuffer();
  SqlParameterMarker? parameter;
  for (final child in childrenOf(node)) {
    if (syntaxKindOf(child) == SqlSyn.stringLiteral) {
      final lowered = _lowerStringLiteral(childrenOf(child));
      if (lowered is SqlString) {
        buffer.write(lowered.raw);
      } else if (lowered is SqlStringLit) {
        for (final part in lowered.parts) {
          if (part is SqlString) {
            buffer.write(part.raw);
          } else if (part is SqlParameterMarker) {
            parameter ??= part;
          }
        }
      } else if (lowered is SqlParameterMarker) {
        parameter ??= lowered;
      }
      continue;
    }
    final text = significantText(child);
    if (text != null) buffer.write(text);
  }
  return (buffer.isEmpty ? null : buffer.toString(), parameter);
}

String? _firstStringDeep(SqlGreen node) {
  final token = significantToken(node);
  if (token != null && token.kind == SqlTok.string) return token.text;
  if (node is GreenTree<SqlTok, SqlSyn>) {
    for (final child in node.children) {
      final found = _firstStringDeep(child);
      if (found != null) return found;
    }
  }
  return null;
}

SqlType? _lowerType(SqlGreen node) {
  final children = childrenOf(node);
  final tokens = <GreenToken<SqlTok, SqlSyn>>[];
  for (final child in children) {
    final token = significantToken(child);
    if (token != null) tokens.add(token);
  }
  if (tokens.isEmpty) return null;
  final name = tokens.first.text;
  final upper = name.toUpperCase();
  if (upper == 'ARRAY' || upper == 'MAP' || upper == 'STRUCT') {
    return _lowerComplexType(name, upper, children);
  }
  if (upper == 'GEOGRAPHY' || upper == 'GEOMETRY') {
    final number = firstTextOfKind(children, SqlTok.number);
    return SqlType.extended(
      name,
      anySrid: hasKeyword(children, 'any'),
      srid: number == null ? null : int.tryParse(number),
    );
  }
  final numbers = <int>[];
  final keywords = <String>[];
  for (final token in tokens.skip(1)) {
    if (token.kind == SqlTok.number) {
      final value = int.tryParse(token.text);
      if (value != null) numbers.add(value);
    } else if (token.kind == SqlTok.keyword) {
      keywords.add(token.text.toUpperCase());
    }
  }
  if (upper == 'INTERVAL') {
    final units = keywords.where((word) => word != 'TO').toList();
    return SqlType.extended(
      name,
      intervalFrom: units.isNotEmpty ? units[0] : null,
      intervalTo: units.length > 1 ? units[1] : null,
    );
  }
  if (upper == 'TIMESTAMP') {
    final zone =
        keywords.contains('LOCAL')
            ? SqlTimeZone.local
            : keywords.contains('WITHOUT')
            ? SqlTimeZone.without
            : SqlTimeZone.none;
    return SqlType.extended(name, timeZone: zone);
  }
  if (upper == 'TIME') {
    final zone =
        keywords.contains('WITHOUT') ? SqlTimeZone.without : SqlTimeZone.none;
    return SqlType.extended(
      name,
      timePrecision: numbers.isNotEmpty ? numbers.first : null,
      timeZone: zone,
    );
  }
  final collationNode = firstOfKind(children, SqlSyn.qualifiedName);
  final collation = collationNode == null ? null : _lowerName(collationNode);
  return SqlType.extended(
    decodeIdentifier(name),
    parameters: numbers,
    collation: collation,
  );
}

SqlType? _lowerComplexType(String name, String upper, List<SqlGreen> children) {
  switch (upper) {
    case 'ARRAY':
      final elementNode = firstOfKind(children, SqlSyn.typeName);
      return SqlType.extended(
        name,
        elementType: elementNode == null ? null : _lowerType(elementNode),
      );
    case 'MAP':
      final typeNodes = [
        for (final child in children)
          if (syntaxKindOf(child) == SqlSyn.typeName) child,
      ];
      if (typeNodes.isEmpty) return SqlType.extended(name);
      if (typeNodes.length < 2) return null;
      final key = _lowerType(typeNodes[0]);
      final value = _lowerType(typeNodes[1]);
      if (key == null || value == null) return null;
      return SqlType.extended(name, keyType: key, valueType: value);
    case 'STRUCT':
      final fields = <SqlStructField>[];
      for (final child in children) {
        if (syntaxKindOf(child) != SqlSyn.complexColType) continue;
        final field = _lowerStructField(child);
        if (field == null) return null;
        fields.add(field);
      }
      return SqlType.extended(name, fields: fields);
    default:
      return null;
  }
}

SqlStructField? _lowerStructField(SqlGreen node) {
  final children = childrenOf(node);
  final typeNode = firstOfKind(children, SqlSyn.typeName);
  final type = typeNode == null ? null : _lowerType(typeNode);
  final nameNode = firstOfKind(children, SqlSyn.identifierName);
  final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
  if (type == null || name == null) return null;
  final commentNode = firstOfKind(children, SqlSyn.commentSpec);
  final commentText =
      commentNode == null
          ? null
          : firstTextOfKind(childrenOf(commentNode), SqlTok.string);
  return SqlStructField(
    type,
    name: name,
    notNull:
        hasKeyword(children, 'not') ||
        firstTextOfKind(children, SqlTok.bang) != null,
    comment: commentText == null ? null : decodeStringLiteral(commentText),
  );
}

SqlTableArgument? _lowerTableArgument(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  final name = nameNode == null ? null : _lowerName(nameNode);
  final queryNode = firstOfKind(children, SqlSyn.query);
  final query = queryNode == null ? null : lowerQuery(queryNode, dialect);
  if (name == null && query == null) return null;
  if (queryNode != null && query == null) return null;
  final partitioning = firstOfKind(children, SqlSyn.tableArgumentPartitioning);
  final partitioningChildren =
      partitioning == null ? const <SqlGreen>[] : childrenOf(partitioning);
  final partitionNode = firstOfKind(
    partitioningChildren,
    SqlSyn.tableArgumentPartitionBy,
  );
  final orderNode = firstOfKind(
    partitioningChildren,
    SqlSyn.tableArgumentOrderBy,
  );
  return SqlTableArgument(
    name,
    query: query,
    alias: _lowerAlias(children),
    partitionBy:
        partitionNode == null
            ? const []
            : _lowerExpressions(childrenOf(partitionNode), dialect),
    orderBy:
        orderNode == null ? const [] : _lowerSortKeysIn(orderNode, dialect),
    singlePartition: hasKeyword(partitioningChildren, 'with'),
  );
}

SqlName? _lowerIdentifierLiteNameNode(SqlGreen nameNode, SqlDialect dialect) {
  SqlGreen? innerNode;
  for (final child in childrenOf(nameNode)) {
    final kind = syntaxKindOf(child);
    if (kind != null && expressionKinds.contains(kind)) {
      innerNode = child;
      break;
    }
  }
  if (innerNode == null) return null;
  final inner = lowerExpression(innerNode, dialect);
  if (inner == null) return null;
  return inner is SqlString
      ? SqlName(
        inner.value.split('.').where((part) => part.isNotEmpty).toList(),
      )
      : SqlName([GreenNodeOps.toSource(innerNode).trim()]);
}

SqlExpression? _lowerIdentifierLiteCall(
  List<SqlGreen> children,
  SqlDialect dialect,
) {
  final nameNode = firstOfKind(children, SqlSyn.identifierLiteName);
  if (nameNode == null) return null;
  final name = _lowerIdentifierLiteNameNode(nameNode, dialect);
  if (name == null) return null;
  final argsNode = firstOfKind(children, SqlSyn.functionArgs);
  return SqlFunctionCall(
    name,
    arguments:
        argsNode == null
            ? const []
            : _lowerArguments(childrenOf(argsNode), dialect),
  );
}

SqlExpression? _lowerFunctionCall(List<SqlGreen> children, SqlDialect dialect) {
  final nameNode = firstOfKind(children, SqlSyn.qualifiedName);
  if (nameNode == null) return null;
  final name = _lowerName(nameNode);
  if (name == null) return null;
  final args = firstOfKind(children, SqlSyn.functionArgs);
  var star = false;
  var arguments = const <SqlExpression>[];
  if (args != null) {
    final argChildren = childrenOf(args);
    // A single `*`/`qualifier.*` argument is the star form. In a
    // comma-separated list a star is an ordinary argument (`count(t.*, t.*)`)
    // and keeps its place in [arguments].
    star =
        argChildren.length == 1 &&
        syntaxKindOf(argChildren.single) == SqlSyn.starExpr;
    if (!star) arguments = _lowerArguments(argChildren, dialect);
  }
  final withinGroup = firstOfKind(children, SqlSyn.withinGroupClause);
  final filterClause = firstOfKind(children, SqlSyn.filterClause);
  final nullsClause = firstOfKind(children, SqlSyn.nullsSuffix);
  final window = firstOfKind(children, SqlSyn.windowSpec);
  return SqlFunctionCall(
    name,
    distinct: hasKeyword(children, 'distinct'),
    star: star,
    arguments: arguments,
    withinGroup:
        withinGroup == null ? null : _lowerSortKeysIn(withinGroup, dialect),
    filter:
        filterClause == null
            ? null
            : _lowerFirstExpression(childrenOf(filterClause), dialect),
    nulls:
        nullsClause == null
            ? SqlNullsOption.none
            : hasKeyword(childrenOf(nullsClause), 'ignore')
            ? SqlNullsOption.ignore
            : SqlNullsOption.respect,
    window: window == null ? null : _lowerWindow(window, dialect),
  );
}

SqlWindowSpec? _lowerWindow(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final reference = firstOfKind(children, SqlSyn.windowReference);
  if (reference != null) return _lowerWindowSpecNode(reference, dialect);
  final definition = firstOfKind(children, SqlSyn.windowDefinition);
  return definition == null ? null : _lowerWindowSpecNode(definition, dialect);
}

SqlWindowSpec? _lowerWindowSpecNode(SqlGreen node, SqlDialect dialect) {
  switch (syntaxKindOf(node)) {
    case SqlSyn.windowReference:
      final nameNode = firstOfKind(childrenOf(node), SqlSyn.windowName);
      final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
      return name == null ? null : SqlWindowReference(name);
    case SqlSyn.windowDefinition:
      return _lowerWindowDefinition(node, dialect);
    default:
      return null;
  }
}

SqlWindowDefinition? _lowerWindowDefinition(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final partitionBy = firstOfKind(children, SqlSyn.windowPartitionBy);
  final orderBy = firstOfKind(children, SqlSyn.windowOrderBy);
  final frame = firstOfKind(children, SqlSyn.windowFrame);
  return SqlWindowDefinition(
    partitionBy:
        partitionBy == null
            ? const []
            : _lowerExpressions(childrenOf(partitionBy), dialect),
    orderBy: orderBy == null ? const [] : _lowerSortKeysIn(orderBy, dialect),
    frame: frame == null ? null : _lowerWindowFrame(frame, dialect),
  );
}

SqlWindowFrame? _lowerWindowFrame(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  final kind =
      hasKeyword(children, 'range') ? SqlFrameKind.range : SqlFrameKind.rows;
  final bounds = <SqlFrameBound>[];
  for (final child in children) {
    if (syntaxKindOf(child) != SqlSyn.frameBound) continue;
    final bound = _lowerFrameBound(child, dialect);
    if (bound != null) bounds.add(bound);
  }
  if (bounds.isEmpty) return null;
  return SqlWindowFrame(kind, bounds[0], bounds.length > 1 ? bounds[1] : null);
}

SqlFrameBound? _lowerFrameBound(SqlGreen node, SqlDialect dialect) {
  final children = childrenOf(node);
  if (hasKeyword(children, 'unbounded')) {
    return hasKeyword(children, 'following')
        ? const SqlUnboundedFollowing()
        : const SqlUnboundedPreceding();
  }
  if (hasKeyword(children, 'current')) return const SqlCurrentRow();
  final value = _lowerFirstExpression(children, dialect);
  if (value == null) return null;
  return hasKeyword(children, 'following')
      ? SqlFollowing(value)
      : SqlPreceding(value);
}

String? _lowerIdentifierName(SqlGreen node) {
  final identifier = firstTextOfKind(childrenOf(node), SqlTok.identifier);
  if (identifier != null) return decodeIdentifier(identifier);
  final string = firstTextOfKind(childrenOf(node), SqlTok.string);
  return string == null ? null : decodeIdentifier(decodeStringLiteral(string));
}

List<SqlNamedWindow> _lowerNamedWindows(
  List<SqlGreen> clauses,
  SqlDialect dialect,
) {
  final windows = <SqlNamedWindow>[];
  for (final clause in clauses) {
    if (syntaxKindOf(clause) != SqlSyn.windowClause) continue;
    for (final child in childrenOf(clause)) {
      if (syntaxKindOf(child) != SqlSyn.namedWindow) continue;
      final nameNode = firstOfKind(childrenOf(child), SqlSyn.windowName);
      final specNode =
          firstOfKind(childrenOf(child), SqlSyn.windowReference) ??
          firstOfKind(childrenOf(child), SqlSyn.windowDefinition);
      final name = nameNode == null ? null : _lowerIdentifierName(nameNode);
      final spec =
          specNode == null ? null : _lowerWindowSpecNode(specNode, dialect);
      if (name == null || spec == null) return const [];
      windows.add(SqlNamedWindow(name, spec));
    }
  }
  return windows;
}

List<SqlSortKey> _lowerSortKeysIn(SqlGreen clause, SqlDialect dialect) {
  final keys = <SqlSortKey>[];
  for (final child in childrenOf(clause)) {
    if (syntaxKindOf(child) != SqlSyn.sortItem) continue;
    final key = _lowerSortKey(child, dialect);
    if (key != null) keys.add(key);
  }
  return keys;
}

/// The canonical spelling of an operator token: word operators uppercased,
/// symbols unchanged.
String canonicalOperator(String text) {
  final first = text.codeUnitAt(0);
  final isLetter =
      (first >= 0x41 && first <= 0x5A) || (first >= 0x61 && first <= 0x7A);
  return isLetter ? text.toUpperCase() : text;
}

/// Decode an identifier as written: backticks removed, doubled backticks
/// collapsed.
String decodeIdentifier(String raw) {
  if (raw.length >= 2 && raw.startsWith('`') && raw.endsWith('`')) {
    return raw.substring(1, raw.length - 1).replaceAll('``', '`');
  }
  return raw;
}

/// Decode a string literal as written, including its quotes.
///
/// Handles the escapes in the subset's corpora: `''` and `\'` for a quote,
/// `\n`, `\t`, `\r`, `\0`, `\\`, and `\"`. Any other `\x` becomes `x`.
/// Raw strings (`R'...'`, `R"..."`) are returned without decoding.
String decodeStringLiteral(String raw) {
  if (raw.length >= 3 && (raw.startsWith("R'") || raw.startsWith('R"'))) {
    return raw.substring(2, raw.length - 1);
  }
  if (raw.length < 2) return raw;
  final quote = raw[0];
  final body = raw.substring(1, raw.length - 1);
  final buffer = StringBuffer();
  for (var i = 0; i < body.length; i++) {
    final char = body[i];
    if (char == '\\' && i + 1 < body.length) {
      final next = body[i + 1];
      buffer.write(switch (next) {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        '0' => '\u0000',
        _ => next,
      });
      i++;
    } else if (char == quote && i + 1 < body.length && body[i + 1] == quote) {
      buffer.write(quote);
      i++;
    } else {
      buffer.write(char);
    }
  }
  return buffer.toString();
}
