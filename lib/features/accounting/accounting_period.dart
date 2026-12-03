import '../../data/json.dart';
import 'accounting_models.dart';

/// Which period a statement covers: this financial year up to today (what the server picks when nothing is asked), one financial year,
/// or two dates. The period travels as query parameters (`fiscalYearId`, or `from` and `to`) and, when a screen opens another one,
/// as `fy` (with `fyn`, the year's name, so the next screen can say it) or `from` / `to` in the route.
enum PeriodKind { thisYear, fiscalYear, custom }

class AccountingPeriod {
  const AccountingPeriod._(this.kind, {this.fiscalYearId, this.name, this.from, this.to});

  /// This financial year up to today.
  const AccountingPeriod.thisYear() : this._(PeriodKind.thisYear);

  factory AccountingPeriod.fiscalYear(FiscalYear fy) => AccountingPeriod._(PeriodKind.fiscalYear, fiscalYearId: fy.id, name: fy.name, from: fy.startDate, to: fy.endDate);

  /// Two dates, inclusive; the earlier one is the start whichever way round they were chosen.
  factory AccountingPeriod.custom(DateTime a, DateTime b) {
    final from = DateTime(a.year, a.month, a.day), to = DateTime(b.year, b.month, b.day);
    return from.isAfter(to) ? AccountingPeriod._(PeriodKind.custom, from: to, to: from) : AccountingPeriod._(PeriodKind.custom, from: from, to: to);
  }

  /// Reads the period a route carries (`?fy=<id>` or `?from=2026-04-01&to=2026-11-23`); anything else is this year.
  factory AccountingPeriod.fromRoute(Map<String, String> query) {
    final fy = query['fy'];
    if (fy != null && fy.isNotEmpty) return AccountingPeriod._(PeriodKind.fiscalYear, fiscalYearId: fy, name: query['fyn']);
    final from = jDay(query['from']), to = jDay(query['to']);
    if (from != null && to != null) return AccountingPeriod.custom(from, to);
    return const AccountingPeriod.thisYear();
  }

  final PeriodKind kind;
  final String? fiscalYearId;

  /// The financial year's name (`2026-27`) when it is known.
  final String? name;
  final DateTime? from;
  final DateTime? to;

  /// The query parameters of the API. Empty for this year: the server's own default.
  Map<String, dynamic> get query => switch (kind) {
    PeriodKind.thisYear => const <String, dynamic>{},
    PeriodKind.fiscalYear => {'fiscalYearId': fiscalYearId},
    PeriodKind.custom => {'from': isoDay(from!), 'to': isoDay(to!)},
  };

  /// What a route carries so the screen it opens shows the same period.
  Map<String, String> get routeQuery => switch (kind) {
    PeriodKind.thisYear => const <String, String>{},
    PeriodKind.fiscalYear => {'fy': fiscalYearId!, 'fyn': ?name},
    PeriodKind.custom => {'from': isoDay(from!), 'to': isoDay(to!)},
  };

  @override
  bool operator ==(Object other) => other is AccountingPeriod && other.kind == kind && other.fiscalYearId == fiscalYearId && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(kind, fiscalYearId, from, to);
}

/// What a statement is compared with.
enum CompareMode {
  none('No comparison'),
  previous('Previous period'),
  year('Same period last year');

  const CompareMode(this.label);
  final String label;

  /// The query value (omitted for [none], which is the server's default).
  String? get wire => this == none ? null : name;
}
