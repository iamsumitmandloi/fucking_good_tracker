import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

import '../../core/clock.dart';

enum PeriodKind { week, month, year }

final _mon3Fmt = DateFormat('MMM');
final _monFullFmt = DateFormat('MMMM yyyy');

/// A calendar week (Mon–Sun), calendar month, or calendar year.
class Period extends Equatable {
  const Period(this.kind, this.start, this.end);

  final PeriodKind kind;

  /// Inclusive `yyyy-MM-dd`, IST.
  final String start;

  /// Inclusive `yyyy-MM-dd`, IST.
  final String end;

  static Period containing(PeriodKind kind, String date) {
    final d = parseDate(date)!;
    switch (kind) {
      case PeriodKind.week:
        final s = d.subtract(Duration(days: d.weekday - DateTime.monday));
        final e = s.add(const Duration(days: 6));
        return Period(kind, formatDate(s), formatDate(e));
      case PeriodKind.month:
        final s = DateTime.utc(d.year, d.month, 1);
        final e = DateTime.utc(d.year, d.month + 1, 0);
        return Period(kind, formatDate(s), formatDate(e));
      case PeriodKind.year:
        return Period(kind, '${d.year}-01-01', '${d.year}-12-31');
    }
  }

  Period shift(int by) {
    if (by == 0) return this;
    final s = parseDate(start)!;
    switch (kind) {
      case PeriodKind.week:
        return Period.containing(kind, addDays(start, by * 7));
      case PeriodKind.month:
        return Period.containing(
          kind,
          formatDate(DateTime.utc(s.year, s.month + by, 1)),
        );
      case PeriodKind.year:
        return Period.containing(
          kind,
          formatDate(DateTime.utc(s.year + by, 1, 1)),
        );
    }
  }

  List<String> get days {
    final n = daysBetween(start, end);
    return [for (var i = 0; i <= n; i++) addDays(start, i)];
  }

  /// Dates of this period inside `[firstDate, today]`.
  List<String> tracked(String firstDate, String today) {
    final s = start.compareTo(firstDate) > 0 ? start : firstDate;
    final e = end.compareTo(today) < 0 ? end : today;
    if (s.compareTo(e) > 0) return const [];
    final n = daysBetween(s, e);
    return [for (var i = 0; i <= n; i++) addDays(s, i)];
  }

  bool hasPrev(String firstDate) => shift(-1).end.compareTo(firstDate) >= 0;

  bool hasNext(String today) => shift(1).start.compareTo(today) <= 0;

  String get label {
    final s = parseDate(start)!;
    final e = parseDate(end)!;
    switch (kind) {
      case PeriodKind.week:
        if (s.year == e.year && s.month == e.month) {
          return '${s.day} – ${e.day} ${_mon3Fmt.format(e)}';
        }
        return '${s.day} ${_mon3Fmt.format(s)} – ${e.day} ${_mon3Fmt.format(e)}';
      case PeriodKind.month:
        return _monFullFmt.format(s);
      case PeriodKind.year:
        return '${s.year}';
    }
  }

  @override
  List<Object?> get props => [kind, start, end];
}
