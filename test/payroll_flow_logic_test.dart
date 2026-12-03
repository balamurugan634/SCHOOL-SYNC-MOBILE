import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/push/push_service.dart' show isSafeRoute;
import 'package:schoolsync/data/models/leave.dart' show LeaveType;
import 'package:schoolsync/data/models/notifications.dart';
import 'package:schoolsync/features/notifications/notifications_providers.dart';
import 'package:schoolsync/data/models/payroll/payroll_run.dart';
import 'package:schoolsync/data/models/staff/leave.dart';
import 'package:schoolsync/features/management/payroll/payroll_logic.dart';
import 'package:schoolsync/features/workspace/me/leave_form_sheet.dart';
import 'package:schoolsync/features/workspace/me/leave_logic.dart';

import 'support/payroll_fixtures.dart';

const _all = PayrollAccess(view: true, create: true, edit: true, approve: true, export: true);
const _viewOnly = PayrollAccess(view: true);

PayrollOverview _overview({String? status, bool setupDone = true, int staffCount = 3, int missingSalary = 0}) => PayrollOverview.fromJson(
  status == null ? overview(setupDone: setupDone, staffCount: staffCount, missingSalary: missingSalary) : overviewFor({...runDetail(status: status), 'month': '2026-11-01'}),
);

PayrollRunDetail _run(String status, {int draft = 2, int approved = 0, int paid = 0, int held = 1, int headcount = 3}) =>
    PayrollRunDetail.fromJson(runDetail(status: status, draft: draft, approved: approved, paid: paid, held: held, headcount: headcount));

RunActions _actions(PayrollAccess access, {String? status, PayrollRunDetail? run, bool future = false, bool setupDone = true, int staffCount = 3}) =>
    runActions(access: access, overview: _overview(status: status, setupDone: setupDone, staffCount: staffCount), run: run, futureMonth: future);

void main() {
  group('the four steps', () {
    test('where each state sits on Prepare, Review, Approve, Pay', () {
      expect(payrollSteps, ['Prepare', 'Review', 'Approve', 'Pay']);
      expect(payrollStepIndex(null), 0, reason: 'not prepared: Prepare is next');
      expect(payrollStepIndex(RunStatus.draft), 1, reason: 'a draft is being reviewed');
      expect(payrollStepIndex(RunStatus.approved), 3, reason: 'approved: Pay is next');
      expect(payrollStepIndex(RunStatus.paid), 4, reason: 'everything is done');
    });
  });

  group('which action is offered in which status', () {
    test('no run yet: Prepare, once salaries are set and the month has begun', () {
      final a = _actions(_all);
      expect(a.prepare, isTrue);
      expect(a.primary, 'prepare');
      expect([a.approve, a.pay, a.reopen, a.regenerate, a.delete, a.exportPayslips, a.exportBankAdvice, a.nextMonth], everyElement(isFalse));
    });

    test('no run, but nothing to prepare from: a plain note instead of a button', () {
      expect(_actions(_all, staffCount: 0).prepare, isFalse);
      expect(_actions(_all, staffCount: 0).note, contains('Nobody has a salary'));
      expect(_actions(_all, setupDone: false).note, contains('not set up'));
      expect(_actions(_all, future: true).note, contains('once the month has begun'));
      expect(_actions(_all, future: true).prepare, isFalse);
    });

    test('a draft: Approve, Prepare again, Delete; no Pay; the bank advice does not exist yet', () {
      final a = _actions(_all, status: 'draft', run: _run('draft'));
      expect([a.approve, a.regenerate, a.delete], everyElement(isTrue));
      expect([a.pay, a.reopen, a.prepare, a.nextMonth], everyElement(isFalse));
      expect(a.primary, 'approve');
      expect(a.exportPayslips, isTrue);
      expect(a.exportBankAdvice, isFalse);
    });

    test('a draft with every payslip on hold has nothing to approve', () {
      final a = _actions(_all, status: 'draft', run: _run('draft', draft: 0, held: 3));
      expect(a.approve, isFalse, reason: 'the server says can.approve is false');
      expect(a.primary, isNull);
      expect(a.regenerate, isTrue);
    });

    test('approved: Pay and Reopen; no Approve, no Delete', () {
      final a = _actions(_all, status: 'approved', run: _run('approved', draft: 0, approved: 2));
      expect([a.pay, a.reopen], everyElement(isTrue));
      expect([a.approve, a.delete, a.regenerate, a.prepare], everyElement(isFalse));
      expect(a.primary, 'pay');
      expect(a.exportBankAdvice, isTrue);
    });

    test('approved but already part-paid cannot be reopened', () {
      final a = _actions(_all, status: 'approved', run: _run('approved', draft: 0, approved: 1, paid: 1));
      expect(a.reopen, isFalse);
      expect(a.pay, isTrue);
    });

    test('paid: only next month and the documents', () {
      final a = _actions(_all, status: 'paid', run: _run('paid', draft: 0, paid: 3, held: 0));
      expect(a.nextMonth, isTrue);
      expect(a.primary, 'next');
      expect([a.approve, a.pay, a.reopen, a.regenerate, a.delete, a.prepare], everyElement(isFalse));
      expect([a.exportPayslips, a.exportBankAdvice], everyElement(isTrue));
    });

    test('while the run is still loading nothing is offered (the server decides what is possible)', () {
      expect(_actions(_all, status: 'draft').any, isFalse);
    });
  });

  group('permission gating', () {
    test('payroll:view alone can look but not start anything', () {
      final none = _actions(_viewOnly);
      expect(none.prepare, isFalse);
      expect(none.note, isNotNull);
      final draft = _actions(_viewOnly, status: 'draft', run: _run('draft'));
      expect(draft.any, isFalse);
      final approved = _actions(_viewOnly, status: 'approved', run: _run('approved', draft: 0, approved: 2));
      expect(approved.any, isFalse);
    });

    test('each action needs its own permission', () {
      const approverOnly = PayrollAccess(view: true, approve: true);
      final draft = _actions(approverOnly, status: 'draft', run: _run('draft'));
      expect((draft.approve, draft.regenerate, draft.delete), (true, false, false), reason: 'prepare / delete need payroll:create');
      const creatorOnly = PayrollAccess(view: true, create: true);
      final d2 = _actions(creatorOnly, status: 'draft', run: _run('draft'));
      expect((d2.approve, d2.regenerate, d2.delete), (false, true, true));
      final a2 = _actions(creatorOnly, status: 'approved', run: _run('approved', draft: 0, approved: 2));
      expect((a2.pay, a2.reopen), (false, false), reason: 'pay / reopen need payroll:approve');
    });

    test('the downloads need payroll:export', () {
      const noExport = PayrollAccess(view: true, create: true, edit: true, approve: true);
      final a = _actions(noExport, status: 'approved', run: _run('approved', draft: 0, approved: 2));
      expect([a.exportPayslips, a.exportBankAdvice], everyElement(isFalse));
      expect(a.pay, isTrue);
    });

    test('access comes from the permissions of /auth/me', () {
      final me = meWith('principal', payrollAll);
      final access = PayrollAccess.of(me);
      expect((access.view, access.create, access.edit, access.approve, access.export), (true, true, true, true, true));
      final teacher = PayrollAccess.of(meWith('teacher', const {}));
      expect(teacher.view, isFalse);
      expect((teacher.create, teacher.edit, teacher.approve, teacher.export), (false, false, false, false));
      expect(PayrollAccess.of(null).view, isFalse);
      final accountant = PayrollAccess.of(meWith('principal', const {'payroll:view': 'school', 'payroll:approve': 'school'}));
      expect((accountant.view, accountant.approve, accountant.create, accountant.export), (true, true, false, false));
    });
  });

  group('editing a payslip', () {
    test('loss of pay and holds change only on a draft run, for a draft or held payslip, with payroll:edit', () {
      bool can(PayrollAccess a, RunStatus run, SlipStatus s) => canEditPayslip(access: a, runStatus: run, status: s);
      expect(can(_all, RunStatus.draft, SlipStatus.draft), isTrue);
      expect(can(_all, RunStatus.draft, SlipStatus.held), isTrue);
      expect(can(_all, RunStatus.draft, SlipStatus.approved), isFalse);
      expect(can(_all, RunStatus.approved, SlipStatus.approved), isFalse);
      expect(can(_all, RunStatus.approved, SlipStatus.draft), isFalse);
      expect(can(_all, RunStatus.paid, SlipStatus.paid), isFalse);
      expect(can(_viewOnly, RunStatus.draft, SlipStatus.draft), isFalse);
    });

    test('loss of pay moves in half days and stays between 0 and the working days', () {
      expect(stepLossOfPay(1, .5, 26), 1.5);
      expect(stepLossOfPay(1.5, -.5, 26), 1);
      expect(stepLossOfPay(0, -.5, 26), 0);
      expect(stepLossOfPay(26, .5, 26), 26);
      expect(stepLossOfPay(25.5, .5, 25.5), 25.5);
      expect(stepLossOfPay(1, 1, 0), 0);
      expect(maxLossOfPay(25.5), 25.5);
      expect(maxLossOfPay(-1), 0);
    });
  });

  group('the month', () {
    test('recent months, newest first, never ahead of the present', () {
      final months = payrollMonths(DateTime(2026, 11, 23), back: 13);
      expect(months.first, DateTime(2026, 11));
      expect(months[2], DateTime(2026, 9));
      expect(months.last, DateTime(2025, 10));
      expect(months, hasLength(14));
      expect(isFutureMonth(DateTime(2026, 12), DateTime(2026, 11, 23)), isTrue);
      expect(isFutureMonth(DateTime(2026, 11), DateTime(2026, 11, 23)), isFalse);
    });

    test('the sentence under the stepper follows the state', () {
      final prepare = runActions(access: _all, overview: _overview(), run: null, futureMonth: false);
      expect(runLead(month: DateTime(2026, 11), overview: _overview(), run: null, actions: prepare), startsWith('Create a payslip for every staff member'));
      expect(runLead(month: DateTime(2026, 11), overview: _overview(missingSalary: 2), run: null, actions: prepare), contains('2 staff members without a salary will be left out'));
      final run = _run('draft');
      final draft = runActions(access: _all, overview: _overview(status: 'draft'), run: run, futureMonth: false);
      expect(runLead(month: DateTime(2026, 11), overview: _overview(status: 'draft'), run: run, actions: draft), allOf(contains('3 payslips ready to review'), contains('1 on hold will stay on hold')));
      final paid = _run('paid', draft: 0, paid: 3, held: 0);
      expect(runLead(month: DateTime(2026, 11), overview: _overview(status: 'paid'), run: paid, actions: const RunActions()), contains('All salaries for November 2026 were paid on 30 Nov 2026'));
    });

    test('the big button says what it does', () {
      final draft = runActions(access: _all, overview: _overview(status: 'draft'), run: _run('draft'), futureMonth: false);
      expect(primaryLabel(actions: draft, month: DateTime(2026, 11), run: _run('draft')), 'Approve 2 payslips');
      final approved = runActions(access: _all, overview: _overview(status: 'approved'), run: _run('approved', draft: 0, approved: 2), futureMonth: false);
      expect(primaryLabel(actions: approved, month: DateTime(2026, 11), run: _run('approved', draft: 0, approved: 2)), 'Mark 2 payslips as paid');
      final none = runActions(access: _all, overview: _overview(), run: null, futureMonth: false);
      expect(primaryLabel(actions: none, month: DateTime(2026, 11), run: null), 'Prepare payroll for November');
      expect(primaryLabel(actions: const RunActions(), month: DateTime(2026, 11), run: null), isNull);
    });
  });

  group('staff leave: allowance and loss of pay wording', () {
    final casual = LeaveBalanceLine.fromJson({'leaveType': 'casual', 'approvedDays': 14, 'pendingDays': 1, 'allowanceDays': 12, 'remainingDays': 0, 'unpaidDays': 2, 'pendingUnpaidDays': 1});
    final sick = LeaveBalanceLine.fromJson({'leaveType': 'sick', 'approvedDays': 3, 'pendingDays': 0, 'allowanceDays': 10, 'remainingDays': 7, 'unpaidDays': 0, 'pendingUnpaidDays': 0});
    final unpaid = LeaveBalanceLine.fromJson({'leaveType': 'unpaid', 'approvedDays': 1, 'pendingDays': 0, 'allowanceDays': null, 'remainingDays': null, 'unpaidDays': 1, 'pendingUnpaidDays': 0});

    test('facts per type', () {
      expect(balanceFacts(sick), ['3 of 10 days used', '7 left']);
      expect(balanceFacts(casual), ['14 of 12 days used', '0 left', '1 waiting', '2 loss of pay']);
      expect(balanceFacts(unpaid), ['1 day taken']);
      expect(allowanceUsed(sick), closeTo(.3, 1e-9));
      expect(allowanceUsed(casual), 1, reason: 'more than the allowance shows as full');
      expect(allowanceUsed(unpaid), isNull);
    });

    test('the loss-of-pay summary', () {
      StaffLeaveBalance b(int unpaid, int pending) => StaffLeaveBalance.fromJson({'byType': [], 'unpaidDays': unpaid, 'pendingUnpaidDays': pending});
      expect(lossOfPaySummary(b(0, 0)), isNull);
      expect(lossOfPaySummary(b(3, 0)), '3 days this year');
      expect(lossOfPaySummary(b(1, 2)), '1 day this year, 2 days more if the waiting requests are approved');
      expect(lossOfPaySummary(b(0, 1)), '1 day more if the waiting requests are approved');
    });

    test('the hint under the leave kinds', () {
      final balance = StaffLeaveBalance.fromJson({
        'byType': [
          {'leaveType': 'casual', 'approvedDays': 3, 'pendingDays': 1, 'allowanceDays': 12, 'remainingDays': 9},
          {'leaveType': 'other', 'approvedDays': 1, 'pendingDays': 0, 'allowanceDays': null, 'remainingDays': null},
        ],
      });
      expect(LeaveAllowanceHint.textFor(LeaveType.casual, balance), '9 paid days left of 12 this year (1 waiting for a decision).');
      expect(LeaveAllowanceHint.textFor(LeaveType.other, balance), isNull, reason: 'no allowance: nothing to count');
      expect(LeaveAllowanceHint.textFor(LeaveType.sick, balance), isNull, reason: 'not in the balance');
      expect(LeaveAllowanceHint.textFor(LeaveType.casual, null), isNull);
      expect(LeaveAllowanceHint.textFor(LeaveType.unpaid, null), contains('always without salary'));
    });

    test('the line under the dates when nothing is loss of pay', () {
      LeavePreview p({int days = 3, int? allowance, int? left}) => LeavePreview.fromJson({'leaveType': 'casual', 'days': days, 'unpaidDays': 0, 'allowanceDays': allowance, 'remainingDays': left, 'warning': null});
      expect(LeavePreviewNote.paidLine(p(allowance: 12, left: 9)), '3 school days, all paid. You have 9 paid days left of 12 this year.');
      expect(LeavePreviewNote.paidLine(p()), '3 school days, all paid.');
      expect(LeavePreviewNote.paidLine(p(days: 0)), contains('No school days'));
    });

    test('the form still validates like before for the new kind', () {
      expect(validateLeaveForm(type: LeaveType.unpaid, from: DateTime(2026, 11, 2), to: DateTime(2026, 11, 2), reason: 'Personal work', today: DateTime(2026, 11, 1)), isEmpty);
    });
  });

  group('"Salary paid" notification', () {
    const id = '01a15f30-0fbd-744b-ad80-6a39209c98d9';

    test('its route opens the payslip, from the inbox and from a push tap', () {
      final n = AppNotification.fromJson({'id': 'n1', 'type': 'system.payroll_paid', 'category': 'system', 'title': 'Salary paid', 'body': 'Your salary for November 2026 has been paid.', 'read': false, 'data': {'month': '2026-11-01', 'route': '/payroll/me/payslips/$id'}});
      expect(mapServerRoute(n.route), '/payroll/me/payslips/$id');
      expect(isSafeRoute('/payroll/me/payslips/$id'), isTrue);
    });

    test('only my payslips open; the office payroll and odd paths do not', () {
      expect(mapServerRoute('/payroll/me/payslips'), '/payroll/me/payslips');
      for (final bad in ['/payroll', '/payroll/runs/abc', '/payroll/me/payslips/../runs', '/payroll/me/payslips/a', '/payroll/me/payslips/$id/pdf', '/payroll/payslips/$id']) {
        expect(mapServerRoute(bad), isNull, reason: bad);
      }
    });
  });
}
