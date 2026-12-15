/// Tolerant JSON boundary parsing: the Fanqie APIs mix strings, numbers
/// and booleans for the same field (score "9.4" vs 9.4, word_number as
/// string or int), so every model field goes through these.
library;

/// A string field: strings trimmed, numbers/booleans stringified, else ''.
String flexStr(Object? value) => switch (value) {
  final String s => s.trim(),
  final num n => _numToStr(n),
  final bool b => '$b',
  _ => '',
};

String _numToStr(num n) {
  if (n is int) return '$n';
  final d = n.toDouble();
  return d == d.truncateToDouble() && d.abs() < 1e15 ? '${d.toInt()}' : '$d';
}

/// An int field: numbers truncated, numeric strings parsed, else 0.
int flexInt(Object? value) => switch (value) {
  final int n => n,
  final num n => n.toInt(),
  final String s => int.tryParse(s.trim()) ?? double.tryParse(s.trim())?.toInt() ?? 0,
  final bool b => b ? 1 : 0,
  _ => 0,
};

/// A double field: numbers as-is, numeric strings parsed, else 0.
double flexDouble(Object? value) => switch (value) {
  final num n => n.toDouble(),
  final String s => double.tryParse(s.trim()) ?? 0,
  _ => 0,
};

/// A bool field: true, 1, "true"/"1" (any case) are true, else false.
bool flexBool(Object? value) => switch (value) {
  final bool b => b,
  final num n => n != 0,
  final String s => const {'true', '1'}.contains(s.trim().toLowerCase()),
  _ => false,
};

/// A list field, or empty when absent or not a list.
List<Object?> flexList(Object? value) => value is List<Object?> ? value : const [];

/// A map field, or null when absent or not a map.
Map<String, Object?>? flexMap(Object? value) => value is Map<String, Object?> ? value : null;

/// The first non-empty trimmed string among [values].
String firstNonEmpty(Iterable<String> values) {
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return '';
}

/// [values] trimmed with empties dropped; accepts mixed JSON values.
List<String> cleanStrings(Object? values) => [
  for (final value in flexList(values))
    if (flexStr(value).isNotEmpty) flexStr(value),
];

final _htmlTagRe = RegExp('<[^>]+>');
final _htmlEntityRe = RegExp('&(#x?[0-9a-fA-F]+|[a-zA-Z]+);');

/// Unescapes the common HTML entities (named, decimal, hex).
String unescapeHtml(String value) {
  if (!value.contains('&')) return value;
  return value.replaceAllMapped(_htmlEntityRe, (match) {
    final body = match.group(1)!;
    if (body.startsWith('#x') || body.startsWith('#X')) {
      final code = int.tryParse(body.substring(2), radix: 16);
      return code == null ? match.group(0)! : String.fromCharCode(code);
    }
    if (body.startsWith('#')) {
      final code = int.tryParse(body.substring(1));
      return code == null ? match.group(0)! : String.fromCharCode(code);
    }
    return switch (body) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' => ' ',
      'hellip' => '…',
      'mdash' => '—',
      'ldquo' => '“',
      'rdquo' => '”',
      'lsquo' => '‘',
      'rsquo' => '’',
      _ => match.group(0)!,
    };
  });
}

/// Strips HTML tags and unescapes entities in titles/abstracts. Search
/// results wrap matched keywords in `<em>` tags.
String stripHtml(String value) {
  if (value.isEmpty) return '';
  return unescapeHtml(value.replaceAll(_htmlTagRe, '')).trim();
}
