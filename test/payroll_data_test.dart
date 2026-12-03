import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/core/util/payroll_format.dart';
import 'package:schoolsync/data/models/leave.dart' show LeaveType;
import 'package:schoolsync/data/models/payroll/payroll_run.dart';
import 'package:schoolsync/data/repositories/my_payslips_repository.dart';
import 'package:schoolsync/data/repositories/payroll_files.dart';
import 'package:schoolsync/data/repositories/payroll_repository.dart';
import 'package:schoolsync/data/repositories/staff/staff_leave_repository.dart';

import 'support/fake_api.dart';
import 'support/payroll_fixtures.dart';

PayrollFiles _files(FakeApi api, [Directory? dir]) => PayrollFiles(clientFor(api), tempDir: dir == null ? null : () async => dir);

void main() {
  group('my payslips (repository parsing)', () {
    test('the list: items, the year it covers, the years to choose from and the totals', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips', myPayslipPage([myPayslip(), myPayslip(id: 'ps-oct-2026', month: '2026-10-01', lop: 1.5, paidOn: null)], nextCursor: 'cur-1'));
      final page = await MyPayslipsRepository(clientFor(api), _files(api)).list(year: 2026, limit: 2);
      expect(api.requests.single.query, {'limit': 2, 'year': 2026});
      expect(page.items.map((p) => p.id), ['ps-nov-2026', 'ps-oct-2026']);
      expect(page.items.first.month, DateTime(2026, 11, 1));
      expect(page.items.first.netMinor, 4567800);
      expect(page.items.first.paidOn, DateTime(2026, 11, 30));
      expect(page.items.first.hasLossOfPay, isFalse);
      expect(page.items.last.lopDays, 1.5);
      expect(page.items.last.paidOn, isNull);
      expect(page.nextCursor, 'cur-1');
      expect(page.year, 2026);
      expect(page.years, [2026, 2025]);
      expect(page.cards.count, 2);
      expect(page.cards.netMinor, 9135600);
      expect(page.cards.lopDays, 1.5);
    });

    test('the cursor and a missing year are sent exactly as asked', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips', myPayslipPage(const []));
      await MyPayslipsRepository(clientFor(api), _files(api)).list(cursor: 'abc');
      expect(api.requests.single.query, {'limit': 24, 'cursor': 'abc'});
    });

    test('an empty answer parses to an empty page', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips', {'data': [], 'nextCursor': null, 'year': 2026, 'years': [], 'cards': {'count': 0, 'grossMinor': 0, 'deductionsMinor': 0, 'netMinor': 0, 'lopDays': 0}});
      final page = await MyPayslipsRepository(clientFor(api), _files(api)).list();
      expect(page.items, isEmpty);
      expect(page.nextCursor, isNull);
      expect(page.years, isEmpty);
    });

    test('the detail: lines split into earnings and deductions, loss of pay breakdown, bank last four', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips/ps-nov-2026', myPayslipDetail());
      final d = await MyPayslipsRepository(clientFor(api), _files(api)).detail('ps-nov-2026');
      expect(d.name, 'Sunita Verma');
      expect(d.employeeId, 'EMP-014');
      expect(d.earnings.map((l) => l.name), ['Basic', 'House rent allowance', 'Festival bonus']);
      expect(d.deductions.map((l) => l.name), ['Provident fund', 'Professional tax', 'Advance recovery']);
      expect(d.earnings.fold<int>(0, (a, l) => a + l.amountMinor), d.grossMinor);
      expect(d.deductions.fold<int>(0, (a, l) => a + l.amountMinor), d.deductionsMinor);
      expect(d.lopAbsent, 2);
      expect(d.lopUnpaidLeave, 0.5);
      expect(d.lopDays, 2.5);
      expect(d.lopSummary, '2 absent, 0.5 unpaid leave');
      expect(d.monthWorkingDays, 26);
      expect(d.bankLast4, '4321');
      expect(d.bankText, 'HDFC Bank, account ending 4321');
      expect(d.reference, 'UTR-77120');
      expect(d.paidAt, isNotNull);
      expect(d.lines[2].source, 'adjustment');
    });

    test('cash payslips have no bank line', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips/ps-nov-2026', {...myPayslipDetail(bankLast4: null), 'bankName': null, 'payMode': 'cash'});
      final d = await MyPayslipsRepository(clientFor(api), _files(api)).detail('ps-nov-2026');
      expect(d.bankText, isNull);
      expect(payModeLabel(d.payMode), 'Cash');
    });

    test('someone else\'s payslip is a plain not-found', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips/ps-other-1', {'title': 'Payslip not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      await expectLater(MyPayslipsRepository(clientFor(api), _files(api)).detail('ps-other-1'), throwsA(isA<AppException>().having((e) => e.kind, 'kind', ErrorKind.notFound)));
    });
  });

  group('payroll for the office (repository parsing)', () {
    test('overview: the month, the run, the next action', () async {
      final api = FakeApi()..on('GET /payroll/overview', overviewFor(runDetail()));
      final o = await PayrollRepository(clientFor(api), _files(api)).overview(DateTime(2026, 11));
      expect(api.requests.single.query, {'month': '2026-11-01'});
      expect(o.month, DateTime(2026, 11, 1));
      expect(o.setupDone, isTrue);
      expect(o.staffCount, 3);
      expect(o.run?.id, 'run-nov-2026');
      expect(o.run?.status, RunStatus.draft);
      expect(o.run?.held, 1);
      expect(o.nextActionCode, 'review');
      expect(o.departments, ['Primary', 'Office']);
      expect(o.lastPaidMonth, DateTime(2026, 10, 1));
    });

    test('a month without a run', () async {
      final api = FakeApi()..on('GET /payroll/overview', overview(code: 'prepare'));
      final o = await PayrollRepository(clientFor(api), _files(api)).overview(DateTime(2026, 11));
      expect(o.run, isNull);
      expect(o.nextActionCode, 'prepare');
    });

    test('a run: cards by status, issues with staff ids, and what can be done', () async {
      final api = FakeApi()
        ..on(
          'GET /payroll/runs/run-nov-2026',
          runDetail(
            issues: [
              {'code': 'held', 'severity': 'warning', 'count': 1, 'message': '1 payslip is on hold', 'staffIds': ['s1']},
              {'code': 'lop', 'severity': 'info', 'count': 1, 'message': '1 staff member has loss of pay days'},
            ],
          ),
        );
      final r = await PayrollRepository(clientFor(api), _files(api)).run('run-nov-2026');
      expect(r.status, RunStatus.draft);
      expect(r.workingDays, 26);
      expect(r.cards.byStatus.draft, 2);
      expect(r.cards.byStatus.held, 1);
      expect(r.cards.lopDays, 1.5);
      expect(r.issues.map((i) => i.code), ['held', 'lop']);
      expect(r.issues.first.staffIds, ['s1']);
      expect(r.issues.last.severity, 'info');
      expect(r.can.approve, isTrue);
      expect(r.can.pay, isFalse);
      expect(r.approvedAt, isNull);
    });

    test('the run list', () async {
      final api = FakeApi()..on('GET /payroll/runs', cursorPage([runDetail(), runDetail(id: 'run-oct-2026', month: '2026-10-01', status: 'paid', paid: 3, draft: 0, held: 0)]));
      final runs = await PayrollRepository(clientFor(api), _files(api)).runs(year: 2026);
      expect(api.requests.single.query, {'limit': 24, 'year': 2026});
      expect(runs.map((r) => r.status), [RunStatus.draft, RunStatus.paid]);
      expect(runs.last.paidAt, isNotNull);
    });

    test('payslips of a run: search, status and cursor go on the wire; blank search is dropped', () async {
      final api = FakeApi()..on('GET /payroll/runs/run-nov-2026/payslips', cursorPage([runPayslip(), runPayslip(id: 'slip-ravi-02', name: 'Ravi Kumar', status: 'held', heldReason: 'Bank form missing')], next: 'c2'));
      final repo = PayrollRepository(clientFor(api), _files(api));
      final page = await repo.payslips('run-nov-2026', q: ' as ', status: 'held', cursor: 'c1');
      expect(api.requests.single.query, {'limit': 30, 'q': 'as', 'status': 'held', 'cursor': 'c1'});
      expect(page.nextCursor, 'c2');
      expect(page.items.first.lopSummary, '1.5 absent');
      expect(page.items.last.status, SlipStatus.held);
      expect(page.items.last.heldReason, 'Bank form missing');
      await repo.payslips('run-nov-2026', q: '   ');
      expect(api.requests.last.query, {'limit': 30});
    });

    test('a payslip with its lines', () async {
      final api = FakeApi()..on('GET /payroll/payslips/slip-asha-01', payslipDetail());
      final d = await PayrollRepository(clientFor(api), _files(api)).payslip('slip-asha-01');
      expect(d.runStatus, RunStatus.draft);
      expect(d.editable, isTrue);
      expect(d.basicMinor, 3500000);
      expect(d.earnings, hasLength(2));
      expect(d.deductions.single.name, 'Provident fund');
      expect(d.asListItem.netMinor, d.netMinor);
      expect(d.asListItem.id, d.id);
    });

    test('the writes send the documented bodies and read the answers', () async {
      final api = FakeApi()
        ..on('POST /payroll/runs', runDetail(), status: 201)
        ..on('POST /payroll/runs/run-nov-2026/approve', runDetail(status: 'approved', draft: 0, approved: 2))
        ..on('POST /payroll/runs/run-nov-2026/reopen', runDetail())
        ..on('POST /payroll/runs/run-nov-2026/pay', {'paid': 2, 'runStatus': 'approved', 'notified': 2})
        ..on('DELETE /payroll/runs/run-nov-2026', {'ok': true})
        ..on('PATCH /payroll/payslips/slip-asha-01', payslipDetail(lop: 2));
      final repo = PayrollRepository(clientFor(api), _files(api));

      final created = await repo.createRun(DateTime(2026, 11), keepEdits: true);
      expect(api.requests.last.body, {'month': '2026-11-01', 'keepEdits': true});
      expect(created.id, 'run-nov-2026');

      final approved = await repo.approve('run-nov-2026');
      expect(approved.status, RunStatus.approved);
      expect(approved.can.pay, isTrue);

      await repo.reopen('run-nov-2026');
      expect(api.requests.last.path, '/payroll/runs/run-nov-2026/reopen');

      final paid = await repo.pay('run-nov-2026', paidOn: DateTime(2026, 11, 30), reference: '  UTR-1 ');
      expect(api.requests.last.body, {'paidOn': '2026-11-30', 'reference': 'UTR-1'});
      expect(paid.paid, 2);
      expect(paid.notified, 2);
      await repo.pay('run-nov-2026', mode: 'cash', paidOn: DateTime(2026, 11, 30), reference: '  ');
      expect(api.requests.last.body, {'mode': 'cash', 'paidOn': '2026-11-30'}, reason: 'no mode = each payslip\'s own, no blank reference');

      await repo.deleteRun('run-nov-2026');
      expect(api.requests.last.method, 'DELETE');

      final edited = await repo.editPayslip('slip-asha-01', lopDays: 2);
      expect(api.requests.last.body, {'lopDays': 2.0});
      expect(edited.lopDays, 2);
      await repo.editPayslip('slip-asha-01', hold: true, heldReason: ' Bank form missing ');
      expect(api.requests.last.body, {'hold': true, 'heldReason': 'Bank form missing'});
      await repo.editPayslip('slip-asha-01', hold: false);
      expect(api.requests.last.body, {'hold': false});
    });

    test('refusals keep the server\'s code (a stale screen is the usual cause)', () async {
      final api = FakeApi()..on('POST /payroll/runs/run-nov-2026/approve', {'title': 'This payroll is already approved', 'code': 'NOT_DRAFT', 'status': 409}, status: 409);
      await expectLater(PayrollRepository(clientFor(api), _files(api)).approve('run-nov-2026'), throwsA(isA<AppException>().having((e) => e.code, 'code', 'NOT_DRAFT')));
    });

    test('loss of pay in words, as the website writes it', () {
      expect(lossOfPayInWords(lopDays: 0), isNull);
      expect(lossOfPayInWords(lopDays: 2, absent: 2), '2 absent');
      expect(lossOfPayInWords(lopDays: 4.5, absent: 2, unpaidLeave: 1, excessLeave: 1.5), '2 absent, 1 unpaid leave, 1.5 leave beyond the allowance');
      expect(lossOfPayInWords(lopDays: 3), '3 days');
      expect(lossOfPayInWords(lopDays: 1), '1 day');
      expect(lossOfPayInWords(lopDays: 3, absent: 2), '2 absent, +1 set by hand');
      expect(lossOfPayInWords(lopDays: 1, absent: 2), '2 absent, -1 set by hand');
    });

    test('changing loss of pay on the list item keeps paid days in step', () {
      final p = RunPayslip.fromJson(runPayslip(lop: 1.5, working: 26));
      final q = p.withLopDays(3);
      expect(q.lopDays, 3);
      expect(q.paidDays, 23);
      expect(q.id, p.id);
      expect(q.netMinor, p.netMinor, reason: 'money is only known after the server recomputes');
      expect(p.withLopDays(40).paidDays, 0);
    });
  });

  group('payroll documents', () {
    test('a file is saved under a safe name and the folder holds only the latest one', () async {
      final api = FakeApi()..on('GET /payroll/runs/run-nov-2026/bank-advice.csv', {'rows': 1})..on('GET /payroll/runs/run-nov-2026/payslips.pdf', {'pdf': true});
      final dir = await Directory.systemTemp.createTemp('payroll-files-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final repo = PayrollRepository(clientFor(api), _files(api, dir));
      final csv = await repo.downloadBankAdvice('run-nov-2026', month: DateTime(2026, 11));
      expect(csv, '${dir.path}/payroll/bank-advice-2026-11.csv');
      expect(File(csv).existsSync(), isTrue);
      expect(File(csv).readAsStringSync(), contains('rows'));
      final pdf = await repo.downloadRunPayslips('run-nov-2026', month: DateTime(2026, 11));
      expect(pdf, '${dir.path}/payroll/payslips-2026-11.pdf');
      expect(File(csv).existsSync(), isFalse, reason: 'the bank advice (full account numbers) does not stay on the phone');
      expect(Directory('${dir.path}/payroll').listSync(), hasLength(1));
    });

    test('names cannot climb out of the folder', () {
      expect(PayrollFiles.safeName('../../etc/passwd'), 'etc-passwd');
      expect(PayrollFiles.safeName('Asha Menon/slip.pdf'), 'Asha-Menon-slip.pdf');
      expect(PayrollFiles.safeName('...'), 'payroll');
    });

    test('my payslip PDF path and name', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips/ps-nov-2026/pdf', {'pdf': true});
      final dir = await Directory.systemTemp.createTemp('payroll-files-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final repo = MyPayslipsRepository(clientFor(api), _files(api, dir));
      expect(repo.pdfPath('ps-nov-2026'), '/payroll/me/payslips/ps-nov-2026/pdf');
      expect(await repo.downloadPdf('ps-nov-2026', month: DateTime(2026, 11)), '${dir.path}/payroll/payslip-2026-11.pdf');
    });

    test('a refused download is an AppException and leaves no file behind', () async {
      final api = FakeApi()..on('GET /payroll/runs/run-nov-2026/bank-advice.csv', {'title': 'Approve the payroll before downloading the bank advice', 'code': 'NOT_APPROVED', 'status': 422}, status: 422);
      final dir = await Directory.systemTemp.createTemp('payroll-files-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      await expectLater(PayrollRepository(clientFor(api), _files(api, dir)).downloadBankAdvice('run-nov-2026', month: DateTime(2026, 11)), throwsA(isA<AppException>().having((e) => e.code, 'code', 'NOT_APPROVED')));
      expect(Directory('${dir.path}/payroll').existsSync(), isFalse);
    });
  });

  group('staff leave (unpaid leave) parsing', () {
    test('the balance carries the year, allowance, remaining days and loss of pay', () async {
      final api = FakeApi()
        ..on('GET /staff-leave/balance', {
          'staffId': 'st',
          'academicYear': '2026-27',
          'yearStart': '2026-04-01',
          'yearEnd': '2027-03-31',
          'byType': [
            {'leaveType': 'casual', 'approvedDays': 14, 'pendingDays': 1, 'allowanceDays': 12, 'remainingDays': 0, 'unpaidDays': 2, 'pendingUnpaidDays': 1},
            {'leaveType': 'sick', 'approvedDays': 3, 'pendingDays': 0, 'allowanceDays': 10, 'remainingDays': 7, 'unpaidDays': 0, 'pendingUnpaidDays': 0},
            {'leaveType': 'unpaid', 'approvedDays': 2, 'pendingDays': 0, 'allowanceDays': null, 'remainingDays': null, 'unpaidDays': 2, 'pendingUnpaidDays': 0},
          ],
          'totalApprovedDays': 19,
          'totalPendingDays': 1,
          'unpaidDays': 4,
          'pendingUnpaidDays': 1,
          'excessLeaveIsUnpaid': true,
        });
      final b = await StaffLeaveRepository(clientFor(api)).balance();
      expect(b.yearStart, DateTime(2026, 4, 1));
      expect(b.yearEnd, DateTime(2027, 3, 31));
      expect(b.unpaidDays, 4);
      expect(b.pendingUnpaidDays, 1);
      expect(b.excessLeaveIsUnpaid, isTrue);
      final casual = b.lines.first;
      expect(casual.leaveType, LeaveType.casual);
      expect((casual.allowanceDays, casual.remainingDays, casual.unpaidDays, casual.pendingUnpaidDays), (12, 0, 2, 1));
      expect(b.lines.last.leaveType, LeaveType.unpaid);
      expect(b.lines.last.allowanceDays, isNull);
      expect(b.lines.last.hasAllowance, isFalse);
    });

    test('an older balance without the new fields still parses', () async {
      final api = FakeApi()..on('GET /staff-leave/balance', {'academicYear': '2026-27', 'byType': [{'leaveType': 'casual', 'approvedDays': 1, 'pendingDays': 0}], 'totalApprovedDays': 1, 'totalPendingDays': 0});
      final b = await StaffLeaveRepository(clientFor(api)).balance();
      expect(b.lines.single.allowanceDays, isNull);
      expect(b.unpaidDays, 0);
      expect(b.yearStart, isNull);
      expect(b.excessLeaveIsUnpaid, isTrue);
    });

    test('a request carries its unpaid days and note; blank notes are no note', () async {
      final api = FakeApi()
        ..on('GET /staff-leave', {
          'data': [
            {'id': 'a', 'staffId': 's', 'staffName': 'X', 'leaveType': 'casual', 'fromDate': '2026-12-01', 'toDate': '2026-12-05', 'days': 5, 'unpaidDays': 2, 'lossOfPayNote': '2 of these 5 days will be loss of pay (casual leave allowance 12 days a year)', 'reason': 'r', 'status': 'pending'},
            {'id': 'b', 'staffId': 's', 'staffName': 'X', 'leaveType': 'unpaid', 'fromDate': '2026-12-08', 'toDate': '2026-12-08', 'days': 1, 'unpaidDays': 1, 'lossOfPayNote': '   ', 'reason': 'r', 'status': 'approved'},
            {'id': 'c', 'staffId': 's', 'staffName': 'X', 'leaveType': 'sick', 'fromDate': '2026-12-09', 'toDate': '2026-12-09', 'days': 1, 'reason': 'r', 'status': 'approved'},
          ],
          'meta': {'page': 1, 'pageSize': 30, 'total': 3, 'totalPages': 1},
        });
      final page = await StaffLeaveRepository(clientFor(api)).staffLeave();
      expect(page.items[0].unpaidDays, 2);
      expect(page.items[0].lossOfPayNote, startsWith('2 of these 5 days'));
      expect(page.items[1].leaveType, LeaveType.unpaid);
      expect(page.items[1].leaveType.title, 'Unpaid leave (loss of pay)');
      expect(page.items[1].lossOfPayNote, isNull);
      expect(page.items[2].unpaidDays, 0);
      expect(page.items[2].lossOfPayNote, isNull);
      expect(page.items[2].leaveType.title, 'Sick leave');
    });

    test('the preview asks with the type and dates and parses the answer', () async {
      final api = FakeApi()
        ..on('GET /staff-leave/preview', {'leaveType': 'casual', 'days': 5, 'unpaidDays': 2, 'allowanceDays': 12, 'remainingDays': 3, 'warning': '2 of these 5 days will be loss of pay'})
        ..on('POST /staff-leave', {'ok': true}, status: 201);
      final repo = StaffLeaveRepository(clientFor(api));
      final p = await repo.previewStaffLeave(type: LeaveType.casual, from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 5));
      expect(api.requests.single.query, {'leaveType': 'casual', 'fromDate': '2026-12-01', 'toDate': '2026-12-05'});
      expect((p.days, p.unpaidDays, p.allowanceDays, p.remainingDays), (5, 2, 12, 3));
      expect(p.hasWarning, isTrue);
      expect(p.warning, '2 of these 5 days will be loss of pay');

      await repo.applyStaffLeave(type: LeaveType.unpaid, from: DateTime(2026, 12, 8), to: DateTime(2026, 12, 8), reason: ' Personal ');
      expect((api.requests.last.body as Map)['leaveType'], 'unpaid');
    });

    test('a preview with nothing to warn about', () async {
      final api = FakeApi()..on('GET /staff-leave/preview', {'leaveType': 'unpaid', 'days': 1, 'unpaidDays': 1, 'allowanceDays': null, 'remainingDays': null, 'warning': null});
      final p = await StaffLeaveRepository(clientFor(api)).previewStaffLeave(type: LeaveType.unpaid, from: DateTime(2026, 12, 8), to: DateTime(2026, 12, 8));
      expect(p.hasWarning, isFalse);
      expect(p.allowanceDays, isNull);
      expect(p.leaveType, LeaveType.unpaid);
    });

    test('students and parents never get the unpaid kind', () {
      expect(LeaveType.studentTypes, isNot(contains(LeaveType.unpaid)));
      expect(LeaveType.staffTypes, contains(LeaveType.unpaid));
      expect(LeaveType.staffTypes.length, LeaveType.studentTypes.length + 1);
    });
  });

  group('payroll format', () {
    test('days, months and keys', () {
      expect(fmtDays(2), '2');
      expect(fmtDays(1.5), '1.5');
      expect(daysText(1), '1 day');
      expect(daysText(1.5), '1.5 days');
      expect(monthTitle(DateTime(2026, 11)), 'November 2026');
      expect(monthKey(DateTime(2026, 3, 9)), '2026-03');
      expect(monthApi(DateTime(2026, 3, 9)), '2026-03-01');
      expect(parseMonthKey('2026-11'), DateTime(2026, 11));
      expect(parseMonthKey('2026-13'), isNull);
      expect(addMonths(DateTime(2026, 1), -1), DateTime(2025, 12));
      expect(addMonths(DateTime(2026, 12), 1), DateTime(2027, 1));
    });
  });
}
