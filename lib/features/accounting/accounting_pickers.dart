import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart' show appNow, fmtFull, sameDay;
import '../workspace/workspace.dart';
import 'accounting_logic.dart';
import 'accounting_models.dart';
import 'accounting_period.dart';
import 'accounting_providers.dart';

/// Asks for a first and a last day, one after the other. Returns null when either step is cancelled.
Future<AccountingPeriod?> _pickDates(BuildContext context, {required DateTime today, AccountingPeriod? from}) async {
  final first = DateTime(2000);
  final last = DateTime(today.year + 1, 12, 31);
  final yearStart = DateTime(today.month >= 4 ? today.year : today.year - 1, 4, 1);
  final start = await pickDay(context, initial: from?.from ?? yearStart, firstDate: first, lastDate: last, help: 'First day');
  if (start == null || !context.mounted) return null;
  final end = await pickDay(context, initial: today.isBefore(start) ? start : today, firstDate: start, lastDate: last, help: 'Last day');
  if (end == null) return null;
  return AccountingPeriod.custom(start, end);
}

// ── period (trial balance, profit and loss, ledger, cash book) ────────────────────────────────

/// Pick the period of a statement: this financial year so far, any financial year, or two dates. Returns null when cancelled.
Future<AccountingPeriod?> showPeriodSheet(BuildContext context, {required AccountingPeriod selected}) => showAppSheet<AccountingPeriod>(context, builder: (_) => _PeriodSheet(selected: selected));

class _PeriodSheet extends ConsumerWidget {
  const _PeriodSheet({required this.selected});
  final AccountingPeriod selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final years = newestFirst(ref.watch(fiscalYearsProvider).value ?? const <FiscalYear>[]);
    final today = appNow();
    const thisYear = AccountingPeriod.thisYear();
    Widget tick(bool on) => on
        ? const Padding(
            padding: EdgeInsets.only(left: Gaps.sm),
            child: Icon(Icons.check_rounded),
          )
        : const SizedBox.shrink();
    return SheetFrame(
      title: 'Choose a period',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            children: [
              ListRow(
                title: 'This financial year so far',
                subtitle: 'From the start of the year to today',
                leading: Icons.today_outlined,
                dense: true,
                chevron: false,
                trailing: tick(selected == thisYear),
                onTap: () => Navigator.pop(context, thisYear),
              ),
              for (final fy in years)
                ListRow(
                  title: fiscalYearLabel(fy.name),
                  subtitle: rangeText(fy.startDate, fy.endDate),
                  leading: Icons.calendar_month_outlined,
                  dense: true,
                  chevron: false,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (fy.closed) const StatusChip('Closed', icon: Icons.lock_outline_rounded),
                      tick(selected.fiscalYearId == fy.id),
                    ],
                  ),
                  onTap: () => Navigator.pop(context, AccountingPeriod.fiscalYear(fy)),
                ),
              ListRow(
                title: 'Choose dates',
                subtitle: selected.kind == PeriodKind.custom ? rangeText(selected.from!, selected.to!) : 'Any first and last day',
                leading: Icons.date_range_outlined,
                dense: true,
                chevron: false,
                trailing: tick(selected.kind == PeriodKind.custom),
                onTap: () async {
                  final p = await _pickDates(context, today: today, from: selected);
                  if (p != null && context.mounted) Navigator.pop(context, p);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── as on (balance sheet) ─────────────────────────────────────────────────────────────────────

/// What the balance sheet sheet answers with. A null [asOn] is "today".
typedef AsOnChoice = ({DateTime? asOn});

/// Pick the date of a balance sheet: today, the end of a financial year, or any date. Returns null when cancelled.
Future<AsOnChoice?> showAsOnSheet(BuildContext context, {required DateTime? selected}) => showAppSheet<AsOnChoice>(context, builder: (_) => _AsOnSheet(selected: selected));

class _AsOnSheet extends ConsumerWidget {
  const _AsOnSheet({required this.selected});
  final DateTime? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final years = newestFirst(ref.watch(fiscalYearsProvider).value ?? const <FiscalYear>[]);
    final today = appNow();
    bool isSelected(DateTime? d) => selected == null ? d == null : (d != null && sameDay(selected!, d));
    Widget tick(bool on) => on
        ? const Padding(
            padding: EdgeInsets.only(left: Gaps.sm),
            child: Icon(Icons.check_rounded),
          )
        : const SizedBox.shrink();
    return SheetFrame(
      title: 'Balance sheet as on',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            children: [
              ListRow(
                title: 'Today',
                subtitle: fmtFull(today),
                leading: Icons.today_outlined,
                dense: true,
                chevron: false,
                trailing: tick(isSelected(null)),
                onTap: () => Navigator.pop<AsOnChoice>(context, (asOn: null)),
              ),
              for (final fy in years)
                if (!fy.startDate.isAfter(today))
                  ListRow(
                    title: fy.endDate.isAfter(today) ? '${fiscalYearLabel(fy.name)} so far' : 'End of ${fiscalYearLabel(fy.name)}',
                    subtitle: fmtFull(balanceSheetDateFor(fy, today)),
                    leading: Icons.calendar_month_outlined,
                    dense: true,
                    chevron: false,
                    trailing: tick(selected != null && sameDay(selected!, balanceSheetDateFor(fy, today))),
                    onTap: () => Navigator.pop<AsOnChoice>(context, (asOn: balanceSheetDateFor(fy, today))),
                  ),
              ListRow(
                title: 'Choose a date',
                subtitle: 'Any day',
                leading: Icons.event_outlined,
                dense: true,
                chevron: false,
                onTap: () async {
                  final d = await pickDay(context, initial: selected ?? today, firstDate: DateTime(2000), lastDate: DateTime(today.year + 1, 12, 31), help: 'Balance sheet as on');
                  if (d != null && context.mounted) Navigator.pop<AsOnChoice>(context, (asOn: DateTime(d.year, d.month, d.day)));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
