import 'package:intl/intl.dart';

/// Loss-of-pay and paid days come in steps of half a day: `1`, `1.5`.
String fmtDays(num n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

/// `fmtDays` with its unit: `1 day`, `1.5 days`.
String daysText(num n) => '${fmtDays(n)} ${n == 1 ? 'day' : 'days'}';

final _monthYear = DateFormat('MMMM y');
final _monthShortYear = DateFormat('MMM y');

/// "November 2026"
String monthTitle(DateTime month) => _monthYear.format(month);

/// "Nov 2026"
String monthShort(DateTime month) => _monthShortYear.format(month);

/// `2026-11`, the way a payroll month travels in the app (the API takes the first of the month).
String monthKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// `2026-11-01`, what the payroll endpoints take as a month.
String monthApi(DateTime d) => '${monthKey(d)}-01';

/// `2026-11` -> 1 Nov 2026 (null when it is not a month key).
DateTime? parseMonthKey(String key) {
  final m = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])').firstMatch(key);
  return m == null ? null : DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!));
}

/// The month [n] months from [month] (negative = earlier), as the first of that month.
DateTime addMonths(DateTime month, int n) => DateTime(month.year, month.month + n);

/// "Bank transfer", "Cash", "Cheque" for the API's `bank`, `cash`, `cheque`.
String payModeLabel(String? mode) => switch (mode) {
  'bank' => 'Bank transfer',
  'cash' => 'Cash',
  'cheque' => 'Cheque',
  null || '' => '-',
  final other => other[0].toUpperCase() + other.substring(1),
};
