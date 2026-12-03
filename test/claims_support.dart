import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';

import 'support/fake_api.dart';

/// A signed-in person with the claim permissions of a role (`teacher`: own claims only; `principal`: also decides; `accountant`: also pays;
/// `admin`: everything; `student`: nothing).
Me claimsMe(String role) {
  const own = {'claims:create': 'own', 'claims:view': 'own'};
  final perms = switch (role) {
    'teacher' => own,
    'principal' => {...own, 'claims:view': 'school', 'claims:approve': 'school'},
    'accountant' => {...own, 'claims:view': 'school', 'claims:pay': 'school'},
    'admin' => {...own, 'claims:view': 'school', 'claims:approve': 'school', 'claims:pay': 'school'},
    _ => <String, String>{},
  };
  return Me.fromJson({
    'id': 'u-$role',
    'userType': role == 'student' ? 'student' : 'staff',
    'displayName': 'Test $role',
    'username': role,
    'experience': role == 'teacher' ? 'teacher' : (role == 'student' ? 'student' : 'management'),
    'roles': [role],
    'permissions': perms,
    'profile': {'staffId': 's-$role'},
  });
}

/// One row of a claim list (`ClaimOut`).
Json claimRow({String id = 'c1', String no = 'EC-2026-0001', String title = 'Science fair travel', String status = 'submitted', bool mine = false, int total = 125000, int? approved, int lines = 2, int warnings = 0, String who = 'Ravi Kumar', String? salaryMonth, String? payMode, String? paidOn}) => {
  'id': id,
  'claimNo': no,
  'title': title,
  'claimDate': '2026-11-10',
  'status': status,
  'totalMinor': total,
  'approvedMinor': approved,
  'lineCount': lines,
  'warningCount': warnings,
  'staffId': 's-$id',
  'claimantName': who,
  'employeeId': 'T001',
  'department': 'Science',
  'submittedAt': '2026-11-11T09:30:00.000Z',
  'decidedAt': null,
  'salaryMonth': salaryMonth,
  'paidOn': paidOn,
  'payMode': payMode,
  'mine': mine,
  'updatedAt': '2026-11-11T09:30:00.000Z',
};

Json claimPage(List<Json> rows, {String? next}) => {'data': rows, 'nextCursor': next};

/// A full claim (`ClaimDetailOut`) with two lines, one with a receipt photo and one with a PDF.
Json claimDetailJson({String id = 'c1', String status = 'submitted', bool mine = false, Json can = const {}, int? approved, String? decisionNote, List<Json> warnings = const [], List<Json>? lines, String? salaryMonth, String? payMode}) => {
  ...claimRow(id: id, status: status, mine: mine, approved: approved, warnings: warnings.length, salaryMonth: salaryMonth, payMode: payMode),
  'event': 'Science fair, Chennai',
  'lines': lines ??
      [
        {
          'id': 'l1',
          'lineNo': 1,
          'date': '2026-11-08',
          'categoryId': 'cat-travel',
          'categoryName': 'Travel',
          'description': 'Bus tickets to Chennai',
          'amountMinor': 100000,
          'approvedMinor': approved == null ? null : 90000,
          'decisionNote': approved == null ? null : 'Return fare only',
          'vendor': 'TNSTC',
          'billNo': 'B-77',
          'receipts': [
            {'fileId': 'f1', 'name': 'ticket.jpg', 'mimeType': 'image/jpeg', 'sizeBytes': 120000, 'url': '/api/v1/files/f1'},
          ],
        },
        {
          'id': 'l2',
          'lineNo': 2,
          'date': '2026-11-09',
          'categoryId': 'cat-food',
          'categoryName': 'Food',
          'description': 'Lunch for the team',
          'amountMinor': 25000,
          'approvedMinor': approved == null ? null : 25000,
          'decisionNote': null,
          'vendor': null,
          'billNo': null,
          'receipts': [
            {'fileId': 'f2', 'name': 'bill.pdf', 'mimeType': 'application/pdf', 'sizeBytes': 30000, 'url': '/api/v1/files/f2'},
          ],
        },
      ],
  'warnings': warnings,
  'decisionNote': decisionNote,
  'decidedByName': decisionNote == null ? null : 'Meena Iyer',
  'paymentReference': null,
  'timeline': [
    {'id': 'e1', 'at': '2026-11-10T08:00:00.000Z', 'kind': 'created', 'actorName': 'Ravi Kumar', 'note': null},
    {'id': 'e2', 'at': '2026-11-11T09:30:00.000Z', 'kind': 'submitted', 'actorName': 'Ravi Kumar', 'note': null},
  ],
  'can': {'edit': false, 'submit': false, 'withdraw': false, 'delete': false, 'approve': false, 'reject': false, 'return': false, 'pay': false, 'unschedule': false, ...can},
};

const claimCategoriesJson = {
  'data': [
    {'id': 'cat-travel', 'name': 'Travel', 'limitMinor': 500000, 'requiresReceipt': true, 'isActive': true, 'sortOrder': 0, 'usedCount': 3},
    {'id': 'cat-food', 'name': 'Food', 'limitMinor': null, 'requiresReceipt': true, 'isActive': true, 'sortOrder': 1, 'usedCount': 1},
    {'id': 'cat-other', 'name': 'Other', 'limitMinor': null, 'requiresReceipt': false, 'isActive': true, 'sortOrder': 2, 'usedCount': 0},
  ],
};

Json overviewJson({bool approver = false, bool accounts = false}) => {
  'mine': {
    'drafts': {'count': 1, 'amountMinor': 50000},
    'open': {'count': 2, 'amountMinor': 250000},
    'approved': {'count': 0, 'amountMinor': 0},
    'paid': {'count': 3, 'amountMinor': 900000},
  },
  'approver': approver
      ? {
          'waiting': {'count': 5, 'amountMinor': 1240000},
        }
      : null,
  'accounts': accounts
      ? {
          'ready': {'count': 3, 'amountMinor': 640000},
          'withSalary': {'count': 1, 'amountMinor': 100000},
        }
      : null,
};

/// A fake API that serves the claim endpoints. Override a route with `api.on(...)` after calling this.
FakeApi claimsApi({bool approver = false, bool accounts = false, List<Json>? mine, List<Json>? queue, Json? detail}) {
  final api = FakeApi();
  api.on('GET /claims/categories', claimCategoriesJson);
  api.on('GET /claims/settings', {'enforceLimits': false, 'maxClaimAgeDays': 90});
  api.on('GET /claims/overview', overviewJson(approver: approver, accounts: accounts));
  api.on('GET /claims', claimPage(mine ?? [claimRow(id: 'c9', no: 'EC-2026-0009', title: 'Stationery for labs', status: 'draft', mine: true, total: 50000, lines: 1)]));
  api.on('GET /claims/queue', claimPage(queue ?? [claimRow()]));
  api.on('GET /claims/c1', detail ?? claimDetailJson());
  return api;
}

/// A 390 x 844 phone.
void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Lets futures finish and one-shot animations end without waiting for looping skeleton shimmers.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// A tiny real file for upload tests.
File tempFile(String name, List<int> bytes) {
  final dir = Directory.systemTemp.createTempSync('claims_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/$name')..writeAsBytesSync(bytes);
}
