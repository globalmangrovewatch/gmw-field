import 'package:flutter/foundation.dart';

/// Immutable year-month value (`1..12`) for GMW monthly period pickers and
/// dynamic STAC `extent.temporal.interval` bounds.
@immutable
class MonthYear implements Comparable<MonthYear> {
  const MonthYear(this.year, this.month)
    : assert(month >= 1 && month <= 12, 'month must be 1..12');

  static const List<String> _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  final int year;
  final int month;

  /// Monotonic month index for ordering and month-difference arithmetic.
  int get serial => year * 12 + (month - 1);

  /// Integer months elapsed from [earlier] to `this` (`>= 0` when `this >= earlier`).
  int monthsBetween(MonthYear earlier) => serial - earlier.serial;

  String format() => '${_monthNames[month - 1]} $year';

  /// Parses labels such as `'Jan 2020'` or `'Oct 2026'`.
  static MonthYear? tryParseLabel(String? label) {
    if (label == null) return null;
    final trimmed = label.trim();
    final match = RegExp(r'^([A-Za-z]{3})\s+(\d{4})$').firstMatch(trimmed);
    if (match == null) return null;
    final monthText = match.group(1)!.toLowerCase();
    final year = int.tryParse(match.group(2)!);
    if (year == null) return null;
    final monthIndex = _monthNames.indexWhere(
      (name) => name.toLowerCase() == monthText,
    );
    if (monthIndex < 0) return null;
    return MonthYear(year, monthIndex + 1);
  }

  /// Parses an ISO-8601 timestamp (e.g. `'2019-01-30T23:00:00Z'`) in UTC.
  static MonthYear? tryParseIso(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(iso.trim())?.toUtc();
    if (parsed == null) return null;
    return MonthYear(parsed.year, parsed.month);
  }

  /// Builds inclusive formatted month labels between [min] and [max].
  static List<String> buildRange(
    MonthYear min,
    MonthYear max, {
    bool descending = true,
  }) {
    if (min.compareTo(max) > 0) return const [];
    final labels = <String>[];
    var y = min.year;
    var m = min.month;
    while (y < max.year || (y == max.year && m <= max.month)) {
      labels.add(MonthYear(y, m).format());
      m += 1;
      if (m > 12) {
        m = 1;
        y += 1;
      }
    }
    return descending ? labels.reversed.toList() : labels;
  }

  @override
  int compareTo(MonthYear other) => serial.compareTo(other.serial);

  @override
  bool operator ==(Object other) =>
      other is MonthYear && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => format();
}
