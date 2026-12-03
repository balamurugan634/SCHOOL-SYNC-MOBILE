import '../../../data/models/leave.dart' show LeaveType;
import '../../../data/models/staff/leave.dart';

/// The API's limits for staff leave (see `LEAVE_TOO_LONG` / `LEAVE_TOO_OLD`).
const maxLeaveDays = 60;
const maxLeaveBackdateDays = 30;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Calendar days from [from] to [to], both included. The school counts only working days, which the API decides.
int calendarDays(DateTime from, DateTime to) => _day(to).difference(_day(from)).inDays + 1;

/// field -> message; empty = valid. Fields: type, from, to, reason.
Map<String, String> validateLeaveForm({required LeaveType? type, required DateTime? from, required DateTime? to, required String reason, DateTime? today}) {
  final errors = <String, String>{};
  final t = _day(today ?? DateTime.now());
  if (type == null) errors['type'] = 'Choose the kind of leave.';
  if (from == null) errors['from'] = 'Pick the first day.';
  if (to == null) errors['to'] = 'Pick the last day.';
  if (from != null && to != null) {
    if (_day(to).isBefore(_day(from))) {
      errors['to'] = 'The last day cannot be before the first day.';
    } else if (calendarDays(from, to) > maxLeaveDays) {
      errors['to'] = 'A request can cover at most $maxLeaveDays days. Split it into shorter requests.';
    }
  }
  if (from != null && _day(from).isBefore(t.subtract(const Duration(days: maxLeaveBackdateDays)))) {
    errors['from'] = 'Leave cannot start more than $maxLeaveBackdateDays days in the past.';
  }
  final r = reason.trim();
  if (r.length < 3) {
    errors['reason'] = 'Say why in a few words.';
  } else if (r.length > 1000) {
    errors['reason'] = 'Keep the reason under 1000 characters.';
  }
  return errors;
}

String _days(int n) => '$n ${n == 1 ? 'day' : 'days'}';

/// The figures of one leave type in the yearly balance, shortest first: `3 of 12 days used`, `9 left`, `1 waiting`, `2 loss of pay`.
/// A type with no allowance (and unpaid leave) just says how many days were taken.
List<String> balanceFacts(LeaveBalanceLine l) {
  final allowance = l.allowanceDays;
  if (allowance == null) {
    return [
      '${_days(l.approvedDays)} taken',
      if (l.pendingDays > 0) '${l.pendingDays} waiting',
    ];
  }
  final left = l.remainingDays ?? (allowance - l.approvedDays).clamp(0, allowance);
  return [
    '${l.approvedDays} of ${_days(allowance)} used',
    '$left left',
    if (l.pendingDays > 0) '${l.pendingDays} waiting',
    // Days beyond the allowance: loss of pay (unpaid leave itself is all loss of pay, so it has no allowance row).
    if (l.unpaidDays > 0) '${l.unpaidDays} loss of pay',
  ];
}

/// How full the yearly allowance is, 0 to 1 (more than the allowance shows as full). Null when the type has no allowance.
double? allowanceUsed(LeaveBalanceLine l) {
  final allowance = l.allowanceDays;
  if (allowance == null || allowance <= 0) return null;
  return (l.approvedDays / allowance).clamp(0.0, 1.0);
}

/// The line under the balance about loss of pay, or null when there is none to talk about.
String? lossOfPaySummary(StaffLeaveBalance b) {
  if (b.unpaidDays <= 0 && b.pendingUnpaidDays <= 0) return null;
  final parts = [
    if (b.unpaidDays > 0) '${_days(b.unpaidDays)} this year',
    if (b.pendingUnpaidDays > 0) '${_days(b.pendingUnpaidDays)} more if the waiting requests are approved',
  ];
  return parts.join(', ');
}
