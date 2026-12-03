import '../json.dart';

/// Expense claims (`/claims`): a staff member claims money spent for the school, an approver decides line by line, accounts pays it.
/// Money is integer minor units, dates are school-local `YYYY-MM-DD` (see `packages/shared/src/claims.ts`).

enum ClaimStatus {
  draft('Draft'),
  submitted('Waiting'),
  approved('Approved'),
  rejected('Rejected'),
  returned('Returned'),
  paid('Paid');

  const ClaimStatus(this.label);
  final String label;

  static ClaimStatus parse(Object? v) => ClaimStatus.values.firstWhere((e) => e.name == v, orElse: () => ClaimStatus.draft);
}

enum ClaimPayMode {
  bank('bank', 'Bank transfer'),
  cash('cash', 'Cash'),
  cheque('cheque', 'Cheque'),
  withSalary('with_salary', 'With salary');

  const ClaimPayMode(this.wire, this.label);
  final String wire;
  final String label;

  static ClaimPayMode? parse(Object? v) {
    for (final m in ClaimPayMode.values) {
      if (m.wire == v) return m;
    }
    return null;
  }
}

class ClaimCategory {
  const ClaimCategory({required this.id, required this.name, this.limitMinor, this.requiresReceipt = true, this.isActive = true, this.sortOrder = 0, this.usedCount = 0});
  final String id;
  final String name;

  /// Per-claim limit (the sum of a claim's lines in this category); null = no limit.
  final int? limitMinor;
  final bool requiresReceipt;
  final bool isActive;
  final int sortOrder;
  final int usedCount;

  factory ClaimCategory.fromJson(Json j) => ClaimCategory(
    id: jStrOr(j['id']),
    name: jStrOr(j['name']),
    limitMinor: jIntN(j['limitMinor']),
    requiresReceipt: jBool(j['requiresReceipt'], true),
    isActive: jBool(j['isActive'], true),
    sortOrder: jInt(j['sortOrder']),
    usedCount: jInt(j['usedCount']),
  );

  static List<ClaimCategory> list(Object? body) => jsonList(jsonMap(body)['data']).map(ClaimCategory.fromJson).toList(growable: false);
}

class ClaimsSettings {
  const ClaimsSettings({this.enforceLimits = false, this.maxClaimAgeDays = 90});
  final bool enforceLimits;
  final int maxClaimAgeDays;

  factory ClaimsSettings.fromJson(Json j) => ClaimsSettings(enforceLimits: jBool(j['enforceLimits']), maxClaimAgeDays: jInt(j['maxClaimAgeDays'], 90));
}

class ClaimAmount {
  const ClaimAmount({this.count = 0, this.amountMinor = 0});
  final int count;
  final int amountMinor;

  factory ClaimAmount.fromJson(Object? v) {
    final j = jsonMap(v);
    return ClaimAmount(count: jInt(j['count']), amountMinor: jInt(j['amountMinor']));
  }
}

/// `GET /claims/overview`: my totals, and (for approvers / accounts only) what is waiting for them.
class ClaimOverview {
  const ClaimOverview({this.drafts = const ClaimAmount(), this.open = const ClaimAmount(), this.approved = const ClaimAmount(), this.paid = const ClaimAmount(), this.waiting, this.ready, this.withSalary});

  /// My drafts.
  final ClaimAmount drafts;

  /// Mine, submitted or returned.
  final ClaimAmount open;

  /// Mine, approved and not paid yet.
  final ClaimAmount approved;

  /// Mine, paid this calendar year.
  final ClaimAmount paid;

  /// Approvers: claims waiting for a decision (not their own). Null for everyone else.
  final ClaimAmount? waiting;

  /// Accounts: approved claims to pay now. Null for everyone else.
  final ClaimAmount? ready;

  /// Accounts: approved claims already added to a salary month.
  final ClaimAmount? withSalary;

  bool get hasApproverBlock => waiting != null;
  bool get hasAccountsBlock => ready != null;

  factory ClaimOverview.fromJson(Json j) {
    final mine = jsonMap(j['mine']);
    final approver = j['approver'] is Map ? jsonMap(j['approver']) : null;
    final accounts = j['accounts'] is Map ? jsonMap(j['accounts']) : null;
    return ClaimOverview(
      drafts: ClaimAmount.fromJson(mine['drafts']),
      open: ClaimAmount.fromJson(mine['open']),
      approved: ClaimAmount.fromJson(mine['approved']),
      paid: ClaimAmount.fromJson(mine['paid']),
      waiting: approver == null ? null : ClaimAmount.fromJson(approver['waiting']),
      ready: accounts == null ? null : ClaimAmount.fromJson(accounts['ready']),
      withSalary: accounts == null ? null : ClaimAmount.fromJson(accounts['withSalary']),
    );
  }
}

/// One row of a claim list (`ClaimOut`).
class ClaimSummary {
  const ClaimSummary({
    required this.id,
    required this.claimNo,
    required this.title,
    required this.status,
    this.claimDate,
    this.totalMinor = 0,
    this.approvedMinor,
    this.lineCount = 0,
    this.warningCount = 0,
    this.claimantName = '',
    this.employeeId = '',
    this.department,
    this.submittedAt,
    this.decidedAt,
    this.salaryMonth,
    this.paidOn,
    this.payMode,
    this.mine = false,
    this.updatedAt,
  });

  final String id;
  final String claimNo;
  final String title;
  final ClaimStatus status;
  final DateTime? claimDate;
  final int totalMinor;

  /// What the approver allowed; null until decided.
  final int? approvedMinor;
  final int lineCount;

  /// Things the approver should look at (over a category limit, a possible duplicate).
  final int warningCount;
  final String claimantName;
  final String employeeId;
  final String? department;
  final DateTime? submittedAt;
  final DateTime? decidedAt;

  /// `YYYY-MM`: approved and added to that payroll month.
  final String? salaryMonth;
  final DateTime? paidOn;
  final ClaimPayMode? payMode;
  final bool mine;
  final DateTime? updatedAt;

  /// Approved and added to a salary month, not paid out yet.
  bool get onSalary => status == ClaimStatus.approved && salaryMonth != null;

  /// The amount that matters now: what was allowed once decided, else what was claimed.
  int get amountMinor => approvedMinor ?? totalMinor;

  /// Reduced by the approver.
  bool get reduced => approvedMinor != null && approvedMinor! < totalMinor;

  factory ClaimSummary.fromJson(Json j) => ClaimSummary(
    id: jStrOr(j['id']),
    claimNo: jStrOr(j['claimNo']),
    title: jStrOr(j['title']),
    status: ClaimStatus.parse(j['status']),
    claimDate: jDay(j['claimDate']),
    totalMinor: jInt(j['totalMinor']),
    approvedMinor: jIntN(j['approvedMinor']),
    lineCount: jInt(j['lineCount']),
    warningCount: jInt(j['warningCount']),
    claimantName: jStrOr(j['claimantName']),
    employeeId: jStrOr(j['employeeId']),
    department: jStr(j['department']),
    submittedAt: jDate(j['submittedAt']),
    decidedAt: jDate(j['decidedAt']),
    salaryMonth: jStr(j['salaryMonth']),
    paidOn: jDay(j['paidOn']),
    payMode: ClaimPayMode.parse(j['payMode']),
    mine: jBool(j['mine']),
    updatedAt: jDate(j['updatedAt']),
  );
}

class ClaimReceipt {
  const ClaimReceipt({required this.fileId, required this.name, this.mimeType = '', this.sizeBytes = 0});
  final String fileId;
  final String name;
  final String mimeType;
  final int sizeBytes;

  bool get isImage => mimeType.startsWith('image/');
  bool get isPdf => mimeType == 'application/pdf' || name.toLowerCase().endsWith('.pdf');

  factory ClaimReceipt.fromJson(Json j) => ClaimReceipt(fileId: jStrOr(j['fileId']), name: jStrOr(j['name'], 'Receipt'), mimeType: jStrOr(j['mimeType']), sizeBytes: jInt(j['sizeBytes']));
}

class ClaimLine {
  const ClaimLine({
    required this.id,
    required this.lineNo,
    required this.date,
    this.categoryId,
    required this.categoryName,
    required this.description,
    required this.amountMinor,
    this.approvedMinor,
    this.decisionNote,
    this.vendor,
    this.billNo,
    this.receipts = const [],
  });

  final String id;
  final int lineNo;
  final DateTime? date;
  final String? categoryId;
  final String categoryName;
  final String description;
  final int amountMinor;

  /// What the approver allows for this line (0 = the line was rejected); null until decided.
  final int? approvedMinor;
  final String? decisionNote;
  final String? vendor;
  final String? billNo;
  final List<ClaimReceipt> receipts;

  bool get reduced => approvedMinor != null && approvedMinor! < amountMinor;
  bool get rejected => approvedMinor == 0;

  factory ClaimLine.fromJson(Json j) => ClaimLine(
    id: jStrOr(j['id']),
    lineNo: jInt(j['lineNo']),
    date: jDay(j['date']),
    categoryId: jStr(j['categoryId']),
    categoryName: jStrOr(j['categoryName']),
    description: jStrOr(j['description']),
    amountMinor: jInt(j['amountMinor']),
    approvedMinor: jIntN(j['approvedMinor']),
    decisionNote: jStr(j['decisionNote']),
    vendor: jStr(j['vendor']),
    billNo: jStr(j['billNo']),
    receipts: jsonList(j['receipts']).map(ClaimReceipt.fromJson).toList(growable: false),
  );
}

class ClaimWarning {
  const ClaimWarning({required this.code, required this.message, this.lineIndex});

  /// `OVER_LIMIT` or `DUPLICATE`.
  final String code;
  final String message;

  /// 0-based line index; null = the whole claim.
  final int? lineIndex;

  factory ClaimWarning.fromJson(Json j) => ClaimWarning(code: jStrOr(j['code']), message: jStrOr(j['message']), lineIndex: jIntN(j['lineIndex']));
}

class ClaimEvent {
  const ClaimEvent({required this.id, this.at, required this.kind, this.actorName, this.note});
  final String id;
  final DateTime? at;

  /// created, edited, submitted, withdrawn, approved, rejected, returned, scheduled, unscheduled, paid.
  final String kind;
  final String? actorName;
  final String? note;

  factory ClaimEvent.fromJson(Json j) => ClaimEvent(id: jStrOr(j['id']), at: jDate(j['at']), kind: jStrOr(j['kind']), actorName: jStr(j['actorName']), note: jStr(j['note']));
}

/// What the caller may do with a claim right now: the screens show exactly these buttons.
class ClaimCan {
  const ClaimCan({this.edit = false, this.submit = false, this.withdraw = false, this.delete = false, this.approve = false, this.reject = false, this.returnClaim = false, this.pay = false, this.unschedule = false});
  final bool edit;
  final bool submit;
  final bool withdraw;
  final bool delete;
  final bool approve;
  final bool reject;
  final bool returnClaim;
  final bool pay;
  final bool unschedule;

  static const none = ClaimCan();

  bool get any => edit || submit || withdraw || delete || approve || reject || returnClaim || pay || unschedule;

  factory ClaimCan.fromJson(Object? v) {
    final j = jsonMap(v);
    return ClaimCan(
      edit: jBool(j['edit']),
      submit: jBool(j['submit']),
      withdraw: jBool(j['withdraw']),
      delete: jBool(j['delete']),
      approve: jBool(j['approve']),
      reject: jBool(j['reject']),
      returnClaim: jBool(j['return']),
      pay: jBool(j['pay']),
      unschedule: jBool(j['unschedule']),
    );
  }
}

/// `GET /claims/:id` (also the answer of every claim action): the row plus lines, receipts, warnings, decision, timeline and `can`.
class ClaimDetail extends ClaimSummary {
  const ClaimDetail({
    required super.id,
    required super.claimNo,
    required super.title,
    required super.status,
    super.claimDate,
    super.totalMinor,
    super.approvedMinor,
    super.lineCount,
    super.warningCount,
    super.claimantName,
    super.employeeId,
    super.department,
    super.submittedAt,
    super.decidedAt,
    super.salaryMonth,
    super.paidOn,
    super.payMode,
    super.mine,
    super.updatedAt,
    this.event,
    this.lines = const [],
    this.warnings = const [],
    this.decisionNote,
    this.decidedByName,
    this.paymentReference,
    this.timeline = const [],
    this.can = ClaimCan.none,
  });

  final String? event;
  final List<ClaimLine> lines;
  final List<ClaimWarning> warnings;

  /// The latest decision comment (reject / return reason, or the approver's note).
  final String? decisionNote;
  final String? decidedByName;
  final String? paymentReference;
  final List<ClaimEvent> timeline;
  final ClaimCan can;

  /// Warnings that belong to the line at [index] (0-based).
  List<ClaimWarning> warningsFor(int index) => warnings.where((w) => w.lineIndex == index).toList(growable: false);

  /// Warnings about the whole claim.
  List<ClaimWarning> get claimWarnings => warnings.where((w) => w.lineIndex == null).toList(growable: false);

  factory ClaimDetail.fromJson(Json j) {
    final s = ClaimSummary.fromJson(j);
    return ClaimDetail(
      id: s.id,
      claimNo: s.claimNo,
      title: s.title,
      status: s.status,
      claimDate: s.claimDate,
      totalMinor: s.totalMinor,
      approvedMinor: s.approvedMinor,
      lineCount: s.lineCount,
      warningCount: s.warningCount,
      claimantName: s.claimantName,
      employeeId: s.employeeId,
      department: s.department,
      submittedAt: s.submittedAt,
      decidedAt: s.decidedAt,
      salaryMonth: s.salaryMonth,
      paidOn: s.paidOn,
      payMode: s.payMode,
      mine: s.mine,
      updatedAt: s.updatedAt,
      event: jStr(j['event']),
      lines: jsonList(j['lines']).map(ClaimLine.fromJson).toList(growable: false),
      warnings: jsonList(j['warnings']).map(ClaimWarning.fromJson).toList(growable: false),
      decisionNote: jStr(j['decisionNote']),
      decidedByName: jStr(j['decidedByName']),
      paymentReference: jStr(j['paymentReference']),
      timeline: jsonList(j['timeline']).map(ClaimEvent.fromJson).toList(growable: false),
      can: ClaimCan.fromJson(j['can']),
    );
  }
}

/// One line as it is sent (`POST /claims`, `PATCH /claims/:id`).
class ClaimLineInput {
  const ClaimLineInput({required this.date, required this.categoryId, required this.description, required this.amountMinor, this.vendor, this.billNo, this.receiptFileIds = const []});
  final DateTime date;
  final String categoryId;
  final String description;
  final int amountMinor;
  final String? vendor;
  final String? billNo;
  final List<String> receiptFileIds;

  Json toJson() => {
    'date': isoDay(date),
    'categoryId': categoryId,
    'description': description.trim(),
    'amountMinor': amountMinor,
    if (vendor != null && vendor!.trim().isNotEmpty) 'vendor': vendor!.trim(),
    if (billNo != null && billNo!.trim().isNotEmpty) 'billNo': billNo!.trim(),
    'receiptFileIds': receiptFileIds,
  };
}

/// A whole claim as it is sent. [submit] saves and submits in one step.
class ClaimInput {
  const ClaimInput({required this.title, this.claimDate, this.event, required this.lines, this.submit = false});
  final String title;
  final DateTime? claimDate;
  final String? event;
  final List<ClaimLineInput> lines;
  final bool submit;

  Json toJson() => {
    'title': title.trim(),
    if (claimDate != null) 'claimDate': isoDay(claimDate!),
    // On an edit an emptied field must clear the stored text, so null is sent on purpose.
    'event': (event == null || event!.trim().isEmpty) ? null : event!.trim(),
    'lines': [for (final l in lines) l.toJson()],
    if (submit) 'submit': true,
  };
}

/// One line of an approval: the amount the approver allows and, when it is less than claimed, why.
class ClaimLineDecision {
  const ClaimLineDecision({required this.lineId, required this.approvedMinor, this.reason});
  final String lineId;
  final int approvedMinor;
  final String? reason;

  Json toJson() => {'lineId': lineId, 'approvedMinor': approvedMinor, if (reason != null && reason!.trim().isNotEmpty) 'reason': reason!.trim()};
}

/// How a claim is paid (`POST /claims/:id/pay`, `POST /claims/bulk-pay`).
class ClaimPayInput {
  const ClaimPayInput({required this.mode, this.paidOn, this.reference, this.month});
  final ClaimPayMode mode;

  /// The day the money was paid; ignored for `with_salary`.
  final DateTime? paidOn;
  final String? reference;

  /// `with_salary`: the payroll month (`YYYY-MM`); null = the first month whose payroll is not approved yet.
  final String? month;

  Json toJson() => {
    'mode': mode.wire,
    if (mode != ClaimPayMode.withSalary && paidOn != null) 'paidOn': isoDay(paidOn!),
    if (reference != null && reference!.trim().isNotEmpty) 'reference': reference!.trim(),
    if (mode == ClaimPayMode.withSalary && month != null) 'month': month,
  };
}

class ClaimSkipped {
  const ClaimSkipped({required this.id, this.claimNo, required this.code, required this.message});
  final String id;
  final String? claimNo;
  final String code;
  final String message;

  factory ClaimSkipped.fromJson(Json j) => ClaimSkipped(id: jStrOr(j['id']), claimNo: jStr(j['claimNo']), code: jStrOr(j['code']), message: jStrOr(j['message']));
}

/// `POST /claims/bulk-pay`: how many were paid, how many added to salary, and the ones that could not be done.
class ClaimBulkPayResult {
  const ClaimBulkPayResult({this.paid = 0, this.scheduled = 0, this.skipped = const []});
  final int paid;
  final int scheduled;
  final List<ClaimSkipped> skipped;

  int get done => paid + scheduled;

  factory ClaimBulkPayResult.fromJson(Json j) => ClaimBulkPayResult(paid: jInt(j['paid']), scheduled: jInt(j['scheduled']), skipped: jsonList(j['skipped']).map(ClaimSkipped.fromJson).toList(growable: false));
}
