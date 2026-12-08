/// Parser-time validation for the Spark 4.2.1 syntax the parser accepts.
///
/// The grammar accepts several forms whose values Spark's parser checks before
/// building an expression: typed literals, interval literals, numeric literal
/// ranges, data type names, inline-table arity, `LATERAL` join constraints,
/// identifier literals, and block-comment termination. These functions hold
/// those checks. They are separate from the grammar and do not add syntax.
///
/// Sources: `AstBuilder.visitTypeConstructor`, `visitInterval`,
/// `visitMultiUnitsInterval`, `visitUnitToUnitInterval`, `visitInlineTable`,
/// `withJoinRelation`; `DataTypeAstBuilder.visitPrimitiveDataType`;
/// `SparkDateTimeUtils.stringToDate`, `parseTimestampString`, `stringToTime`;
/// `IntervalUtils.fromYearMonthString`, `fromDayTimeString`.
library;

/// A validation result: null when valid, otherwise a reason.
typedef Reason = String?;

/// The maximum absolute year in `LocalDate`.
const int _maxDateYear = 999999999;

/// The maximum int and long values used by Spark's interval checks.
final BigInt _maxInt = BigInt.from(2147483647);
final BigInt _minInt = BigInt.from(-2147483648);
final BigInt _maxLong = BigInt.parse('9223372036854775807');
final BigInt _minLong = BigInt.parse('-9223372036854775808');

const int _microsPerSecond = 1000000;
const int _microsPerMinute = 60 * _microsPerSecond;
const int _microsPerHour = 60 * _microsPerMinute;
const int _microsPerDay = 24 * _microsPerHour;

/// Validates a `DATE '...'` literal value.
Reason validateDateLiteral(String value) {
  if (_isSpecialDateValue(value)) return null;
  return _validDate(value) ? null : 'invalid DATE literal "$value"';
}

/// Validates a `TIME '...'` literal value.
Reason validateTimeLiteral(String value) =>
    _validTime(value) ? null : 'invalid TIME literal "$value"';

/// Validates a `TIMESTAMP [WITH ...] '...'` literal value.
///
/// [withoutTimeZone] is true for `TIMESTAMP_NTZ`; `TIMESTAMP` and
/// `TIMESTAMP_LTZ` accept a time-of-day-only value.
Reason validateTimestampLiteral(String value, {required bool withoutTimeZone}) {
  if (_isSpecialTimestampValue(value)) return null;
  final valid =
      withoutTimeZone
          ? _validTimestamp(value, allowTimeOnly: false, allowZone: true)
          : _validTimestamp(value, allowTimeOnly: true, allowZone: true);
  return valid ? null : 'invalid TIMESTAMP literal "$value"';
}

/// Validates a numeric literal token, including its type suffix.
Reason validateNumericLiteral(String text) {
  final body = text;
  final lower = body.toLowerCase();
  String suffix = '';
  String number = body;
  for (final candidate in const ['bd', 'l', 's', 'y', 'f', 'd']) {
    if (lower.endsWith(candidate)) {
      suffix = candidate.toUpperCase();
      number = body.substring(0, body.length - candidate.length);
      break;
    }
  }
  if (suffix == 'Y' || suffix == 'S' || suffix == 'L') {
    if (number.contains('.') || number.contains('e') || number.contains('E')) {
      return 'invalid $suffix literal "$text"';
    }
    final value = BigInt.tryParse(number);
    if (value == null) return 'invalid $suffix literal "$text"';
    final (min, max) = switch (suffix) {
      'Y' => (BigInt.from(-128), BigInt.from(127)),
      'S' => (BigInt.from(-32768), BigInt.from(32767)),
      _ => (_minLong, _maxLong),
    };
    return value >= min && value <= max
        ? null
        : 'numeric literal out of range "$text"';
  }
  if (suffix == 'F') {
    final value = double.tryParse(number);
    if (value == null || !value.isFinite) {
      return 'numeric literal out of range "$text"';
    }
    const maxFloat = 3.4028234663852886e38;
    return value.abs() <= maxFloat
        ? null
        : 'numeric literal out of range "$text"';
  }
  if (suffix == 'D') {
    final value = double.tryParse(number);
    return value != null && value.isFinite
        ? null
        : 'numeric literal out of range "$text"';
  }
  if (suffix == 'BD') {
    final decimalError = _decimalRangeError(number);
    return decimalError;
  }
  if (number.contains('e') || number.contains('E')) {
    final value = double.tryParse(number);
    if (value == null || !value.isFinite) {
      return 'numeric literal out of range "$text"';
    }
  }
  return null;
}

/// Validates a bare numeric literal with an optional sign.
///
/// The parser's number token does not see a leading sign, so this check runs
/// on the select item's source and handles `-9223372036854775808L`, which is
/// the one long value whose magnitude exceeds `Long.MAX_VALUE`.
Reason validateSignedNumericLiteral(String source) {
  final match = RegExp(
    r'^([+-]?)((?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)([A-Za-z]*)$',
  ).firstMatch(_stripOuterTrivia(source));
  if (match == null) return null;
  final sign = match.group(1) == '-' ? -1 : 1;
  final number = match.group(2)!;
  final suffix = match.group(3)!.toUpperCase();
  if (suffix == 'Y' || suffix == 'S' || suffix == 'L') {
    final value = BigInt.tryParse(number);
    if (value == null) return 'invalid numeric literal "$source"';
    final (min, max) = switch (suffix) {
      'Y' => (BigInt.from(-128), BigInt.from(127)),
      'S' => (BigInt.from(-32768), BigInt.from(32767)),
      _ => (_minLong, _maxLong),
    };
    final signed = sign < 0 ? -value : value;
    return signed >= min && signed <= max
        ? null
        : 'numeric literal out of range "$source"';
  }
  if (suffix == 'F') {
    final value = double.tryParse(number);
    if (value == null || !value.isFinite) {
      return 'numeric literal out of range "$source"';
    }
    const maxFloat = 3.4028234663852886e38;
    return value <= maxFloat ? null : 'numeric literal out of range "$source"';
  }
  if (suffix == 'D') {
    final value = double.tryParse(number);
    return value != null && value.isFinite
        ? null
        : 'numeric literal out of range "$source"';
  }
  if (suffix == 'BD') {
    return _decimalRangeError(number);
  }
  if (suffix.isEmpty && (number.contains('e') || number.contains('E'))) {
    final value = double.tryParse(number);
    if (value == null || !value.isFinite) {
      return 'numeric literal out of range "$source"';
    }
  }
  return null;
}

String _stripOuterTrivia(String source) {
  var s = source.trim();
  while (true) {
    if (s.startsWith('--')) {
      final end = s.indexOf('\n');
      if (end == -1) return '';
      s = s.substring(end + 1).trimLeft();
    } else if (s.startsWith('/*')) {
      final end = s.indexOf('*/');
      if (end == -1) return '';
      s = s.substring(end + 2).trimLeft();
    } else {
      return s;
    }
  }
}

Reason? _decimalRangeError(String number) {
  final match = RegExp(
    r'^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$',
  ).firstMatch(number.trim());
  if (match == null) return 'invalid decimal literal "$number"';
  final integer = match.group(2) ?? '';
  final fraction = match.group(3) ?? '';
  final exponent = int.tryParse(match.group(4) ?? '0') ?? 0;
  final digits = '$integer$fraction'.replaceFirst(RegExp(r'^0+'), '');
  final precision = digits.isEmpty ? 1 : digits.length;
  final scale = fraction.length - exponent;
  if (precision > 38 || scale > 38) {
    return 'decimal precision exceeds 38: "$number"';
  }
  return null;
}

/// Validates a type name as written after `AS` or `::`.
Reason validateTypeName(String source) {
  var text = source.trim();
  String? collation;
  final collate = RegExp(
    r'\s+collate\s+([\s\S]+)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (collate != null) {
    collation = collate.group(1)!.trim();
    text = text.substring(0, collate.start).trim();
  }
  final match = RegExp(
    r'^([A-Za-z_][A-Za-z0-9_]*)(?:\s*\(([^)]*)\))?$',
  ).firstMatch(text);
  if (match == null) return 'invalid data type "$text"';
  final name = match.group(1)!.toUpperCase();
  const stringTypes = {'STRING', 'CHAR', 'CHARACTER', 'VARCHAR'};
  if (collation != null && !stringTypes.contains(name)) {
    return 'collation is only valid on string types';
  }
  if (collation != null && collation.isEmpty) {
    return 'empty collation name';
  }
  final params =
      (match.group(2) ?? '')
          .split(',')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toList();
  const trivial = {
    'BOOLEAN',
    'TINYINT',
    'BYTE',
    'SMALLINT',
    'SHORT',
    'INT',
    'INTEGER',
    'BIGINT',
    'LONG',
    'FLOAT',
    'REAL',
    'DOUBLE',
    'DATE',
    'TIMESTAMP_LTZ',
    'TIMESTAMP_NTZ',
    'BINARY',
    'VOID',
    'VARIANT',
  };
  if (trivial.contains(name)) {
    return params.isEmpty ? null : 'data type "$name" takes no parameters';
  }
  switch (name) {
    case 'STRING':
      return params.isEmpty ? null : 'data type STRING takes no parameters';
    case 'CHAR':
    case 'CHARACTER':
    case 'VARCHAR':
      if (params.length != 1) {
        return 'data type $name requires a length';
      }
      final length = int.tryParse(params.single);
      return length != null && length > 0
          ? null
          : 'invalid $name length "${params.single}"';
    case 'DECIMAL':
    case 'DEC':
    case 'NUMERIC':
      if (params.isEmpty) return null;
      if (params.length > 2) return 'invalid DECIMAL parameters';
      final precision = int.tryParse(params.first);
      if (precision == null || precision < 1 || precision > 38) {
        return 'invalid DECIMAL precision "${params.first}"';
      }
      if (params.length == 2) {
        final scale = int.tryParse(params[1]);
        if (scale == null || scale < 0 || scale > precision) {
          return 'invalid DECIMAL scale "${params[1]}"';
        }
      }
      return null;
    case 'GEOGRAPHY':
    case 'GEOMETRY':
      if (params.length != 1) {
        return 'data type $name requires one parameter';
      }
      if (params.single.toUpperCase() == 'ANY') return null;
      return int.tryParse(params.single) != null
          ? null
          : 'invalid $name parameter "${params.single}"';
    case 'INTERVAL':
    case 'TIMESTAMP':
    case 'TIME':
      // These have dedicated grammar branches; a generic form is invalid.
      return 'invalid data type "$text"';
    default:
      return 'unsupported data type "$text"';
  }
}

/// Validates the content of an `X'...'` binary literal.
///
/// The content is checked after string-escape decoding. Empty content is
/// valid and decodes to zero bytes. Every other character must be a hex
/// digit; whitespace is not allowed. Odd length is valid.
Reason validateBinaryLiteral(String value) {
  for (var i = 0; i < value.length; i++) {
    if (_hexDigit(value.codeUnitAt(i)) == null) {
      return 'invalid binary literal "$value"';
    }
  }
  return null;
}

/// Decodes validated `X'...'` content with Spark's `Hex.unhex` rule.
///
/// For an odd length the first character is the low nibble of the first
/// byte, then the remainder is read in pairs.
List<int> binaryLiteralBytes(String value) {
  final bytes = <int>[];
  var i = 0;
  if (value.length.isOdd) {
    bytes.add(_hexDigit(value.codeUnitAt(0))!);
    i = 1;
  }
  while (i + 1 < value.length) {
    bytes.add(
      _hexDigit(value.codeUnitAt(i))! * 16 +
          _hexDigit(value.codeUnitAt(i + 1))!,
    );
    i += 2;
  }
  return bytes;
}

int? _hexDigit(int code) {
  if (code >= 0x30 && code <= 0x39) return code - 0x30;
  if (code >= 0x41 && code <= 0x46) return code - 0x41 + 10;
  if (code >= 0x61 && code <= 0x66) return code - 0x61 + 10;
  return null;
}

/// Validates an interval literal from its source text.
Reason validateIntervalLiteral(String source) {
  final match = RegExp(
    r'^\s*interval\s*([\s\S]*?)\s*$',
    caseSensitive: false,
  ).firstMatch(source);
  if (match == null) return 'invalid interval "$source"';
  final body = match.group(1)!;
  final range = RegExp(
    r'''^([+-]?)\s*('(?:[^']|'')*'|"(?:[^"]|"")*")\s+([A-Za-z]+)\s+to\s+([A-Za-z]+)$''',
    caseSensitive: false,
  ).firstMatch(body);
  if (range != null) {
    return _validateIntervalRange(
      sign: range.group(1) ?? '',
      literal: sqlStringValue(range.group(2)!),
      from: range.group(3)!.toLowerCase(),
      to: range.group(4)!.toLowerCase(),
    );
  }
  final parts = <_IntervalPart>[];
  var offset = 0;
  final partPattern = RegExp(
    r'''\s*([+-]?)\s*('(?:[^']|'')*'|"(?:[^"]|"")*"|\d+(?:\.\d+)?)\s+([A-Za-z]+)''',
  );
  while (offset < body.length) {
    final part = partPattern.matchAsPrefix(body, offset);
    if (part == null) return 'invalid interval form "$body"';
    parts.add(
      _IntervalPart(
        sign: part.group(1) ?? '',
        value: part.group(2)!,
        unit: part.group(3)!.toLowerCase(),
      ),
    );
    offset = part.end;
  }
  return _validateIntervalMulti(parts);
}

/// Validates the string of the typed-literal form `INTERVAL '...'`.
///
/// Spark's builder trims the string, strips one optional leading `interval`
/// word, and parses the rest with `IntervalUtils.stringToInterval`. The
/// existing unquoted body validator covers the unit, sign, range, and
/// mixed-unit rules.
Reason validateStringIntervalLiteral(String value) {
  var body = value.trim();
  final leading = RegExp(r'^interval\b', caseSensitive: false).firstMatch(body);
  if (leading != null) body = body.substring(leading.end).trimLeft();
  if (body.isEmpty) return 'invalid interval ""';
  return validateIntervalLiteral('interval $body');
}

final class _IntervalPart {
  const _IntervalPart({
    required this.sign,
    required this.value,
    required this.unit,
  });

  final String sign;
  final String value;
  final String unit;
}

Reason _validateIntervalRange({
  required String sign,
  required String literal,
  required String from,
  required String to,
}) {
  final trimmed = literal.trim();
  final inner = RegExp(r'^([+-])?([\s\S]*)$').firstMatch(trimmed)!;
  final innerSign = inner.group(1) ?? '';
  final value = inner.group(2)!;
  final negative = (sign == '-') != (innerSign == '-');
  final range = '$from to $to';
  switch (range) {
    case 'year to month':
      final match = RegExp(r'^(\d{1,9})-(\d{1,2})$').firstMatch(value);
      if (match == null) return 'invalid YEAR TO MONTH value "$literal"';
      final months =
          BigInt.parse(match.group(1)!) * BigInt.from(12) +
          BigInt.parse(match.group(2)!);
      final signed = negative ? -months : months;
      return signed >= _minInt && signed <= _maxInt
          ? null
          : 'YEAR TO MONTH value out of range "$literal"';
    case 'day to hour':
    case 'day to minute':
    case 'day to second':
    case 'hour to minute':
    case 'hour to second':
    case 'minute to second':
      return _validateDayTimeRange(range, value, negative)
          ? null
          : 'invalid $range value "$literal"';
    default:
      return 'unsupported interval range "$range"';
  }
}

bool _validateDayTimeRange(String range, String value, bool negative) {
  final sign = negative ? -1 : 1;
  switch (range) {
    case 'day to hour':
      final m = RegExp(r'^(\d{1,9}) (\d{1,2})$').firstMatch(value);
      if (m == null) return false;
      return _dayTimeMicros(
        days: int.parse(m.group(1)!),
        hours: int.parse(m.group(2)!),
        minutes: 0,
        seconds: 0,
        micros: 0,
        sign: sign,
        maxHours: 23,
        maxMinutes: 59,
      );
    case 'day to minute':
      final m = RegExp(r'^(\d{1,9}) (\d{1,2}):(\d{1,2})$').firstMatch(value);
      if (m == null) return false;
      return _dayTimeMicros(
        days: int.parse(m.group(1)!),
        hours: int.parse(m.group(2)!),
        minutes: int.parse(m.group(3)!),
        seconds: 0,
        micros: 0,
        sign: sign,
        maxHours: 23,
        maxMinutes: 59,
      );
    case 'day to second':
      final m = RegExp(
        r'^(\d{1,9}) (\d{1,2}):(\d{1,2}):(\d{1,2})(?:\.(\d{1,9}))?$',
      ).firstMatch(value);
      if (m == null) return false;
      return _dayTimeMicros(
        days: int.parse(m.group(1)!),
        hours: int.parse(m.group(2)!),
        minutes: int.parse(m.group(3)!),
        seconds: int.parse(m.group(4)!),
        micros: _fractionMicros(m.group(5)),
        sign: sign,
        maxHours: 23,
        maxMinutes: 59,
      );
    case 'hour to minute':
      final m = RegExp(r'^(\d{1,10}):(\d{1,2})$').firstMatch(value);
      if (m == null) return false;
      return _dayTimeMicros(
        days: 0,
        hours: int.parse(m.group(1)!),
        minutes: int.parse(m.group(2)!),
        seconds: 0,
        micros: 0,
        sign: sign,
        maxHours: 2562047788,
        maxMinutes: 59,
      );
    case 'hour to second':
      final m = RegExp(
        r'^(\d{1,10}):(\d{1,2}):(\d{1,2})(?:\.(\d{1,9}))?$',
      ).firstMatch(value);
      if (m == null) return false;
      return _dayTimeMicros(
        days: 0,
        hours: int.parse(m.group(1)!),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
        micros: _fractionMicros(m.group(4)),
        sign: sign,
        maxHours: 2562047788,
        maxMinutes: 59,
      );
    case 'minute to second':
      final m = RegExp(
        r'^(\d{1,12}):(\d{1,2})(?:\.(\d{1,9}))?$',
      ).firstMatch(value);
      if (m == null) return false;
      return _dayTimeMicros(
        days: 0,
        hours: 0,
        minutes: int.parse(m.group(1)!),
        seconds: int.parse(m.group(2)!),
        micros: _fractionMicros(m.group(3)),
        sign: sign,
        maxHours: 0,
        maxMinutes: 153722867280,
      );
  }
  return false;
}

bool _dayTimeMicros({
  required int days,
  required int hours,
  required int minutes,
  required int seconds,
  required int micros,
  required int sign,
  required int maxHours,
  required int maxMinutes,
}) {
  if (hours < 0 || hours > maxHours) return false;
  if (minutes < 0 || minutes > maxMinutes) return false;
  if (seconds < 0 || seconds > 59) return false;
  final total =
      BigInt.from(days) * BigInt.from(_microsPerDay) +
      BigInt.from(hours) * BigInt.from(_microsPerHour) +
      BigInt.from(minutes) * BigInt.from(_microsPerMinute) +
      BigInt.from(seconds) * BigInt.from(_microsPerSecond) +
      BigInt.from(micros);
  final value = sign < 0 ? -total : total;
  return value >= _minLong && value <= _maxLong;
}

int _fractionMicros(String? fraction) {
  if (fraction == null || fraction.isEmpty) return 0;
  final padded = fraction.padRight(6, '0').substring(0, 6);
  return int.parse(padded);
}

/// Validates a `SET TIME ZONE INTERVAL ...` value.
///
/// Spark's `visitSetTimeZone` rejects a month or day component, an offset
/// beyond 18 hours, and a sub-second component, then formats the rest as a
/// zone offset. The interval itself is validated by the normal interval
/// rules first.
Reason validateTimeZoneInterval(String source) {
  final match = RegExp(
    r'^\s*interval\s*([\s\S]*?)\s*$',
    caseSensitive: false,
  ).firstMatch(source);
  if (match == null) return 'invalid interval "$source"';
  final body = match.group(1)!;
  final range = RegExp(
    r'''^([+-]?)\s*('(?:[^']|'')*'|"(?:[^"]|"")*")\s+([A-Za-z]+)\s+to\s+([A-Za-z]+)$''',
    caseSensitive: false,
  ).firstMatch(body);
  BigInt total;
  if (range != null) {
    final sign = (range.group(1) == '-') ? -1 : 1;
    final literal = sqlStringValue(range.group(2)!);
    final inner = RegExp(r'^([+-])?([\s\S]*)$').firstMatch(literal.trim())!;
    final innerSign = (inner.group(1) == '-') ? -1 : 1;
    final value = inner.group(2)!;
    final micros = _rangeMicros(
      '${range.group(3)!.toLowerCase()} to ${range.group(4)!.toLowerCase()}',
      value,
    );
    if (micros == null) return 'invalid interval value "$literal"';
    total = micros * BigInt.from(sign * innerSign);
  } else {
    final parts = <_IntervalPart>[];
    var offset = 0;
    final partPattern = RegExp(
      r'''\s*([+-]?)\s*('(?:[^']|'')*'|"(?:[^"]|"")*"|\d+(?:\.\d+)?)\s+([A-Za-z]+)''',
    );
    while (offset < body.length) {
      final part = partPattern.matchAsPrefix(body, offset);
      if (part == null) return 'invalid interval form "$body"';
      parts.add(
        _IntervalPart(
          sign: part.group(1) ?? '',
          value: part.group(2)!,
          unit: part.group(3)!.toLowerCase(),
        ),
      );
      offset = part.end;
    }
    var micros = BigInt.zero;
    for (final part in parts) {
      final unit = part.unit;
      if (unit == 'year' ||
          unit == 'years' ||
          unit == 'month' ||
          unit == 'months') {
        return 'time zone interval has a month component';
      }
      final isString = part.value.startsWith("'") || part.value.startsWith('"');
      var raw = isString ? sqlStringValue(part.value) : part.value;
      final negative = (part.sign == '-') != raw.startsWith('-');
      if (raw.startsWith('+') || raw.startsWith('-')) {
        raw = raw.substring(1);
      }
      final scaled = _dayTimeUnitMicros(raw, unit);
      if (scaled == null) return 'invalid interval value "$raw"';
      micros += negative ? -scaled : scaled;
    }
    total = micros;
  }
  final dayMicros = BigInt.from(_microsPerDay);
  if (total ~/ dayMicros != BigInt.zero) {
    return 'time zone interval has a day component';
  }
  final subDay = total % dayMicros;
  if (subDay.abs() > BigInt.from(18 * _microsPerHour)) {
    return 'time zone offset out of range';
  }
  if (subDay % BigInt.from(_microsPerSecond) != BigInt.zero) {
    return 'time zone offset has sub-second precision';
  }
  return null;
}

BigInt? _rangeMicros(String range, String value) {
  switch (range) {
    case 'day to hour':
      final m = RegExp(r'^(\d{1,9}) (\d{1,2})$').firstMatch(value);
      if (m == null) return null;
      return BigInt.parse(m.group(1)!) * BigInt.from(_microsPerDay) +
          BigInt.parse(m.group(2)!) * BigInt.from(_microsPerHour);
    case 'day to minute':
      final m = RegExp(r'^(\d{1,9}) (\d{1,2}):(\d{1,2})$').firstMatch(value);
      if (m == null) return null;
      return BigInt.parse(m.group(1)!) * BigInt.from(_microsPerDay) +
          BigInt.parse(m.group(2)!) * BigInt.from(_microsPerHour) +
          BigInt.parse(m.group(3)!) * BigInt.from(_microsPerMinute);
    case 'day to second':
      final m = RegExp(
        r'^(\d{1,9}) (\d{1,2}):(\d{1,2}):(\d{1,2})(?:\.(\d{1,9}))?$',
      ).firstMatch(value);
      if (m == null) return null;
      return BigInt.parse(m.group(1)!) * BigInt.from(_microsPerDay) +
          BigInt.parse(m.group(2)!) * BigInt.from(_microsPerHour) +
          BigInt.parse(m.group(3)!) * BigInt.from(_microsPerMinute) +
          BigInt.parse(m.group(4)!) * BigInt.from(_microsPerSecond) +
          BigInt.from(_fractionMicros(m.group(5)));
    case 'hour to minute':
      final m = RegExp(r'^(\d{1,10}):(\d{1,2})$').firstMatch(value);
      if (m == null) return null;
      return BigInt.parse(m.group(1)!) * BigInt.from(_microsPerHour) +
          BigInt.parse(m.group(2)!) * BigInt.from(_microsPerMinute);
    case 'hour to second':
      final m = RegExp(
        r'^(\d{1,10}):(\d{1,2}):(\d{1,2})(?:\.(\d{1,9}))?$',
      ).firstMatch(value);
      if (m == null) return null;
      return BigInt.parse(m.group(1)!) * BigInt.from(_microsPerHour) +
          BigInt.parse(m.group(2)!) * BigInt.from(_microsPerMinute) +
          BigInt.parse(m.group(3)!) * BigInt.from(_microsPerSecond) +
          BigInt.from(_fractionMicros(m.group(4)));
    case 'minute to second':
      final m = RegExp(
        r'^(\d{1,12}):(\d{1,2})(?:\.(\d{1,9}))?$',
      ).firstMatch(value);
      if (m == null) return null;
      return BigInt.parse(m.group(1)!) * BigInt.from(_microsPerMinute) +
          BigInt.parse(m.group(2)!) * BigInt.from(_microsPerSecond) +
          BigInt.from(_fractionMicros(m.group(3)));
    default:
      return null;
  }
}

Reason _validateIntervalMulti(List<_IntervalPart> parts) {
  var yearMonth = false;
  var dayTime = false;
  var months = BigInt.zero;
  for (final part in parts) {
    final unit = part.unit;
    final isYearMonth =
        unit == 'year' ||
        unit == 'years' ||
        unit == 'month' ||
        unit == 'months';
    final isDayTime =
        unit == 'week' ||
        unit == 'weeks' ||
        unit == 'day' ||
        unit == 'days' ||
        unit == 'hour' ||
        unit == 'hours' ||
        unit == 'minute' ||
        unit == 'minutes' ||
        unit == 'second' ||
        unit == 'seconds' ||
        unit == 'millisecond' ||
        unit == 'milliseconds' ||
        unit == 'microsecond' ||
        unit == 'microseconds' ||
        unit == 'nanosecond' ||
        unit == 'nanoseconds';
    if (!isYearMonth && !isDayTime) {
      return 'unsupported interval unit "$unit"';
    }
    yearMonth = yearMonth || isYearMonth;
    dayTime = dayTime || isDayTime;
    final isString = part.value.startsWith("'") || part.value.startsWith('"');
    String raw = isString ? sqlStringValue(part.value) : part.value;
    if (isString && raw.contains(RegExp('[A-Za-z]'))) {
      return 'invalid interval form "$raw"';
    }
    final negative = (part.sign == '-') != raw.startsWith('-');
    if (raw.startsWith('+') || raw.startsWith('-')) {
      raw = raw.substring(1);
    }
    final number = raw;
    if (isYearMonth) {
      final value = int.tryParse(number);
      if (value == null) return 'invalid interval value "$number"';
      final partMonths =
          BigInt.from(value) *
          (unit.startsWith('year') ? BigInt.from(12) : BigInt.one);
      months += negative ? -partMonths : partMonths;
    } else {
      final scaled = _dayTimeUnitMicros(number, unit);
      if (scaled == null) return 'invalid interval value "$number"';
      // The value is valid; the total is checked by interval arithmetic.
    }
  }
  if (yearMonth && dayTime) {
    return 'mixed year-month and day-time interval units';
  }
  if (yearMonth) {
    return months >= _minInt && months <= _maxInt
        ? null
        : 'interval months out of range';
  }
  // Multi-unit day-time values are built as a CalendarInterval at parse time;
  // a total that overflows the day-time interval is an analysis error, not a
  // parse error.
  return null;
}

BigInt? _dayTimeUnitMicros(String raw, String unit) {
  final factor = switch (unit) {
    'week' || 'weeks' => BigInt.from(7 * _microsPerDay),
    'day' || 'days' => BigInt.from(_microsPerDay),
    'hour' || 'hours' => BigInt.from(_microsPerHour),
    'minute' || 'minutes' => BigInt.from(_microsPerMinute),
    'second' || 'seconds' => BigInt.from(_microsPerSecond),
    'millisecond' || 'milliseconds' => BigInt.from(1000),
    'microsecond' || 'microseconds' => BigInt.one,
    'nanosecond' || 'nanoseconds' => null,
    _ => null,
  };
  if (unit == 'nanosecond' || unit == 'nanoseconds') {
    final value = double.tryParse(raw);
    if (value == null || !value.isFinite) return null;
    return BigInt.from((value / 1000).round());
  }
  if (factor == null) return null;
  if (RegExp(r'^\d+$').hasMatch(raw)) {
    return BigInt.parse(raw) * factor;
  }
  final value = double.tryParse(raw);
  if (value == null || !value.isFinite) return null;
  return BigInt.from((value * factor.toInt()).round());
}

/// Validates an inline table's row widths and optional alias width.
Reason validateInlineTable(List<int> rowWidths, int? aliasWidth) {
  if (rowWidths.isEmpty) return 'inline table has no rows';
  final expected = rowWidths.first;
  for (var i = 0; i < rowWidths.length; i++) {
    if (rowWidths[i] != expected) {
      return 'inline table row $i has ${rowWidths[i]} columns, expected $expected';
    }
  }
  if (aliasWidth != null && aliasWidth != expected) {
    return 'inline table alias has $aliasWidth columns, expected $expected';
  }
  return null;
}

/// Validates the `LATERAL` constraints that Spark checks in `withJoinRelation`.
Reason validateLateralJoin({
  required bool natural,
  required bool lateral,
  required bool using,
}) {
  if (lateral && natural) {
    return 'NATURAL JOIN LATERAL is not allowed';
  }
  if (lateral && using) {
    return 'JOIN LATERAL with USING is not allowed';
  }
  return null;
}

/// Validates the content of `IDENTIFIER('...')`.
Reason validateIdentifierLiteral(String content) =>
    _parseIdentifierLiteral(content).reason;

/// The parts of an `IDENTIFIER('...')` literal, or null when it is invalid.
///
/// Backtick quoting protects a dot, so `` `a.b` `` is one part and `a.b` is
/// two. The parts keep their backticks; use `decodeIdentifier` to remove them.
List<String>? identifierLiteralParts(String content) =>
    _parseIdentifierLiteral(content).parts;

/// Validates an `IDENTIFIER('...')` literal where exactly one part is needed,
/// as in `|> AS IDENTIFIER(...)`.
///
/// Spark's `getIdentifierText` requires one part and raises
/// `IDENTIFIER_TOO_MANY_NAME_PARTS` otherwise. The literal still has to pass
/// [validateIdentifierLiteral] first.
Reason validateSingleIdentifierLiteral(String content) {
  final parsed = _parseIdentifierLiteral(content);
  if (parsed.reason != null) return parsed.reason;
  if (parsed.parts!.length != 1) {
    return 'IDENTIFIER literal must name exactly one part';
  }
  return null;
}

({List<String>? parts, Reason reason}) _parseIdentifierLiteral(String content) {
  if (content.isEmpty) {
    return (parts: null, reason: 'IDENTIFIER literal is empty');
  }
  final parts = <String>[];
  var current = StringBuffer();
  var quoted = false;
  for (var i = 0; i < content.length; i++) {
    final char = content[i];
    if (char == '`') {
      quoted = !quoted;
      current.write(char);
    } else if (char == '.' && !quoted) {
      parts.add(current.toString());
      current = StringBuffer();
    } else {
      current.write(char);
    }
  }
  parts.add(current.toString());
  if (quoted) {
    return (parts: null, reason: 'IDENTIFIER literal has an unclosed backtick');
  }
  for (final part in parts) {
    if (part.isEmpty) {
      return (parts: null, reason: 'IDENTIFIER literal has an empty part');
    }
    if (part.startsWith('`') && part.endsWith('`') && part.length >= 2) {
      continue;
    }
    if (RegExp(r'\s').hasMatch(part)) {
      return (
        parts: null,
        reason: 'IDENTIFIER literal "$part" contains whitespace',
      );
    }
  }
  return (parts: parts, reason: null);
}

/// The offset of the first unclosed block comment, or null.
///
/// Spark's lexer nests block comments and marks the outermost one unclosed
/// when it reaches end of input. Quotes and line comments are skipped.
int? unclosedBlockCommentOffset(String source) {
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (char == "'" || char == '"' || char == '`') {
      i = _skipQuoted(source, i, char);
      continue;
    }
    if (char == '-' && i + 1 < source.length && source[i + 1] == '-') {
      final end = source.indexOf('\n', i);
      i = end == -1 ? source.length : end + 1;
      continue;
    }
    if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final start = i;
      i += 2;
      var depth = 1;
      while (i < source.length && depth > 0) {
        if (source[i] == '/' && i + 1 < source.length && source[i + 1] == '*') {
          depth++;
          i += 2;
        } else if (source[i] == '*' &&
            i + 1 < source.length &&
            source[i + 1] == '/') {
          depth--;
          i += 2;
        } else {
          i++;
        }
      }
      if (depth > 0) return start;
      continue;
    }
    i++;
  }
  return null;
}

/// The offset of a hint comment containing an `IDENTIFIER(...)` form, or null.
int? invalidHintOffset(String source) {
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (char == "'" || char == '"' || char == '`') {
      i = _skipQuoted(source, i, char);
      continue;
    }
    if (char == '-' && i + 1 < source.length && source[i + 1] == '-') {
      final end = source.indexOf('\n', i);
      i = end == -1 ? source.length : end + 1;
      continue;
    }
    if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final start = i;
      final end = source.indexOf('*/', i + 2);
      if (end == -1) return start;
      final body = source.substring(i + 2, end);
      if (body.startsWith('+') &&
          RegExp(r'\bIDENTIFIER\s*\(', caseSensitive: false).hasMatch(body)) {
        return start;
      }
      i = end + 2;
      continue;
    }
    i++;
  }
  return null;
}

int _skipQuoted(String source, int offset, String quote) {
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

bool _validDate(String value) {
  final s = value.trim();
  if (s.isEmpty) return false;
  var i = 0;
  var sign = 1;
  if (s[0] == '-' || s[0] == '+') {
    sign = s[0] == '-' ? -1 : 1;
    i = 1;
  }
  final segments = <int>[];
  var current = 0;
  var digits = 0;
  void pushSegment() {
    segments.add(current);
    current = 0;
    digits = 0;
  }

  while (i < s.length && segments.length < 3) {
    final char = s[i];
    if (segments.length < 2 && char == '-') {
      if (!_validDateDigits(segments.length, digits)) return false;
      pushSegment();
      i++;
      continue;
    }
    if (char == ' ' || char == 'T') break;
    final code = char.codeUnitAt(0);
    if (code < 0x30 || code > 0x39) return false;
    current = current * 10 + (code - 0x30);
    digits++;
    i++;
  }
  if (!_validDateDigits(segments.length, digits)) return false;
  if (segments.length < 2 && i < s.length) return false;
  pushSegment();
  while (segments.length < 3) {
    segments.add(1);
  }
  return _validYmd(sign * segments[0], segments[1], segments[2]);
}

bool _validDateDigits(int segment, int digits) =>
    (segment == 0 && digits >= 4 && digits <= 7) ||
    (segment != 0 && digits > 0 && digits <= 2);

bool _validYmd(int year, int month, int day) {
  if (year.abs() > _maxDateYear) return false;
  if (month < 1 || month > 12) return false;
  if (day < 1) return false;
  final days = switch (month) {
    2 => _isLeapYear(year) ? 29 : 28,
    4 || 6 || 9 || 11 => 30,
    _ => 31,
  };
  return day <= days;
}

bool _isLeapYear(int year) {
  final y = year.abs();
  return y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
}

bool _validTime(String value) {
  var s = value.trim();
  var hasSuffix = false;
  var isAM = false;
  var isPM = false;
  if (s.length > 2) {
    final last = s[s.length - 1];
    if (last == 'M' || last == 'm') {
      final prev = s[s.length - 2];
      isAM = prev == 'A' || prev == 'a';
      isPM = prev == 'P' || prev == 'p';
      hasSuffix = isAM || isPM;
      if (hasSuffix) {
        s = s.substring(0, s.length - 2).trimRight();
      }
    }
  }
  final match = RegExp(
    r'^(\d{1,2}):(\d{1,2})(?::(\d{1,2})(?:\.(\d{1,9}))?)?$',
  ).firstMatch(s);
  if (match == null) return false;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  final second = int.parse(match.group(3) ?? '0');
  final fraction = match.group(4);
  if (minute > 59 || second > 59) return false;
  if (hasSuffix) {
    if (hour < 1 || hour > 12) return false;
  } else if (hour > 23) {
    return false;
  }
  if (fraction != null && fraction.length > 9) return false;
  return true;
}

bool _validTimestamp(
  String value, {
  required bool allowTimeOnly,
  required bool allowZone,
}) {
  final s = value.trim();
  if (s.isEmpty) return false;
  final dateTime = RegExp(
    r'^([+-]?\d{4,6})(?:-(\d{1,2})(?:-(\d{1,2}))?)?'
    r'(?:([ T])(\d{1,2}):(\d{1,2})(?::(\d{1,2})(?:\.(\d{1,9}))?)?'
    r'(?:\s*(Z|z|[A-Za-z0-9_+\-/:]+))?)?$',
  ).firstMatch(s);
  if (dateTime != null) {
    final year = int.parse(dateTime.group(1)!);
    final month = int.parse(dateTime.group(2) ?? '1');
    final day = int.parse(dateTime.group(3) ?? '1');
    if (!_validYmd(year, month, day)) return false;
    final hasTime = dateTime.group(4) != null;
    if (hasTime) {
      final hour = int.parse(dateTime.group(5)!);
      final minute = int.parse(dateTime.group(6)!);
      final second = int.parse(dateTime.group(7) ?? '0');
      final fraction = dateTime.group(8);
      if (hour > 23 || minute > 59 || second > 59) return false;
      if (fraction != null && fraction.length > 9) return false;
      final zone = dateTime.group(9);
      if (zone != null) {
        if (!allowZone) return false;
        if (!_plausibleZone(zone)) return false;
      }
    }
    return true;
  }
  if (!allowTimeOnly) return false;
  final timeOnly = RegExp(
    r'^(\d{1,2}):(\d{1,2})(?::(\d{1,2})(?:\.(\d{1,9}))?)?'
    r'(?:\s*(Z|z|[A-Za-z0-9_+\-/:]+))?$',
  ).firstMatch(s);
  if (timeOnly == null) return false;
  final hour = int.parse(timeOnly.group(1)!);
  final minute = int.parse(timeOnly.group(2)!);
  final second = int.parse(timeOnly.group(3) ?? '0');
  final fraction = timeOnly.group(4);
  final zone = timeOnly.group(5);
  if (hour > 23 || minute > 59 || second > 59) return false;
  if (fraction != null && fraction.length > 9) return false;
  if (zone != null) {
    if (!allowZone || !_plausibleZone(zone)) return false;
  }
  return true;
}

bool _plausibleZone(String zone) {
  if (zone.isEmpty) return false;
  if (zone == 'Z' || zone == 'z') return true;
  if (RegExp(r'^[+-]\d{1,2}(?::?\d{2})?(?::?\d{2})?$').hasMatch(zone)) {
    return true;
  }
  if (RegExp(r'^[A-Za-z_]+(?:/[A-Za-z_]+)+$').hasMatch(zone)) return true;
  return RegExp(r'^[A-Za-z]{2,5}$').hasMatch(zone);
}

bool _isSpecialDateValue(String value) {
  final s = value.trim().toLowerCase();
  return s == 'epoch' ||
      s == 'now' ||
      s == 'today' ||
      s == 'tomorrow' ||
      s == 'yesterday';
}

bool _isSpecialTimestampValue(String value) {
  final parts = value.trim().toLowerCase().split(RegExp(r'\s+'));
  if (parts.isEmpty) return false;
  final word = parts.first;
  if (parts.length == 1) {
    return word == 'epoch' ||
        word == 'now' ||
        word == 'today' ||
        word == 'tomorrow' ||
        word == 'yesterday';
  }
  // `today`, `tomorrow`, and `yesterday` accept a trailing zone that Spark
  // ignores for this data type.
  return parts.length == 2 &&
      (word == 'today' || word == 'tomorrow' || word == 'yesterday');
}

/// Decodes a SQL string literal token, including its quotes and escapes.
String sqlStringValue(String raw) {
  if (raw.length < 2) return raw;
  final quote = raw[0];
  final content = raw.substring(1, raw.length - 1);
  final out = StringBuffer();
  var i = 0;
  while (i < content.length) {
    final char = content[i];
    if (char == '\\' && i + 1 < content.length) {
      final next = content[i + 1];
      out.write(switch (next) {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        'b' => '\b',
        'f' => '\f',
        '\\' => '\\',
        "'" => "'",
        '"' => '"',
        _ => next,
      });
      i += 2;
      continue;
    }
    if (char == quote && i + 1 < content.length && content[i + 1] == quote) {
      out.write(quote);
      i += 2;
      continue;
    }
    out.write(char);
    i++;
  }
  return out.toString();
}
