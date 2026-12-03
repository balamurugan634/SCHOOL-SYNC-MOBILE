import '../../../core/util/format.dart' show fmtFull, plural;
import '../../../core/util/payroll_format.dart' show fmtDays, monthTitle;
import '../../../data/models/me.dart';
import '../../../data/models/payroll/payroll_run.dart';

/// What the signed-in person may do in payroll (`payroll:*` at school scope). The API enforces every call; this only decides what to show.
class PayrollAccess {
  const PayrollAccess({this.view = false, this.create = false, this.edit = false, this.approve = false, this.export = false});

  final bool view;

  /// Prepare a month, prepare it again, delete a draft.
  final bool create;

  /// Change loss of pay days and holds on draft payslips.
  final bool edit;

  /// Approve, reopen and mark as paid.
  final bool approve;

  /// Download the bank advice and the payslip PDFs of a run.
  final bool export;

  factory PayrollAccess.of(Me? me) => me == null
      ? const PayrollAccess()
      : PayrollAccess(view: me.can('payroll:view'), create: me.can('payroll:create'), edit: me.can('payroll:edit'), approve: me.can('payroll:approve'), export: me.can('payroll:export'));
}

/// The four steps of the month, in order.
const payrollSteps = ['Prepare', 'Review', 'Approve', 'Pay'];

/// The step the month is at: 0 not prepared yet, 1 a draft to review, 3 approved and waiting to be paid (Approve is done), 4 all paid.
int payrollStepIndex(RunStatus? status) => switch (status) {
  null => 0,
  RunStatus.draft => 1,
  RunStatus.approved => 3,
  RunStatus.paid => 4,
};

/// What the screen offers for a month, from the run's state, what the server says may be done to it (`can`) and what the person may do.
class RunActions {
  const RunActions({this.prepare = false, this.regenerate = false, this.approve = false, this.reopen = false, this.pay = false, this.delete = false, this.nextMonth = false, this.exportPayslips = false, this.exportBankAdvice = false, this.note});

  /// Create the draft of a month that has no run yet.
  final bool prepare;

  /// Prepare a draft again from the current salaries and attendance.
  final bool regenerate;
  final bool approve;
  final bool reopen;
  final bool pay;
  final bool delete;

  /// A paid month: carry on with the next one.
  final bool nextMonth;
  final bool exportPayslips;
  final bool exportBankAdvice;

  /// Why nothing can be started, in plain words, when that is not obvious (no salaries yet, a month that has not begun, view-only access).
  final String? note;

  /// The one action the month is waiting for, if there is one: it gets the big button.
  String? get primary => prepare
      ? 'prepare'
      : approve
      ? 'approve'
      : pay
      ? 'pay'
      : nextMonth
      ? 'next'
      : null;

  bool get any => prepare || regenerate || approve || reopen || pay || delete || nextMonth || exportPayslips || exportBankAdvice;
}

/// Which actions to offer.
///
/// * [overview] is the month's overview, [run] the run's detail (null while it loads or when the month has no run).
/// * No run: Prepare, when salaries are set, payroll is set up, the month has begun and the person may create payroll.
/// * Draft: Approve, Prepare again, Delete draft. Approved: Pay, Reopen. Paid: next month. The server's `can` flags decide whether a
///   draft has anything left to approve, whether an approved run can still be reopened (nothing paid yet) and so on.
/// * Downloads need `payroll:export`; the bank advice only exists once the run is approved.
RunActions runActions({required PayrollAccess access, required PayrollOverview? overview, required PayrollRunDetail? run, required bool futureMonth}) {
  if (overview == null) return const RunActions();
  final hasRun = overview.run != null;
  if (!hasRun) {
    if (!access.create) return const RunActions(note: 'You can look at payroll, but preparing it needs more access than your role has.');
    if (!overview.setupDone) return const RunActions(note: 'Payroll is not set up yet. Add the salary components and set each salary on the website first.');
    if (futureMonth) return const RunActions(note: 'Payroll can be prepared once the month has begun.');
    if (overview.staffCount == 0) return const RunActions(note: 'Nobody has a salary set yet. Set the salaries on the website, then come back to prepare the payroll.');
    return const RunActions(prepare: true);
  }
  if (run == null) return const RunActions();
  final can = run.can;
  return RunActions(
    regenerate: access.create && can.regenerate,
    approve: access.approve && can.approve,
    reopen: access.approve && can.reopen,
    pay: access.approve && can.pay,
    delete: access.create && can.delete,
    nextMonth: run.status == RunStatus.paid,
    exportPayslips: access.export && run.headcount > 0,
    exportBankAdvice: access.export && run.status != RunStatus.draft,
  );
}

/// Loss-of-pay days and holds can be changed while the run is a draft, on a draft or held payslip, by someone with `payroll:edit`.
bool canEditPayslip({required PayrollAccess access, required RunStatus runStatus, required SlipStatus status}) => access.edit && runStatus == RunStatus.draft && (status == SlipStatus.draft || status == SlipStatus.held);

/// The largest loss of pay a payslip can have: its working days.
double maxLossOfPay(double workingDays) => workingDays < 0 ? 0 : (workingDays * 2).floor() / 2;

/// [current] moved by [delta] days, in steps of half a day and kept between 0 and [max].
double stepLossOfPay(double current, double delta, double max) {
  final v = ((current + delta) * 2).round() / 2;
  final top = maxLossOfPay(max);
  return v < 0 ? 0 : (v > top ? top : v);
}

/// The first of the month for [now] and the [back] months before it, newest first (a month that has not begun cannot be prepared).
List<DateTime> payrollMonths(DateTime now, {int back = 24}) => [for (var i = 0; i <= back; i++) DateTime(now.year, now.month - i)];

bool isFutureMonth(DateTime month, DateTime now) => DateTime(month.year, month.month).isAfter(DateTime(now.year, now.month));

/// The status filters of the payslip list, in the order they are shown (null = all).
const payslipFilters = <SlipStatus?>[null, SlipStatus.draft, SlipStatus.approved, SlipStatus.paid, SlipStatus.held];

String payslipFilterLabel(SlipStatus? s) => s?.label ?? 'All';

/// Short words for the day counts under a payslip: `26 of 30 days paid`.
String paidDaysText(RunPayslip p) => '${fmtDays(p.paidDays)} of ${fmtDays(p.workingDays)} days paid';

/// The sentence under the stepper: what the month needs next.
String runLead({required DateTime month, required PayrollOverview overview, required PayrollRunDetail? run, required RunActions actions}) {
  final status = overview.run?.status;
  if (status == null) {
    if (actions.note != null) return actions.note!;
    final left = overview.missingSalary > 0 ? ' ${plural(overview.missingSalary, 'staff member')} without a salary will be left out.' : '';
    return 'Create a payslip for every staff member from their salary, this month\'s attendance and any adjustments.$left';
  }
  if (run == null) return 'Loading the payroll...';
  switch (status) {
    case RunStatus.draft:
      final held = run.cards.byStatus.held;
      final heldText = held > 0 ? ' $held on hold will stay on hold.' : '';
      return '${plural(run.headcount, 'payslip')} ready to review.$heldText Change loss of pay days below if needed, then approve.';
    case RunStatus.approved:
      final on = run.approvedAt == null ? '' : 'Approved on ${fmtFull(run.approvedAt!)}. ';
      return '${on}Mark it as paid once the salaries have been transferred or handed over.';
    case RunStatus.paid:
      final on = run.paidAt == null ? '' : ' on ${fmtFull(run.paidAt!)}';
      return 'All salaries for ${monthTitle(month)} were paid$on.';
  }
}

/// The label of the big button for [actions] (null when there is none).
String? primaryLabel({required RunActions actions, required DateTime month, required PayrollRunDetail? run}) => switch (actions.primary) {
  'prepare' => 'Prepare payroll for ${monthTitle(month).split(' ').first}',
  'approve' => 'Approve ${plural(run?.cards.byStatus.draft ?? 0, 'payslip')}',
  'pay' => 'Mark ${plural(run?.cards.byStatus.approved ?? 0, 'payslip')} as paid',
  'next' => 'Go to next month',
  _ => null,
};
