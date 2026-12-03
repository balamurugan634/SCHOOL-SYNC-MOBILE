import '../../json.dart';
import '../leave.dart' show LeaveType;

/// A student leave request as a decision-maker sees it (`GET /leave`).
class StudentLeaveItem {
  const StudentLeaveItem({
    required this.id,
    required this.studentId,
    required this.studentName,
    this.admissionNo = '',
    this.sectionName,
    required this.leaveType,
    required this.fromDate,
    required this.toDate,
    this.days = 1,
    required this.reason,
    this.attachmentFileId,
    required this.status,
    this.requestedByName,
    this.decidedByName,
    this.decidedAt,
    this.decisionNote,
    this.createdAt,
    this.canDecide = false,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String admissionNo;
  final String? sectionName;
  final LeaveType leaveType;
  final DateTime fromDate;
  final DateTime toDate;
  final int days;
  final String reason;
  final String? attachmentFileId;

  /// pending | approved | rejected | cancelled
  final String status;
  final String? requestedByName;
  final String? decidedByName;
  final DateTime? decidedAt;
  final String? decisionNote;
  final DateTime? createdAt;
  final bool canDecide;

  bool get pending => status == 'pending';

  factory StudentLeaveItem.fromJson(Json j) {
    final from = jDay(j['fromDate']) ?? DateTime.now();
    return StudentLeaveItem(
      id: jStrOr(j['id']),
      studentId: jStrOr(j['studentId']),
      studentName: jStrOr(j['studentName']),
      admissionNo: jStrOr(j['admissionNo']),
      sectionName: jStr(j['sectionName']),
      leaveType: LeaveType.parse(jStr(j['leaveType'])),
      fromDate: from,
      toDate: jDay(j['toDate']) ?? from,
      days: jInt(j['days'], 1),
      reason: jStrOr(j['reason']),
      attachmentFileId: jStr(j['attachmentFileId']),
      status: jStrOr(j['status'], 'pending'),
      requestedByName: jStr(j['requestedByName']),
      decidedByName: jStr(j['decidedByName']),
      decidedAt: jDate(j['decidedAt']),
      decisionNote: jStr(j['decisionNote']),
      createdAt: jDate(j['createdAt']),
      canDecide: jBool(j['canDecide']),
    );
  }
}

/// A staff leave request (`GET /staff-leave`).
class StaffLeaveItem {
  const StaffLeaveItem({
    required this.id,
    required this.staffId,
    required this.staffName,
    this.employeeId = '',
    this.designation,
    required this.leaveType,
    required this.fromDate,
    required this.toDate,
    this.days = 1,
    this.unpaidDays = 0,
    this.lossOfPayNote,
    required this.reason,
    required this.status,
    this.decidedByName,
    this.decidedAt,
    this.decisionNote,
    this.createdAt,
    this.canDecide = false,
    this.canCancel = false,
  });

  final String id;
  final String staffId;
  final String staffName;
  final String employeeId;
  final String? designation;
  final LeaveType leaveType;
  final DateTime fromDate;
  final DateTime toDate;
  final int days;

  /// How many of [days] are (or, while pending, would be) loss of pay. 0 for rejected and cancelled requests.
  final int unpaidDays;

  /// Plain words for the warning ("2 of these 5 days will be loss of pay ..."); null when every day is paid.
  final String? lossOfPayNote;
  final String reason;
  final String status;
  final String? decidedByName;
  final DateTime? decidedAt;
  final String? decisionNote;
  final DateTime? createdAt;
  final bool canDecide;
  final bool canCancel;

  bool get pending => status == 'pending';

  factory StaffLeaveItem.fromJson(Json j) {
    final from = jDay(j['fromDate']) ?? DateTime.now();
    return StaffLeaveItem(
      id: jStrOr(j['id']),
      staffId: jStrOr(j['staffId']),
      staffName: jStrOr(j['staffName']),
      employeeId: jStrOr(j['employeeId']),
      designation: jStr(j['designation']),
      leaveType: LeaveType.parse(jStr(j['leaveType'])),
      fromDate: from,
      toDate: jDay(j['toDate']) ?? from,
      days: jInt(j['days'], 1),
      unpaidDays: jInt(j['unpaidDays']),
      lossOfPayNote: _note(j['lossOfPayNote']),
      reason: jStrOr(j['reason']),
      status: jStrOr(j['status'], 'pending'),
      decidedByName: jStr(j['decidedByName']),
      decidedAt: jDate(j['decidedAt']),
      decisionNote: jStr(j['decisionNote']),
      createdAt: jDate(j['createdAt']),
      canDecide: jBool(j['canDecide']),
      canCancel: jBool(j['canCancel']),
    );
  }
}

/// A note that is empty or only blanks is no note.
String? _note(Object? v) {
  final t = jStr(v)?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// One leave type in the yearly balance (`GET /staff-leave/balance` -> `byType`).
class LeaveBalanceLine {
  const LeaveBalanceLine({required this.leaveType, this.approvedDays = 0, this.pendingDays = 0, this.allowanceDays, this.remainingDays, this.unpaidDays = 0, this.pendingUnpaidDays = 0});
  final LeaveType leaveType;
  final int approvedDays;
  final int pendingDays;

  /// Paid days a year; null = no allowance check for this type (and for unpaid leave).
  final int? allowanceDays;

  /// Allowance minus approved days, never below 0; null when there is no allowance.
  final int? remainingDays;

  /// Approved days of this type that are loss of pay (all of unpaid leave, or the days beyond the allowance).
  final int unpaidDays;

  /// Pending days that would become loss of pay if approved now.
  final int pendingUnpaidDays;

  bool get hasAllowance => allowanceDays != null;

  factory LeaveBalanceLine.fromJson(Json j) => LeaveBalanceLine(
    leaveType: LeaveType.parse(jStr(j['leaveType'])),
    approvedDays: jInt(j['approvedDays']),
    pendingDays: jInt(j['pendingDays']),
    allowanceDays: jIntN(j['allowanceDays']),
    remainingDays: jIntN(j['remainingDays']),
    unpaidDays: jInt(j['unpaidDays']),
    pendingUnpaidDays: jInt(j['pendingUnpaidDays']),
  );
}

class StaffLeaveBalance {
  const StaffLeaveBalance({
    this.academicYear,
    this.yearStart,
    this.yearEnd,
    this.lines = const [],
    this.totalApprovedDays = 0,
    this.totalPendingDays = 0,
    this.unpaidDays = 0,
    this.pendingUnpaidDays = 0,
    this.excessLeaveIsUnpaid = true,
  });
  final String? academicYear;

  /// The academic year the balance covers (an April to March year when the school has not set one up).
  final DateTime? yearStart;
  final DateTime? yearEnd;
  final List<LeaveBalanceLine> lines;
  final int totalApprovedDays;
  final int totalPendingDays;

  /// Approved loss-of-pay days this year (unpaid leave plus the days beyond the allowances).
  final int unpaidDays;
  final int pendingUnpaidDays;

  /// Approved leave beyond the yearly allowance becomes loss of pay (a school setting).
  final bool excessLeaveIsUnpaid;

  factory StaffLeaveBalance.fromJson(Json j) => StaffLeaveBalance(
    academicYear: jStr(j['academicYear']),
    yearStart: jDay(j['yearStart']),
    yearEnd: jDay(j['yearEnd']),
    lines: jsonList(j['byType']).map(LeaveBalanceLine.fromJson).toList(growable: false),
    totalApprovedDays: jInt(j['totalApprovedDays']),
    totalPendingDays: jInt(j['totalPendingDays']),
    unpaidDays: jInt(j['unpaidDays']),
    pendingUnpaidDays: jInt(j['pendingUnpaidDays']),
    excessLeaveIsUnpaid: j['excessLeaveIsUnpaid'] is bool ? j['excessLeaveIsUnpaid'] as bool : true,
  );
}

/// What would happen to some dates, before the request is sent (`GET /staff-leave/preview`). It never blocks the request.
class LeavePreview {
  const LeavePreview({required this.leaveType, this.days = 0, this.unpaidDays = 0, this.allowanceDays, this.remainingDays, this.warning});
  final LeaveType leaveType;

  /// School days in the dates.
  final int days;

  /// Of those, how many will be loss of pay.
  final int unpaidDays;

  /// Paid days a year; null = no allowance.
  final int? allowanceDays;

  /// Allowance minus approved and pending days before these dates (never below 0); null = no allowance.
  final int? remainingDays;

  /// The sentence to show, or null when every day is paid.
  final String? warning;

  bool get hasWarning => warning != null;

  factory LeavePreview.fromJson(Json j) => LeavePreview(
    leaveType: LeaveType.parse(jStr(j['leaveType'])),
    days: jInt(j['days']),
    unpaidDays: jInt(j['unpaidDays']),
    allowanceDays: jIntN(j['allowanceDays']),
    remainingDays: jIntN(j['remainingDays']),
    warning: _note(j['warning']),
  );
}

/// One day of the signed-in staff member's own attendance (`GET /staff-attendance/me`).
class StaffDayRecord {
  const StaffDayRecord({required this.id, required this.date, required this.status, this.checkIn, this.checkOut, this.note});
  final String id;
  final DateTime date;
  final String status;
  final String? checkIn;
  final String? checkOut;
  final String? note;

  factory StaffDayRecord.fromJson(Json j) => StaffDayRecord(id: jStrOr(j['id']), date: jDay(j['date']) ?? DateTime.now(), status: jStrOr(j['status']), checkIn: jStr(j['checkIn']), checkOut: jStr(j['checkOut']), note: jStr(j['note']));
}

class MyStaffAttendance {
  const MyStaffAttendance({this.today, this.records = const [], this.present = 0, this.total = 0, this.percentage});
  final StaffDayRecord? today;
  final List<StaffDayRecord> records;
  final int present;
  final int total;
  final double? percentage;

  bool get checkedIn => today?.checkIn != null;
  bool get checkedOut => today?.checkOut != null;

  factory MyStaffAttendance.fromJson(Json j) {
    final t = jsonMap(j['totals']);
    return MyStaffAttendance(
      today: j['today'] is Map ? StaffDayRecord.fromJson(jsonMap(j['today'])) : null,
      records: jsonList(j['records']).map(StaffDayRecord.fromJson).toList(growable: false),
      present: jInt(t['present']) + jInt(t['late']),
      total: jInt(t['total']),
      percentage: jDoubleN(t['percentage']),
    );
  }
}
