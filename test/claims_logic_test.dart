import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/claims.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/claims/claims_access.dart';
import 'package:schoolsync/features/claims/claims_logic.dart';

import 'claims_support.dart';

final _today = DateTime(2026, 11, 23);
const _cats = [
  ClaimCategory(id: 'travel', name: 'Travel', limitMinor: 500000, requiresReceipt: true),
  ClaimCategory(id: 'food', name: 'Food', requiresReceipt: true),
  ClaimCategory(id: 'other', name: 'Other', requiresReceipt: false),
  ClaimCategory(id: 'old', name: 'Retired', isActive: false),
];
const _receipt = ReceiptDraft(fileId: 'f1', name: 'bill.jpg', mimeType: 'image/jpeg');

LineDraft _line({String cat = 'travel', String amount = '450', DateTime? date, String desc = 'Bus tickets', List<ReceiptDraft> receipts = const [_receipt]}) => LineDraft(date: date ?? DateTime(2026, 11, 20), categoryId: cat, description: desc, amount: amount, receipts: receipts);

ClaimErrors _check(ClaimDraft d, {bool submit = true, ClaimsSettings settings = const ClaimsSettings()}) => validateClaim(d, categories: _cats, settings: settings, submit: submit, today: _today);

AppException _api(String code, {int status = 422, String? detail}) => AppException.from(DioException(
  requestOptions: RequestOptions(path: '/claims'),
  response: Response(requestOptions: RequestOptions(path: '/claims'), statusCode: status, data: {'title': 'x', 'code': code, 'status': status, 'detail': ?detail}),
  type: DioExceptionType.badResponse,
));

void main() {
  group('amounts', () {
    test('what people type becomes minor units, or nothing', () {
      expect(parseAmountMinor('450'), 45000);
      expect(parseAmountMinor('1,250.50'), 125050);
      expect(parseAmountMinor(' ₹ 80 '), 8000);
      expect(parseAmountMinor('0.5'), 50);
      expect(parseAmountMinor('12.'), 1200);
      expect(parseAmountMinor('.5'), isNull);
      expect(parseAmountMinor('0'), isNull);
      expect(parseAmountMinor('-5'), isNull);
      expect(parseAmountMinor('12.345'), isNull, reason: 'more than two decimals');
      expect(parseAmountMinor('abc'), isNull);
      expect(parseAmountMinor(''), isNull);
      expect(parseAmountMinor('9999999999999'), isNull, reason: 'beyond what the server allows');
    });

    test('and back into a field', () {
      expect(amountFieldText(125050), '1250.50');
      expect(amountFieldText(125000), '1250');
      expect(amountFieldText(5), '0.05');
    });

    test('months read as words and the pay month choices run from last month to three ahead', () {
      expect(monthLabel('2026-03'), 'March 2026');
      expect(monthLabel(null), '');
      expect(payMonthChoices(DateTime(2026, 11, 23)), ['2026-10', '2026-11', '2026-12', '2027-01', '2027-02']);
      expect(payMonthChoices(DateTime(2026, 1, 5)).first, '2025-12');
    });
  });

  group('the claim form', () {
    test('a complete claim passes, as a draft and when sent', () {
      final d = ClaimDraft(title: 'Science fair travel', claimDate: _today, lines: [_line()]);
      expect(_check(d, submit: false).isEmpty, isTrue);
      expect(_check(d).isEmpty, isTrue);
    });

    test('an empty form needs a title and an expense', () {
      final e = _check(const ClaimDraft());
      expect(e.fields.keys, containsAll(['title', 'lines']));
      final e2 = _check(const ClaimDraft(title: 'Trip', lines: [LineDraft()]));
      expect(e2.lines[0]!.keys, containsAll(['date', 'category', 'description', 'amount']));
    });

    test('a receipt is needed to SEND where the category asks for one, never to save a draft', () {
      final d = ClaimDraft(title: 'Science fair travel', lines: [_line(receipts: const [])]);
      expect(_check(d, submit: false).isEmpty, isTrue);
      expect(_check(d).lines[0]!['receipts'], contains('Travel needs a receipt'));
      // a category that does not need one
      expect(_check(ClaimDraft(title: 'Science fair travel', lines: [_line(cat: 'other', receipts: const [])])).isEmpty, isTrue);
    });

    test('amounts must be real, positive money', () {
      for (final bad in ['', '0', 'x', '12.345', '-1']) {
        expect(_check(ClaimDraft(title: 'Trip abc', lines: [_line(amount: bad)])).lines[0]!['amount'], isNotNull, reason: 'amount "$bad"');
      }
      expect(_check(ClaimDraft(title: 'Trip abc', lines: [_line(amount: '12.50')])).isEmpty, isTrue);
    });

    test('dates: not in the future; sending also refuses what is older than the school allows', () {
      final future = ClaimDraft(title: 'Trip abc', lines: [_line(date: DateTime(2026, 11, 24))]);
      expect(_check(future, submit: false).lines[0]!['date'], contains('future'));
      final old = ClaimDraft(title: 'Trip abc', lines: [_line(date: DateTime(2026, 6, 1))]);
      expect(_check(old, submit: false).isEmpty, isTrue, reason: 'an old draft can still be saved');
      expect(_check(old).lines[0]!['date'], contains('90 days'));
      expect(_check(old, settings: const ClaimsSettings(maxClaimAgeDays: 365)).isEmpty, isTrue);
      expect(_check(ClaimDraft(title: 'Trip abc', claimDate: DateTime(2026, 12, 1), lines: [_line()])).fields['claimDate'], isNotNull);
    });

    test('a retired category cannot be used', () {
      expect(_check(ClaimDraft(title: 'Trip abc', lines: [_line(cat: 'old')])).lines[0]!['category'], contains('no longer used'));
    });

    test('a category limit is a warning, or a hard stop when the school says so', () {
      final d = ClaimDraft(title: 'Trip abc', lines: [_line(amount: '3000'), _line(amount: '2500')]);
      expect(limitOverruns(d, _cats), {'travel': 550000});
      expect(_check(d).isEmpty, isTrue, reason: 'only a warning: the claim goes through');
      final hard = _check(d, settings: const ClaimsSettings(enforceLimits: true));
      expect(hard.lines[0]!['amount'], contains('limited to'));
      expect(_check(d, submit: false, settings: const ClaimsSettings(enforceLimits: true)).isEmpty, isTrue, reason: 'a draft can always be saved');
      expect(limitOverruns(ClaimDraft(title: 'x', lines: [_line(amount: '5000')]), _cats), isEmpty, reason: 'exactly at the limit is fine');
    });

    test('the draft becomes the wire form, and totals add up the lines that are valid so far', () {
      final d = ClaimDraft(title: ' Trip abc ', claimDate: _today, event: '', lines: [_line(amount: '1,250.50'), _line(cat: 'food', amount: 'oops')]);
      expect(d.totalMinor, 125050);
      final ok = ClaimDraft(title: ' Trip abc ', claimDate: _today, lines: [_line(amount: '1,250.50')]);
      final json = buildClaimInput(ok, submit: true).toJson();
      expect(json['submit'], isTrue);
      expect(((json['lines'] as List).single as Map)['amountMinor'], 125050);
      expect(((json['lines'] as List).single as Map)['receiptFileIds'], ['f1']);
    });

    test('an existing claim fills the form again, receipts included', () {
      final d = ClaimDraft.fromDetail(ClaimDetail.fromJson(claimDetailJson(mine: true, status: 'returned')));
      expect(d.title, 'Science fair travel');
      expect(d.lines, hasLength(2));
      expect(d.lines[0].amount, '1000');
      expect(d.lines[0].receipts.single.fileId, 'f1');
      expect(d.lines[0].receipts.single.isImage, isTrue);
      expect(d.lines[1].receipts.single.isPdf, isTrue);
    });
  });

  group('approving', () {
    final lines = [
      const ApprovalLineDraft(lineId: 'l1', claimedMinor: 100000, amount: '1000'),
      const ApprovalLineDraft(lineId: 'l2', claimedMinor: 25000, amount: '250'),
    ];

    test('untouched lines are approved in full: nothing is listed', () {
      final c = checkApproval(lines);
      expect(c.ok, isTrue);
      expect(c.decisions, isEmpty);
      expect(c.totalMinor, 125000);
    });

    test('a reduced line needs a reason and is listed with its amount', () {
      var l = [lines[0].copyWith(amount: '900'), lines[1]];
      var c = checkApproval(l);
      expect(c.errors[0]!['reason'], contains('reduced'));
      l = [lines[0].copyWith(amount: '900', reason: 'Return fare only'), lines[1]];
      c = checkApproval(l);
      expect(c.ok, isTrue);
      expect(c.decisions.single.lineId, 'l1');
      expect(c.decisions.single.approvedMinor, 90000);
      expect(c.totalMinor, 115000);
    });

    test('0 or an empty field rejects the line, with a reason', () {
      expect(checkApproval([lines[0].copyWith(amount: '0'), lines[1]]).errors[0]!['reason'], contains('rejected'));
      expect(checkApproval([lines[0].copyWith(amount: '', reason: 'Not for school'), lines[1]]).decisions.single.approvedMinor, 0);
    });

    test('never more than was claimed, and not an amount nobody can read', () {
      expect(checkApproval([lines[0].copyWith(amount: '1500'), lines[1]]).errors[0]!['amount'], contains('more than'));
      expect(checkApproval([lines[0].copyWith(amount: 'a lot'), lines[1]]).errors[0]!['amount'], isNotNull);
    });

    test('rejecting every line is not an approval', () {
      final c = checkApproval([lines[0].copyWith(amount: '0', reason: 'No'), lines[1].copyWith(amount: '0', reason: 'No')]);
      expect(c.ok, isFalse);
      expect(c.general, contains('Use Reject'));
    });
  });

  group('paying', () {
    test('a bank, cash or cheque payment needs a day that is not in the future; with salary needs none', () {
      expect(validatePayment(mode: ClaimPayMode.bank, paidOn: DateTime(2026, 11, 20), today: _today), isNull);
      expect(validatePayment(mode: ClaimPayMode.cash, paidOn: DateTime(2026, 11, 24), today: _today), contains('future'));
      expect(validatePayment(mode: ClaimPayMode.cheque, today: _today), isNotNull);
      expect(validatePayment(mode: ClaimPayMode.withSalary, today: _today), isNull);
      expect(validatePayment(mode: ClaimPayMode.bank, paidOn: _today, reference: 'x' * 121, today: _today), contains('120'));
    });
  });

  group('the buttons follow `can`', () {
    test('a claimant\'s draft: send is the main button; edit, delete follow', () {
      final bar = ClaimActionBar.from(const ClaimCan(edit: true, submit: true, delete: true));
      expect(bar.primary, ClaimAction.submit);
      expect(bar.secondary, [ClaimAction.edit, ClaimAction.delete]);
    });

    test('a submitted claim of mine can only be taken back', () {
      final bar = ClaimActionBar.from(const ClaimCan(withdraw: true));
      expect(bar.primary, isNull);
      expect(bar.secondary, [ClaimAction.withdraw]);
    });

    test('a returned claim: edit is the main button when it cannot be sent as it is', () {
      final bar = ClaimActionBar.from(const ClaimCan(edit: true));
      expect(bar.primary, ClaimAction.edit);
      expect(bar.secondary, isEmpty);
    });

    test('an approver: approve, with send back and reject beside it', () {
      final bar = ClaimActionBar.from(const ClaimCan(approve: true, reject: true, returnClaim: true));
      expect(bar.primary, ClaimAction.approve);
      expect(bar.secondary, [ClaimAction.returnClaim, ClaimAction.reject]);
    });

    test('accounts: pay; a claim already on a salary can come off it', () {
      expect(ClaimActionBar.from(const ClaimCan(pay: true)).primary, ClaimAction.pay);
      final onSalary = ClaimActionBar.from(const ClaimCan(unschedule: true));
      expect(onSalary.primary, isNull);
      expect(onSalary.secondary, [ClaimAction.unschedule]);
    });

    test('nothing allowed, nothing shown', () {
      expect(ClaimActionBar.from(ClaimCan.none).isEmpty, isTrue);
      expect(ClaimActionBar.from(ClaimCan.none).all, isEmpty);
    });

    test('every action has words and an icon', () {
      for (final a in ClaimAction.values) {
        expect(claimActionLabel(a), isNotEmpty);
        expect(claimActionIcon(a), isNotNull);
      }
    });
  });

  group('status', () {
    ClaimSummary of(String status, {String? salary}) => ClaimSummary.fromJson(claimRow(status: status, salaryMonth: salary));

    test('the words and tones', () {
      expect(claimStatusLabel(of('submitted')), 'Waiting');
      expect(claimStatusLabel(of('returned')), 'Returned');
      expect(claimStatusLabel(of('approved')), 'Approved');
      expect(claimStatusLabel(of('approved', salary: '2026-12')), 'On salary');
      expect(claimStatusTone(of('rejected')), StatusTone.danger);
      expect(claimStatusTone(of('approved')), StatusTone.success);
      expect(claimStatusTone(of('approved', salary: '2026-12')), StatusTone.info);
      expect(claimStatusTone(of('draft')), StatusTone.neutral);
    });

    test('the payment line', () {
      expect(claimPaymentLine(of('approved', salary: '2026-12')), contains('December 2026'));
      final paid = ClaimSummary.fromJson(claimRow(status: 'paid', payMode: 'bank', paidOn: '2026-11-20'));
      expect(claimPaymentLine(paid, reference: 'UTR9'), 'Paid on 20 Nov 2026 by bank transfer. Reference UTR9');
      expect(claimPaymentLine(of('submitted')), isNull);
    });
  });

  group('errors in plain words', () {
    test('the claim codes', () {
      expect(claimsError(_api('OWN_CLAIM', status: 403)), 'You cannot approve or pay your own claim. Someone else has to do it.');
      expect(claimsError(_api('ALREADY_PAID', status: 409)), contains('already been paid'));
      expect(claimsError(_api('ALREADY_SCHEDULED', status: 409)), contains('Take it off the salary'));
      expect(claimsError(_api('RUN_LOCKED', status: 409)), contains('payroll is already approved or paid'));
      expect(claimsError(_api('NO_STAFF_PROFILE')), contains('not linked to a staff record'));
      expect(claimsError(_api('NO_SALARY')), contains('no salary'));
    });

    test('the server names the line when it can', () {
      expect(claimsError(_api('RECEIPT_REQUIRED', detail: 'Line 2 (Travel) needs a receipt. Attach a photo or PDF.')), 'Line 2 (Travel) needs a receipt. Attach a photo or PDF.');
      expect(claimsError(_api('RECEIPT_REQUIRED')), contains('needs a receipt'));
      expect(claimsError(_api('OVER_LIMIT', detail: 'Travel is over its limit. Reduce it.')), 'Travel is over its limit. Reduce it.');
      expect(claimsError(_api('CLAIM_TOO_OLD')), contains('too old'));
    });

    test('anything else falls back to the app-wide wording, and stale states ask for a refresh', () {
      expect(claimsError(_api('FORBIDDEN', status: 403)), 'Your role does not allow this.');
      expect(isStaleClaimError(_api('NOT_SUBMITTED', status: 409)), isTrue);
      expect(isStaleClaimError(_api('ALREADY_PAID', status: 409)), isTrue);
      expect(isStaleClaimError(_api('OVER_LIMIT')), isFalse);
    });
  });

  group('who sees which tab', () {
    test('plain staff: only their own claims, and they may raise them', () {
      final a = ClaimsAccess.of(claimsMe('teacher'));
      expect(a.tabs, [ClaimsTab.mine]);
      expect(a.canRaise, isTrue);
      expect(a.canApprove, isFalse);
      expect(a.canPay, isFalse);
    });

    test('an approver also gets the queue; accounts also gets the payments; an administrator gets all three', () {
      expect(ClaimsAccess.of(claimsMe('principal')).tabs, [ClaimsTab.mine, ClaimsTab.approve]);
      expect(ClaimsAccess.of(claimsMe('accountant')).tabs, [ClaimsTab.mine, ClaimsTab.pay]);
      expect(ClaimsAccess.of(claimsMe('admin')).tabs, [ClaimsTab.mine, ClaimsTab.approve, ClaimsTab.pay]);
    });

    test('students and parents, and nobody signed in, get nothing', () {
      expect(ClaimsAccess.of(claimsMe('student')).any, isFalse);
      expect(ClaimsAccess.of(claimsMe('student')).tabs, isEmpty);
      expect(ClaimsAccess.of(null).any, isFalse);
    });

    test('approving needs the school-wide permission, not only the key', () {
      final m = claimsMe('teacher');
      final partial = m.copyWith(permissions: {...m.permissions, 'claims:approve': PermissionScope.own});
      expect(ClaimsAccess.of(partial).canApprove, isFalse);
    });

    test('the tab in a link', () {
      expect(ClaimsTab.parse('approve'), ClaimsTab.approve);
      expect(ClaimsTab.parse('pay'), ClaimsTab.pay);
      expect(ClaimsTab.parse('nonsense'), isNull);
      expect(ClaimsTab.parse(null), isNull);
    });
  });
}
