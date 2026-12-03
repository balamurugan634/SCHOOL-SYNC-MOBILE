import 'dart:convert';
import 'dart:io';

import 'package:schoolsync/data/models/me.dart';

/// Small payroll payloads in the shapes of `packages/shared/src/payroll.ts` (money in paise, months as the first of the month).

Map<String, dynamic> myPayslip({String id = 'ps-nov-2026', String month = '2026-11-01', int gross = 5000000, int deductions = 432200, int net = 4567800, num lop = 0, num working = 26, String payMode = 'bank', String? paidOn = '2026-11-30'}) => {
  'id': id,
  'month': month,
  'grossMinor': gross,
  'deductionsMinor': deductions,
  'netMinor': net,
  'lopDays': lop,
  'workingDays': working,
  'paidDays': working - lop,
  'payMode': payMode,
  'paidOn': paidOn,
};

Map<String, dynamic> myPayslipPage(List<Map<String, dynamic>> items, {String? nextCursor, int year = 2026, List<int> years = const [2026, 2025], int count = 2, int gross = 10000000, int deductions = 864400, int net = 9135600, num lop = 1.5}) => {
  'data': items,
  'nextCursor': nextCursor,
  'year': year,
  'years': years,
  'cards': {'count': count, 'grossMinor': gross, 'deductionsMinor': deductions, 'netMinor': net, 'lopDays': lop},
};

Map<String, dynamic> myPayslipDetail({String id = 'ps-nov-2026', num lop = 2.5, String? bankLast4 = '4321', String? lopSummary = '2 absent, 0.5 unpaid leave'}) => {
  ...myPayslip(id: id, lop: lop),
  'employeeId': 'EMP-014',
  'name': 'Sunita Verma',
  'designation': 'Teacher',
  'department': 'Primary',
  'monthWorkingDays': 26,
  'lopAbsent': 2,
  'lopUnpaidLeave': 0.5,
  'lopExcessLeave': 0,
  'lopSummary': lopSummary,
  'bankName': 'HDFC Bank',
  'bankLast4': bankLast4,
  'reference': 'UTR-77120',
  'paidAt': '2026-11-30T10:15:00.000Z',
  'lines': [
    {'name': 'Basic', 'kind': 'earning', 'amountMinor': 3500000, 'source': 'structure'},
    {'name': 'House rent allowance', 'kind': 'earning', 'amountMinor': 1400000, 'source': 'structure'},
    {'name': 'Festival bonus', 'kind': 'earning', 'amountMinor': 100000, 'source': 'adjustment'},
    {'name': 'Provident fund', 'kind': 'deduction', 'amountMinor': 180000, 'source': 'structure'},
    {'name': 'Professional tax', 'kind': 'deduction', 'amountMinor': 20000, 'source': 'structure'},
    {'name': 'Advance recovery', 'kind': 'deduction', 'amountMinor': 232200, 'source': 'manual'},
  ],
};

Map<String, dynamic> runDetail({String id = 'run-nov-2026', String month = '2026-11-01', String status = 'draft', int headcount = 3, int draft = 2, int approved = 0, int paid = 0, int held = 1, List<Map<String, dynamic>> issues = const [], Map<String, bool>? can}) => {
  'id': id,
  'month': month,
  'status': status,
  'workingDays': 26,
  'headcount': headcount,
  'grossMinor': 15000000,
  'deductionsMinor': 1296600,
  'netMinor': 13703400,
  'createdByName': 'Accounts',
  'approvedByName': status == 'draft' ? null : 'Principal',
  'approvedAt': status == 'draft' ? null : '2026-11-28T09:00:00.000Z',
  'paidAt': status == 'paid' ? '2026-11-30T10:00:00.000Z' : null,
  'createdAt': '2026-11-25T09:00:00.000Z',
  'cards': {
    'headcount': headcount,
    'grossMinor': 15000000,
    'deductionsMinor': 1296600,
    'netMinor': 13703400,
    'byStatus': {'draft': draft, 'approved': approved, 'paid': paid, 'held': held},
    'lopStaff': 1,
    'lopDays': 1.5,
  },
  'issues': issues,
  'can': can ??
      {
        'regenerate': status == 'draft',
        'approve': status == 'draft' && draft > 0,
        'reopen': status == 'approved' && paid == 0,
        'pay': status == 'approved' && approved > 0,
        'delete': status == 'draft',
      },
};

Map<String, dynamic> overview({String month = '2026-11-01', bool setupDone = true, int staffCount = 3, int missingSalary = 0, Map<String, dynamic>? run, String code = 'prepare'}) => {
  'month': month,
  'setupDone': setupDone,
  'staffCount': staffCount,
  'missingSalary': missingSalary,
  'run': run,
  'lastPaidMonth': '2026-10-01',
  'nextAction': {'code': code, 'label': 'Prepare payroll for November'},
  'departments': ['Primary', 'Office'],
};

/// The overview of a month that has [r] (a `runDetail`) as its run.
Map<String, dynamic> overviewFor(Map<String, dynamic> r) => overview(
  month: r['month'] as String,
  run: {'id': r['id'], 'status': r['status'], 'headcount': r['headcount'], 'grossMinor': r['grossMinor'], 'deductionsMinor': r['deductionsMinor'], 'netMinor': r['netMinor'], 'held': (r['cards'] as Map)['byStatus']['held']},
  code: 'review',
);

Map<String, dynamic> runPayslip({String id = 'slip-asha-01', String name = 'Asha Menon', String status = 'draft', num lop = 1.5, num working = 26, int net = 4567800, String runId = 'run-nov-2026', String? heldReason}) => {
  'id': id,
  'runId': runId,
  'month': '2026-11-01',
  'staffId': 'staff-$id',
  'employeeId': 'EMP-${id.split('-').last}',
  'name': name,
  'designation': 'Teacher',
  'department': 'Primary',
  'workingDays': working,
  'lopDays': lop,
  'lopAbsent': lop,
  'lopUnpaidLeave': 0,
  'lopExcessLeave': 0,
  'paidDays': working - lop,
  'unmarkedDays': 0,
  'grossMinor': 5000000,
  'deductionsMinor': 432200,
  'netMinor': net,
  'status': status,
  'heldReason': heldReason,
  'payMode': 'bank',
  'bankLast4': '4321',
  'paidOn': status == 'paid' ? '2026-11-30' : null,
  'reference': null,
};

Map<String, dynamic> payslipDetail({String id = 'slip-asha-01', String name = 'Asha Menon', String status = 'draft', String runStatus = 'draft', num lop = 1.5, bool editable = true, String? heldReason}) => {
  ...runPayslip(id: id, name: name, status: status, lop: lop, heldReason: heldReason),
  'runStatus': runStatus,
  'monthWorkingDays': 26,
  'basicMinor': 3500000,
  'bankName': 'HDFC Bank',
  'notes': null,
  'paidAt': null,
  'editable': editable,
  'lines': [
    {'id': 'l1', 'componentCode': 'BASIC', 'name': 'Basic', 'kind': 'earning', 'amountMinor': 3500000, 'sortOrder': 1, 'source': 'structure'},
    {'id': 'l2', 'componentCode': 'HRA', 'name': 'House rent allowance', 'kind': 'earning', 'amountMinor': 1500000, 'sortOrder': 2, 'source': 'structure'},
    {'id': 'l3', 'componentCode': 'PF', 'name': 'Provident fund', 'kind': 'deduction', 'amountMinor': 432200, 'sortOrder': 3, 'source': 'structure'},
  ],
};

Map<String, dynamic> cursorPage(List<Map<String, dynamic>> items, {String? next}) => {'data': items, 'nextCursor': next};

/// A signed-in staff member from a recorded `/auth/me`, with extra permissions (`key: scope`).
Me meWith(String role, Map<String, String> extra, {bool Function(String key)? drop}) {
  final j = (jsonDecode(File('test/fixtures/me_$role.json').readAsStringSync()) as Map).cast<String, dynamic>();
  final perms = (j['permissions'] as Map).cast<String, dynamic>();
  if (drop != null) perms.removeWhere((k, _) => drop(k));
  perms.addAll(extra);
  return Me.fromJson(j);
}

/// Everything the payroll screens use, at school scope.
const payrollAll = {'payroll:view': 'school', 'payroll:create': 'school', 'payroll:edit': 'school', 'payroll:approve': 'school', 'payroll:export': 'school'};
