/// The backend returns `getDisplayValues()`, so every cell is a string.
/// These helpers turn cells into typed values without ever throwing.
library;

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

import 'clock.dart';

String cellStr(Object? v) => v == null ? '' : v.toString().trim();

String? cellStrOrNull(Object? v) {
  final s = cellStr(v);
  return s.isEmpty ? null : s;
}

/// "87.91", "1,234.50", "₹130", 87.91 → number. Anything else → null.
num? cellNum(Object? v) {
  if (v is num) return v;
  var s = cellStr(v);
  if (s.isEmpty) return null;
  s = s.replaceAll(RegExp(r'[₹,\s]'), '');
  if (s.startsWith('Rs.')) s = s.substring(3);
  final n = num.tryParse(s);
  if (n == null || n.isNaN || n.isInfinite) return null;
  return n;
}

double? cellDouble(Object? v) => cellNum(v)?.toDouble();

int? cellInt(Object? v) {
  final n = cellNum(v);
  if (n == null) return null;
  return n == n.roundToDouble() ? n.toInt() : null;
}

/// "TRUE"/"true"/true → true. Everything else → false.
bool cellBool(Object? v) {
  if (v is bool) return v;
  return cellStr(v).toLowerCase() == 'true';
}

const _months = <String, int>{
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};

/// `yyyy-MM-dd` passes through. `d/M/yyyy` and `30 November 2026` are normalised.
String? cellDate(Object? v) {
  final s = cellStr(v);
  if (s.isEmpty) return null;
  final iso = parseDate(s);
  if (iso != null) return formatDate(iso);
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s);
  if (m != null) {
    final d = parseDate('${m[3]}-${m[2]}-${m[1]}');
    if (d != null) return formatDate(d);
  }
  final named = RegExp(r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$').firstMatch(s);
  if (named != null) {
    final mo = _months[named[2]!.toLowerCase()];
    if (mo != null) {
      final d = parseDate('${named[3]}-$mo-${named[1]}');
      if (d != null) return formatDate(d);
    }
  }
  return null;
}

/// `H:mm`, `HH:mm`, `HH:mm:ss` → `HH:mm`. Anything else → null.
String? cellTime(Object? v) {
  final mins = minutesOf(cellStr(v));
  if (mins == null) return null;
  return mins == 24 * 60 ? '24:00' : hhmmOf(mins);
}

/// Normalizes a Firestore `Timestamp`, `DateTime`, or ISO string to UTC.
DateTime? cellTimestamp(Object? v) {
  if (v is Timestamp) return v.toDate().toUtc();
  if (v is DateTime) return v.toUtc();
  final s = cellStrOrNull(v);
  return s == null ? null : DateTime.tryParse(s)?.toUtc();
}

/// Reads an optional list of non-empty strings.
List<String> cellStringList(Object? v) {
  if (v is! Iterable) return const [];
  return [for (final item in v) ?cellStrOrNull(item)];
}

/// Reads an optional map with string keys.
Map<String, dynamic>? cellMap(Object? v) {
  if (v is! Map) return null;
  return {for (final e in v.entries) cellStr(e.key): e.value};
}
