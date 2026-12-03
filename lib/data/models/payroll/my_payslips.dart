import '../../json.dart';

/// One line of a payslip: an earning or a deduction.
class PayslipLine {
  const PayslipLine({required this.name, required this.kind, required this.amountMinor, this.source = 'structure', this.id, this.sortOrder = 0});
  final String name;

  /// `earning` | `deduction`
  final String kind;
  final int amountMinor;

  /// `structure` (from the salary structure, also the automatic "Rounding" line) | `adjustment` | `manual`
  final String source;

  /// Only the office's payslips carry an id.
  final String? id;
  final int sortOrder;

  bool get isEarning => kind != 'deduction';
  bool get isDeduction => kind == 'deduction';

  factory PayslipLine.fromJson(Json j) => PayslipLine(name: jStrOr(j['name']), kind: jStrOr(j['kind'], 'earning'), amountMinor: jInt(j['amountMinor']), source: jStrOr(j['source'], 'structure'), id: jStr(j['id']), sortOrder: jInt(j['sortOrder']));

  static List<PayslipLine> list(Object? v) => jsonList(v).map(PayslipLine.fromJson).toList(growable: false);
}

/// One of my own paid payslips in the list (`GET /payroll/me/payslips`). Money is minor units (paise).
class MyPayslip {
  const MyPayslip({
    required this.id,
    required this.month,
    this.grossMinor = 0,
    this.deductionsMinor = 0,
    this.netMinor = 0,
    this.lopDays = 0,
    this.workingDays = 0,
    this.paidDays = 0,
    this.payMode = 'bank',
    this.paidOn,
  });

  final String id;

  /// The first day of the month the payslip is for.
  final DateTime month;
  final int grossMinor;
  final int deductionsMinor;
  final int netMinor;

  /// Loss-of-pay days, in steps of half a day.
  final double lopDays;
  final double workingDays;
  final double paidDays;

  /// `bank` | `cash` | `cheque`
  final String payMode;
  final DateTime? paidOn;

  bool get hasLossOfPay => lopDays > 0;

  factory MyPayslip.fromJson(Json j) => MyPayslip(
    id: jStrOr(j['id']),
    month: jDay(j['month']) ?? DateTime.now(),
    grossMinor: jInt(j['grossMinor']),
    deductionsMinor: jInt(j['deductionsMinor']),
    netMinor: jInt(j['netMinor']),
    lopDays: jDouble(j['lopDays']),
    workingDays: jDouble(j['workingDays']),
    paidDays: jDouble(j['paidDays']),
    payMode: jStrOr(j['payMode'], 'bank'),
    paidOn: jDay(j['paidOn']),
  );
}

/// The totals of the paid payslips of one year.
class MyPayslipCards {
  const MyPayslipCards({this.count = 0, this.grossMinor = 0, this.deductionsMinor = 0, this.netMinor = 0, this.lopDays = 0});
  final int count;
  final int grossMinor;
  final int deductionsMinor;
  final int netMinor;
  final double lopDays;

  factory MyPayslipCards.fromJson(Object? v) {
    final j = jsonMap(v);
    return MyPayslipCards(count: jInt(j['count']), grossMinor: jInt(j['grossMinor']), deductionsMinor: jInt(j['deductionsMinor']), netMinor: jInt(j['netMinor']), lopDays: jDouble(j['lopDays']));
  }
}

/// A page of my payslips with the year they cover, the years to choose from and that year's totals.
class MyPayslipPage {
  const MyPayslipPage({required this.items, this.nextCursor, required this.year, this.years = const [], this.cards = const MyPayslipCards()});
  final List<MyPayslip> items;
  final String? nextCursor;

  /// The year the cards and the list cover (the school's current year unless one was asked for).
  final int year;

  /// Years that have at least one paid payslip, newest first.
  final List<int> years;
  final MyPayslipCards cards;

  factory MyPayslipPage.fromJson(Object? body) {
    final j = jsonMap(body);
    return MyPayslipPage(
      items: jsonList(j['data']).map(MyPayslip.fromJson).toList(growable: false),
      nextCursor: jStr(j['nextCursor']),
      year: jInt(j['year'], DateTime.now().year),
      years: [if (j['years'] is List) for (final y in j['years'] as List) jInt(y)],
      cards: MyPayslipCards.fromJson(j['cards']),
    );
  }
}

/// One of my payslips with its lines (`GET /payroll/me/payslips/:id`). The bank account is only its last four digits.
class MyPayslipDetail extends MyPayslip {
  const MyPayslipDetail({
    required super.id,
    required super.month,
    super.grossMinor,
    super.deductionsMinor,
    super.netMinor,
    super.lopDays,
    super.workingDays,
    super.paidDays,
    super.payMode,
    super.paidOn,
    this.employeeId = '',
    this.name = '',
    this.designation,
    this.department,
    this.monthWorkingDays = 0,
    this.lopAbsent = 0,
    this.lopUnpaidLeave = 0,
    this.lopExcessLeave = 0,
    this.lopSummary,
    this.bankName,
    this.bankLast4,
    this.reference,
    this.paidAt,
    this.lines = const [],
  });

  final String employeeId;
  final String name;
  final String? designation;
  final String? department;

  /// Working days of the whole month.
  final double monthWorkingDays;
  final double lopAbsent;
  final double lopUnpaidLeave;
  final double lopExcessLeave;

  /// The loss of pay in words ("2 absent, 1 unpaid leave"), or null.
  final String? lopSummary;
  final String? bankName;
  final String? bankLast4;
  final String? reference;
  final DateTime? paidAt;
  final List<PayslipLine> lines;

  List<PayslipLine> get earnings => [for (final l in lines) if (l.isEarning) l];
  List<PayslipLine> get deductions => [for (final l in lines) if (l.isDeduction) l];

  /// "HDFC Bank, account ending 4321"; null when no account is on record (cash or cheque).
  String? get bankText {
    final last4 = bankLast4;
    if (last4 == null || last4.isEmpty) return null;
    return [if (bankName != null && bankName!.isNotEmpty) bankName!, 'account ending $last4'].join(', ');
  }

  factory MyPayslipDetail.fromJson(Json j) {
    final base = MyPayslip.fromJson(j);
    return MyPayslipDetail(
      id: base.id,
      month: base.month,
      grossMinor: base.grossMinor,
      deductionsMinor: base.deductionsMinor,
      netMinor: base.netMinor,
      lopDays: base.lopDays,
      workingDays: base.workingDays,
      paidDays: base.paidDays,
      payMode: base.payMode,
      paidOn: base.paidOn,
      employeeId: jStrOr(j['employeeId']),
      name: jStrOr(j['name']),
      designation: jStr(j['designation']),
      department: jStr(j['department']),
      monthWorkingDays: jDouble(j['monthWorkingDays']),
      lopAbsent: jDouble(j['lopAbsent']),
      lopUnpaidLeave: jDouble(j['lopUnpaidLeave']),
      lopExcessLeave: jDouble(j['lopExcessLeave']),
      lopSummary: _text(j['lopSummary']),
      bankName: _text(j['bankName']),
      bankLast4: _text(j['bankLast4']),
      reference: _text(j['reference']),
      paidAt: jDate(j['paidAt']),
      lines: PayslipLine.list(j['lines']),
    );
  }
}

String? _text(Object? v) {
  final t = jStr(v)?.trim();
  return t == null || t.isEmpty ? null : t;
}
