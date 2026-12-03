import '../../../core/util/payroll_format.dart' show fmtDays;
import '../../json.dart';
import 'my_payslips.dart';

/// The state of a monthly run. A month with no run yet has no status (null where one is optional).
enum RunStatus {
  draft,
  approved,
  paid;

  static RunStatus parse(String? v) => RunStatus.values.firstWhere((e) => e.name == v, orElse: () => RunStatus.draft);
  String get label => switch (this) { draft => 'Draft', approved => 'Approved', paid => 'Paid' };
}

/// The state of one payslip: the run's states plus `held` (put on hold, not approved or paid).
enum SlipStatus {
  draft,
  approved,
  paid,
  held;

  static SlipStatus parse(String? v) => SlipStatus.values.firstWhere((e) => e.name == v, orElse: () => SlipStatus.draft);
  String get label => switch (this) { draft => 'Draft', approved => 'Approved', paid => 'Paid', held => 'On hold' };
}

/// A monthly run as listed (`GET /payroll/runs`).
class PayrollRun {
  const PayrollRun({
    required this.id,
    required this.month,
    required this.status,
    this.workingDays = 0,
    this.headcount = 0,
    this.grossMinor = 0,
    this.deductionsMinor = 0,
    this.netMinor = 0,
    this.createdByName,
    this.approvedByName,
    this.approvedAt,
    this.paidAt,
    this.createdAt,
  });

  final String id;

  /// The first day of the month.
  final DateTime month;
  final RunStatus status;

  /// The working days of the month (calendar days minus holidays, or 30 / 26 by the school's setting).
  final double workingDays;
  final int headcount;
  final int grossMinor;
  final int deductionsMinor;
  final int netMinor;
  final String? createdByName;
  final String? approvedByName;
  final DateTime? approvedAt;
  final DateTime? paidAt;
  final DateTime? createdAt;

  factory PayrollRun.fromJson(Json j) => PayrollRun(
    id: jStrOr(j['id']),
    month: jDay(j['month']) ?? DateTime.now(),
    status: RunStatus.parse(jStr(j['status'])),
    workingDays: jDouble(j['workingDays']),
    headcount: jInt(j['headcount']),
    grossMinor: jInt(j['grossMinor']),
    deductionsMinor: jInt(j['deductionsMinor']),
    netMinor: jInt(j['netMinor']),
    createdByName: jStr(j['createdByName']),
    approvedByName: jStr(j['approvedByName']),
    approvedAt: jDate(j['approvedAt']),
    paidAt: jDate(j['paidAt']),
    createdAt: jDate(j['createdAt']),
  );
}

/// Payslip counts of a run by status.
class RunStatusCounts {
  const RunStatusCounts({this.draft = 0, this.approved = 0, this.paid = 0, this.held = 0});
  final int draft;
  final int approved;
  final int paid;
  final int held;

  factory RunStatusCounts.fromJson(Object? v) {
    final j = jsonMap(v);
    return RunStatusCounts(draft: jInt(j['draft']), approved: jInt(j['approved']), paid: jInt(j['paid']), held: jInt(j['held']));
  }
}

class RunCards {
  const RunCards({this.headcount = 0, this.grossMinor = 0, this.deductionsMinor = 0, this.netMinor = 0, this.byStatus = const RunStatusCounts(), this.lopStaff = 0, this.lopDays = 0});
  final int headcount;
  final int grossMinor;
  final int deductionsMinor;
  final int netMinor;
  final RunStatusCounts byStatus;

  /// Staff with loss-of-pay days, and the total of those days.
  final int lopStaff;
  final double lopDays;

  factory RunCards.fromJson(Object? v) {
    final j = jsonMap(v);
    return RunCards(
      headcount: jInt(j['headcount']),
      grossMinor: jInt(j['grossMinor']),
      deductionsMinor: jInt(j['deductionsMinor']),
      netMinor: jInt(j['netMinor']),
      byStatus: RunStatusCounts.fromJson(j['byStatus']),
      lopStaff: jInt(j['lopStaff']),
      lopDays: jDouble(j['lopDays']),
    );
  }
}

/// Something worth a look before approving (`error` | `warning` | `info`).
class PayrollIssue {
  const PayrollIssue({required this.code, required this.severity, this.count = 0, required this.message, this.staffIds = const []});

  /// `missing_salary` | `not_in_run` | `left_no_date` | `missing_bank` | `unmarked_attendance` | `held` | `lop` | `no_working_days` (the API may add more).
  final String code;
  final String severity;
  final int count;
  final String message;
  final List<String> staffIds;

  factory PayrollIssue.fromJson(Json j) => PayrollIssue(
    code: jStrOr(j['code']),
    severity: jStrOr(j['severity'], 'info'),
    count: jInt(j['count']),
    message: jStrOr(j['message']),
    staffIds: [if (j['staffIds'] is List) for (final id in j['staffIds'] as List) '$id'],
  );
}

/// What the API says may be done to a run right now (the screen still checks the person's permission).
class RunCan {
  const RunCan({this.regenerate = false, this.approve = false, this.reopen = false, this.pay = false, this.delete = false});
  final bool regenerate;
  final bool approve;
  final bool reopen;
  final bool pay;
  final bool delete;

  factory RunCan.fromJson(Object? v) {
    final j = jsonMap(v);
    return RunCan(regenerate: jBool(j['regenerate']), approve: jBool(j['approve']), reopen: jBool(j['reopen']), pay: jBool(j['pay']), delete: jBool(j['delete']));
  }
}

/// A run with its summary cards, issues and what can be done next (`GET /payroll/runs/:id`).
class PayrollRunDetail extends PayrollRun {
  const PayrollRunDetail({
    required super.id,
    required super.month,
    required super.status,
    super.workingDays,
    super.headcount,
    super.grossMinor,
    super.deductionsMinor,
    super.netMinor,
    super.createdByName,
    super.approvedByName,
    super.approvedAt,
    super.paidAt,
    super.createdAt,
    this.cards = const RunCards(),
    this.issues = const [],
    this.can = const RunCan(),
  });

  final RunCards cards;
  final List<PayrollIssue> issues;
  final RunCan can;

  factory PayrollRunDetail.fromJson(Json j) {
    final r = PayrollRun.fromJson(j);
    return PayrollRunDetail(
      id: r.id,
      month: r.month,
      status: r.status,
      workingDays: r.workingDays,
      headcount: r.headcount,
      grossMinor: r.grossMinor,
      deductionsMinor: r.deductionsMinor,
      netMinor: r.netMinor,
      createdByName: r.createdByName,
      approvedByName: r.approvedByName,
      approvedAt: r.approvedAt,
      paidAt: r.paidAt,
      createdAt: r.createdAt,
      cards: RunCards.fromJson(j['cards']),
      issues: jsonList(j['issues']).map(PayrollIssue.fromJson).toList(growable: false),
      can: RunCan.fromJson(j['can']),
    );
  }
}

/// The month's run inside the overview.
class OverviewRun {
  const OverviewRun({required this.id, required this.status, this.headcount = 0, this.grossMinor = 0, this.deductionsMinor = 0, this.netMinor = 0, this.held = 0});
  final String id;
  final RunStatus status;
  final int headcount;
  final int grossMinor;
  final int deductionsMinor;
  final int netMinor;
  final int held;

  factory OverviewRun.fromJson(Json j) => OverviewRun(id: jStrOr(j['id']), status: RunStatus.parse(jStr(j['status'])), headcount: jInt(j['headcount']), grossMinor: jInt(j['grossMinor']), deductionsMinor: jInt(j['deductionsMinor']), netMinor: jInt(j['netMinor']), held: jInt(j['held']));
}

/// Home cards for a month (`GET /payroll/overview`): the run (if any), staff ready or missing a salary, the next action.
class PayrollOverview {
  const PayrollOverview({required this.month, this.setupDone = true, this.staffCount = 0, this.missingSalary = 0, this.run, this.lastPaidMonth, this.nextActionCode = 'prepare', this.nextActionLabel = '', this.departments = const []});

  final DateTime month;
  final bool setupDone;

  /// Staff who would be paid (current staff included in payroll).
  final int staffCount;
  final int missingSalary;
  final OverviewRun? run;
  final DateTime? lastPaidMonth;

  /// `setup` | `set_salaries` | `prepare` | `review` | `approve` | `pay` | `done`
  final String nextActionCode;
  final String nextActionLabel;
  final List<String> departments;

  factory PayrollOverview.fromJson(Json j) {
    final next = jsonMap(j['nextAction']);
    return PayrollOverview(
      month: jDay(j['month']) ?? DateTime.now(),
      setupDone: j['setupDone'] is bool ? j['setupDone'] as bool : true,
      staffCount: jInt(j['staffCount']),
      missingSalary: jInt(j['missingSalary']),
      run: j['run'] is Map ? OverviewRun.fromJson(jsonMap(j['run'])) : null,
      lastPaidMonth: jDay(j['lastPaidMonth']),
      nextActionCode: jStrOr(next['code'], 'prepare'),
      nextActionLabel: jStrOr(next['label']),
      departments: [if (j['departments'] is List) for (final d in j['departments'] as List) '$d'],
    );
  }
}

/// One staff member's payslip in a run (`GET /payroll/runs/:id/payslips`).
class RunPayslip {
  const RunPayslip({
    required this.id,
    required this.runId,
    required this.month,
    this.staffId = '',
    this.employeeId = '',
    this.name = '',
    this.designation,
    this.department,
    this.workingDays = 0,
    this.lopDays = 0,
    this.lopAbsent = 0,
    this.lopUnpaidLeave = 0,
    this.lopExcessLeave = 0,
    this.paidDays = 0,
    this.unmarkedDays = 0,
    this.grossMinor = 0,
    this.deductionsMinor = 0,
    this.netMinor = 0,
    this.status = SlipStatus.draft,
    this.heldReason,
    this.payMode = 'bank',
    this.bankLast4,
    this.paidOn,
    this.reference,
  });

  final String id;
  final String runId;
  final DateTime month;
  final String staffId;
  final String employeeId;
  final String name;
  final String? designation;
  final String? department;

  /// Working days this person was in service (the whole month, or from the joining date / until the last day).
  final double workingDays;

  /// Loss-of-pay days in total, and the breakdown (absent / unpaid leave / leave beyond the allowance).
  final double lopDays;
  final double lopAbsent;
  final double lopUnpaidLeave;
  final double lopExcessLeave;
  final double paidDays;

  /// Attendance days not marked yet (counted as present).
  final double unmarkedDays;
  final int grossMinor;
  final int deductionsMinor;
  final int netMinor;
  final SlipStatus status;
  final String? heldReason;
  final String payMode;
  final String? bankLast4;
  final DateTime? paidOn;
  final String? reference;

  bool get held => status == SlipStatus.held;

  /// The same payslip with a new loss-of-pay total (paid days follow). The money is unchanged until the server answers with the recomputed payslip.
  RunPayslip withLopDays(double days) => RunPayslip(
    id: id,
    runId: runId,
    month: month,
    staffId: staffId,
    employeeId: employeeId,
    name: name,
    designation: designation,
    department: department,
    workingDays: workingDays,
    lopDays: days,
    lopAbsent: lopAbsent,
    lopUnpaidLeave: lopUnpaidLeave,
    lopExcessLeave: lopExcessLeave,
    paidDays: (workingDays - days).clamp(0, workingDays).toDouble(),
    unmarkedDays: unmarkedDays,
    grossMinor: grossMinor,
    deductionsMinor: deductionsMinor,
    netMinor: netMinor,
    status: status,
    heldReason: heldReason,
    payMode: payMode,
    bankLast4: bankLast4,
    paidOn: paidOn,
    reference: reference,
  );

  /// "2 absent, 1 unpaid leave, 1.5 leave beyond the allowance": the loss-of-pay days in words; null when there are none.
  String? get lopSummary => lossOfPayInWords(lopDays: lopDays, absent: lopAbsent, unpaidLeave: lopUnpaidLeave, excessLeave: lopExcessLeave);

  factory RunPayslip.fromJson(Json j) => RunPayslip(
    id: jStrOr(j['id']),
    runId: jStrOr(j['runId']),
    month: jDay(j['month']) ?? DateTime.now(),
    staffId: jStrOr(j['staffId']),
    employeeId: jStrOr(j['employeeId']),
    name: jStrOr(j['name']),
    designation: jStr(j['designation']),
    department: jStr(j['department']),
    workingDays: jDouble(j['workingDays']),
    lopDays: jDouble(j['lopDays']),
    lopAbsent: jDouble(j['lopAbsent']),
    lopUnpaidLeave: jDouble(j['lopUnpaidLeave']),
    lopExcessLeave: jDouble(j['lopExcessLeave']),
    paidDays: jDouble(j['paidDays']),
    unmarkedDays: jDouble(j['unmarkedDays']),
    grossMinor: jInt(j['grossMinor']),
    deductionsMinor: jInt(j['deductionsMinor']),
    netMinor: jInt(j['netMinor']),
    status: SlipStatus.parse(jStr(j['status'])),
    heldReason: jStr(j['heldReason']),
    payMode: jStrOr(j['payMode'], 'bank'),
    bankLast4: jStr(j['bankLast4']),
    paidOn: jDay(j['paidOn']),
    reference: jStr(j['reference']),
  );
}

/// A payslip with its lines (`GET` and `PATCH /payroll/payslips/:id`).
class PayslipDetail extends RunPayslip {
  const PayslipDetail({
    required super.id,
    required super.runId,
    required super.month,
    super.staffId,
    super.employeeId,
    super.name,
    super.designation,
    super.department,
    super.workingDays,
    super.lopDays,
    super.lopAbsent,
    super.lopUnpaidLeave,
    super.lopExcessLeave,
    super.paidDays,
    super.unmarkedDays,
    super.grossMinor,
    super.deductionsMinor,
    super.netMinor,
    super.status,
    super.heldReason,
    super.payMode,
    super.bankLast4,
    super.paidOn,
    super.reference,
    this.runStatus = RunStatus.draft,
    this.monthWorkingDays = 0,
    this.basicMinor = 0,
    this.bankName,
    this.notes,
    this.paidAt,
    this.lines = const [],
    this.editable = false,
  });

  final RunStatus runStatus;

  /// Working days of the whole month (the denominator of the proration).
  final double monthWorkingDays;
  final int basicMinor;
  final String? bankName;
  final String? notes;
  final DateTime? paidAt;
  final List<PayslipLine> lines;

  /// Draft payslips of a draft run can be edited.
  final bool editable;

  List<PayslipLine> get earnings => [for (final l in lines) if (l.isEarning) l];
  List<PayslipLine> get deductions => [for (final l in lines) if (l.isDeduction) l];

  factory PayslipDetail.fromJson(Json j) {
    final p = RunPayslip.fromJson(j);
    return PayslipDetail(
      id: p.id,
      runId: p.runId,
      month: p.month,
      staffId: p.staffId,
      employeeId: p.employeeId,
      name: p.name,
      designation: p.designation,
      department: p.department,
      workingDays: p.workingDays,
      lopDays: p.lopDays,
      lopAbsent: p.lopAbsent,
      lopUnpaidLeave: p.lopUnpaidLeave,
      lopExcessLeave: p.lopExcessLeave,
      paidDays: p.paidDays,
      unmarkedDays: p.unmarkedDays,
      grossMinor: p.grossMinor,
      deductionsMinor: p.deductionsMinor,
      netMinor: p.netMinor,
      status: p.status,
      heldReason: p.heldReason,
      payMode: p.payMode,
      bankLast4: p.bankLast4,
      paidOn: p.paidOn,
      reference: p.reference,
      runStatus: RunStatus.parse(jStr(j['runStatus'])),
      monthWorkingDays: jDouble(j['monthWorkingDays']),
      basicMinor: jInt(j['basicMinor']),
      bankName: jStr(j['bankName']),
      notes: jStr(j['notes']),
      paidAt: jDate(j['paidAt']),
      lines: PayslipLine.list(j['lines']),
      editable: jBool(j['editable']),
    );
  }

  /// This payslip as a list row (what the run's list shows), for putting an edited payslip back into the list.
  RunPayslip get asListItem => RunPayslip(
    id: id,
    runId: runId,
    month: month,
    staffId: staffId,
    employeeId: employeeId,
    name: name,
    designation: designation,
    department: department,
    workingDays: workingDays,
    lopDays: lopDays,
    lopAbsent: lopAbsent,
    lopUnpaidLeave: lopUnpaidLeave,
    lopExcessLeave: lopExcessLeave,
    paidDays: paidDays,
    unmarkedDays: unmarkedDays,
    grossMinor: grossMinor,
    deductionsMinor: deductionsMinor,
    netMinor: netMinor,
    status: status,
    heldReason: heldReason,
    payMode: payMode,
    bankLast4: bankLast4,
    paidOn: paidOn,
    reference: reference,
  );
}

/// The answer to "mark paid" (`POST /payroll/runs/:id/pay`).
class PayResult {
  const PayResult({this.paid = 0, required this.runStatus, this.notified = 0});
  final int paid;
  final RunStatus runStatus;
  final int notified;

  factory PayResult.fromJson(Json j) => PayResult(paid: jInt(j['paid']), runStatus: RunStatus.parse(jStr(j['runStatus'])), notified: jInt(j['notified']));
}

/// The loss-of-pay days in words, as the website writes them: `2 absent, 1 unpaid leave, 1.5 leave beyond the allowance`
/// (`+1 set by hand` when somebody changed the total). Null when there are none.
String? lossOfPayInWords({required double lopDays, double absent = 0, double unpaidLeave = 0, double excessLeave = 0}) {
  if (lopDays <= 0) return null;
  final parts = <String>[
    if (absent > 0) '${fmtDays(absent)} absent',
    if (unpaidLeave > 0) '${fmtDays(unpaidLeave)} unpaid leave',
    if (excessLeave > 0) '${fmtDays(excessLeave)} leave beyond the allowance',
  ];
  if (parts.isEmpty) return '${fmtDays(lopDays)} ${lopDays == 1 ? 'day' : 'days'}';
  final explained = ((absent + unpaidLeave + excessLeave) * 2).round() / 2;
  final diff = ((lopDays - explained) * 2).round() / 2;
  if (diff != 0) parts.add('${diff > 0 ? '+' : '-'}${fmtDays(diff.abs())} set by hand');
  return parts.join(', ');
}
