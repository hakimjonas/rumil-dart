/// Typed abstract syntax for the Spark SQL subset.
///
/// The AST is lowered from the green tree in `lower.dart`; it is a view, not
/// a second parse. Parentheses and trivia are absent, identifiers are
/// decoded (backticks stripped, doubled backticks unescaped), and clause
/// order is fixed by the node shapes rather than by source position.
///
/// The subset is the one in `SPIKE.md`: one query, with SELECT bodies, set
/// operations, joins, subqueries, and the query-level organization. CTEs and
/// the other statement classes are out.
library;

/// The SQL dialect a parse was requested for.
///
/// [databricks] behaves as [spark] in this increment. The value is recorded
/// on [SqlSelect] so later dialect-specific rules have a place to diverge.
enum SqlDialect {
  /// Apache Spark SQL.
  spark,

  /// Databricks SQL.
  databricks,
}

/// A dotted name such as `db.schema.table`.
final class SqlName {
  /// The name parts, in source order, decoded.
  final List<String> parts;

  /// Creates a name from decoded [parts].
  const SqlName(this.parts);

  /// The last part: the name without its qualifier.
  String get last => parts.last;

  /// The name as written, parts joined with `.`.
  String get joined => parts.join('.');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SqlName &&
          other.parts.length == parts.length &&
          _sameParts(other.parts, parts);

  @override
  int get hashCode => Object.hashAll(parts);

  @override
  String toString() => 'SqlName($joined)';
}

bool _sameParts(List<String> a, List<String> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A time-zone modifier on a type.
enum SqlTimeZone {
  /// No modifier was written.
  none,

  /// `WITH LOCAL TIME ZONE`.
  local,

  /// `WITHOUT TIME ZONE`.
  without,
}

/// One field of a `STRUCT` type.
///
/// The name is required; the colon between the name and the type is optional
/// in the grammar. `NOT NULL` (or `! NULL`) and `COMMENT '...'` are kept when
/// written.
final class SqlStructField {
  /// The field name, decoded. Always present: Spark's builder rejects a
  /// nameless field.
  final String name;

  /// The field's type.
  final SqlType type;

  /// Whether `NOT NULL` or `! NULL` was written.
  final bool notNull;

  /// The decoded `COMMENT` literal, or null.
  final String? comment;

  /// Creates a struct field.
  const SqlStructField(
    this.type, {
    required this.name,
    this.notNull = false,
    this.comment,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SqlStructField &&
          other.name == name &&
          other.type == type &&
          other.notNull == notNull &&
          other.comment == comment;

  @override
  int get hashCode => Object.hash(name, type, notNull, comment);

  @override
  String toString() {
    final buffer = StringBuffer();
    buffer.write('$name: ');
    buffer.write(type);
    if (notNull) buffer.write(' NOT NULL');
    if (comment != null) buffer.write(" COMMENT '$comment'");
    return buffer.toString();
  }
}

/// A data type as written in a `CAST`: a name, optional numeric parameters,
/// the interval, time-precision, or time-zone modifiers, or a structured
/// complex type.
///
/// The complex forms are additive: [elementType] is set for `ARRAY`,
/// [keyType] and [valueType] for `MAP`, [fields] for `STRUCT`, and
/// [anySrid]/[srid] for `GEOGRAPHY`/`GEOMETRY`. The primitive fields keep
/// their meaning for the non-complex forms.
final class SqlType {
  /// The type name, decoded and case preserved.
  final String name;

  /// Numeric parameters, as written. Empty when the type has none.
  final List<int> parameters;

  /// The interval's first unit, or null.
  final String? intervalFrom;

  /// The interval's `TO` unit, or null.
  final String? intervalTo;

  /// `TIME(p)` precision, or null.
  final int? timePrecision;

  /// The timestamp or time time-zone modifier.
  final SqlTimeZone timeZone;

  /// The collation name, or null.
  final SqlName? collation;

  /// `ARRAY`'s element type. Set for every parsed `ARRAY<...>`.
  final SqlType? elementType;

  /// `MAP`'s key type. Set for every parsed `MAP<..., ...>`.
  final SqlType? keyType;

  /// `MAP`'s value type. Set for every parsed `MAP<..., ...>`.
  final SqlType? valueType;

  /// `STRUCT`'s fields, in source order. Empty for `STRUCT<>`.
  final List<SqlStructField> fields;

  /// Whether `GEOGRAPHY(ANY)` or `GEOMETRY(ANY)` was written.
  final bool anySrid;

  /// The geospatial SRID, when one was written.
  final int? srid;

  /// Creates a type from a name and optional numeric parameters.
  const SqlType(this.name, [this.parameters = const []])
    : intervalFrom = null,
      intervalTo = null,
      timePrecision = null,
      timeZone = SqlTimeZone.none,
      collation = null,
      elementType = null,
      keyType = null,
      valueType = null,
      fields = const [],
      anySrid = false,
      srid = null;

  /// Creates a type with interval, precision, time-zone, collation, or
  /// structured modifiers.
  const SqlType.extended(
    this.name, {
    this.parameters = const [],
    this.intervalFrom,
    this.intervalTo,
    this.timePrecision,
    this.timeZone = SqlTimeZone.none,
    this.collation,
    this.elementType,
    this.keyType,
    this.valueType,
    this.fields = const [],
    this.anySrid = false,
    this.srid,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SqlType &&
          other.name == name &&
          other.parameters.length == parameters.length &&
          _sameNumbers(other.parameters, parameters) &&
          other.intervalFrom == intervalFrom &&
          other.intervalTo == intervalTo &&
          other.timePrecision == timePrecision &&
          other.timeZone == timeZone &&
          other.collation == collation &&
          other.elementType == elementType &&
          other.keyType == keyType &&
          other.valueType == valueType &&
          _sameFields(other.fields, fields) &&
          other.anySrid == anySrid &&
          other.srid == srid;

  @override
  int get hashCode => Object.hash(
    name,
    Object.hashAll(parameters),
    intervalFrom,
    intervalTo,
    timePrecision,
    timeZone,
    collation,
    elementType,
    keyType,
    valueType,
    Object.hashAll(fields),
    anySrid,
    srid,
  );

  @override
  String toString() {
    if (elementType != null) {
      return 'SqlType($name<$elementType>)';
    }
    if (keyType != null || valueType != null) {
      return 'SqlType($name<$keyType, $valueType>)';
    }
    if (fields.isNotEmpty) {
      return 'SqlType($name<${fields.join(', ')}>)';
    }
    if (anySrid) return 'SqlType($name(ANY))';
    if (srid != null) return 'SqlType($name($srid))';
    final buffer = StringBuffer('SqlType($name');
    if (parameters.isNotEmpty) {
      buffer.write('(${parameters.join(', ')})');
    }
    if (timePrecision != null) {
      buffer.write('($timePrecision)');
    }
    if (intervalFrom != null) {
      buffer.write(' $intervalFrom');
      if (intervalTo != null) buffer.write(' TO $intervalTo');
    }
    switch (timeZone) {
      case SqlTimeZone.local:
        buffer.write(' WITH LOCAL TIME ZONE');
      case SqlTimeZone.without:
        buffer.write(' WITHOUT TIME ZONE');
      case SqlTimeZone.none:
        break;
    }
    if (collation != null) {
      buffer.write(' COLLATE ${collation!.joined}');
    }
    buffer.write(')');
    return buffer.toString();
  }
}

bool _sameFields(List<SqlStructField> a, List<SqlStructField> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameNumbers(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// An expression.
sealed class SqlExpression {
  /// Allows subclass construction.
  const SqlExpression();
}

/// A numeric literal, with the source text preserved.
final class SqlNumber extends SqlExpression {
  /// The literal as written, for example `1.5e3`.
  final String raw;

  /// Creates a numeric literal.
  const SqlNumber(this.raw);

  @override
  String toString() => 'SqlNumber($raw)';
}

/// The kind of a typed date/time literal.
enum SqlTypedLiteralKind {
  /// `DATE '...'`.
  date,

  /// `TIME '...'`.
  time,

  /// `TIMESTAMP '...'`.
  timestamp,

  /// `TIMESTAMP_LTZ '...'`.
  timestampLtz,

  /// `TIMESTAMP_NTZ '...'`.
  timestampNtz,

  /// `INTERVAL '...'`.
  interval,
}

/// A typed date/time literal such as `DATE '2020-01-01'`.
final class SqlTypedLiteral extends SqlExpression {
  /// The literal kind.
  final SqlTypedLiteralKind kind;

  /// The source text, keyword and string, without leading trivia.
  final String raw;

  /// The decoded string value.
  final String value;

  /// Creates a typed literal.
  const SqlTypedLiteral(this.kind, this.raw, this.value);

  @override
  String toString() => 'SqlTypedLiteral(${kind.name}, $value)';
}

/// An `X'...'` binary literal.
///
/// The bytes are the result of Spark's `Hex.unhex`. An odd-length literal
/// uses its first character as the low nibble of the first byte.
final class SqlBinaryLiteral extends SqlExpression {
  /// The decoded bytes.
  final List<int> bytes;

  /// The source text without leading trivia, including the quotes.
  final String raw;

  /// Creates a binary literal.
  const SqlBinaryLiteral(this.bytes, this.raw);

  @override
  String toString() => 'SqlBinaryLiteral($raw, $bytes)';
}

/// One `value unit` pair in a multi-unit interval.
final class SqlIntervalPart {
  /// The value as written, including any sign.
  final String value;

  /// The unit, uppercased.
  final String unit;

  /// The parameter marker when the value is a `?` or `:name`.
  final SqlParameterMarker? valueParameter;

  /// Creates an interval part.
  const SqlIntervalPart(this.value, this.unit, {this.valueParameter});

  @override
  String toString() =>
      valueParameter == null ? '$value $unit' : '${valueParameter!} $unit';
}

/// An interval literal.
sealed class SqlInterval extends SqlExpression {
  /// Allows subclass construction.
  const SqlInterval();

  /// The source text, without leading trivia.
  String get raw;
}

/// `INTERVAL <value> <unit> ...`, one or more pairs.
final class SqlIntervalMulti extends SqlInterval {
  /// The value-unit pairs, in source order.
  final List<SqlIntervalPart> parts;

  @override
  final String raw;

  /// Creates a multi-unit interval.
  const SqlIntervalMulti(this.parts, this.raw);

  @override
  String toString() => 'SqlIntervalMulti(${parts.join(', ')})';
}

/// `INTERVAL <value> <from> TO <to>`.
final class SqlIntervalRange extends SqlInterval {
  /// The value as written, including any sign.
  final String value;

  /// The lower unit, uppercased.
  final String fromUnit;

  /// The upper unit, uppercased.
  final String toUnit;

  @override
  final String raw;

  /// The parameter marker when the value is a `?` or `:name`.
  final SqlParameterMarker? valueParameter;

  /// Creates a range interval.
  const SqlIntervalRange(
    this.value,
    this.fromUnit,
    this.toUnit,
    this.raw, {
    this.valueParameter,
  });

  @override
  String toString() =>
      valueParameter == null
          ? 'SqlIntervalRange($value $fromUnit TO $toUnit)'
          : 'SqlIntervalRange($valueParameter $fromUnit TO $toUnit)';
}

/// A string literal.
final class SqlString extends SqlExpression {
  /// The literal as written, including its quotes and any raw prefix.
  /// Adjacent literals are joined in source order.
  final String raw;

  /// The literal's content with quotes removed and the subset's escapes
  /// resolved. Raw strings are returned unescaped. Adjacent literals are
  /// concatenated.
  final String value;

  /// Creates a string literal.
  const SqlString(this.raw, this.value);

  @override
  String toString() => 'SqlString($value)';
}

/// A `stringLit` that mixes string literals and parameter markers.
///
/// A string literal with no marker stays a [SqlString]; this node preserves
/// the order of adjacent strings and markers when both occur.
final class SqlStringLit extends SqlExpression {
  /// The parts, in source order: [SqlString] and [SqlParameterMarker].
  final List<SqlExpression> parts;

  /// Creates a mixed string literal.
  const SqlStringLit(this.parts);

  @override
  String toString() => 'SqlStringLit($parts)';
}

/// Whether a parameter marker is positional or named.
enum SqlParameterKind {
  /// `?`.
  positional,

  /// `:name`.
  named,
}

/// A `?` or `:name` parameter marker.
final class SqlParameterMarker extends SqlExpression {
  /// The marker kind.
  final SqlParameterKind kind;

  /// The decoded name for a named marker, or null for a positional marker.
  final String? name;

  /// Creates a positional marker.
  const SqlParameterMarker.positional()
    : kind = SqlParameterKind.positional,
      name = null;

  /// Creates a named marker.
  const SqlParameterMarker.named(this.name) : kind = SqlParameterKind.named;

  @override
  String toString() =>
      kind == SqlParameterKind.positional
          ? 'SqlParameterMarker(positional)'
          : 'SqlParameterMarker(named: $name)';
}

/// `NULL`.
final class SqlNull extends SqlExpression {
  /// Creates the NULL literal.
  const SqlNull();

  @override
  String toString() => 'SqlNull';
}

/// `TRUE` or `FALSE`.
final class SqlBoolean extends SqlExpression {
  /// The literal's value.
  final bool value;

  /// Creates a boolean literal.
  const SqlBoolean(this.value);

  @override
  String toString() => 'SqlBoolean($value)';
}

/// A column reference: a dotted name with no call or window.
final class SqlColumn extends SqlExpression {
  /// The referenced name.
  final SqlName name;

  /// Creates a column reference.
  const SqlColumn(this.name);

  @override
  String toString() => 'SqlColumn(${name.joined})';
}

/// `base[index]`.
///
/// The base is any primary expression: a column, a call, a cast, a collation,
/// a parenthesised expression, a lambda body value, or another subscript. The
/// index is a value expression, so it can be a comparison but not a boolean
/// connective.
final class SqlSubscript extends SqlExpression {
  /// The indexed expression.
  final SqlExpression operand;

  /// The index expression.
  final SqlExpression index;

  /// Creates a subscript.
  const SqlSubscript(this.operand, this.index);

  @override
  String toString() => 'SqlSubscript($operand[$index])';
}

/// `base.field` where the base is not a plain column name.
///
/// A dereference on a column merges into [SqlColumn], so this node only holds
/// a computed base: a subscript, a call, a cast, or an arithmetic expression.
/// Spark's builder produces `UnresolvedExtractValue(base, Literal(field))`
/// for those bases.
final class SqlDereference extends SqlExpression {
  /// The expression the field is read from.
  final SqlExpression base;

  /// The field name, decoded.
  final String field;

  /// Creates a field dereference.
  const SqlDereference(this.base, this.field);

  @override
  String toString() => 'SqlDereference($base.$field)';
}

/// `(item, item, ...)` with two or more items.
///
/// A one-item parenthesis stays a [SqlColumn] or the inner expression; it is
/// not a row constructor. Item aliases parse but are dropped, matching
/// Spark's `CreateStruct` over the item expressions.
final class SqlRowConstructor extends SqlExpression {
  /// The item expressions, in source order.
  final List<SqlExpression> items;

  /// Creates a row constructor.
  const SqlRowConstructor(this.items);

  @override
  String toString() => 'SqlRowConstructor($items)';
}

/// `operand:path`, the semi-structured extraction.
///
/// [path] is the canonical Spark JSON path. The written path stays in the
/// green tree; this node carries the canonical form the analyzer consumes.
/// [alias] is the last named path element, matching the builder's
/// `Alias(node, name)`, or null when no element has a name.
final class SqlSemiStructuredExtract extends SqlExpression {
  /// The extracted expression.
  final SqlExpression operand;

  /// The canonical JSON path, for example `$.price` or `$[0].id`.
  final String path;

  /// The last named path element, decoded, or null.
  final String? alias;

  /// Creates a semi-structured extraction.
  const SqlSemiStructuredExtract(this.operand, this.path, [this.alias]);

  @override
  String toString() =>
      'SqlSemiStructuredExtract($operand, $path'
      '${alias == null ? '' : ' AS $alias'})';
}

/// `expr COLLATE name`.
final class SqlCollate extends SqlExpression {
  /// The operand.
  final SqlExpression operand;

  /// The collation name.
  final SqlName collation;

  /// Creates a collate expression.
  const SqlCollate(this.operand, this.collation);

  @override
  String toString() => 'SqlCollate($operand, ${collation.joined})';
}

/// `*` or `qualifier.*`.
final class SqlStar extends SqlExpression {
  /// The qualifier, or null for a bare `*`.
  final SqlName? qualifier;

  /// The columns excluded by `EXCEPT (...)`. Empty when absent.
  final List<SqlName> excluded;

  /// Creates a star expression.
  const SqlStar([this.qualifier, this.excluded = const []]);

  @override
  String toString() {
    final base =
        qualifier == null ? 'SqlStar' : 'SqlStar(${qualifier!.joined})';
    if (excluded.isEmpty) return base;
    return '$base EXCEPT (${excluded.map((name) => name.joined).join(', ')})';
  }
}

/// A prefix operator applied to an operand.
final class SqlUnary extends SqlExpression {
  /// The operator as written, uppercased for word operators.
  final String operator;

  /// The operand.
  final SqlExpression operand;

  /// Creates a unary expression.
  const SqlUnary(this.operator, this.operand);

  @override
  String toString() => 'SqlUnary($operator, $operand)';
}

/// A binary operator applied to two operands.
final class SqlBinary extends SqlExpression {
  /// The operator as written, uppercased for word operators.
  final String operator;

  /// The left operand.
  final SqlExpression left;

  /// The right operand.
  final SqlExpression right;

  /// Creates a binary expression.
  const SqlBinary(this.operator, this.left, this.right);

  @override
  String toString() => 'SqlBinary($left $operator $right)';
}

/// `expr IS [NOT] NULL`.
final class SqlIsNull extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// Whether the test is negated.
  final bool negated;

  /// Creates an IS NULL test.
  const SqlIsNull(this.operand, {this.negated = false});

  @override
  String toString() => 'SqlIsNull($operand, negated: $negated)';
}

/// The boolean literal in an `IS [NOT] TRUE|FALSE|UNKNOWN` test.
enum SqlBooleanValue {
  /// `TRUE`.
  trueValue,

  /// `FALSE`.
  falseValue,

  /// `UNKNOWN`.
  unknown,
}

/// `expr IS [NOT] TRUE|FALSE|UNKNOWN`.
final class SqlIsBoolean extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The tested boolean value.
  final SqlBooleanValue value;

  /// Whether the test is negated.
  final bool negated;

  /// Creates an IS boolean test.
  const SqlIsBoolean(this.operand, this.value, {this.negated = false});

  @override
  String toString() =>
      'SqlIsBoolean($operand, ${value.name}, negated: $negated)';
}

/// `expr IS [NOT] DISTINCT FROM right`.
final class SqlIsDistinctFrom extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The comparison expression.
  final SqlExpression right;

  /// Whether the test is negated.
  final bool negated;

  /// Creates an IS DISTINCT FROM test.
  const SqlIsDistinctFrom(this.operand, this.right, {this.negated = false});

  @override
  String toString() => 'SqlIsDistinctFrom($operand, $right, negated: $negated)';
}

/// `expr [NOT] BETWEEN lower AND upper`.
final class SqlBetween extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The lower bound.
  final SqlExpression lower;

  /// The upper bound.
  final SqlExpression upper;

  /// Whether the test is negated.
  final bool negated;

  /// Creates a BETWEEN test.
  const SqlBetween(
    this.operand,
    this.lower,
    this.upper, {
    this.negated = false,
  });

  @override
  String toString() =>
      'SqlBetween($operand, $lower, $upper, negated: $negated)';
}

/// `expr [NOT] IN (item, ...)`.
final class SqlIn extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The listed values.
  final List<SqlExpression> values;

  /// Whether the test is negated.
  final bool negated;

  /// Creates an IN test.
  const SqlIn(this.operand, this.values, {this.negated = false});

  @override
  String toString() => 'SqlIn($operand, $values, negated: $negated)';
}

/// `expr [NOT] IN (query)`.
final class SqlInSubquery extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The subquery.
  final SqlQuery query;

  /// Whether the test is negated.
  final bool negated;

  /// Creates an IN-subquery test.
  const SqlInSubquery(this.operand, this.query, {this.negated = false});

  @override
  String toString() => 'SqlInSubquery($operand, $query, negated: $negated)';
}

/// `EXISTS (query)`.
final class SqlExists extends SqlExpression {
  /// The subquery.
  final SqlQuery query;

  /// Creates an EXISTS test.
  const SqlExists(this.query);

  @override
  String toString() => 'SqlExists($query)';
}

/// `(query)` in an expression position.
final class SqlScalarSubquery extends SqlExpression {
  /// The subquery.
  final SqlQuery query;

  /// Creates a scalar subquery.
  const SqlScalarSubquery(this.query);

  @override
  String toString() => 'SqlScalarSubquery($query)';
}

/// `expr [NOT] LIKE|ILIKE pattern [ESCAPE string]`.
///
/// The pattern is any value expression, so it can be a column or an
/// arithmetic expression, not only a string literal. [caseInsensitive] is
/// true for `ILIKE`. [escape] is the decoded `ESCAPE` literal, with one
/// character in practice.
final class SqlLike extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The pattern value.
  final SqlExpression pattern;

  /// Whether the keyword was `ILIKE`.
  final bool caseInsensitive;

  /// The decoded `ESCAPE` literal, or null when absent.
  final String? escape;

  /// Whether the test is negated.
  final bool negated;

  /// Creates a LIKE or ILIKE test.
  const SqlLike(
    this.operand,
    this.pattern, {
    this.caseInsensitive = false,
    this.escape,
    this.negated = false,
  });

  @override
  String toString() =>
      'SqlLike($operand, $pattern'
      '${caseInsensitive ? ', ilike' : ''}'
      '${escape == null ? '' : ', escape: "$escape"'}'
      ', negated: $negated)';
}

/// `expr [NOT] LIKE|ILIKE (ANY|SOME|ALL) (value, ...)`.
final class SqlQuantifiedLike extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// Whether the keyword was `ILIKE`.
  final bool caseInsensitive;

  /// The quantifier: [SqlQuantifier.any], [SqlQuantifier.some], or
  /// [SqlQuantifier.all].
  final SqlQuantifier quantifier;

  /// The listed patterns. Empty for the `()` form.
  final List<SqlExpression> values;

  /// Whether the test is negated.
  final bool negated;

  /// Creates a quantified LIKE or ILIKE test.
  const SqlQuantifiedLike(
    this.operand,
    this.quantifier,
    this.values, {
    this.caseInsensitive = false,
    this.negated = false,
  });

  @override
  String toString() =>
      'SqlQuantifiedLike($operand, '
      '${caseInsensitive ? 'ilike' : 'like'} ${quantifier.name} $values'
      ', negated: $negated)';
}

/// `expr [NOT] RLIKE pattern`.
final class SqlRlike extends SqlExpression {
  /// The tested expression.
  final SqlExpression operand;

  /// The pattern value.
  final SqlExpression pattern;

  /// Whether the test is negated.
  final bool negated;

  /// Creates an RLIKE test.
  const SqlRlike(this.operand, this.pattern, {this.negated = false});

  @override
  String toString() => 'SqlRlike($operand, $pattern, negated: $negated)';
}

/// `CASE WHEN condition THEN result ... [ELSE result] END`.
///
/// Only the searched form is in the subset; the simple form
/// (`CASE operand WHEN ...`) is deferred.
final class SqlCase extends SqlExpression {
  /// The WHEN branches, in source order.
  final List<SqlWhen> branches;

  /// The ELSE result, or null when there is no ELSE.
  final SqlExpression? otherwise;

  /// The simple case's value, or null for the searched form.
  final SqlExpression? caseValue;

  /// Creates a CASE expression.
  const SqlCase(this.branches, [this.otherwise, this.caseValue]);

  @override
  String toString() =>
      caseValue == null
          ? 'SqlCase($branches, else: $otherwise)'
          : 'SqlCase($caseValue, $branches, else: $otherwise)';
}

/// One `WHEN condition THEN result` branch.
final class SqlWhen {
  /// The branch condition.
  final SqlExpression condition;

  /// The branch result.
  final SqlExpression result;

  /// Creates a branch.
  const SqlWhen(this.condition, this.result);

  @override
  String toString() => 'SqlWhen($condition -> $result)';
}

/// `CAST(expr AS type)` or `expr::type`.
final class SqlCast extends SqlExpression {
  /// The converted expression.
  final SqlExpression operand;

  /// The target type.
  final SqlType type;

  /// Whether the cast was written as `TRY_CAST`.
  ///
  /// `CAST` and the `::` postfix leave this false. `TRY_CAST` sets it true.
  final bool tryCast;

  /// Creates a cast.
  const SqlCast(this.operand, this.type, {this.tryCast = false});

  @override
  String toString() =>
      'SqlCast(${tryCast ? 'TRY_CAST' : 'CAST'}($operand AS $type))';
}

/// `expr AS (name, ...)` in a select item.
///
/// The names are decoded and keep their case. This is the parser-side
/// multi-alias node; the analyzer's generator semantics are out of scope.
final class SqlMultiAlias extends SqlExpression {
  /// The aliased expression.
  final SqlExpression expression;

  /// The alias names, in source order.
  final List<String> names;

  /// Creates a multi-alias expression.
  const SqlMultiAlias(this.expression, this.names);

  @override
  String toString() => 'SqlMultiAlias($expression, [${names.join(', ')}])';
}

/// The trim direction in a `TRIM` special form.
enum SqlTrimOption {
  /// `BOTH` or the default.
  both,

  /// `LEADING`.
  leading,

  /// `TRAILING`.
  trailing,
}

/// `TRIM([BOTH | LEADING | TRAILING] [trimString] FROM operand)`.
final class SqlTrim extends SqlExpression {
  /// The source expression.
  final SqlExpression operand;

  /// The trim string expression, or null.
  final SqlExpression? trimString;

  /// The trim direction; `BOTH` when omitted.
  final SqlTrimOption option;

  /// Creates a trim expression.
  const SqlTrim(
    this.operand, {
    this.trimString,
    this.option = SqlTrimOption.both,
  });

  @override
  String toString() =>
      'SqlTrim($operand, trimString: $trimString, option: ${option.name})';
}

/// `SUBSTRING|SUBSTR(str FROM pos [FOR len])`.
final class SqlSubstring extends SqlExpression {
  /// The source string.
  final SqlExpression str;

  /// The start position.
  final SqlExpression pos;

  /// The optional length.
  final SqlExpression? len;

  /// Creates a substring expression.
  const SqlSubstring(this.str, this.pos, [this.len]);

  @override
  String toString() => 'SqlSubstring($str, $pos, $len)';
}

/// `OVERLAY(input PLACING replace FROM pos [FOR len])`.
final class SqlOverlay extends SqlExpression {
  /// The input string.
  final SqlExpression input;

  /// The replacement string.
  final SqlExpression replace;

  /// The start position.
  final SqlExpression pos;

  /// The optional length.
  final SqlExpression? len;

  /// Creates an overlay expression.
  const SqlOverlay(this.input, this.replace, this.pos, [this.len]);

  @override
  String toString() => 'SqlOverlay($input, $replace, $pos, $len)';
}

/// `POSITION(substr IN str)`.
final class SqlPosition extends SqlExpression {
  /// The substring to find.
  final SqlExpression substr;

  /// The string to search.
  final SqlExpression str;

  /// Creates a position expression.
  const SqlPosition(this.substr, this.str);

  @override
  String toString() => 'SqlPosition($substr, $str)';
}

/// One argument of a `STRUCT(...)` constructor.
sealed class SqlStructArgument {
  /// Allows subclass construction.
  const SqlStructArgument();
}

/// An expression argument, optionally named by `AS name`.
final class SqlStructFieldArgument extends SqlStructArgument {
  /// The argument expression.
  final SqlExpression expression;

  /// The decoded alias, or null.
  final String? name;

  /// Creates an expression argument.
  const SqlStructFieldArgument(this.expression, [this.name]);

  @override
  String toString() =>
      name == null
          ? 'SqlStructFieldArgument($expression)'
          : 'SqlStructFieldArgument($expression AS $name)';
}

/// A star argument: `*` or `qualifier.*`.
final class SqlStructStarArgument extends SqlStructArgument {
  /// The qualifier, or null for a bare `*`.
  final SqlName? qualifier;

  /// Creates a star argument.
  const SqlStructStarArgument([this.qualifier]);

  @override
  String toString() =>
      qualifier == null
          ? 'SqlStructStarArgument'
          : 'SqlStructStarArgument(${qualifier!.joined})';
}

/// `STRUCT([argument, ...])`.
final class SqlStruct extends SqlExpression {
  /// The arguments, in source order.
  final List<SqlStructArgument> arguments;

  /// Creates a struct constructor.
  const SqlStruct(this.arguments);

  @override
  String toString() => 'SqlStruct($arguments)';
}

/// `EXTRACT(field FROM source)`.
///
/// [field] is the name as written, decoded (backticks removed) and with its
/// case preserved; the analyzer normalizes the unit. It is a name literal,
/// not an expression, so this is not a [SqlFunctionCall].
final class SqlExtract extends SqlExpression {
  /// The field name.
  final String field;

  /// The source expression.
  final SqlExpression source;

  /// Creates an EXTRACT expression.
  const SqlExtract(this.field, this.source);

  @override
  String toString() => 'SqlExtract(EXTRACT($field FROM $source))';
}

/// A lambda expression: `x -> body` or `(x, y, ...) -> body`.
///
/// The parameters are not bound at parse time. References in [body] stay
/// [SqlColumn] nodes, as Spark's builder leaves them before analysis.
final class SqlLambda extends SqlExpression {
  /// The parameter names, in source order.
  final List<String> parameters;

  /// The body, parsed at the full expression level so the arrow binds it.
  final SqlExpression body;

  /// Creates a lambda.
  const SqlLambda(this.parameters, this.body);

  @override
  String toString() => 'SqlLambda(${parameters.join(', ')} -> $body)';
}

/// A named function argument: `name => value`.
///
/// Appears only in a function-call or table-function argument list, so
/// [SqlFunctionCall.arguments] and [SqlTableFunction.arguments] can hold it.
/// The value is a full expression; a lambda value is a [SqlLambda].
final class SqlNamedArgument extends SqlExpression {
  /// The argument name.
  final String name;

  /// The argument value.
  final SqlExpression value;

  /// Creates a named argument.
  const SqlNamedArgument(this.name, this.value);

  @override
  String toString() => 'SqlNamedArgument($name => $value)';
}

/// A `TABLE(table) ...` argument of a table-valued function.
final class SqlTableArgument extends SqlExpression {
  /// The input table name, or null for the query form.
  final SqlName? name;

  /// The input query, or null for the identifier forms.
  final SqlQuery? query;

  /// The decoded alias, or null.
  final String? alias;

  /// The partition expressions, in source order.
  final List<SqlExpression> partitionBy;

  /// The order keys, in source order.
  final List<SqlSortKey> orderBy;

  /// Whether `WITH SINGLE PARTITION` was written.
  final bool singlePartition;

  /// Creates a table argument.
  const SqlTableArgument(
    this.name, {
    this.query,
    this.alias,
    this.partitionBy = const [],
    this.orderBy = const [],
    this.singlePartition = false,
  });

  @override
  String toString() =>
      'SqlTableArgument(name: $name, query: $query, alias: $alias, '
      'partitionBy: $partitionBy, orderBy: $orderBy, '
      'singlePartition: $singlePartition)';
}

/// The `IGNORE NULLS`/`RESPECT NULLS` option on a function call.
enum SqlNullsOption {
  /// No option was written.
  none,

  /// `IGNORE NULLS`.
  ignore,

  /// `RESPECT NULLS`.
  respect,
}

/// A function call, with optional suffixes and a window specification.
final class SqlFunctionCall extends SqlExpression {
  /// The function name.
  final SqlName name;

  /// Whether the call was written with `DISTINCT`.
  final bool distinct;

  /// Whether the argument list is `*`.
  final bool star;

  /// The arguments, in source order. Empty when [star] is true.
  final List<SqlExpression> arguments;

  /// The `WITHIN GROUP (ORDER BY ...)` keys, or null.
  final List<SqlSortKey>? withinGroup;

  /// The `FILTER (WHERE ...)` condition, or null.
  final SqlExpression? filter;

  /// The `IGNORE NULLS`/`RESPECT NULLS` option.
  final SqlNullsOption nulls;

  /// The `OVER` specification, or null.
  final SqlWindowSpec? window;

  /// Creates a function call.
  const SqlFunctionCall(
    this.name, {
    this.distinct = false,
    this.star = false,
    this.arguments = const [],
    this.withinGroup,
    this.filter,
    this.nulls = SqlNullsOption.none,
    this.window,
  });

  @override
  String toString() {
    final buffer = StringBuffer('SqlFunctionCall(${name.joined}, $arguments)');
    if (withinGroup != null) {
      buffer.write(' WITHIN GROUP (ORDER BY ${withinGroup!.join(', ')})');
    }
    if (filter != null) buffer.write(' FILTER (WHERE $filter)');
    if (nulls == SqlNullsOption.ignore) buffer.write(' IGNORE NULLS');
    if (nulls == SqlNullsOption.respect) buffer.write(' RESPECT NULLS');
    if (window != null) buffer.write(' OVER $window');
    return buffer.toString();
  }
}

/// A window specification: a reference to a named window or a definition.
sealed class SqlWindowSpec {
  /// Allows subclass construction.
  const SqlWindowSpec();
}

/// `OVER name`, `OVER (name)`, or `AS name` in a `WINDOW` clause.
final class SqlWindowReference extends SqlWindowSpec {
  /// The referenced name, decoded.
  final String name;

  /// Creates a window reference.
  const SqlWindowReference(this.name);

  @override
  String toString() => 'SqlWindowReference($name)';
}

/// `( [PARTITION BY ...] [ORDER BY ...] [frame] )`.
final class SqlWindowDefinition extends SqlWindowSpec {
  /// The `PARTITION BY` expressions, in source order.
  final List<SqlExpression> partitionBy;

  /// The `ORDER BY` keys, in source order.
  final List<SqlSortKey> orderBy;

  /// The frame, or null.
  final SqlWindowFrame? frame;

  /// Creates a window definition.
  const SqlWindowDefinition({
    this.partitionBy = const [],
    this.orderBy = const [],
    this.frame,
  });

  @override
  String toString() =>
      'SqlWindowDefinition(partitionBy: $partitionBy, '
      'orderBy: $orderBy, frame: $frame)';
}

/// The frame kind.
enum SqlFrameKind {
  /// `ROWS`.
  rows,

  /// `RANGE`.
  range,
}

/// `ROWS|RANGE bound [BETWEEN bound AND bound]`.
final class SqlWindowFrame {
  /// The frame kind.
  final SqlFrameKind kind;

  /// The start bound.
  final SqlFrameBound start;

  /// The end bound, or null for a single-bound frame.
  final SqlFrameBound? end;

  /// Creates a window frame.
  const SqlWindowFrame(this.kind, this.start, [this.end]);

  @override
  String toString() =>
      'SqlWindowFrame(${kind.name}, $start${end == null ? '' : ', $end'})';
}

/// One frame bound.
sealed class SqlFrameBound {
  /// Allows subclass construction.
  const SqlFrameBound();
}

/// `UNBOUNDED PRECEDING`.
final class SqlUnboundedPreceding extends SqlFrameBound {
  /// Creates an unbounded preceding bound.
  const SqlUnboundedPreceding();

  @override
  String toString() => 'SqlUnboundedPreceding';
}

/// `UNBOUNDED FOLLOWING`.
final class SqlUnboundedFollowing extends SqlFrameBound {
  /// Creates an unbounded following bound.
  const SqlUnboundedFollowing();

  @override
  String toString() => 'SqlUnboundedFollowing';
}

/// `CURRENT ROW`.
final class SqlCurrentRow extends SqlFrameBound {
  /// Creates a current-row bound.
  const SqlCurrentRow();

  @override
  String toString() => 'SqlCurrentRow';
}

/// `expr PRECEDING`.
final class SqlPreceding extends SqlFrameBound {
  /// The written value.
  final SqlExpression value;

  /// Creates a preceding bound.
  const SqlPreceding(this.value);

  @override
  String toString() => 'SqlPreceding($value)';
}

/// `expr FOLLOWING`.
final class SqlFollowing extends SqlFrameBound {
  /// The written value.
  final SqlExpression value;

  /// Creates a following bound.
  const SqlFollowing(this.value);

  @override
  String toString() => 'SqlFollowing($value)';
}

/// One `name AS windowSpec` entry in a `WINDOW` clause.
final class SqlNamedWindow {
  /// The decoded window name.
  final String name;

  /// The referenced or defined specification.
  final SqlWindowSpec spec;

  /// Creates a named window.
  const SqlNamedWindow(this.name, this.spec);

  @override
  String toString() => 'SqlNamedWindow($name, $spec)';
}

/// A sort direction.
enum SqlSortDirection {
  /// `ASC`.
  ascending,

  /// `DESC`.
  descending,

  /// Neither direction was written.
  unspecified,
}

/// The quantifier that follows `SELECT`.
enum SqlQuantifier {
  /// No quantifier was written.
  none,

  /// `SELECT ALL`.
  all,

  /// `SELECT DISTINCT`.
  distinct,

  /// `ANY` in a quantified predicate. `SELECT` never produces this value.
  any,

  /// `SOME` in a quantified predicate. `SELECT` never produces this value.
  some,
}

/// The null ordering on a sort key.
enum SqlNullsOrdering {
  /// `NULLS FIRST`.
  first,

  /// `NULLS LAST`.
  last,
}

/// One `ORDER BY` element.
final class SqlSortKey {
  /// The sort expression.
  final SqlExpression expression;

  /// The direction, or [SqlSortDirection.unspecified].
  final SqlSortDirection direction;

  /// The null ordering, or null when none was written.
  final SqlNullsOrdering? nulls;

  /// Creates a sort key.
  const SqlSortKey(
    this.expression, [
    this.direction = SqlSortDirection.unspecified,
    this.nulls,
  ]);

  @override
  String toString() {
    final base = 'SqlSortKey($expression, $direction)';
    if (nulls == null) return base;
    return '$base NULLS ${nulls == SqlNullsOrdering.first ? 'FIRST' : 'LAST'}';
  }
}

/// One item in a select list.
sealed class SqlSelectItem {
  /// Allows subclass construction.
  const SqlSelectItem();
}

/// `*` or `qualifier.*`.
final class SqlStarItem extends SqlSelectItem {
  /// The qualifier, or null for a bare `*`.
  final SqlName? qualifier;

  /// The columns excluded by `EXCEPT (...)`. Empty when absent.
  final List<SqlName> excluded;

  /// Creates a star item.
  const SqlStarItem([this.qualifier, this.excluded = const []]);

  @override
  String toString() {
    final base =
        qualifier == null ? 'SqlStarItem' : 'SqlStarItem(${qualifier!.joined})';
    if (excluded.isEmpty) return base;
    return '$base EXCEPT (${excluded.map((name) => name.joined).join(', ')})';
  }
}

/// An expression with an optional alias.
final class SqlExpressionItem extends SqlSelectItem {
  /// The selected expression.
  final SqlExpression expression;

  /// The alias, decoded, or null.
  final String? alias;

  /// Creates an expression item.
  const SqlExpressionItem(this.expression, [this.alias]);

  @override
  String toString() =>
      alias == null
          ? 'SqlExpressionItem($expression)'
          : 'SqlExpressionItem($expression AS $alias)';
}

/// One item in a GROUP BY clause.
///
/// The hierarchy keeps the written form: a plain expression, a parenthesized
/// grouping set, and the three analytics forms are distinct nodes. Nested
/// analytics inside [SqlGroupingSets.elements] are not flattened.
sealed class SqlGrouping {
  /// Allows subclass construction.
  const SqlGrouping();
}

/// A plain GROUP BY expression, with an alias in a pipe aggregate.
final class SqlGroupingExpression extends SqlGrouping {
  /// The grouping expression.
  final SqlExpression expression;

  /// The alias, or null. Only a pipe aggregate accepts an alias.
  final String? alias;

  /// Creates a plain grouping expression.
  const SqlGroupingExpression(this.expression, [this.alias]);

  @override
  String toString() =>
      alias == null
          ? 'SqlGroupingExpression($expression)'
          : 'SqlGroupingExpression($expression AS $alias)';
}

/// One grouping set: `(expr, ...)` or a bare expression.
///
/// The empty list is the empty set `()`.
final class SqlGroupingSetNode extends SqlGrouping {
  /// The set members, in source order.
  final List<SqlExpression> expressions;

  /// Creates a grouping set.
  const SqlGroupingSetNode(this.expressions);

  @override
  String toString() => 'SqlGroupingSetNode($expressions)';
}

/// `ROLLUP(set, ...)` or the `WITH ROLLUP` suffix.
final class SqlRollup extends SqlGrouping {
  /// The grouping sets, in source order.
  final List<SqlGroupingSetNode> sets;

  /// Creates a rollup.
  const SqlRollup(this.sets);

  @override
  String toString() => 'SqlRollup($sets)';
}

/// `CUBE(set, ...)` or the `WITH CUBE` suffix.
final class SqlCube extends SqlGrouping {
  /// The grouping sets, in source order.
  final List<SqlGroupingSetNode> sets;

  /// Creates a cube.
  const SqlCube(this.sets);

  @override
  String toString() => 'SqlCube($sets)';
}

/// `GROUPING SETS (element, ...)`, with the preceding plain expressions of
/// the suffix form.
final class SqlGroupingSets extends SqlGrouping {
  /// The elements: grouping sets and nested analytics, in source order.
  final List<SqlGrouping> elements;

  /// The plain expressions written before a suffix `GROUPING SETS`. Empty for
  /// the explicit form.
  final List<SqlExpression> plain;

  /// Creates a grouping-sets node.
  const SqlGroupingSets(this.elements, {this.plain = const []});

  @override
  String toString() =>
      plain.isEmpty
          ? 'SqlGroupingSets($elements)'
          : 'SqlGroupingSets($elements, plain: $plain)';
}

/// A table alias with its optional column aliases.
final class SqlTableAlias {
  /// The alias name, decoded.
  final String name;

  /// The column aliases, decoded. Empty when none were written.
  final List<String> columns;

  /// Creates a table alias.
  const SqlTableAlias(this.name, [this.columns = const []]);

  @override
  String toString() => columns.isEmpty ? name : '$name(${columns.join(', ')})';
}

/// One `expression [AS alias]` pivot value.
final class SqlPivotValue {
  /// The value expression, which may be a [SqlRowConstructor].
  final SqlExpression expression;

  /// The value alias, decoded, or null.
  final String? alias;

  /// Creates a pivot value.
  const SqlPivotValue(this.expression, [this.alias]);

  @override
  String toString() => alias == null ? '$expression' : '$expression AS $alias';
}

/// `PIVOT (aggregates FOR columns IN (values)) [alias]`.
final class SqlPivot {
  /// The aggregate expressions, with their aliases.
  final List<SqlSelectItem> aggregates;

  /// The `FOR` columns, in source order.
  final List<SqlName> forColumns;

  /// The `IN` values, in source order.
  final List<SqlPivotValue> values;

  /// The clause alias, decoded, or null.
  final String? alias;

  /// Creates a pivot clause.
  const SqlPivot(this.aggregates, this.forColumns, this.values, {this.alias});

  @override
  String toString() =>
      'SqlPivot($aggregates, FOR $forColumns IN $values'
      '${alias == null ? '' : ' AS $alias'})';
}

/// One column tuple of a multi-value unpivot, with an optional alias.
final class SqlUnpivotColumn {
  /// The unpivoted column names, in source order.
  final List<SqlName> columns;

  /// The tuple alias, decoded, or null.
  final String? alias;

  /// Creates an unpivot column entry.
  const SqlUnpivotColumn(this.columns, [this.alias]);

  @override
  String toString() =>
      '(${columns.map((name) => name.joined).join(', ')})'
      '${alias == null ? '' : ' AS $alias'}';
}

/// `UNPIVOT [INCLUDE | EXCLUDE NULLS] (operator) [alias]`.
final class SqlUnpivot {
  /// Whether `INCLUDE NULLS` was written, `EXCLUDE NULLS`, or null when the
  /// clause was absent. Spark excludes nulls by default.
  final bool? includeNulls;

  /// The value columns, in source order. One for a single-value unpivot,
  /// several for a multi-value one.
  final List<SqlName> valueColumns;

  /// The name column, decoded.
  final String nameColumn;

  /// The unpivoted column sets, in source order.
  final List<SqlUnpivotColumn> columns;

  /// The clause alias, decoded, or null.
  final String? alias;

  /// Creates an unpivot clause.
  const SqlUnpivot(
    this.includeNulls,
    this.valueColumns,
    this.nameColumn,
    this.columns, {
    this.alias,
  });

  @override
  String toString() =>
      'SqlUnpivot(${includeNulls == null ? '' : 'includeNulls: $includeNulls, '}'
      '$valueColumns FOR $nameColumn IN $columns'
      '${alias == null ? '' : ' AS $alias'})';
}

/// A relation in a FROM clause.
sealed class SqlRelation {
  /// Allows subclass construction.
  const SqlRelation();

  /// The table alias, or null.
  SqlTableAlias? get alias;
}

/// The sample type written before the `TABLESAMPLE` method.
enum SqlSampleType {
  /// `SYSTEM`.
  system,

  /// `BERNOULLI`.
  bernoulli,
}

/// The method inside a `TABLESAMPLE` parenthesis.
sealed class SqlSampleMethod {
  /// Allows subclass construction.
  const SqlSampleMethod();
}

/// `[MINUS] number PERCENT`.
final class SqlSamplePercent extends SqlSampleMethod {
  /// The signed percentage as written.
  final double percent;

  /// Whether the value was written with a decimal point.
  final bool decimal;

  /// Creates a percentage sample.
  const SqlSamplePercent(this.percent, {this.decimal = false});

  @override
  String toString() =>
      'SqlSamplePercent($percent${decimal ? ', decimal: true' : ''})';
}

/// `expression ROWS`.
final class SqlSampleRows extends SqlSampleMethod {
  /// The row-count expression.
  final SqlExpression rows;

  /// Creates a row sample.
  const SqlSampleRows(this.rows);

  @override
  String toString() => 'SqlSampleRows($rows)';
}

/// `BUCKET numerator OUT OF denominator [ON target]`.
final class SqlSampleBucket extends SqlSampleMethod {
  /// The bucket numerator, or null when it is a parameter.
  final int? numerator;

  /// The bucket denominator, or null when it is a parameter.
  final int? denominator;

  /// The numerator parameter marker, or null for an integer numerator.
  final SqlParameterMarker? numeratorParameter;

  /// The denominator parameter marker, or null for an integer denominator.
  final SqlParameterMarker? denominatorParameter;

  /// The `ON` target, or null.
  final SqlSampleOn? on;

  /// Creates a bucket sample.
  const SqlSampleBucket(
    this.numerator,
    this.denominator, {
    this.on,
    this.numeratorParameter,
    this.denominatorParameter,
  });

  @override
  String toString() =>
      'SqlSampleBucket(${numerator ?? numeratorParameter} OUT OF '
      '${denominator ?? denominatorParameter}'
      '${on == null ? '' : ', on: $on'})';
}

/// A byte-length sampling expression.
final class SqlSampleBytes extends SqlSampleMethod {
  /// The byte-length expression.
  final SqlExpression bytes;

  /// Creates a byte-length sample.
  const SqlSampleBytes(this.bytes);

  @override
  String toString() => 'SqlSampleBytes($bytes)';
}

/// The `ON` target of a bucket sample: a column or a zero-argument function.
final class SqlSampleOn {
  /// The column or function name.
  final SqlName name;

  /// Whether the name was written with `()`.
  final bool function;

  /// Creates a bucket target.
  const SqlSampleOn(this.name, {required this.function});

  @override
  String toString() => 'SqlSampleOn(${name.joined}${function ? '()' : ''})';
}

/// One `TABLESAMPLE (method) [REPEATABLE (seed)]` clause.
final class SqlSample {
  /// The written `SYSTEM` or `BERNOULLI`, or null when neither was written.
  final SqlSampleType? type;

  /// The sampling method.
  final SqlSampleMethod method;

  /// The `REPEATABLE` seed, or null.
  final int? seed;

  /// The seed parameter marker, or null.
  final SqlParameterMarker? seedParameter;

  /// Creates a sample clause.
  const SqlSample(this.method, {this.type, this.seed, this.seedParameter});

  @override
  String toString() =>
      'SqlSample(type: ${type?.name}, method: $method, '
      'seed: ${seed ?? seedParameter})';
}

/// The version or timestamp domain of a temporal or changes clause.
enum SqlTemporalKind {
  /// `SYSTEM_VERSION`.
  systemVersion,

  /// `VERSION`.
  version,

  /// `SYSTEM_TIME`.
  systemTime,

  /// `TIMESTAMP`.
  timestamp,
}

/// A `version` value: an integer literal or a string literal.
final class SqlVersion {
  /// The written value, decoded for a string literal.
  final String value;

  /// Whether the value was an integer literal.
  final bool integer;

  /// The parameter marker when the version is `?` or `:name`.
  final SqlParameterMarker? parameter;

  /// Creates a version.
  const SqlVersion(this.value, {required this.integer, this.parameter});

  /// Creates a parameter version.
  const SqlVersion.parameter(SqlParameterMarker this.parameter)
    : value = '',
      integer = false;

  @override
  String toString() =>
      parameter != null
          ? 'SqlVersion(parameter: $parameter)'
          : integer
          ? 'SqlVersion($value)'
          : 'SqlVersion(\'$value\')';
}

/// A `FOR? (SYSTEM_VERSION | VERSION | SYSTEM_TIME | TIMESTAMP) AS OF value`
/// temporal clause.
final class SqlTemporalClause {
  /// The written kind.
  final SqlTemporalKind kind;

  /// Whether `FOR` was written.
  final bool forClause;

  /// The version value for a version kind, or null for a time kind.
  final SqlVersion? version;

  /// The timestamp value for a time kind, or null for a version kind.
  final SqlExpression? timestamp;

  /// Creates a temporal clause.
  const SqlTemporalClause(
    this.kind, {
    required this.forClause,
    this.version,
    this.timestamp,
  });

  @override
  String toString() =>
      'SqlTemporalClause(${kind.name}, forClause: $forClause'
      '${version == null ? '' : ', version: $version'}'
      '${timestamp == null ? '' : ', timestamp: $timestamp'})';
}

/// The optional `INCLUSIVE` or `EXCLUSIVE` marker on a changes bound.
enum SqlChangesBoundary {
  /// `INCLUSIVE`.
  inclusive,

  /// `EXCLUSIVE`.
  exclusive,
}

/// One start or end bound of a [SqlChangesClause].
final class SqlChangesBound {
  /// The written kind.
  final SqlTemporalKind kind;

  /// The version value for a version kind, or null for a time kind.
  final SqlVersion? version;

  /// The timestamp value for a time kind, or null for a version kind.
  final SqlExpression? timestamp;

  /// The written boundary marker, or null when neither was written.
  final SqlChangesBoundary? boundary;

  /// Creates a changes bound.
  const SqlChangesBound({
    required this.kind,
    this.version,
    this.timestamp,
    this.boundary,
  });

  @override
  String toString() =>
      'SqlChangesBound(${kind.name}'
      '${version == null ? '' : ', version: $version'}'
      '${timestamp == null ? '' : ', timestamp: $timestamp'}'
      '${boundary == null ? '' : ', boundary: ${boundary!.name}'})';
}

/// A `CHANGES FROM ... [TO ...]` changes clause.
final class SqlChangesClause {
  /// The optional start bound. Null only for a streaming changes clause.
  final SqlChangesBound? start;

  /// The optional end bound.
  final SqlChangesBound? end;

  /// Creates a changes clause.
  const SqlChangesClause({this.start, this.end});

  @override
  String toString() => 'SqlChangesClause(start: $start, end: $end)';
}

/// A `CHANGES [FROM ...]` streaming changes clause with no end bound.
final class SqlStreamChangesClause {
  /// The optional start bound, or null when the clause is bare `CHANGES`.
  final SqlChangesBound? start;

  /// Creates a streaming changes clause.
  const SqlStreamChangesClause({this.start});

  @override
  String toString() => 'SqlStreamChangesClause(start: $start)';
}

/// A `WATERMARK expression DELAY OF interval` clause.
final class SqlWatermarkClause {
  /// The watermark column expression.
  final SqlExpression column;

  /// The delay interval expression.
  final SqlExpression delay;

  /// Creates a watermark clause.
  const SqlWatermarkClause(this.column, this.delay);

  @override
  String toString() => 'SqlWatermarkClause($column DELAY OF $delay)';
}

/// An `IDENTIFIED BY name` clause.
final class SqlIdentifiedByClause {
  /// The source name as written.
  final String source;

  /// Creates an identified-by clause.
  const SqlIdentifiedByClause(this.source);

  @override
  String toString() => 'SqlIdentifiedByClause($source)';
}

/// A `WITH (property, ...)` relation options clause.
final class SqlRelationOptions {
  /// The options, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a relation options clause.
  const SqlRelationOptions(this.properties);

  @override
  String toString() => 'SqlRelationOptions($properties)';
}

/// A table reference.
final class SqlTable extends SqlRelation {
  /// The table name.
  final SqlName name;

  @override
  final SqlTableAlias? alias;

  /// The optional temporal clause.
  final SqlTemporalClause? temporal;

  /// The optional `WITH (...)` relation options.
  final SqlRelationOptions? options;

  /// Creates a table relation.
  const SqlTable(this.name, {this.alias, this.temporal, this.options});

  @override
  String toString() {
    final parts = <String>[
      if (alias != null) 'AS $alias',
      if (temporal != null) 'temporal: $temporal',
      if (options != null) 'options: $options',
    ];
    return parts.isEmpty
        ? 'SqlTable(${name.joined})'
        : 'SqlTable(${name.joined} ${parts.join(', ')})';
  }
}

/// A parenthesized query used as a relation.
final class SqlSubquery extends SqlRelation {
  /// The subquery.
  final SqlQuery query;

  @override
  final SqlTableAlias? alias;

  /// Creates a subquery relation.
  const SqlSubquery(this.query, [this.alias]);

  @override
  String toString() =>
      alias == null ? 'SqlSubquery($query)' : 'SqlSubquery($query AS $alias)';
}

/// `VALUES (...), (...)` used as a relation.
final class SqlInlineTable extends SqlRelation {
  /// The rows, each a list of column expressions, in source order.
  final List<List<SqlExpression>> rows;

  @override
  final SqlTableAlias? alias;

  /// The `AS (name, ...)` column aliases with no table name, in source order.
  final List<String> columnAliases;

  /// Creates an inline table.
  const SqlInlineTable(this.rows, [this.alias, this.columnAliases = const []]);

  @override
  String toString() {
    final base = 'SqlInlineTable($rows';
    if (columnAliases.isNotEmpty) {
      return '$base AS (${columnAliases.join(', ')}))';
    }
    return alias == null ? '$base)' : '$base AS $alias)';
  }
}

/// A table-valued function call used as a relation.
final class SqlTableFunction extends SqlRelation {
  /// The function name.
  final SqlName name;

  /// The arguments, in source order.
  final List<SqlExpression> arguments;

  @override
  final SqlTableAlias? alias;

  /// Creates a table function relation.
  const SqlTableFunction(this.name, this.arguments, [this.alias]);

  @override
  String toString() =>
      alias == null
          ? 'SqlTableFunction(${name.joined}, $arguments)'
          : 'SqlTableFunction(${name.joined}, $arguments AS $alias)';
}

/// A `STREAM ...` relation.
final class SqlStreamRelation extends SqlRelation {
  /// The streamed source: a table or a table function.
  final SqlRelation source;

  /// Whether the source name or call was parenthesized.
  final bool parenthesized;

  /// The optional streaming changes clause.
  final SqlStreamChangesClause? changes;

  /// The optional `WITH (...)` relation options.
  final SqlRelationOptions? options;

  /// The optional `IDENTIFIED BY` clause.
  final SqlIdentifiedByClause? identifiedBy;

  /// The optional watermark clause.
  final SqlWatermarkClause? watermark;

  /// Creates a stream relation.
  const SqlStreamRelation(
    this.source, {
    this.parenthesized = false,
    this.changes,
    this.options,
    this.identifiedBy,
    this.watermark,
  });

  @override
  SqlTableAlias? get alias => source.alias;

  @override
  String toString() =>
      'SqlStreamRelation($source'
      '${parenthesized ? ', parenthesized: true' : ''}'
      '${changes == null ? '' : ', changes: $changes'}'
      '${options == null ? '' : ', options: $options'}'
      '${identifiedBy == null ? '' : ', identifiedBy: $identifiedBy'}'
      '${watermark == null ? '' : ', watermark: $watermark'})';
}

/// An `identifierReference CHANGES FROM ...` relation.
final class SqlChangelogRelation extends SqlRelation {
  /// The changed table.
  final SqlTable table;

  /// The changes clause.
  final SqlChangesClause changes;

  /// Creates a changelog relation.
  const SqlChangelogRelation(this.table, this.changes);

  @override
  SqlTableAlias? get alias => table.alias;

  @override
  String toString() => 'SqlChangelogRelation($table, $changes)';
}

/// A relation followed by a watermark clause.
final class SqlWatermarkedRelation extends SqlRelation {
  /// The watermarked relation.
  final SqlRelation relation;

  /// The watermark clause.
  final SqlWatermarkClause watermark;

  /// Creates a watermarked relation.
  const SqlWatermarkedRelation(this.relation, this.watermark);

  @override
  SqlTableAlias? get alias => relation.alias;

  @override
  String toString() => 'SqlWatermarkedRelation($relation, $watermark)';
}

/// A relation followed by an `IDENTIFIED BY` clause.
final class SqlIdentifiedByRelation extends SqlRelation {
  /// The identified relation.
  final SqlRelation relation;

  /// The identified-by clause.
  final SqlIdentifiedByClause identifiedBy;

  /// Creates an identified-by relation.
  const SqlIdentifiedByRelation(this.relation, this.identifiedBy);

  @override
  SqlTableAlias? get alias => relation.alias;

  @override
  String toString() => 'SqlIdentifiedByRelation($relation, $identifiedBy)';
}

/// The join kind in a FROM clause.
enum SqlJoinKind {
  /// Bare `JOIN` or `INNER JOIN`.
  inner,

  /// `CROSS JOIN`.
  cross,

  /// `LEFT [OUTER] JOIN`.
  left,

  /// `RIGHT [OUTER] JOIN`.
  right,

  /// `FULL [OUTER] JOIN`.
  full,

  /// `[LEFT] SEMI JOIN`.
  semi,

  /// `[LEFT] ANTI JOIN`.
  anti,
}

/// The criteria on a join: `ON expression` or `USING (name, ...)`.
final class SqlJoinCriteria {
  /// The `ON` expression, or null for a `USING` criterion.
  final SqlExpression? on;

  /// The `USING` names, decoded. Empty for an `ON` criterion.
  final List<String> using;

  /// Creates an `ON` criterion.
  const SqlJoinCriteria.on(this.on) : using = const [];

  /// Creates a `USING` criterion.
  const SqlJoinCriteria.using(this.using) : on = null;

  @override
  String toString() => on != null ? 'ON $on' : 'USING (${using.join(', ')})';
}

/// The nearest-neighbour ranking on a join.
///
/// `APPROX` sets [approximate]; `EXACT` clears it. [k] is the written count or
/// the default 1. `DISTANCE` sets [distance]; `SIMILARITY` clears it.
final class SqlNearestBy {
  /// Whether the clause is `APPROX` rather than `EXACT`.
  final bool approximate;

  /// The requested match count, at least 1 and at most 100000.
  final int k;

  /// Whether the ranking is `DISTANCE` (true) or `SIMILARITY` (false).
  final bool distance;

  /// The ranking expression.
  final SqlExpression ranking;

  /// Creates a nearest-by clause.
  const SqlNearestBy({
    required this.approximate,
    this.k = 1,
    required this.distance,
    required this.ranking,
  });

  @override
  String toString() =>
      'SqlNearestBy(${approximate ? 'APPROX' : 'EXACT'}, k: $k, '
      '${distance ? 'DISTANCE' : 'SIMILARITY'}, $ranking)';
}

/// A join between two relations.
final class SqlJoin extends SqlRelation {
  /// The join kind.
  final SqlJoinKind kind;

  /// The left relation.
  final SqlRelation left;

  /// The right relation.
  final SqlRelation right;

  /// The join criteria, or null.
  final SqlJoinCriteria? criteria;

  /// The nearest-by clause, or null.
  final SqlNearestBy? nearest;

  /// Whether `NATURAL` was written.
  final bool natural;

  /// Whether `LATERAL` followed `JOIN`.
  final bool lateral;

  /// Creates a join.
  const SqlJoin(
    this.kind,
    this.left,
    this.right, {
    this.criteria,
    this.nearest,
    this.natural = false,
    this.lateral = false,
  });

  @override
  SqlTableAlias? get alias => null;

  @override
  String toString() =>
      'SqlJoin(${natural ? 'NATURAL ' : ''}${kind.name}'
      '${lateral ? ' LATERAL' : ''}, $left, $right'
      '${criteria == null ? '' : ', $criteria'}'
      '${nearest == null ? '' : ', $nearest'})';
}

/// A parenthesized relation with its own alias, such as `(a JOIN b) AS x`.
final class SqlAliasedRelation extends SqlRelation {
  /// The wrapped relation.
  final SqlRelation relation;

  @override
  final SqlTableAlias alias;

  /// Creates an aliased relation wrapper.
  const SqlAliasedRelation(this.relation, this.alias);

  @override
  String toString() => 'SqlAliasedRelation($relation AS $alias)';
}

/// A relation prefixed with `LATERAL`.
final class SqlLateralRelation extends SqlRelation {
  /// The wrapped relation.
  final SqlRelation relation;

  /// Creates a lateral relation.
  const SqlLateralRelation(this.relation);

  @override
  SqlTableAlias? get alias => relation.alias;

  @override
  String toString() => 'SqlLateralRelation($relation)';
}

/// A relation followed by a `TABLESAMPLE` clause.
final class SqlSampledRelation extends SqlRelation {
  /// The sampled relation.
  final SqlRelation relation;

  /// The sample clause.
  final SqlSample sample;

  /// Creates a sampled relation.
  const SqlSampledRelation(this.relation, this.sample);

  @override
  SqlTableAlias? get alias => relation.alias;

  @override
  String toString() => 'SqlSampledRelation($relation, $sample)';
}

/// A relation followed by a `PIVOT` clause.
final class SqlPivotRelation extends SqlRelation {
  /// The pivoted relation.
  final SqlRelation base;

  /// The pivot clause.
  final SqlPivot pivot;

  /// Creates a pivoted relation.
  const SqlPivotRelation(this.base, this.pivot);

  @override
  SqlTableAlias? get alias => null;

  @override
  String toString() => 'SqlPivotRelation($base, $pivot)';
}

/// A relation followed by an `UNPIVOT` clause.
final class SqlUnpivotRelation extends SqlRelation {
  /// The unpivoted relation.
  final SqlRelation base;

  /// The unpivot clause.
  final SqlUnpivot unpivot;

  /// Creates an unpivoted relation.
  const SqlUnpivotRelation(this.base, this.unpivot);

  @override
  SqlTableAlias? get alias => null;

  @override
  String toString() => 'SqlUnpivotRelation($base, $unpivot)';
}

/// A FROM clause: one or more relations separated by commas.
final class SqlFrom {
  /// The relations, in source order.
  final List<SqlRelation> relations;

  /// Creates a FROM clause.
  const SqlFrom(this.relations);

  @override
  String toString() => 'SqlFrom($relations)';
}

/// The `LIMIT` clause of a query.
sealed class SqlLimit {
  /// Allows subclass construction.
  const SqlLimit();
}

/// `LIMIT ALL`, which Spark treats as no limit.
final class SqlLimitAll extends SqlLimit {
  /// Creates a `LIMIT ALL` clause.
  const SqlLimitAll();

  @override
  String toString() => 'SqlLimitAll';
}

/// `LIMIT expression`.
final class SqlLimitExpression extends SqlLimit {
  /// The limit expression.
  final SqlExpression expression;

  /// Creates an expression limit.
  const SqlLimitExpression(this.expression);

  @override
  String toString() => 'SqlLimitExpression($expression)';
}

/// `OFFSET expression`.
///
/// An offset is not a limit: it skips rows without bounding the result, so it
/// stays a separate node and a separate [SqlQuery] field.
final class SqlOffset {
  /// The offset expression.
  final SqlExpression expression;

  /// Creates an offset.
  const SqlOffset(this.expression);

  @override
  String toString() => 'SqlOffset($expression)';
}

/// One `name [(columns)] AS (query)` definition in a `WITH` prefix.
final class SqlCte {
  /// The decoded CTE name.
  final String name;

  /// The decoded column aliases, or empty.
  final List<String> columns;

  /// The CTE query.
  final SqlQuery query;

  /// The optional `MAX RECURSION LEVEL` value.
  final int? maxRecursionLevel;

  /// Creates a CTE definition.
  const SqlCte(
    this.name,
    this.query, {
    this.columns = const [],
    this.maxRecursionLevel,
  });

  @override
  String toString() =>
      'SqlCte($name, columns: $columns, '
      'maxRecursionLevel: $maxRecursionLevel, $query)';
}

/// A query with a `WITH` prefix.
final class SqlWith extends SqlQueryBody {
  /// The CTE definitions, in source order.
  final List<SqlCte> ctes;

  /// The query body after the prefix.
  final SqlQueryBody body;

  /// Whether the prefix is `WITH RECURSIVE`.
  final bool recursive;

  /// Creates a with query.
  const SqlWith(this.ctes, this.body, {this.recursive = false});

  @override
  String toString() =>
      recursive
          ? 'SqlWith(recursive: true, $ctes, $body)'
          : 'SqlWith($ctes, $body)';
}

/// A parsed top-level statement.
///
/// The query, DDL, DML, and metadata families all implement it, so an
/// `EXPLAIN` can carry any of them.
sealed class SqlParsedStatement {
  /// Allows subclass construction.
  const SqlParsedStatement();
}

/// A parsed non-query statement.
sealed class SqlDdl implements SqlParsedStatement {
  /// Allows subclass construction.
  const SqlDdl();
}

/// `CREATE [OR REPLACE] [TEMPORARY] FUNCTION ...`, either the
/// `AS 'class'` form or the SQL UDF form.
final class SqlCreateFunction extends SqlDdl {
  /// The decoded function name.
  final SqlName name;

  /// Whether `OR REPLACE` was written.
  final bool orReplace;

  /// Whether `TEMPORARY` (or `TEMP`) was written.
  final bool temporary;

  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// The decoded `AS 'class'` class name, or null for a SQL UDF.
  final String? className;

  /// The `USING resource` entries, in source order.
  final List<SqlFunctionResource> resources;

  /// The SQL UDF parameters, in source order.
  final List<SqlFunctionParameter> parameters;

  /// The `RETURNS` clause, or null when it was omitted.
  final SqlFunctionReturn? returns;

  /// The routine characteristics, in source order.
  final List<SqlRoutineCharacteristic> characteristics;

  /// The `RETURN` body, or null for the `AS 'class'` form.
  final SqlFunctionBody? body;

  /// Creates a `CREATE FUNCTION` statement.
  const SqlCreateFunction(
    this.name, {
    this.orReplace = false,
    this.temporary = false,
    this.ifNotExists = false,
    this.className,
    this.resources = const [],
    this.parameters = const [],
    this.returns,
    this.characteristics = const [],
    this.body,
  });

  @override
  String toString() =>
      'SqlCreateFunction(${name.joined}, orReplace: $orReplace, '
      'temporary: $temporary, ifNotExists: $ifNotExists, '
      'className: $className, resources: $resources, '
      'parameters: $parameters, returns: $returns, '
      'characteristics: $characteristics, body: $body)';
}

/// One `USING resource` entry: a kind and a path string.
final class SqlFunctionResource {
  /// The resource kind, decoded.
  final String kind;

  /// The decoded path.
  final String path;

  /// Creates a function resource.
  const SqlFunctionResource(this.kind, this.path);

  @override
  String toString() => 'SqlFunctionResource($kind, $path)';
}

/// One SQL UDF parameter.
final class SqlFunctionParameter {
  /// The decoded parameter name.
  final String name;

  /// The parameter type.
  final SqlType type;

  /// Whether `NOT NULL` was written.
  final bool notNull;

  /// The `DEFAULT` expression, or null.
  final SqlExpression? defaultExpression;

  /// The decoded `COMMENT`, or null.
  final String? comment;

  /// Creates a function parameter.
  const SqlFunctionParameter(
    this.name,
    this.type, {
    this.notNull = false,
    this.defaultExpression,
    this.comment,
  });

  @override
  String toString() =>
      'SqlFunctionParameter($name, $type, notNull: $notNull, '
      'default: $defaultExpression, comment: $comment)';
}

/// The `RETURNS` clause of a SQL UDF.
sealed class SqlFunctionReturn {
  /// Allows subclass construction.
  const SqlFunctionReturn();
}

/// `RETURNS type`.
final class SqlFunctionTypeReturn extends SqlFunctionReturn {
  /// The return type.
  final SqlType type;

  /// Creates a scalar return type.
  const SqlFunctionTypeReturn(this.type);

  @override
  String toString() => 'SqlFunctionTypeReturn($type)';
}

/// `RETURNS TABLE (...)`.
final class SqlFunctionTableReturn extends SqlFunctionReturn {
  /// The table columns.
  final List<SqlColumnDefinition> columns;

  /// Whether the column list was omitted and the schema is inferred from the
  /// `RETURN` query.
  final bool inferred;

  /// Creates a table return type.
  const SqlFunctionTableReturn(this.columns, {this.inferred = false});

  @override
  String toString() => 'SqlFunctionTableReturn($columns, inferred: $inferred)';
}

/// The `RETURN` body of a SQL UDF.
sealed class SqlFunctionBody {
  /// Allows subclass construction.
  const SqlFunctionBody();
}

/// `RETURN query`.
final class SqlFunctionQueryBody extends SqlFunctionBody {
  /// The query body.
  final SqlQuery query;

  /// Creates a query body.
  const SqlFunctionQueryBody(this.query);

  @override
  String toString() => 'SqlFunctionQueryBody($query)';
}

/// `RETURN expression`.
final class SqlFunctionExpressionBody extends SqlFunctionBody {
  /// The expression body.
  final SqlExpression expression;

  /// Creates an expression body.
  const SqlFunctionExpressionBody(this.expression);

  @override
  String toString() => 'SqlFunctionExpressionBody($expression)';
}

/// The kind of a routine characteristic.
enum SqlRoutineCharacteristicKind {
  /// `LANGUAGE ...`.
  language,

  /// `SPECIFIC name`.
  specific,

  /// `DETERMINISTIC`.
  deterministic,

  /// `NOT DETERMINISTIC`.
  notDeterministic,

  /// `NO SQL`.
  noSql,

  /// `CONTAINS SQL`.
  containsSql,

  /// `READS SQL DATA`.
  readsSqlData,

  /// `MODIFIES SQL DATA`.
  modifiesSqlData,

  /// `RETURNS NULL ON NULL INPUT`.
  returnsNullOnNullInput,

  /// `CALLED ON NULL INPUT`.
  calledOnNullInput,

  /// `COMMENT '...'`.
  comment,

  /// `SQL SECURITY INVOKER`.
  securityInvoker,

  /// `SQL SECURITY DEFINER`.
  securityDefiner,

  /// `DEFAULT COLLATION name`.
  collation,
}

/// One routine characteristic.
final class SqlRoutineCharacteristic {
  /// The characteristic kind.
  final SqlRoutineCharacteristicKind kind;

  /// The language, specific name, comment, or collation, when the kind has one.
  final String? value;

  /// Creates a routine characteristic.
  const SqlRoutineCharacteristic(this.kind, [this.value]);

  @override
  String toString() =>
      'SqlRoutineCharacteristic(${kind.name}${value == null ? '' : ', $value'})';
}

/// `ALTER TABLE name operation`.
final class SqlAlterTable extends SqlDdl {
  /// The decoded table name.
  final SqlName name;

  /// The table operation.
  final SqlAlterTableOperation operation;

  /// Creates an `ALTER TABLE` statement.
  const SqlAlterTable(this.name, this.operation);

  @override
  String toString() => 'SqlAlterTable(${name.joined}, $operation)';
}

/// One `ALTER TABLE` operation.
sealed class SqlAlterTableOperation {
  /// Allows subclass construction.
  const SqlAlterTableOperation();
}

/// `RENAME TO newName`.
final class SqlAlterRenameTable extends SqlAlterTableOperation {
  /// The new name.
  final SqlName newName;

  /// Creates a table rename.
  const SqlAlterRenameTable(this.newName);

  @override
  String toString() => 'SqlAlterRenameTable(${newName.joined})';
}

/// `RENAME COLUMN oldName TO newName`.
final class SqlAlterRenameColumn extends SqlAlterTableOperation {
  /// The existing column.
  final SqlName oldName;

  /// The new column name.
  final SqlName newName;

  /// Creates a column rename.
  const SqlAlterRenameColumn(this.oldName, this.newName);

  @override
  String toString() =>
      'SqlAlterRenameColumn(${oldName.joined}, ${newName.joined})';
}

/// `ALTER|CHANGE COLUMN` with one or more column actions.
final class SqlAlterColumnActions extends SqlAlterTableOperation {
  /// The actions, in source order.
  final List<SqlAlterColumnAction> actions;

  /// Creates a column action list.
  const SqlAlterColumnActions(this.actions);

  @override
  String toString() => 'SqlAlterColumnActions($actions)';
}

/// `ADD COLUMN|COLUMNS` with one or more column definitions.
final class SqlAlterAddColumns extends SqlAlterTableOperation {
  /// The new columns, in source order.
  final List<SqlAlterColumnDefinition> columns;

  /// Creates an add-columns operation.
  const SqlAlterAddColumns(this.columns);

  @override
  String toString() => 'SqlAlterAddColumns($columns)';
}

/// `DROP COLUMN|COLUMNS` with one or more names.
final class SqlAlterDropColumns extends SqlAlterTableOperation {
  /// The dropped column names, in source order.
  final List<SqlName> columns;

  /// Whether `IF EXISTS` was written.
  final bool ifExists;

  /// Creates a drop-columns operation.
  const SqlAlterDropColumns(this.columns, {this.ifExists = false});

  @override
  String toString() =>
      'SqlAlterDropColumns(${columns.map((column) => column.joined).toList()}, '
      'ifExists: $ifExists)';
}

/// `ADD [IF NOT EXISTS] PARTITION ...`.
final class SqlAlterAddPartition extends SqlAlterTableOperation {
  /// The partitions and their optional locations, in source order.
  final List<SqlPartitionSpecLocation> partitions;

  /// Creates an add-partition operation.
  const SqlAlterAddPartition(this.partitions);

  @override
  String toString() => 'SqlAlterAddPartition($partitions)';
}

/// `PARTITION ... RENAME TO PARTITION ...`.
final class SqlAlterRenamePartition extends SqlAlterTableOperation {
  /// The existing partition.
  final SqlPartitionSpec from;

  /// The new partition.
  final SqlPartitionSpec to;

  /// Creates a partition rename.
  const SqlAlterRenamePartition(this.from, this.to);

  @override
  String toString() => 'SqlAlterRenamePartition($from, $to)';
}

/// `SET TBLPROPERTIES (...)`.
final class SqlAlterSetProperties extends SqlAlterTableOperation {
  /// The properties, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a set-properties operation.
  const SqlAlterSetProperties(this.properties);

  @override
  String toString() => 'SqlAlterSetProperties($properties)';
}

/// `UNSET TBLPROPERTIES [IF EXISTS] (...)`.
final class SqlAlterUnsetProperties extends SqlAlterTableOperation {
  /// The property names, in source order.
  final List<SqlSerdeProperty> properties;

  /// Whether `IF EXISTS` was written.
  final bool ifExists;

  /// Creates an unset-properties operation.
  const SqlAlterUnsetProperties(this.properties, {this.ifExists = false});

  @override
  String toString() =>
      'SqlAlterUnsetProperties($properties, ifExists: $ifExists)';
}

/// `[PARTITION ...] SET LOCATION '...'`.
final class SqlAlterSetLocation extends SqlAlterTableOperation {
  /// The optional partition, or null for the table location.
  final SqlPartitionSpec? partition;

  /// The decoded location.
  final String location;

  /// Creates a set-location operation.
  const SqlAlterSetLocation(this.location, {this.partition});

  @override
  String toString() => 'SqlAlterSetLocation($location, partition: $partition)';
}

/// `SET SERDE '...' [WITH SERDEPROPERTIES (...)]` or
/// `SET SERDEPROPERTIES (...)`.
final class SqlAlterSetSerde extends SqlAlterTableOperation {
  /// The decoded serde class, or null for `SET SERDEPROPERTIES`.
  final String? serde;

  /// The serde properties, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a set-serde operation.
  const SqlAlterSetSerde({this.serde, this.properties = const []});

  @override
  String toString() => 'SqlAlterSetSerde($serde, $properties)';
}

/// One `name action` entry of `ALTER|CHANGE COLUMN`.
final class SqlAlterColumnAction {
  /// The decoded column name.
  final SqlName name;

  /// The new type, or null.
  final SqlType? type;

  /// The decoded comment, or null.
  final String? comment;

  /// The column position, or null.
  final SqlColumnPosition? position;

  /// The `SET NOT NULL`/`DROP NOT NULL` action, or null.
  final SqlAlterNullAction? nullAction;

  /// The `SET DEFAULT expression` action, or null.
  final SqlExpression? defaultExpression;

  /// Whether `DROP DEFAULT` was written.
  final bool dropDefault;

  /// Creates a column action.
  const SqlAlterColumnAction(
    this.name, {
    this.type,
    this.comment,
    this.position,
    this.nullAction,
    this.defaultExpression,
    this.dropDefault = false,
  });

  @override
  String toString() =>
      'SqlAlterColumnAction(${name.joined}, type: $type, comment: $comment, '
      'position: $position, nullAction: $nullAction'
      '${defaultExpression == null ? '' : ', default: $defaultExpression'}'
      '${dropDefault ? ', dropDefault: true' : ''})';
}

/// The `SET NOT NULL` or `DROP NOT NULL` choice.
enum SqlAlterNullAction {
  /// `SET NOT NULL`.
  setNotNull,

  /// `DROP NOT NULL`.
  dropNotNull,
}

/// One `name type [descriptor]` on `ADD COLUMN`.
final class SqlAlterColumnDefinition {
  /// The decoded column name.
  final SqlName name;

  /// The column type.
  final SqlType type;

  /// Whether `NOT NULL` was written.
  final bool notNull;

  /// The `DEFAULT` expression, or null.
  final SqlExpression? defaultExpression;

  /// The decoded comment, or null.
  final String? comment;

  /// The column position, or null.
  final SqlColumnPosition? position;

  /// Creates an added column.
  const SqlAlterColumnDefinition(
    this.name,
    this.type, {
    this.notNull = false,
    this.defaultExpression,
    this.comment,
    this.position,
  });

  @override
  String toString() =>
      'SqlAlterColumnDefinition(${name.joined}, $type, notNull: $notNull, '
      'default: $defaultExpression, comment: $comment, position: $position)';
}

/// `FIRST` or `AFTER name`.
final class SqlColumnPosition {
  /// The position kind.
  final SqlColumnPositionKind kind;

  /// The column after which to place the new column, for [SqlColumnPositionKind.after].
  final SqlName? after;

  /// Creates a column position.
  const SqlColumnPosition(this.kind, {this.after});

  @override
  String toString() =>
      'SqlColumnPosition(${kind.name}${after == null ? '' : ', ${after!.joined}'})';
}

/// The kind of a column position.
enum SqlColumnPositionKind {
  /// `FIRST`.
  first,

  /// `AFTER name`.
  after,
}

/// `PARTITION (name [= value], ...)`.
final class SqlPartitionSpec {
  /// The partition values, in source order.
  final List<SqlPartitionValue> values;

  /// Creates a partition spec.
  const SqlPartitionSpec(this.values);

  @override
  String toString() => 'SqlPartitionSpec($values)';
}

/// One `name [= value]` in a partition spec.
final class SqlPartitionValue {
  /// The decoded field name.
  final SqlName name;

  /// The value, or null when it was omitted or `DEFAULT`.
  final SqlExpression? value;

  /// Whether the value was `DEFAULT`.
  final bool isDefault;

  /// Creates a partition value.
  const SqlPartitionValue(this.name, {this.value, this.isDefault = false});

  @override
  String toString() =>
      'SqlPartitionValue(${name.joined}, value: $value, default: $isDefault)';
}

/// A partition spec with an optional `LOCATION '...'`.
final class SqlPartitionSpecLocation {
  /// The partition.
  final SqlPartitionSpec spec;

  /// The decoded location, or null.
  final String? location;

  /// Creates a partition spec location.
  const SqlPartitionSpecLocation(this.spec, {this.location});

  @override
  String toString() => 'SqlPartitionSpecLocation($spec, location: $location)';
}

/// `ALTER VIEW name operation`.
final class SqlAlterView extends SqlDdl {
  /// The decoded view name.
  final SqlName name;

  /// The view operation.
  final SqlAlterViewOperation operation;

  /// Creates an `ALTER VIEW` statement.
  const SqlAlterView(this.name, this.operation);

  @override
  String toString() => 'SqlAlterView(${name.joined}, $operation)';
}

/// One `ALTER VIEW` operation.
sealed class SqlAlterViewOperation {
  /// Allows subclass construction.
  const SqlAlterViewOperation();
}

/// `AS? query`.
final class SqlAlterViewQuery extends SqlAlterViewOperation {
  /// The new view body.
  final SqlQuery query;

  /// Creates a view query operation.
  const SqlAlterViewQuery(this.query);

  @override
  String toString() => 'SqlAlterViewQuery($query)';
}

/// `WITH SCHEMA ...`.
final class SqlAlterViewSchema extends SqlAlterViewOperation {
  /// The schema mode.
  final SqlSchemaMode mode;

  /// Creates a view schema operation.
  const SqlAlterViewSchema(this.mode);

  @override
  String toString() => 'SqlAlterViewSchema(${mode.name})';
}

/// `SET TBLPROPERTIES (...)` on a view.
final class SqlAlterViewSetProperties extends SqlAlterViewOperation {
  /// The properties, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a view set-properties operation.
  const SqlAlterViewSetProperties(this.properties);

  @override
  String toString() => 'SqlAlterViewSetProperties($properties)';
}

/// `UNSET TBLPROPERTIES [IF EXISTS] (...)` on a view.
final class SqlAlterViewUnsetProperties extends SqlAlterViewOperation {
  /// The property names, in source order.
  final List<SqlSerdeProperty> properties;

  /// Whether `IF EXISTS` was written.
  final bool ifExists;

  /// Creates a view unset-properties operation.
  const SqlAlterViewUnsetProperties(this.properties, {this.ifExists = false});

  @override
  String toString() =>
      'SqlAlterViewUnsetProperties($properties, ifExists: $ifExists)';
}

/// `ALTER SCHEMA|DATABASE name operation`.
final class SqlAlterSchema extends SqlDdl {
  /// The decoded schema or database name.
  final SqlName name;

  /// The operation kind.
  final SqlAlterSchemaKind kind;

  /// Whether the statement names a `SCHEMA` or a `DATABASE`.
  final SqlNamespaceKind namespaceKind;

  /// The `SET|UNSET (DBPROPERTIES|PROPERTIES)` entries.
  final List<SqlSerdeProperty> properties;

  /// The decoded `SET LOCATION`, or null.
  final String? location;

  /// The decoded `DEFAULT COLLATION`, or null.
  final String? collation;

  /// Whether `UNSET` was written or `IF EXISTS` on an unset.
  final bool ifExists;

  /// Creates an `ALTER SCHEMA` statement.
  const SqlAlterSchema(
    this.name,
    this.kind, {
    required this.namespaceKind,
    this.properties = const [],
    this.location,
    this.collation,
    this.ifExists = false,
  });

  @override
  String toString() =>
      'SqlAlterSchema(${name.joined}, ${kind.name}, '
      'namespaceKind: ${namespaceKind.name}, properties: $properties, '
      'location: $location, collation: $collation, ifExists: $ifExists)';
}

/// The kind of an `ALTER SCHEMA|DATABASE` operation.
enum SqlAlterSchemaKind {
  /// `SET (DBPROPERTIES|PROPERTIES)`.
  setProperties,

  /// `UNSET (DBPROPERTIES|PROPERTIES)`.
  unsetProperties,

  /// `SET LOCATION`.
  setLocation,

  /// `DEFAULT COLLATION`.
  setCollation,
}

/// The object kind of a `DROP` statement.
enum SqlDropKind {
  /// `DROP TABLE`.
  table,

  /// `DROP VIEW`.
  view,

  /// `DROP [TEMPORARY] FUNCTION`.
  function,

  /// `DROP SCHEMA`.
  schema,

  /// `DROP DATABASE`.
  database,

  /// `DROP NAMESPACE`.
  namespace,

  /// `DROP TEMPORARY VARIABLE`/`VAR`.
  variable,
}

/// The optional `CASCADE` or `RESTRICT` on a `DROP`.
enum SqlDropBehavior {
  /// `CASCADE`.
  cascade,

  /// `RESTRICT`.
  restrict,
}

/// `DROP TABLE|VIEW|FUNCTION|SCHEMA|DATABASE|VARIABLE ...`.
final class SqlDrop extends SqlDdl {
  /// The object kind.
  final SqlDropKind kind;

  /// The decoded object name.
  final SqlName name;

  /// Whether `IF EXISTS` was written.
  final bool ifExists;

  /// Whether `PURGE` was written (tables only).
  final bool purge;

  /// Whether `TEMPORARY` (or `TEMP`) was written.
  final bool temporary;

  /// The optional `CASCADE`/`RESTRICT` choice.
  final SqlDropBehavior? behavior;

  /// Creates a `DROP` statement.
  const SqlDrop(
    this.kind,
    this.name, {
    this.ifExists = false,
    this.purge = false,
    this.temporary = false,
    this.behavior,
  });

  @override
  String toString() =>
      'SqlDrop(${kind.name}, ${name.joined}, ifExists: $ifExists, '
      'purge: $purge, temporary: $temporary, behavior: $behavior)';
}

/// `CREATE TABLE [IF NOT EXISTS] name (columns) [USING provider] ...`.
final class SqlCreateTable extends SqlDdl {
  /// The decoded table name.
  final SqlName name;

  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// Whether `REPLACE TABLE` was written instead of `CREATE TABLE`.
  final bool replace;

  /// The column definitions, in source order. Empty when no list was written.
  final List<SqlColumnDefinition> columns;

  /// The `USING` provider, or null.
  final SqlName? provider;

  /// The decoded table `COMMENT`, or null.
  final String? comment;

  /// The decoded `LOCATION`, or null.
  final String? location;

  /// The decoded table `DEFAULT COLLATION` name, or null.
  final String? collation;

  /// The `TBLPROPERTIES`, in source order.
  final List<SqlSerdeProperty> properties;

  /// The `OPTIONS`, in source order.
  final List<SqlSerdeProperty> options;

  /// The `PARTITIONED BY` fields, in source order.
  final List<SqlPartitionField> partitionBy;

  /// The `CLUSTERED BY ... INTO n BUCKETS` specification, or null.
  final SqlBucketSpec? bucketSpec;

  /// The `AS query` body, or null.
  final SqlQuery? query;

  /// Whether `CREATE TEMPORARY TABLE` was written.
  final bool temporary;

  /// Whether `CREATE EXTERNAL TABLE` was written.
  final bool external;

  /// The `tableElementList` constraints, in source order.
  final List<SqlConstraint> constraints;

  /// The `SKEWED BY` specification, or null.
  final SqlSkewSpec? skew;

  /// The `CLUSTER BY (...)` columns, in source order.
  final List<SqlName> clusterBy;

  /// The `ROW FORMAT` clause, or null.
  final SqlRowFormat? rowFormat;

  /// The `STORED AS|BY` clause, or null.
  final SqlCreateFileFormat? fileFormat;

  /// The `OPTIONS (key = expression, ...)` entries, in source order.
  final List<SqlExpressionProperty> expressionOptions;

  /// Creates a `CREATE TABLE` statement.
  const SqlCreateTable(
    this.name, {
    this.ifNotExists = false,
    this.replace = false,
    this.columns = const [],
    this.provider,
    this.comment,
    this.location,
    this.collation,
    this.properties = const [],
    this.options = const [],
    this.partitionBy = const [],
    this.bucketSpec,
    this.query,
    this.temporary = false,
    this.external = false,
    this.constraints = const [],
    this.skew,
    this.clusterBy = const [],
    this.rowFormat,
    this.fileFormat,
    this.expressionOptions = const [],
  });

  @override
  String toString() {
    final extras = <String>[
      if (temporary) 'temporary: true',
      if (external) 'external: true',
      if (constraints.isNotEmpty) 'constraints: $constraints',
      if (skew != null) 'skew: $skew',
      if (clusterBy.isNotEmpty) 'clusterBy: $clusterBy',
      if (rowFormat != null) 'rowFormat: $rowFormat',
      if (fileFormat != null) 'fileFormat: $fileFormat',
      if (expressionOptions.isNotEmpty) 'expressionOptions: $expressionOptions',
    ];
    return 'SqlCreateTable(${name.joined}, columns: $columns, '
        'provider: ${provider?.joined}, comment: $comment, '
        'location: $location, properties: $properties, options: $options, '
        'partitionBy: $partitionBy, bucketSpec: $bucketSpec, query: $query, '
        'ifNotExists: $ifNotExists'
        '${collation == null ? '' : ', collation: $collation'}'
        '${replace ? ', replace: true' : ''}'
        '${extras.isEmpty ? '' : ', ${extras.join(', ')}'})';
  }
}

/// `CREATE INDEX [IF NOT EXISTS] name ON [TABLE] table [USING type]`
/// `(column [OPTIONS (...)], ...) [OPTIONS (...)]`.
final class SqlCreateIndex extends SqlDdl {
  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// The decoded index name.
  final String name;

  /// The indexed table name.
  final SqlName table;

  /// The `USING` index type, or null.
  final String? using;

  /// The indexed columns, in source order.
  final List<SqlIndexColumn> columns;

  /// The trailing `OPTIONS (...)`, in source order.
  final List<SqlSerdeProperty> options;

  /// Creates a `CREATE INDEX` statement.
  const SqlCreateIndex(
    this.name,
    this.table, {
    this.ifNotExists = false,
    this.using,
    this.columns = const [],
    this.options = const [],
  });

  @override
  String toString() =>
      'SqlCreateIndex($name, ${table.joined}, ifNotExists: $ifNotExists, '
      'using: $using, columns: $columns, options: $options)';
}

/// One `multipartIdentifier [OPTIONS (...)]` in a `CREATE INDEX` column list.
final class SqlIndexColumn {
  /// The decoded column name.
  final SqlName name;

  /// The column-level `OPTIONS`, in source order.
  final List<SqlSerdeProperty> options;

  /// Creates an index column.
  const SqlIndexColumn(this.name, {this.options = const []});

  @override
  String toString() => 'SqlIndexColumn(${name.joined}, options: $options)';
}

/// `CREATE TABLE [IF NOT EXISTS] name LIKE source [USING provider]`
/// `[LOCATION '...'] [TBLPROPERTIES (...)]`.
///
/// The `LIKE` form. The row-format and file-format clauses are outside the
/// subset.
final class SqlCreateTableLike extends SqlDdl {
  /// The decoded target table name.
  final SqlName name;

  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// The decoded source table name.
  final SqlName source;

  /// The `USING` provider, or null.
  final SqlName? provider;

  /// The decoded `LOCATION`, or null.
  final String? location;

  /// The `TBLPROPERTIES`, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a `CREATE TABLE ... LIKE` statement.
  const SqlCreateTableLike(
    this.name,
    this.source, {
    this.ifNotExists = false,
    this.provider,
    this.location,
    this.properties = const [],
  });

  @override
  String toString() =>
      'SqlCreateTableLike(${name.joined}, like: ${source.joined}, '
      'ifNotExists: $ifNotExists, provider: ${provider?.joined}, '
      'location: $location, properties: $properties)';
}

/// One `PARTITIONED BY` field.
sealed class SqlPartitionField {
  /// Allows subclass construction.
  const SqlPartitionField();
}

/// A typed partition column, `name type`.
final class SqlPartitionColumn extends SqlPartitionField {
  /// The decoded column name.
  final String name;

  /// The column type.
  final SqlType type;

  /// Creates a typed partition column.
  const SqlPartitionColumn(this.name, this.type);

  @override
  String toString() => 'SqlPartitionColumn($name, $type)';
}

/// An identity or `name(args)` partition transform.
final class SqlPartitionTransform extends SqlPartitionField {
  /// The decoded transform name.
  final String name;

  /// The transform arguments, in source order. Empty for an identity name;
  /// the parser does not produce apply-transform arguments yet.
  final List<SqlExpression> arguments;

  /// Creates a partition transform.
  const SqlPartitionTransform(this.name, [this.arguments = const []]);

  @override
  String toString() => 'SqlPartitionTransform($name, $arguments)';
}

/// `CLUSTERED BY (...) [SORTED BY (...)] INTO n BUCKETS`.
final class SqlBucketSpec {
  /// The clustering column names.
  final List<String> columns;

  /// The `SORTED BY` keys, in source order.
  final List<SqlBucketSort> sortedBy;

  /// The bucket count, or null when it is a parameter.
  final int? buckets;

  /// The bucket-count parameter marker, or null.
  final SqlParameterMarker? bucketsParameter;

  /// Creates a bucket specification.
  const SqlBucketSpec(
    this.columns, {
    this.sortedBy = const [],
    this.buckets,
    this.bucketsParameter,
  });

  @override
  String toString() =>
      'SqlBucketSpec($columns, sortedBy: $sortedBy, '
      'buckets: ${buckets ?? bucketsParameter})';
}

/// One `name [ASC|DESC]` bucket sort key.
final class SqlBucketSort {
  /// The decoded column name.
  final String name;

  /// The sort direction.
  final SqlSortDirection direction;

  /// Creates a bucket sort key.
  const SqlBucketSort(
    this.name, [
    this.direction = SqlSortDirection.unspecified,
  ]);

  @override
  String toString() => 'SqlBucketSort($name, $direction)';
}

/// One `name type [NOT NULL] [COMMENT '...']` table column.
final class SqlColumnDefinition {
  /// The decoded column name.
  final String name;

  /// The column type.
  final SqlType type;

  /// Whether `NOT NULL` was written.
  final bool notNull;

  /// The decoded `COMMENT`, or null.
  final String? comment;

  /// The `DEFAULT expression`, or null.
  final SqlExpression? defaultExpression;

  /// The `GENERATED ...` clause, or null.
  final SqlGeneration? generation;

  /// The column constraints, in source order.
  final List<SqlConstraint> constraints;

  /// Creates a table column.
  const SqlColumnDefinition(
    this.name,
    this.type, {
    this.notNull = false,
    this.comment,
    this.defaultExpression,
    this.generation,
    this.constraints = const [],
  });

  @override
  String toString() =>
      'SqlColumnDefinition($name, $type, notNull: $notNull, '
      'comment: $comment'
      '${defaultExpression == null ? '' : ', default: $defaultExpression'}'
      '${generation == null ? '' : ', generation: $generation'}'
      '${constraints.isEmpty ? '' : ', constraints: $constraints'})';
}

/// The kind of a column or table constraint.
enum SqlConstraintKind {
  /// `PRIMARY KEY`.
  primaryKey,

  /// `UNIQUE`.
  unique,

  /// `CHECK (...)`.
  check,

  /// `REFERENCES table [(columns)]` on a column.
  references,

  /// `FOREIGN KEY (...) REFERENCES ...`.
  foreignKey,
}

/// One column or table constraint.
final class SqlConstraint {
  /// The `CONSTRAINT name`, or null.
  final String? name;

  /// The constraint kind.
  final SqlConstraintKind kind;

  /// The constrained columns, in source order.
  final List<SqlName> columns;

  /// The `CHECK (...)` expression, or null.
  final SqlExpression? check;

  /// The referenced table, or null.
  final SqlName? referencedTable;

  /// The referenced columns, in source order.
  final List<SqlName> referencedColumns;

  /// The constraint characteristics, uppercased: `ENFORCED`, `NOT ENFORCED`,
  /// `RELY`, or `NORELY`.
  final List<String> characteristics;

  /// Creates a constraint.
  const SqlConstraint({
    this.name,
    required this.kind,
    this.columns = const [],
    this.check,
    this.referencedTable,
    this.referencedColumns = const [],
    this.characteristics = const [],
  });

  @override
  String toString() =>
      'SqlConstraint(${kind.name}, name: $name, columns: $columns, '
      'check: $check, referencedTable: ${referencedTable?.joined}, '
      'referencedColumns: $referencedColumns, '
      'characteristics: $characteristics)';
}

/// A `GENERATED ...` column clause.
sealed class SqlGeneration {
  /// Creates a generation clause.
  const SqlGeneration();
}

/// `GENERATED ALWAYS AS (expression)`.
final class SqlGeneratedColumn extends SqlGeneration {
  /// The generation expression.
  final SqlExpression expression;

  /// Creates a generated-column clause.
  const SqlGeneratedColumn(this.expression);

  @override
  String toString() => 'SqlGeneratedColumn($expression)';
}

/// `GENERATED (ALWAYS|BY DEFAULT) AS IDENTITY [(options)]`.
final class SqlIdentityColumn extends SqlGeneration {
  /// Whether `ALWAYS` was written.
  final bool always;

  /// Whether `BY DEFAULT` was written.
  final bool byDefault;

  /// The sequence generator options, in source order.
  final List<SqlSequenceOption> options;

  /// Creates an identity-column clause.
  const SqlIdentityColumn({
    this.always = false,
    this.byDefault = false,
    this.options = const [],
  });

  @override
  String toString() =>
      'SqlIdentityColumn(always: $always, byDefault: $byDefault, '
      'options: $options)';
}

/// One `START WITH` or `INCREMENT BY` sequence generator option.
final class SqlSequenceOption {
  /// The option kind.
  final SqlSequenceOptionKind kind;

  /// The value as written, including a leading `-`.
  final String value;

  /// Creates a sequence option.
  const SqlSequenceOption(this.kind, this.value);

  @override
  String toString() => 'SqlSequenceOption(${kind.name}, $value)';
}

/// The sequence generator option kind.
enum SqlSequenceOptionKind {
  /// `START WITH`.
  startWith,

  /// `INCREMENT BY`.
  incrementBy,
}

/// `SKEWED BY (columns) ON (values) [STORED AS DIRECTORIES]`.
final class SqlSkewSpec {
  /// The skewed columns, in source order.
  final List<SqlName> columns;

  /// The skewed values, in source order.
  final List<SqlExpression> values;

  /// Whether the values were a nested constant list.
  final bool nested;

  /// Whether `STORED AS DIRECTORIES` was written.
  final bool storedAsDirectories;

  /// Creates a skew specification.
  const SqlSkewSpec(
    this.columns,
    this.values, {
    this.nested = false,
    this.storedAsDirectories = false,
  });

  @override
  String toString() =>
      'SqlSkewSpec($columns, $values, nested: $nested, '
      'storedAsDirectories: $storedAsDirectories)';
}

/// One `key = expression` or `key expression` in an expression property list.
final class SqlExpressionProperty {
  /// The decoded key.
  final String key;

  /// The expression value, or null for the key-only form.
  final SqlExpression? value;

  /// Whether `=` separated the key and the value.
  final bool hasEquals;

  /// Creates an expression property.
  const SqlExpressionProperty(this.key, {this.value, this.hasEquals = false});

  @override
  String toString() =>
      'SqlExpressionProperty($key, value: $value, hasEquals: $hasEquals)';
}

/// The `WITH SCHEMA` mode of a view.
enum SqlSchemaMode {
  /// `WITH SCHEMA BINDING`.
  binding,

  /// `WITH SCHEMA COMPENSATION`.
  compensation,

  /// `WITH SCHEMA EVOLUTION`.
  evolution,

  /// `WITH SCHEMA TYPE EVOLUTION`.
  typeEvolution,
}

/// `CREATE [OR REPLACE] [GLOBAL TEMPORARY] VIEW [IF NOT EXISTS] name
/// [(columns)] [COMMENT '...'] [WITH SCHEMA ...] [DEFAULT COLLATION name]
/// [TBLPROPERTIES (...)] AS query`.
final class SqlCreateView extends SqlDdl {
  /// The decoded view name.
  final SqlName name;

  /// Whether `OR REPLACE` was written.
  final bool orReplace;

  /// Whether `GLOBAL` was written.
  final bool global;

  /// Whether `TEMPORARY` was written.
  final bool temporary;

  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// The column names and comments, in source order. Empty when absent.
  final List<SqlViewColumn> columns;

  /// The decoded view `COMMENT`, or null.
  final String? comment;

  /// The `WITH SCHEMA` mode, or null.
  final SqlSchemaMode? schemaMode;

  /// The decoded `DEFAULT COLLATION` name, or null.
  final String? collation;

  /// The `TBLPROPERTIES`, in source order.
  final List<SqlSerdeProperty> properties;

  /// The view body.
  final SqlQuery query;

  /// Creates a `CREATE VIEW` statement.
  const SqlCreateView(
    this.name,
    this.query, {
    this.orReplace = false,
    this.global = false,
    this.temporary = false,
    this.ifNotExists = false,
    this.columns = const [],
    this.comment,
    this.schemaMode,
    this.collation,
    this.properties = const [],
  });

  @override
  String toString() =>
      'SqlCreateView(${name.joined}, columns: $columns, comment: $comment, '
      'schemaMode: $schemaMode, collation: $collation, '
      'properties: $properties, query: $query, orReplace: $orReplace, '
      'global: $global, temporary: $temporary, ifNotExists: $ifNotExists)';
}

/// `CREATE [OR REPLACE] [GLOBAL] TEMPORARY VIEW name [(colTypeList)]`
/// `USING provider [OPTIONS (...)]`.
///
/// The datasource temporary view. It has no query body.
final class SqlCreateTempView extends SqlDdl {
  /// The decoded view name.
  final SqlName name;

  /// Whether `OR REPLACE` was written.
  final bool orReplace;

  /// Whether `GLOBAL` was written.
  final bool global;

  /// The typed columns, in source order. Empty when the list was omitted.
  final List<SqlColumnDefinition> columns;

  /// The `USING` provider name.
  final SqlName provider;

  /// The `OPTIONS` entries, in source order.
  final List<SqlSerdeProperty> options;

  /// Creates a datasource temporary view.
  const SqlCreateTempView(
    this.name,
    this.provider, {
    this.orReplace = false,
    this.global = false,
    this.columns = const [],
    this.options = const [],
  });

  @override
  String toString() =>
      'SqlCreateTempView(${name.joined}, provider: ${provider.joined}, '
      'orReplace: $orReplace, global: $global, columns: $columns, '
      'options: $options)';
}

/// One name in a view column list, with an optional `COMMENT`.
final class SqlViewColumn {
  /// The decoded column name.
  final String name;

  /// The decoded `COMMENT`, or null.
  final String? comment;

  /// Creates a view column.
  const SqlViewColumn(this.name, {this.comment});

  @override
  String toString() => 'SqlViewColumn($name, comment: $comment)';
}

/// The namespace kind of a `CREATE` or `ALTER` schema statement.
enum SqlNamespaceKind {
  /// `SCHEMA`.
  schema,

  /// `DATABASE`.
  database,

  /// `NAMESPACE`.
  namespace,
}

/// `CREATE SCHEMA|DATABASE [IF NOT EXISTS] name`
/// `[COMMENT '...'] [LOCATION '...'] [DEFAULT COLLATION name]`
/// `[WITH (DBPROPERTIES | PROPERTIES) (...)]`.
final class SqlCreateSchema extends SqlDdl {
  /// The decoded namespace name.
  final SqlName name;

  /// Whether the statement names a `SCHEMA` or a `DATABASE`.
  final SqlNamespaceKind namespaceKind;

  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// The decoded `COMMENT`, or null.
  final String? comment;

  /// The decoded `LOCATION`, or null.
  final String? location;

  /// The decoded `DEFAULT COLLATION` name, or null.
  final String? collation;

  /// The `WITH (DBPROPERTIES | PROPERTIES)` entries, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a `CREATE SCHEMA|DATABASE` statement.
  const SqlCreateSchema(
    this.name,
    this.namespaceKind, {
    this.ifNotExists = false,
    this.comment,
    this.location,
    this.collation,
    this.properties = const [],
  });

  @override
  String toString() =>
      'SqlCreateSchema(${name.joined}, ${namespaceKind.name}, '
      'ifNotExists: $ifNotExists, comment: $comment, location: $location, '
      'collation: $collation, properties: $properties)';
}

/// A DML statement.
sealed class SqlDml implements SqlParsedStatement {
  /// Allows subclass construction.
  const SqlDml();
}

/// `[WITH ctes] INSERT INTO|OVERWRITE [TABLE] name [PARTITION (...)]`
/// `[IF NOT EXISTS] [(BY NAME) | (column, ...)] (VALUES ... | query)`.
final class SqlInsert extends SqlDml {
  /// Whether `OVERWRITE` was written; false for `INTO`.
  final bool overwrite;

  /// The decoded target table name.
  final SqlName target;

  /// The `PARTITION (...)` specification, or null.
  final SqlPartitionSpec? partition;

  /// The target column names, in source order. Empty when omitted.
  final List<String> columns;

  /// Whether `IF NOT EXISTS` was written.
  final bool ifNotExists;

  /// Whether `BY NAME` was written.
  final bool byName;

  /// The `WITH` CTE definitions, in source order. Empty when absent.
  final List<SqlCte> ctes;

  /// Whether the `WITH` prefix is `RECURSIVE`.
  final bool ctesRecursive;

  /// The source query: `VALUES (...)` or a query body.
  final SqlQuery query;

  /// Whether `WITH SCHEMA EVOLUTION` was written.
  final bool withSchemaEvolution;

  /// The `WITH (...)` options of the insert head, in source order.
  final List<SqlSerdeProperty> options;

  /// The target table alias of a `REPLACE` form, or null.
  final SqlTableAlias? targetAlias;

  /// The `REPLACE` clause, or null.
  final SqlInsertReplace? replace;

  /// Creates an `INSERT` statement.
  const SqlInsert(
    this.target,
    this.query, {
    this.overwrite = false,
    this.partition,
    this.columns = const [],
    this.ifNotExists = false,
    this.byName = false,
    this.ctes = const [],
    this.ctesRecursive = false,
    this.withSchemaEvolution = false,
    this.options = const [],
    this.targetAlias,
    this.replace,
  });

  @override
  String toString() {
    final extras = <String>[
      if (withSchemaEvolution) 'withSchemaEvolution: true',
      if (options.isNotEmpty) 'options: $options',
      if (targetAlias != null) 'targetAlias: $targetAlias',
      if (replace != null) 'replace: $replace',
    ];
    return 'SqlInsert(${overwrite ? 'overwrite' : 'into'}, ${target.joined}, '
        'partition: $partition, columns: $columns, '
        'ifNotExists: $ifNotExists, byName: $byName, '
        'ctes: $ctes, ctesRecursive: $ctesRecursive, query: $query'
        '${extras.isEmpty ? '' : ', ${extras.join(', ')}'})';
  }
}

/// The `REPLACE` clause of an `INSERT INTO ... REPLACE ...`.
sealed class SqlInsertReplace {
  /// Creates a replace clause.
  const SqlInsertReplace();
}

/// `REPLACE WHERE condition` or `REPLACE ON condition`.
final class SqlInsertReplaceCondition extends SqlInsertReplace {
  /// Whether the separator was `ON` rather than `WHERE`.
  final bool on;

  /// The replacement condition.
  final SqlExpression condition;

  /// Creates a replace-condition clause.
  const SqlInsertReplaceCondition(this.condition, {this.on = false});

  @override
  String toString() =>
      'SqlInsertReplaceCondition(${on ? 'ON' : 'WHERE'} $condition)';
}

/// `REPLACE USING (column, ...)`.
final class SqlInsertReplaceUsing extends SqlInsertReplace {
  /// The replacement column names, in source order.
  final List<SqlName> columns;

  /// Creates a replace-using clause.
  const SqlInsertReplaceUsing(this.columns);

  @override
  String toString() => 'SqlInsertReplaceUsing($columns)';
}

/// `INSERT OVERWRITE [LOCAL] DIRECTORY ...`.
final class SqlInsertDirectory extends SqlDml {
  /// Whether `LOCAL` was written.
  final bool local;

  /// The decoded directory path, or null for the provider-only form.
  final String? path;

  /// The `ROW FORMAT` clause, or null.
  final SqlRowFormat? rowFormat;

  /// The `STORED AS|BY` clause, or null.
  final SqlCreateFileFormat? fileFormat;

  /// The `USING provider` clause name, or null.
  final SqlName? tableProvider;

  /// The `OPTIONS (...)` properties, in source order.
  final List<SqlSerdeProperty> options;

  /// The `WITH` CTE definitions, in source order. Empty when absent.
  final List<SqlCte> ctes;

  /// Whether the `WITH` prefix is `RECURSIVE`.
  final bool ctesRecursive;

  /// The source query.
  final SqlQuery query;

  /// Creates a directory insert.
  const SqlInsertDirectory(
    this.query, {
    this.local = false,
    this.path,
    this.rowFormat,
    this.fileFormat,
    this.tableProvider,
    this.options = const [],
    this.ctes = const [],
    this.ctesRecursive = false,
  });

  @override
  String toString() =>
      'SqlInsertDirectory(local: $local, path: $path, '
      'rowFormat: $rowFormat, fileFormat: $fileFormat, '
      'tableProvider: ${tableProvider?.joined}, options: $options, '
      'ctes: $ctes, ctesRecursive: $ctesRecursive, query: $query)';
}

/// `STORED AS fileFormat` or `STORED BY storageHandler`.
sealed class SqlCreateFileFormat {
  /// Creates a create-file-format clause.
  const SqlCreateFileFormat();
}

/// `STORED AS <fileFormat>`.
final class SqlStoredAsFormat extends SqlCreateFileFormat {
  /// The stored file format.
  final SqlFileFormat format;

  /// Creates a stored-as clause.
  const SqlStoredAsFormat(this.format);

  @override
  String toString() => 'SqlStoredAsFormat($format)';
}

/// `STORED BY storageHandler`.
final class SqlStoredByHandler extends SqlCreateFileFormat {
  /// The storage handler.
  final SqlStorageHandler handler;

  /// Creates a stored-by clause.
  const SqlStoredByHandler(this.handler);

  @override
  String toString() => 'SqlStoredByHandler($handler)';
}

/// A `fileFormat` alternative.
sealed class SqlFileFormat {
  /// Creates a file format.
  const SqlFileFormat();
}

/// `INPUTFORMAT '...' OUTPUTFORMAT '...'`.
final class SqlInputOutputFormat extends SqlFileFormat {
  /// The decoded input format class.
  final String input;

  /// The decoded output format class.
  final String output;

  /// Creates an input/output format.
  const SqlInputOutputFormat(this.input, this.output);

  @override
  String toString() => 'SqlInputOutputFormat($input, $output)';
}

/// A generic file format name.
final class SqlGenericFileFormat extends SqlFileFormat {
  /// The format name.
  final String name;

  /// Creates a generic file format.
  const SqlGenericFileFormat(this.name);

  @override
  String toString() => 'SqlGenericFileFormat($name)';
}

/// `'handler' [WITH SERDEPROPERTIES (...)]`.
final class SqlStorageHandler {
  /// The decoded handler class.
  final String handler;

  /// The serde properties, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a storage handler.
  const SqlStorageHandler(this.handler, {this.properties = const []});

  @override
  String toString() => 'SqlStorageHandler($handler, properties: $properties)';
}

/// One `INSERT INTO ... SELECT ...` branch of a [SqlMultiInsert].
final class SqlMultiInsertBranch {
  /// The decoded target table name.
  final SqlName target;

  /// The `PARTITION (...)` specification, or null.
  final SqlPartitionSpec? partition;

  /// The target column names, in source order. Empty when omitted.
  final List<String> columns;

  /// The `SELECT` or `TRANSFORM` body after the target.
  final SqlFromStatementBody body;

  /// Creates a multi-insert branch.
  const SqlMultiInsertBranch(
    this.target,
    this.body, {
    this.partition,
    this.columns = const [],
  });

  @override
  String toString() =>
      'SqlMultiInsertBranch(${target.joined}, '
      'partition: $partition, columns: $columns, body: $body)';
}

/// `[WITH ctes] FROM relation (INSERT INTO ... SELECT ...)+`.
///
/// A query body rather than a [SqlDml]: the splitter classes it with the
/// WITH statements, and its FROM clause and branches are query-level parts.
final class SqlMultiInsert extends SqlQueryBody {
  /// The `WITH` CTE definitions, in source order. Empty when absent.
  final List<SqlCte> ctes;

  /// Whether the `WITH` prefix is `RECURSIVE`.
  final bool ctesRecursive;

  /// The shared `FROM` clause.
  final SqlFrom from;

  /// The insert branches, in source order.
  final List<SqlMultiInsertBranch> branches;

  /// Creates a multi-insert statement.
  const SqlMultiInsert(
    this.from,
    this.branches, {
    this.ctes = const [],
    this.ctesRecursive = false,
  });

  @override
  String toString() =>
      'SqlMultiInsert(from: $from, branches: $branches, '
      'ctes: $ctes, ctesRecursive: $ctesRecursive)';
}

/// `DELETE FROM name [WHERE expression]`.
final class SqlDelete extends SqlDml {
  /// The decoded target name.
  final SqlName target;

  /// The target alias, or null.
  final SqlTableAlias? alias;

  /// The `WHERE` condition, or null.
  final SqlExpression? where;

  /// Creates a `DELETE` statement.
  const SqlDelete(this.target, {this.alias, this.where});

  @override
  String toString() =>
      'SqlDelete(${target.joined}'
      '${alias == null ? '' : ', alias: $alias'}'
      '${where == null ? '' : ', where: $where'})';
}

/// One `col = expression` assignment in an `UPDATE` or a `MERGE`.
///
/// The pipe `|> SET` assignment and the `UPDATE`/`MERGE` assignment share the
/// shape; [SqlAssignment] is declared once near [SqlPipeSet].
/// `UPDATE name SET col = expression, ... [WHERE expression]`.
final class SqlUpdate extends SqlDml {
  /// The decoded target name.
  final SqlName target;

  /// The `SET` assignments, in source order.
  final List<SqlAssignment> assignments;

  /// The target alias, or null.
  final SqlTableAlias? alias;

  /// The `WHERE` condition, or null.
  final SqlExpression? where;

  /// Creates an `UPDATE` statement.
  const SqlUpdate(this.target, this.assignments, {this.alias, this.where});

  @override
  String toString() =>
      'SqlUpdate(${target.joined}, $assignments'
      '${alias == null ? '' : ', alias: $alias'}'
      '${where == null ? '' : ', where: $where'})';
}

/// The source of a `MERGE INTO`: a name or a parenthesized query.
sealed class SqlMergeSource {
  /// Allows subclass construction.
  const SqlMergeSource();
}

/// A table or view name in `USING`.
final class SqlMergeTableSource extends SqlMergeSource {
  /// The decoded source name.
  final SqlName name;

  /// Creates a table source.
  const SqlMergeTableSource(this.name);

  @override
  String toString() => 'SqlMergeTableSource(${name.joined})';
}

/// A parenthesized query in `USING`.
final class SqlMergeQuerySource extends SqlMergeSource {
  /// The source query.
  final SqlQuery query;

  /// Creates a query source.
  const SqlMergeQuerySource(this.query);

  @override
  String toString() => 'SqlMergeQuerySource($query)';
}

/// One `WHEN ... THEN ...` action of a `MERGE INTO`.
sealed class SqlMergeAction {
  /// Creates a merge action with an optional `AND` condition.
  const SqlMergeAction({this.condition});

  /// The `AND` condition of the clause, or null.
  final SqlExpression? condition;
}

/// `WHEN MATCHED ... THEN DELETE`.
final class SqlMergeDelete extends SqlMergeAction {
  /// Creates a delete action.
  const SqlMergeDelete({super.condition});

  @override
  String toString() => 'SqlMergeDelete(condition: $condition)';
}

/// `WHEN MATCHED ... THEN UPDATE SET *`.
final class SqlMergeUpdateStar extends SqlMergeAction {
  /// Creates an update-star action.
  const SqlMergeUpdateStar({super.condition});

  @override
  String toString() => 'SqlMergeUpdateStar(condition: $condition)';
}

/// `WHEN MATCHED ... THEN UPDATE SET col = expression, ...`.
final class SqlMergeUpdateSet extends SqlMergeAction {
  /// The `SET` assignments, in source order.
  final List<SqlAssignment> assignments;

  /// Creates an update-set action.
  const SqlMergeUpdateSet(this.assignments, {super.condition});

  @override
  String toString() => 'SqlMergeUpdateSet($assignments, condition: $condition)';
}

/// `WHEN NOT MATCHED BY SOURCE ... THEN DELETE`.
final class SqlMergeDeleteBySource extends SqlMergeAction {
  /// Creates a by-source delete action.
  const SqlMergeDeleteBySource({super.condition});

  @override
  String toString() => 'SqlMergeDeleteBySource(condition: $condition)';
}

/// `WHEN NOT MATCHED BY SOURCE ... THEN UPDATE SET col = expression, ...`.
final class SqlMergeUpdateSetBySource extends SqlMergeAction {
  /// The `SET` assignments, in source order.
  final List<SqlAssignment> assignments;

  /// Creates a by-source update-set action.
  const SqlMergeUpdateSetBySource(this.assignments, {super.condition});

  @override
  String toString() =>
      'SqlMergeUpdateSetBySource($assignments, condition: $condition)';
}

/// `WHEN NOT MATCHED ... THEN INSERT *`.
final class SqlMergeInsertStar extends SqlMergeAction {
  /// Creates an insert-star action.
  const SqlMergeInsertStar({super.condition});

  @override
  String toString() => 'SqlMergeInsertStar(condition: $condition)';
}

/// `WHEN NOT MATCHED ... THEN INSERT (col, ...) VALUES (...)`.
final class SqlMergeInsertValues extends SqlMergeAction {
  /// The inserted column names, in source order.
  final List<SqlName> columns;

  /// The `VALUES` expressions, in source order.
  final List<SqlExpression> values;

  /// Creates an insert-values action.
  const SqlMergeInsertValues(this.columns, this.values, {super.condition});

  @override
  String toString() =>
      'SqlMergeInsertValues($columns, $values, condition: $condition)';
}

/// `MERGE INTO target USING source ON condition WHEN ...`.
final class SqlMerge extends SqlDml {
  /// The decoded target name.
  final SqlName target;

  /// The target alias, or null.
  final SqlTableAlias? targetAlias;

  /// The `USING` source.
  final SqlMergeSource source;

  /// The source alias, or null.
  final SqlTableAlias? sourceAlias;

  /// The `ON` condition.
  final SqlExpression condition;

  /// The `WHEN` clauses, in source order.
  final List<SqlMergeAction> actions;

  /// Creates a `MERGE` statement.
  const SqlMerge(
    this.target,
    this.source,
    this.condition,
    this.actions, {
    this.targetAlias,
    this.sourceAlias,
  });

  @override
  String toString() =>
      'SqlMerge(${target.joined}, '
      'targetAlias: $targetAlias, source: $source, '
      'sourceAlias: $sourceAlias, on: $condition, actions: $actions)';
}

/// What a [SqlSet] sets.
enum SqlSetKind {
  /// `SET key[=value]`, bare `SET`, or `SET -v`.
  config,

  /// `SET VARIABLE|VAR ...`.
  variable,

  /// `SET PATH = ...`.
  path,

  /// `SET TIME ZONE ...`.
  timeZone,
}

/// A `SET` statement.
final class SqlSet extends SqlMetadata {
  /// What the statement sets.
  final SqlSetKind kind;

  /// The configuration key, or null for the variable, path, and time-zone
  /// forms and for bare `SET`.
  final String? key;

  /// The configuration value as written and trimmed, or null when it was
  /// omitted.
  final String? value;

  /// Whether the statement is a bare `SET`.
  final bool all;

  /// Whether `SET -v` was written.
  final bool verbose;

  /// The assignments of a variable set, in source order.
  final List<SqlSetAssignment> assignments;

  /// The row targets of `SET VARIABLE (a, b) = (query)`, in source order.
  final List<SqlName> targets;

  /// The query of a row assignment, or null.
  final SqlQuery? query;

  /// The path elements of `SET PATH`, in source order.
  final List<SqlSetPathElement> path;

  /// The decoded zone or interval text of `SET TIME ZONE`, or null.
  final String? timeZone;

  /// Whether [timeZone] is an interval source text.
  final bool timeZoneIsInterval;

  /// Creates a `SET` statement.
  const SqlSet({
    required this.kind,
    this.key,
    this.value,
    this.all = false,
    this.verbose = false,
    this.assignments = const [],
    this.targets = const [],
    this.query,
    this.path = const [],
    this.timeZone,
    this.timeZoneIsInterval = false,
  });

  @override
  String toString() =>
      'SqlSet(${kind.name}, key: $key, value: $value, all: $all, '
      'verbose: $verbose, assignments: $assignments, targets: $targets, '
      'query: $query, path: $path, timeZone: $timeZone, '
      'timeZoneIsInterval: $timeZoneIsInterval)';
}

/// One `name = expression` of a `SET VARIABLE` statement.
final class SqlSetAssignment {
  /// The target name as written.
  final SqlName name;

  /// The assigned expression.
  final SqlExpression value;

  /// Creates an assignment.
  const SqlSetAssignment(this.name, this.value);

  @override
  String toString() => 'SqlSetAssignment(${name.joined}, $value)';
}

/// One element of `SET PATH = ...`.
///
/// [special] is `DEFAULT_PATH`, `SYSTEM_PATH`, `PATH`, `CURRENT_DATABASE`, or
/// `CURRENT_SCHEMA`, written as the keyword spelling. [schema] is the two-part
/// `catalog.schema` name for a plain element; it is null for a shortcut.
final class SqlSetPathElement {
  /// The shortcut keyword, or null for a schema name.
  final String? special;

  /// The schema name, or null for a shortcut.
  final SqlName? schema;

  /// Creates a path element.
  const SqlSetPathElement.special(this.special) : schema = null;

  /// Creates a schema path element.
  const SqlSetPathElement.schema(this.schema) : special = null;

  @override
  String toString() => 'SqlSetPathElement(${special ?? schema?.joined})';
}

/// A `DECLARE` variable statement.
///
/// `DECLARE [OR REPLACE] [VARIABLE | VAR] name [, name ...] [dataType]`
/// `[(DEFAULT | =) expression]`. The grammar requires a type or an
/// initializer; `DECLARE name` alone rejects.
final class SqlDeclare extends SqlMetadata {
  /// Whether `OR REPLACE` was written.
  final bool orReplace;

  /// Whether `VARIABLE` or `VAR` was written.
  final bool variable;

  /// The declared names, in source order.
  final List<SqlName> names;

  /// The declared type, or null when only an initializer was written.
  final SqlType? type;

  /// The initializer expression, or null when only a type was written.
  final SqlExpression? initializer;

  /// Creates a `DECLARE` statement.
  const SqlDeclare({
    required this.names,
    this.orReplace = false,
    this.variable = false,
    this.type,
    this.initializer,
  });

  @override
  String toString() =>
      'SqlDeclare(orReplace: $orReplace, variable: $variable, '
      'names: $names, type: $type, initializer: $initializer)';
}

/// The written namespace word of a [SqlUse].
enum SqlUseKind {
  /// Plain `USE name`; the analyzer resolves a catalog or a database.
  none,

  /// `USE SCHEMA name`.
  schema,

  /// `USE DATABASE name`.
  database,

  /// `USE NAMESPACE name`.
  namespace,
}

/// A `USE` statement.
final class SqlUse extends SqlMetadata {
  /// The written namespace word.
  final SqlUseKind kind;

  /// The referenced name as written.
  final SqlName name;

  /// Creates a `USE` statement.
  const SqlUse(this.kind, this.name);

  @override
  String toString() => 'SqlUse(${kind.name}, ${name.joined})';
}

/// A parsed metadata statement: a `DESCRIBE`/`DESC`, `SHOW`, `SET`,
/// `DECLARE`, `USE`, `EXPLAIN`, or `EXECUTE IMMEDIATE`.
sealed class SqlMetadata implements SqlParsedStatement {
  /// Allows subclass construction.
  const SqlMetadata();
}

/// A statement handled by the extra statement grammar: the pinned
/// `statement` alternatives that do not need a dedicated AST yet.
final class SqlExtraStatement extends SqlMetadata {
  /// The leading keywords, uppercased and joined by spaces.
  final String kind;

  /// Creates an extra statement.
  const SqlExtraStatement(this.kind);

  @override
  String toString() => 'SqlExtraStatement($kind)';
}

/// The written mode of a [SqlExplain].
enum SqlExplainMode {
  /// Bare `EXPLAIN`.
  simple,

  /// `EXPLAIN LOGICAL`.
  logical,

  /// `EXPLAIN FORMATTED`.
  formatted,

  /// `EXPLAIN EXTENDED`.
  extended,

  /// `EXPLAIN CODEGEN`.
  codegen,

  /// `EXPLAIN COST`.
  cost,
}

/// An `EXPLAIN` statement wrapping another statement.
final class SqlExplain extends SqlMetadata {
  /// The written mode.
  final SqlExplainMode mode;

  /// The wrapped statement.
  final SqlParsedStatement statement;

  /// Creates an `EXPLAIN` statement.
  const SqlExplain(this.mode, this.statement);

  @override
  String toString() => 'SqlExplain(${mode.name}, $statement)';
}

/// A `TRUNCATE TABLE` statement.
final class SqlTruncate extends SqlMetadata {
  /// The table name as written.
  final SqlName name;

  /// The `PARTITION (...)` specification, or null.
  final SqlPartitionSpec? partition;

  /// Creates a `TRUNCATE TABLE` statement.
  const SqlTruncate(this.name, {this.partition});

  @override
  String toString() =>
      'SqlTruncate(${name.joined}'
      '${partition == null ? '' : ', partition: $partition'})';
}

/// A `RESET` statement.
final class SqlReset extends SqlMetadata {
  /// The configuration key as written, or null for a bare `RESET`.
  final String? key;

  /// Creates a `RESET` statement.
  const SqlReset({this.key});

  @override
  String toString() => 'SqlReset(${key ?? 'all'})';
}

/// What a [SqlRefresh] refreshes.
enum SqlRefreshKind {
  /// `REFRESH TABLE name`.
  table,

  /// `REFRESH FUNCTION name`.
  function,

  /// `REFRESH <resource>`.
  resource,
}

/// A `REFRESH` statement.
final class SqlRefresh extends SqlMetadata {
  /// What is refreshed.
  final SqlRefreshKind kind;

  /// The table or function name as written, or null for a resource.
  final SqlName? name;

  /// The resource text as written and trimmed, or null for a table or
  /// function.
  final String? resource;

  /// Creates a `REFRESH` statement.
  const SqlRefresh(this.kind, {this.name, this.resource});

  @override
  String toString() =>
      'SqlRefresh(${kind.name}'
      '${name == null ? '' : ', name: ${name!.joined}'}'
      '${resource == null ? '' : ", resource: '$resource'"})';
}

/// A `CACHE TABLE` statement.
final class SqlCache extends SqlMetadata {
  /// The table name as written.
  final SqlName name;

  /// The `OPTIONS (...)` entries, in source order. Empty when omitted.
  final List<SqlSerdeProperty> options;

  /// The `AS? query` source, or null when the table is cached as stored.
  final SqlQuery? query;

  /// Creates a `CACHE TABLE` statement.
  const SqlCache(this.name, {this.options = const [], this.query});

  @override
  String toString() =>
      'SqlCache(${name.joined}, options: $options'
      '${query == null ? '' : ', query: $query'})';
}

/// A `CLEAR CACHE` statement.
final class SqlClearCache extends SqlMetadata {
  /// Creates a `CLEAR CACHE` statement.
  const SqlClearCache();

  @override
  String toString() => 'SqlClearCache';
}

/// What a [SqlRepair] does after its table name.
enum SqlRepairAction {
  /// `ADD PARTITIONS`.
  add,

  /// `DROP PARTITIONS`.
  drop,

  /// `SYNC PARTITIONS`.
  sync,
}

/// A `MSCK REPAIR TABLE` or `REPAIR TABLE` statement.
final class SqlRepair extends SqlMetadata {
  /// The table name as written.
  final SqlName name;

  /// Whether the `MSCK` prefix was written.
  final bool msck;

  /// The optional `ADD|DROP|SYNC PARTITIONS` action, or null.
  final SqlRepairAction? action;

  /// Creates a repair statement.
  const SqlRepair(this.name, {this.msck = false, this.action});

  @override
  String toString() =>
      'SqlRepair(${name.joined}, msck: $msck'
      '${action == null ? '' : ', action: ${action!.name}'})';
}

/// An `EXECUTE IMMEDIATE` statement.
final class SqlExecuteImmediate extends SqlMetadata {
  /// The query-string expression.
  final SqlExpression query;

  /// The `INTO` target variables, in source order. Empty when omitted.
  final List<SqlName> into;

  /// The `USING` arguments, in source order. Empty when omitted.
  final List<SqlExecuteImmediateArgument> arguments;

  /// Creates an `EXECUTE IMMEDIATE` statement.
  const SqlExecuteImmediate(
    this.query, {
    this.into = const [],
    this.arguments = const [],
  });

  @override
  String toString() =>
      'SqlExecuteImmediate($query'
      '${into.isEmpty ? '' : ', into: [${into.map((n) => n.joined).join(', ')}]'}'
      '${arguments.isEmpty ? '' : ', arguments: $arguments'})';
}

/// One `USING` argument of a [SqlExecuteImmediate].
final class SqlExecuteImmediateArgument {
  /// The argument expression.
  final SqlExpression expression;

  /// The written alias, or null for a positional argument.
  final String? alias;

  /// Creates a `USING` argument.
  const SqlExecuteImmediateArgument(this.expression, {this.alias});

  @override
  String toString() =>
      'SqlExecuteImmediateArgument($expression'
      '${alias == null ? '' : ', alias: $alias'})';
}

/// An `UNCACHE TABLE` statement.
final class SqlUncache extends SqlMetadata {
  /// The table name as written.
  final SqlName name;

  /// Whether `IF EXISTS` was written.
  final bool ifExists;

  /// Creates an `UNCACHE TABLE` statement.
  const SqlUncache(this.name, {this.ifExists = false});

  @override
  String toString() => 'SqlUncache(${name.joined}, ifExists: $ifExists)';
}

/// The statistics scope of an [SqlAnalyze].
enum SqlAnalyzeScope {
  /// Plain `COMPUTE STATISTICS`.
  table,

  /// `COMPUTE STATISTICS FOR COLUMNS a, b`.
  columns,

  /// `COMPUTE STATISTICS FOR ALL COLUMNS`.
  allColumns,
}

/// An `ANALYZE TABLE` statement.
final class SqlAnalyze extends SqlMetadata {
  /// The table name as written.
  final SqlName name;

  /// The `PARTITION (...)` specification, or null.
  final SqlPartitionSpec? partition;

  /// The statistics scope.
  final SqlAnalyzeScope scope;

  /// The column names of a `FOR COLUMNS` scope, in source order; empty
  /// otherwise.
  final List<String> columns;

  /// Whether `NOSCAN` was written.
  final bool noscan;

  /// Creates an `ANALYZE TABLE` statement.
  const SqlAnalyze(
    this.name, {
    this.partition,
    this.scope = SqlAnalyzeScope.table,
    this.columns = const [],
    this.noscan = false,
  });

  @override
  String toString() =>
      'SqlAnalyze(${name.joined}'
      '${partition == null ? '' : ', partition: $partition'}'
      '${scope == SqlAnalyzeScope.table ? '' : ', scope: ${scope.name}'}'
      '${columns.isEmpty ? '' : ', columns: $columns'}'
      '${noscan ? ', noscan: true' : ''})';
}

/// The object kind of a [SqlComment].
enum SqlCommentKind {
  /// `COMMENT ON TABLE`.
  table,

  /// `COMMENT ON SCHEMA`.
  schema,

  /// `COMMENT ON DATABASE`.
  database,

  /// `COMMENT ON NAMESPACE`.
  namespace,
}

/// A `COMMENT ON` statement.
final class SqlComment extends SqlMetadata {
  /// The object kind.
  final SqlCommentKind kind;

  /// The referenced name as written.
  final SqlName name;

  /// The decoded comment, or null for `IS NULL`.
  final String? comment;

  /// Creates a `COMMENT ON` statement.
  const SqlComment(this.kind, this.name, {this.comment});

  @override
  String toString() =>
      'SqlComment(${kind.name}, ${name.joined}, '
      'comment: ${comment == null ? 'NULL' : "'$comment'"})';
}

/// The written command of a [SqlDescribe].
enum SqlDescribeCommand {
  /// `DESCRIBE`.
  describe,

  /// `DESC`.
  desc,
}

/// What a [SqlDescribe] describes.
enum SqlDescribeKind {
  /// A table name, with an optional partition spec and column name.
  relation,

  /// A query.
  query,

  /// A function name.
  function,
}

/// A `DESCRIBE` or `DESC` statement.
final class SqlDescribe extends SqlMetadata {
  /// The written command.
  final SqlDescribeCommand command;

  /// What the statement describes.
  final SqlDescribeKind kind;

  /// Whether the `TABLE` keyword was written.
  final bool table;

  /// Whether `EXTENDED` was written.
  final bool extended;

  /// Whether `FORMATTED` was written.
  final bool formatted;

  /// The relation or function name, or null for a query describe or a
  /// function named by a literal or operator.
  final SqlName? name;

  /// The function name when it is a string literal or an operator, or null.
  final String? functionName;

  /// The described query, or null for a relation or function describe.
  final SqlQuery? query;

  /// The `PARTITION (...)` specification, or null.
  final SqlPartitionSpec? partition;

  /// The optional column name after a relation name, or null.
  final SqlName? column;

  /// Whether `AS JSON` was written.
  final bool asJson;

  /// Creates a describe statement.
  const SqlDescribe({
    required this.command,
    required this.kind,
    this.table = false,
    this.extended = false,
    this.formatted = false,
    this.name,
    this.functionName,
    this.query,
    this.partition,
    this.column,
    this.asJson = false,
  });

  @override
  String toString() =>
      'SqlDescribe(${command.name}, ${kind.name}, '
      'table: $table, extended: $extended, formatted: $formatted, '
      'name: ${name?.joined}, functionName: $functionName, '
      'query: $query, partition: $partition, column: ${column?.joined}, '
      'asJson: $asJson)';
}

/// What a [SqlShow] lists.
enum SqlShowKind {
  /// `SHOW TABLES`.
  tables,

  /// `SHOW COLUMNS`.
  columns,

  /// `SHOW CREATE TABLE`.
  createTable,

  /// `SHOW VIEWS`.
  views,

  /// `SHOW TABLE EXTENDED`.
  tableExtended,

  /// `SHOW TBLPROPERTIES`.
  tblProperties,

  /// `SHOW DATABASES`.
  databases,

  /// `SHOW SCHEMAS`.
  schemas,

  /// `SHOW NAMESPACES`.
  namespaces,
}

/// A `SHOW` statement.
final class SqlShow extends SqlMetadata {
  /// What the statement lists.
  final SqlShowKind kind;

  /// The table name for `SHOW COLUMNS`, `SHOW CREATE TABLE`, and
  /// `SHOW TBLPROPERTIES`; null for the other forms.
  final SqlName? name;

  /// The `IN|FROM` namespace, or null.
  final SqlName? namespace;

  /// The decoded `LIKE` pattern, or null.
  final String? pattern;

  /// The `PARTITION (...)` specification of `SHOW TABLE EXTENDED`, or null.
  final SqlPartitionSpec? partition;

  /// The decoded `TBLPROPERTIES` key, or null.
  final String? key;

  /// Whether `AS SERDE` was written on `SHOW CREATE TABLE`.
  final bool asSerde;

  /// Creates a show statement.
  const SqlShow({
    required this.kind,
    this.name,
    this.namespace,
    this.pattern,
    this.partition,
    this.key,
    this.asSerde = false,
  });

  @override
  String toString() =>
      'SqlShow(${kind.name}, name: ${name?.joined}, '
      'namespace: ${namespace?.joined}, pattern: $pattern, '
      'partition: $partition, key: $key, asSerde: $asSerde)';
}

/// A `DESCRIBE SCHEMA|DATABASE|NAMESPACE` statement.
final class SqlDescribeNamespace extends SqlMetadata {
  /// The written command.
  final SqlDescribeCommand command;

  /// The written namespace word, uppercased: `SCHEMA`, `DATABASE`, or
  /// `NAMESPACE`.
  final String namespaceKind;

  /// Whether `EXTENDED` was written.
  final bool extended;

  /// The referenced name as written.
  final SqlName name;

  /// Creates a namespace describe statement.
  const SqlDescribeNamespace(
    this.command,
    this.namespaceKind,
    this.name, {
    this.extended = false,
  });

  @override
  String toString() =>
      'SqlDescribeNamespace(${command.name}, $namespaceKind, '
      '${name.joined}, extended: $extended)';
}

/// A `SHOW CURRENT SCHEMA|DATABASE|NAMESPACE` statement.
final class SqlShowCurrentNamespace extends SqlMetadata {
  /// The written namespace word, uppercased: `SCHEMA`, `DATABASE`, or
  /// `NAMESPACE`.
  final String namespaceKind;

  /// Creates a show-current-namespace statement.
  const SqlShowCurrentNamespace(this.namespaceKind);

  @override
  String toString() => 'SqlShowCurrentNamespace($namespaceKind)';
}

/// A `SHOW PARTITIONS name [PARTITION (...)]` statement.
final class SqlShowPartitions extends SqlMetadata {
  /// The referenced name as written.
  final SqlName name;

  /// The `PARTITION (...)` specification, or null.
  final SqlPartitionSpec? partition;

  /// Creates a show-partitions statement.
  const SqlShowPartitions(this.name, {this.partition});

  @override
  String toString() =>
      'SqlShowPartitions(${name.joined}'
      '${partition == null ? '' : ', partition: $partition'})';
}

/// A query: a body plus the query-level ORDER BY, LIMIT, and OFFSET.
final class SqlQuery implements SqlParsedStatement {
  /// The query body.
  final SqlQueryBody body;

  /// The ORDER BY keys, in source order.
  final List<SqlSortKey> orderBy;

  /// The CLUSTER BY expressions, in source order.
  final List<SqlExpression> clusterBy;

  /// The DISTRIBUTE BY expressions, in source order.
  final List<SqlExpression> distributeBy;

  /// The SORT BY keys, in source order.
  final List<SqlSortKey> sortBy;

  /// The LIMIT clause, or null.
  final SqlLimit? limit;

  /// The OFFSET clause, or null.
  final SqlOffset? offset;

  /// The dialect this query was parsed for.
  final SqlDialect dialect;

  /// Creates a query.
  const SqlQuery({
    required this.body,
    required this.dialect,
    this.orderBy = const [],
    this.clusterBy = const [],
    this.distributeBy = const [],
    this.sortBy = const [],
    this.limit,
    this.offset,
  });

  @override
  String toString() =>
      'SqlQuery(body: $body, orderBy: $orderBy'
      '${clusterBy.isEmpty ? '' : ', clusterBy: $clusterBy'}'
      '${distributeBy.isEmpty ? '' : ', distributeBy: $distributeBy'}'
      '${sortBy.isEmpty ? '' : ', sortBy: $sortBy'}, limit: $limit, '
      'offset: $offset)';
}

/// A query body: a SELECT, a set operation, a TABLE, an inline table, or a
/// parenthesized query.
sealed class SqlQueryBody {
  /// Allows subclass construction.
  const SqlQueryBody();
}

/// The body of a `TABLE name` query.
final class SqlTableQuery extends SqlQueryBody {
  /// The table name.
  final SqlName name;

  /// Creates a table query.
  const SqlTableQuery(this.name);

  @override
  String toString() => 'SqlTableQuery(${name.joined})';
}

/// The body of a `VALUES (...), (...)` query.
final class SqlInlineTableQuery extends SqlQueryBody {
  /// The rows, each a list of column expressions, in source order.
  final List<List<SqlExpression>> rows;

  /// The table alias, or null.
  final SqlTableAlias? alias;

  /// The `AS (name, ...)` column aliases with no table name, in source order.
  final List<String> columnAliases;

  /// Creates an inline-table query.
  const SqlInlineTableQuery(
    this.rows, [
    this.alias,
    this.columnAliases = const [],
  ]);

  @override
  String toString() {
    final base = 'SqlInlineTableQuery($rows';
    if (columnAliases.isNotEmpty) {
      return '$base AS (${columnAliases.join(', ')}))';
    }
    return alias == null ? '$base)' : '$base AS $alias)';
  }
}

/// A parenthesized query used as a set-operation operand.
final class SqlParenthesizedQuery extends SqlQueryBody {
  /// The nested query, including its own ORDER BY and LIMIT.
  final SqlQuery query;

  /// Creates a parenthesized query body.
  const SqlParenthesizedQuery(this.query);

  @override
  String toString() => 'SqlParenthesizedQuery($query)';
}

/// The kind of a set operation.
enum SqlSetOperationKind {
  /// `UNION`.
  union,

  /// `INTERSECT`.
  intersect,

  /// `EXCEPT` or `SETMINUS`.
  except,
}

/// A set operation: two query bodies, the kind, and the quantifier.
final class SqlSetOperation extends SqlQueryBody {
  /// The set-operation kind.
  final SqlSetOperationKind kind;

  /// Whether `ALL` was written; absent or `DISTINCT` is false.
  final bool all;

  /// The left operand.
  final SqlQueryBody left;

  /// The right operand.
  final SqlQueryBody right;

  /// Creates a set operation.
  const SqlSetOperation(this.kind, this.left, this.right, {this.all = false});

  @override
  String toString() =>
      'SqlSetOperation(${kind.name}${all ? ' ALL' : ''}, $left, $right)';
}

/// A pipe operator: a query body followed by one pipe right side.
final class SqlPipe extends SqlQueryBody {
  /// The input body.
  final SqlQueryBody input;

  /// The pipe operator.
  final SqlPipeOperator operator;

  /// Creates a pipe body.
  const SqlPipe(this.input, this.operator);

  @override
  String toString() => 'SqlPipe($input, $operator)';
}

/// One pipe right side.
sealed class SqlPipeOperator {
  /// Allows subclass construction.
  const SqlPipeOperator();
}

/// `|> SELECT [DISTINCT | ALL] items [GROUP BY items]`.
final class SqlPipeSelect extends SqlPipeOperator {
  /// The select quantifier.
  final SqlQuantifier quantifier;

  /// The projection items.
  final List<SqlSelectItem> items;

  /// The GROUP BY items.
  final List<SqlGrouping> groupBy;

  /// The named windows, in source order.
  final List<SqlNamedWindow> windows;

  /// Creates a pipe select.
  const SqlPipeSelect(
    this.quantifier,
    this.items, {
    this.groupBy = const [],
    this.windows = const [],
  });

  @override
  String toString() =>
      'SqlPipeSelect($quantifier, $items, groupBy: $groupBy, '
      'windows: $windows)';
}

/// `|> WHERE condition`.
final class SqlPipeWhere extends SqlPipeOperator {
  /// The condition.
  final SqlExpression condition;

  /// Creates a pipe where.
  const SqlPipeWhere(this.condition);

  @override
  String toString() => 'SqlPipeWhere($condition)';
}

/// `|> EXTEND namedExpression, ...`.
final class SqlPipeExtend extends SqlPipeOperator {
  /// The extended items.
  final List<SqlSelectItem> items;

  /// Creates a pipe extend.
  const SqlPipeExtend(this.items);

  @override
  String toString() => 'SqlPipeExtend($items)';
}

/// One `SET name = expression` assignment.
final class SqlAssignment {
  /// The target name.
  final SqlName name;

  /// The assigned expression.
  final SqlExpression expression;

  /// Creates an assignment.
  const SqlAssignment(this.name, this.expression);

  @override
  String toString() => '${name.joined} = $expression';
}

/// `|> SET name = expression, ...`.
final class SqlPipeSet extends SqlPipeOperator {
  /// The assignments.
  final List<SqlAssignment> assignments;

  /// Creates a pipe set.
  const SqlPipeSet(this.assignments);

  @override
  String toString() => 'SqlPipeSet($assignments)';
}

/// `|> DROP name, ...`.
final class SqlPipeDrop extends SqlPipeOperator {
  /// The dropped names.
  final List<SqlName> names;

  /// Creates a pipe drop.
  const SqlPipeDrop(this.names);

  @override
  String toString() => 'SqlPipeDrop($names)';
}

/// `|> AS alias`.
final class SqlPipeAlias extends SqlPipeOperator {
  /// The alias, decoded.
  final String alias;

  /// Creates a pipe alias.
  const SqlPipeAlias(this.alias);

  @override
  String toString() => 'SqlPipeAlias($alias)';
}

/// `|> JOIN ...`, one join.
final class SqlPipeJoin extends SqlPipeOperator {
  /// The join kind.
  final SqlJoinKind kind;

  /// Whether `NATURAL` was written.
  final bool natural;

  /// Whether `LATERAL` followed `JOIN`.
  final bool lateral;

  /// The right relation.
  final SqlRelation right;

  /// The join criteria, or null.
  final SqlJoinCriteria? criteria;

  /// The nearest-by clause, or null.
  final SqlNearestBy? nearest;

  /// Creates a pipe join.
  const SqlPipeJoin(
    this.kind,
    this.right, {
    this.natural = false,
    this.lateral = false,
    this.criteria,
    this.nearest,
  });

  @override
  String toString() =>
      'SqlPipeJoin(${natural ? 'NATURAL ' : ''}${kind.name}'
      '${lateral ? ' LATERAL' : ''}, $right'
      '${criteria == null ? '' : ', $criteria'}'
      '${nearest == null ? '' : ', $nearest'})';
}

/// `|> AGGREGATE items [GROUP BY namedExpression, ...]`.
final class SqlPipeAggregate extends SqlPipeOperator {
  /// The aggregate items.
  final List<SqlSelectItem> items;

  /// The grouping items, with their optional aliases.
  final List<SqlGrouping> groupBy;

  /// Creates a pipe aggregate.
  const SqlPipeAggregate(this.items, {this.groupBy = const []});

  @override
  String toString() => 'SqlPipeAggregate($items, groupBy: $groupBy)';
}

/// `|> ORDER BY ...`.
final class SqlPipeOrderBy extends SqlPipeOperator {
  /// The sort keys.
  final List<SqlSortKey> orderBy;

  /// Creates a pipe order by.
  const SqlPipeOrderBy(this.orderBy);

  @override
  String toString() => 'SqlPipeOrderBy($orderBy)';
}

/// `|> CLUSTER BY expression, ...`.
final class SqlPipeClusterBy extends SqlPipeOperator {
  /// The clustering expressions.
  final List<SqlExpression> expressions;

  /// Creates a pipe cluster by.
  const SqlPipeClusterBy(this.expressions);

  @override
  String toString() => 'SqlPipeClusterBy($expressions)';
}

/// `|> DISTRIBUTE BY expression, ...`.
final class SqlPipeDistributeBy extends SqlPipeOperator {
  /// The distribution expressions.
  final List<SqlExpression> expressions;

  /// Creates a pipe distribute by.
  const SqlPipeDistributeBy(this.expressions);

  @override
  String toString() => 'SqlPipeDistributeBy($expressions)';
}

/// `|> SORT BY sortItem, ... [DISTRIBUTE BY expression, ...]`.
final class SqlPipeSortBy extends SqlPipeOperator {
  /// The sort keys.
  final List<SqlSortKey> sortBy;

  /// The distribution expressions, in source order. Empty when absent.
  final List<SqlExpression> distributeBy;

  /// Creates a pipe sort by.
  const SqlPipeSortBy(this.sortBy, {this.distributeBy = const []});

  @override
  String toString() =>
      'SqlPipeSortBy($sortBy'
      '${distributeBy.isEmpty ? '' : ', distributeBy: $distributeBy'})';
}

/// `|> LIMIT ... [OFFSET ...]`.
final class SqlPipeLimit extends SqlPipeOperator {
  /// The limit.
  final SqlLimit limit;

  /// The offset, or null.
  final SqlOffset? offset;

  /// Creates a pipe limit.
  const SqlPipeLimit(this.limit, {this.offset});

  @override
  String toString() => 'SqlPipeLimit($limit, offset: $offset)';
}

/// `|> OFFSET ...` without a limit.
final class SqlPipeOffset extends SqlPipeOperator {
  /// The offset.
  final SqlOffset offset;

  /// Creates a pipe offset.
  const SqlPipeOffset(this.offset);

  @override
  String toString() => 'SqlPipeOffset($offset)';
}

/// `|> TABLESAMPLE (...)`.
final class SqlPipeSample extends SqlPipeOperator {
  /// The sample clause.
  final SqlSample sample;

  /// Creates a pipe sample.
  const SqlPipeSample(this.sample);

  @override
  String toString() => 'SqlPipeSample($sample)';
}

/// `|> PIVOT (...)`.
final class SqlPipePivot extends SqlPipeOperator {
  /// The pivot clause.
  final SqlPivot pivot;

  /// Creates a pipe pivot.
  const SqlPipePivot(this.pivot);

  @override
  String toString() => 'SqlPipePivot($pivot)';
}

/// `|> UNPIVOT (...)`.
final class SqlPipeUnpivot extends SqlPipeOperator {
  /// The unpivot clause.
  final SqlUnpivot unpivot;

  /// Creates a pipe unpivot.
  const SqlPipeUnpivot(this.unpivot);

  @override
  String toString() => 'SqlPipeUnpivot($unpivot)';
}

/// The kind of a script-transform clause.
enum SqlTransformKind {
  /// `SELECT TRANSFORM (...)`.
  transform,

  /// `MAP ...`.
  map,

  /// `REDUCE ...`.
  reduce,
}

/// One output column of a transform: a name and a type.
final class SqlTransformColumn {
  /// The decoded column name.
  final String name;

  /// The column type.
  final SqlType type;

  /// Whether `NOT NULL` was written.
  final bool notNull;

  /// The optional `COMMENT` text, decoded.
  final String? comment;

  /// Creates a transform output column.
  const SqlTransformColumn(
    this.name,
    this.type, {
    this.notNull = false,
    this.comment,
  });

  @override
  String toString() =>
      'SqlTransformColumn($name, $type, notNull: $notNull, '
      'comment: $comment)';
}

/// The optional `AS` output list of a transform clause.
sealed class SqlTransformOutput {
  /// Creates an output list.
  const SqlTransformOutput({this.parenthesized = false});

  /// Whether the list was written in parentheses.
  final bool parenthesized;
}

/// `AS (name, name, ...)`: untyped output columns.
final class SqlTransformIdentifiers extends SqlTransformOutput {
  /// The decoded names, in source order.
  final List<String> names;

  /// Creates an untyped output list.
  const SqlTransformIdentifiers(this.names, {super.parenthesized});

  @override
  String toString() =>
      'SqlTransformIdentifiers($names, parenthesized: $parenthesized)';
}

/// `AS (name type, ...)`: typed output columns.
final class SqlTransformColumns extends SqlTransformOutput {
  /// The columns, in source order.
  final List<SqlTransformColumn> columns;

  /// Creates a typed output list.
  const SqlTransformColumns(this.columns, {super.parenthesized});

  @override
  String toString() =>
      'SqlTransformColumns($columns, parenthesized: $parenthesized)';
}

/// One `key=value` or `key value` entry in a `WITH SERDEPROPERTIES` clause.
final class SqlSerdeProperty {
  /// The decoded key; dotted keys keep their dots.
  final String key;

  /// The decoded value, or null when none was written.
  final String? value;

  /// Whether `=` separated the key and the value.
  final bool hasEquals;

  /// The parameter marker when the value is a `?` or `:name`.
  final SqlParameterMarker? valueParameter;

  /// Creates a serde property.
  const SqlSerdeProperty(
    this.key, {
    this.value,
    this.hasEquals = false,
    this.valueParameter,
  });

  @override
  String toString() =>
      'SqlSerdeProperty($key, ${value ?? valueParameter}, '
      'hasEquals: $hasEquals)';
}

/// A `ROW FORMAT` clause.
sealed class SqlRowFormat {
  /// Creates a row format.
  const SqlRowFormat();
}

/// `ROW FORMAT SERDE '...' [WITH SERDEPROPERTIES (...)]`.
///
/// The transform builder rejects this form, so a successful parse never
/// carries one; the node exists for the grammar rule and for callers that
/// inspect a rejected tree.
final class SqlSerdeRowFormat extends SqlRowFormat {
  /// The decoded serde class name.
  final String serde;

  /// The serde properties, in source order.
  final List<SqlSerdeProperty> properties;

  /// Creates a serde row format.
  const SqlSerdeRowFormat(this.serde, {this.properties = const []});

  @override
  String toString() => 'SqlSerdeRowFormat($serde, properties: $properties)';
}

/// `ROW FORMAT DELIMITED` and its optional delimiter strings.
final class SqlDelimitedRowFormat extends SqlRowFormat {
  /// `FIELDS TERMINATED BY`, or null.
  final String? fieldsTerminatedBy;

  /// `ESCAPED BY` after the field terminator, or null.
  final String? escapedBy;

  /// `COLLECTION ITEMS TERMINATED BY`, or null.
  final String? collectionItemsTerminatedBy;

  /// `MAP KEYS TERMINATED BY`, or null.
  final String? keysTerminatedBy;

  /// `LINES TERMINATED BY`, or null.
  final String? linesSeparatedBy;

  /// `NULL DEFINED AS`, or null.
  final String? nullDefinedAs;

  /// Creates a delimited row format.
  const SqlDelimitedRowFormat({
    this.fieldsTerminatedBy,
    this.escapedBy,
    this.collectionItemsTerminatedBy,
    this.keysTerminatedBy,
    this.linesSeparatedBy,
    this.nullDefinedAs,
  });

  @override
  String toString() =>
      'SqlDelimitedRowFormat(fields: $fieldsTerminatedBy, '
      'escaped: $escapedBy, collectionItems: $collectionItemsTerminatedBy, '
      'keys: $keysTerminatedBy, lines: $linesSeparatedBy, '
      'null: $nullDefinedAs)';
}

/// One `LATERAL VIEW [OUTER] generator(...) tableAlias [AS column, ...]`.
///
/// The generator is the written function call. `tableAlias` is the required
/// table name after the closing parenthesis; `columns` are the optional output
/// column aliases, in source order.
final class SqlLateralView {
  /// Whether `OUTER` was written.
  final bool outer;

  /// The generator expression, a [SqlFunctionCall].
  final SqlExpression generator;

  /// The decoded table alias.
  final String tableAlias;

  /// The decoded column aliases, in source order. Empty when absent.
  final List<String> columns;

  /// Creates a lateral view.
  const SqlLateralView({
    required this.outer,
    required this.generator,
    required this.tableAlias,
    this.columns = const [],
  });

  @override
  String toString() =>
      'SqlLateralView(outer: $outer, generator: $generator, '
      'tableAlias: $tableAlias, columns: $columns)';
}

/// A `FROM fromClause body*` query.
///
/// The FROM is written before the bodies, so the node keeps the clause, the
/// optional from-level lateral views, and the bodies in source order. A
/// `FROM t` with no body has an empty [bodies] list.
final class SqlFromStatement extends SqlQueryBody {
  /// The FROM clause.
  final SqlFrom from;

  /// The from-level lateral views, in source order.
  final List<SqlLateralView> lateralViews;

  /// The bodies after the FROM clause, in source order.
  final List<SqlFromStatementBody> bodies;

  /// Creates a FROM-first query.
  const SqlFromStatement(
    this.from, {
    this.lateralViews = const [],
    this.bodies = const [],
  });

  @override
  String toString() =>
      'SqlFromStatement($from, lateralViews: $lateralViews, '
      'bodies: $bodies)';
}

/// One body of a `FROM` statement, with its own query organization.
sealed class SqlFromStatementBody {
  /// Creates a FROM body.
  const SqlFromStatementBody({
    this.orderBy = const [],
    this.clusterBy = const [],
    this.distributeBy = const [],
    this.sortBy = const [],
    this.limit,
    this.offset,
  });

  /// The ORDER BY keys, in source order.
  final List<SqlSortKey> orderBy;

  /// The CLUSTER BY expressions, in source order.
  final List<SqlExpression> clusterBy;

  /// The DISTRIBUTE BY expressions, in source order.
  final List<SqlExpression> distributeBy;

  /// The SORT BY keys, in source order.
  final List<SqlSortKey> sortBy;

  /// The LIMIT clause, or null.
  final SqlLimit? limit;

  /// The OFFSET clause, or null.
  final SqlOffset? offset;
}

/// A `SELECT ...` body inside a `FROM` statement.
final class SqlFromSelectBody extends SqlFromStatementBody {
  /// The select body; its `from` is null because the FROM is at the statement
  /// level.
  final SqlSelect select;

  /// Creates a select body.
  const SqlFromSelectBody(
    this.select, {
    super.orderBy,
    super.clusterBy,
    super.distributeBy,
    super.sortBy,
    super.limit,
    super.offset,
  });

  @override
  String toString() =>
      'SqlFromSelectBody($select, orderBy: $orderBy'
      '${clusterBy.isEmpty ? '' : ', clusterBy: $clusterBy'}'
      '${distributeBy.isEmpty ? '' : ', distributeBy: $distributeBy'}'
      '${sortBy.isEmpty ? '' : ', sortBy: $sortBy'}, limit: $limit, '
      'offset: $offset)';
}

/// A transform body inside a `FROM` statement.
final class SqlFromTransformBody extends SqlFromStatementBody {
  /// The transform clause; its `from` is null because the FROM is at the
  /// statement level.
  final SqlTransform transform;

  /// Creates a transform body.
  const SqlFromTransformBody(
    this.transform, {
    super.orderBy,
    super.clusterBy,
    super.distributeBy,
    super.sortBy,
    super.limit,
    super.offset,
  });

  @override
  String toString() =>
      'SqlFromTransformBody($transform, orderBy: $orderBy'
      '${clusterBy.isEmpty ? '' : ', clusterBy: $clusterBy'}'
      '${distributeBy.isEmpty ? '' : ', distributeBy: $distributeBy'}'
      '${sortBy.isEmpty ? '' : ', sortBy: $sortBy'}, limit: $limit, '
      'offset: $offset)';
}

/// A `SELECT TRANSFORM (...)`, `MAP ...`, or `REDUCE ...` query body.
final class SqlTransform extends SqlQueryBody {
  /// The script-transform kind.
  final SqlTransformKind kind;

  /// The input expressions, in source order.
  final List<SqlExpression> expressions;

  /// The input row format, or null.
  final SqlRowFormat? inputRowFormat;

  /// The decoded `RECORDWRITER` script, or null.
  final String? recordWriter;

  /// The decoded `USING` script.
  final String script;

  /// The optional `AS` output list.
  final SqlTransformOutput? output;

  /// The output row format, or null.
  final SqlRowFormat? outputRowFormat;

  /// The decoded `RECORDREADER` script, or null.
  final String? recordReader;

  /// The FROM clause, or null.
  final SqlFrom? from;

  /// The WHERE condition, or null.
  final SqlExpression? where;

  /// The GROUP BY items, in source order.
  final List<SqlGrouping> groupBy;

  /// The HAVING condition, or null.
  final SqlExpression? having;

  /// The named windows, in source order.
  final List<SqlNamedWindow> windows;

  /// The lateral views, in source order.
  final List<SqlLateralView> lateralViews;

  /// Creates a transform body.
  const SqlTransform({
    required this.kind,
    required this.expressions,
    required this.script,
    this.inputRowFormat,
    this.recordWriter,
    this.output,
    this.outputRowFormat,
    this.recordReader,
    this.from,
    this.where,
    this.groupBy = const [],
    this.having,
    this.windows = const [],
    this.lateralViews = const [],
  });

  @override
  String toString() =>
      'SqlTransform(${kind.name}, $expressions, '
      'inputRowFormat: $inputRowFormat, recordWriter: $recordWriter, '
      'script: $script, output: $output, outputRowFormat: $outputRowFormat, '
      'recordReader: $recordReader, from: $from, where: $where, '
      'groupBy: $groupBy, having: $having, windows: $windows'
      '${lateralViews.isEmpty ? '' : ', lateralViews: $lateralViews'})';
}

/// A SELECT query body.
final class SqlSelect extends SqlQueryBody {
  /// The `SELECT` quantifier: none, `ALL`, or `DISTINCT`.
  final SqlQuantifier quantifier;

  /// The select items, in source order.
  final List<SqlSelectItem> items;

  /// The FROM clause, or null.
  final SqlFrom? from;

  /// The WHERE condition, or null.
  final SqlExpression? where;

  /// The GROUP BY items, in source order.
  final List<SqlGrouping> groupBy;

  /// The HAVING condition, or null.
  final SqlExpression? having;

  /// The named windows, in source order.
  final List<SqlNamedWindow> windows;

  /// The lateral views, in source order.
  final List<SqlLateralView> lateralViews;

  /// The QUALIFY condition, or null.
  final SqlExpression? qualify;

  /// Creates a SELECT body.
  const SqlSelect({
    this.quantifier = SqlQuantifier.none,
    this.items = const [],
    this.from,
    this.where,
    this.groupBy = const [],
    this.having,
    this.windows = const [],
    this.lateralViews = const [],
    this.qualify,
  });

  @override
  String toString() =>
      'SqlSelect(quantifier: $quantifier, items: $items, '
      'from: $from, where: $where, groupBy: $groupBy, having: $having, '
      'windows: $windows'
      '${lateralViews.isEmpty ? '' : ', lateralViews: $lateralViews'}'
      '${qualify == null ? '' : ', qualify: $qualify'})';
}
