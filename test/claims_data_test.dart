import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/claims.dart';
import 'package:schoolsync/data/repositories/claims_repository.dart';
import 'package:schoolsync/data/repositories/files_repository.dart';

import 'claims_support.dart';
import 'support/fake_api.dart';

void main() {
  group('parsing', () {
    test('a claim with lines, receipts, warnings, timeline and what the caller may do', () {
      final d = ClaimDetail.fromJson(claimDetailJson(
        status: 'approved',
        approved: 115000,
        decisionNote: 'Fine, return fare only.',
        warnings: [
          {'code': 'OVER_LIMIT', 'message': 'Travel is over its limit', 'lineIndex': null},
          {'code': 'DUPLICATE', 'message': 'Line 2 looks like a line already claimed', 'lineIndex': 1},
        ],
        can: {'pay': true},
      ));
      expect(d.claimNo, 'EC-2026-0001');
      expect(d.status, ClaimStatus.approved);
      expect(d.totalMinor, 125000);
      expect(d.approvedMinor, 115000);
      expect(d.reduced, isTrue);
      expect(d.claimDate, DateTime(2026, 11, 10));
      expect(d.event, 'Science fair, Chennai');
      expect(d.lines, hasLength(2));
      expect(d.lines[0].approvedMinor, 90000);
      expect(d.lines[0].reduced, isTrue);
      expect(d.lines[1].reduced, isFalse);
      expect(d.lines[0].receipts.single.isImage, isTrue);
      expect(d.lines[1].receipts.single.isPdf, isTrue);
      expect(d.claimWarnings.single.code, 'OVER_LIMIT');
      expect(d.warningsFor(1).single.code, 'DUPLICATE');
      expect(d.warningsFor(0), isEmpty);
      expect(d.timeline.map((e) => e.kind), ['created', 'submitted']);
      expect(d.decisionNote, 'Fine, return fare only.');
      expect(d.decidedByName, 'Meena Iyer');
      expect(d.can.pay, isTrue);
      expect(d.can.approve, isFalse);
      expect(d.can.any, isTrue);
    });

    test('a list row, a claim on a salary month, and unknown values do not break parsing', () {
      final c = ClaimSummary.fromJson(claimRow(status: 'approved', approved: 125000, salaryMonth: '2026-12', payMode: 'with_salary'));
      expect(c.onSalary, isTrue);
      expect(c.payMode, ClaimPayMode.withSalary);
      expect(c.amountMinor, 125000, reason: 'once decided the approved amount is the one that counts');
      expect(ClaimSummary.fromJson(claimRow(status: 'submitted')).amountMinor, 125000);
      expect(ClaimSummary.fromJson({'id': 'x', 'status': 'from-the-future'}).status, ClaimStatus.draft);
      expect(ClaimPayMode.parse('cheque'), ClaimPayMode.cheque);
      expect(ClaimPayMode.parse('bitcoin'), isNull);
    });

    test('categories and the overview of an approver, of accounts and of a plain staff member', () {
      final cats = ClaimCategory.list(claimCategoriesJson);
      expect(cats.map((c) => c.name), ['Travel', 'Food', 'Other']);
      expect(cats.first.limitMinor, 500000);
      expect(cats.last.requiresReceipt, isFalse);

      final approver = ClaimOverview.fromJson(overviewJson(approver: true));
      expect(approver.waiting!.count, 5);
      expect(approver.waiting!.amountMinor, 1240000);
      expect(approver.ready, isNull);
      expect(approver.paid.amountMinor, 900000);

      final accounts = ClaimOverview.fromJson(overviewJson(accounts: true));
      expect(accounts.ready!.count, 3);
      expect(accounts.withSalary!.count, 1);
      expect(accounts.waiting, isNull);

      final plain = ClaimOverview.fromJson(overviewJson());
      expect(plain.hasApproverBlock, isFalse);
      expect(plain.hasAccountsBlock, isFalse);
      expect(plain.drafts.count, 1);
    });

    test('a bulk payment with a skipped claim', () {
      final r = ClaimBulkPayResult.fromJson({
        'paid': 2,
        'scheduled': 1,
        'skipped': [
          {'id': 'c3', 'claimNo': 'EC-2026-0003', 'code': 'NO_SALARY', 'message': 'Asha has no salary set up yet'},
        ],
      });
      expect(r.done, 3);
      expect(r.skipped.single.code, 'NO_SALARY');
      expect(r.skipped.single.claimNo, 'EC-2026-0003');
    });
  });

  group('what is sent', () {
    late FakeApi api;
    late ClaimsRepository repo;

    setUp(() {
      api = claimsApi(approver: true, accounts: true);
      repo = ClaimsRepository(clientFor(api));
    });

    test('my claims: status and search, with the cursor of the next page', () async {
      api.on('GET /claims', claimPage([claimRow(mine: true)], next: 'cur-2'));
      final page = await repo.mine(status: ClaimStatus.draft, q: ' fair ', cursor: 'cur-1');
      expect(page.items.single.claimNo, 'EC-2026-0001');
      expect(page.nextCursor, 'cur-2');
      final q = api.find('GET', '/claims')!.query;
      expect(q['status'], 'draft');
      expect(q['q'], 'fair');
      expect(q['cursor'], 'cur-1');
      expect(q['limit'], 20);
    });

    test('the queue: waiting by default, accounts\' ready-to-pay list, no empty search', () async {
      await repo.queue();
      expect(api.find('GET', '/claims/queue')!.query, {'limit': 20, 'status': 'submitted'});
      await repo.queue(status: 'approved', salary: 'none', q: '');
      final q = api.requests.last.query;
      expect(q['status'], 'approved');
      expect(q['salary'], 'none');
      expect(q.containsKey('q'), isFalse);
    });

    test('a new claim: lines with money in minor units and the uploaded receipt ids, saved and sent in one step', () async {
      api.on('POST /claims', claimDetailJson(status: 'submitted', mine: true), status: 201);
      final input = ClaimInput(
        title: ' Science fair travel ',
        claimDate: DateTime(2026, 11, 10),
        event: '',
        submit: true,
        lines: [
          ClaimLineInput(date: DateTime(2026, 11, 8), categoryId: 'cat-travel', description: 'Bus tickets', amountMinor: 100000, vendor: 'TNSTC', billNo: ' ', receiptFileIds: ['f1', 'f3']),
        ],
      );
      final saved = await repo.create(input);
      expect(saved.status, ClaimStatus.submitted);
      final body = api.find('POST', '/claims')!.body as Map;
      expect(body['title'], 'Science fair travel');
      expect(body['claimDate'], '2026-11-10');
      expect(body['event'], isNull, reason: 'an empty text is sent as null so an edit can clear it');
      expect(body['submit'], isTrue);
      final line = (body['lines'] as List).single as Map;
      expect(line, {'date': '2026-11-08', 'categoryId': 'cat-travel', 'description': 'Bus tickets', 'amountMinor': 100000, 'vendor': 'TNSTC', 'receiptFileIds': ['f1', 'f3']});
    });

    test('an edit replaces the lines (PATCH); a draft is not sent unless asked', () async {
      api.on('PATCH /claims/c1', claimDetailJson(status: 'draft', mine: true));
      await repo.update('c1', ClaimInput(title: 'Again', lines: [ClaimLineInput(date: DateTime(2026, 11, 8), categoryId: 'cat-food', description: 'Lunch', amountMinor: 25000)]));
      final body = api.find('PATCH', '/claims/c1')!.body as Map;
      expect(body.containsKey('submit'), isFalse);
      expect(((body['lines'] as List).single as Map)['receiptFileIds'], isEmpty);
    });

    test('submit, take back and delete a draft', () async {
      api.on('POST /claims/c1/submit', claimDetailJson(mine: true));
      api.on('POST /claims/c1/withdraw', claimDetailJson(status: 'draft', mine: true));
      api.on('DELETE /claims/c1', {'ok': true});
      await repo.submit('c1');
      await repo.withdraw('c1');
      await repo.delete('c1');
      expect(api.count('POST', '/claims/c1/submit'), 1);
      expect(api.count('POST', '/claims/c1/withdraw'), 1);
      expect(api.count('DELETE', '/claims/c1'), 1);
    });

    test('approve: only the changed lines are listed (the rest are approved in full); reject and send back carry the reason', () async {
      api.on('POST /claims/c1/approve', claimDetailJson(status: 'approved', approved: 115000));
      api.on('POST /claims/c1/reject', claimDetailJson(status: 'rejected'));
      api.on('POST /claims/c1/return', claimDetailJson(status: 'returned'));
      await repo.approve('c1', note: ' ok ', lines: const [ClaimLineDecision(lineId: 'l1', approvedMinor: 90000, reason: 'Return fare only')]);
      expect(api.find('POST', '/claims/c1/approve')!.body, {
        'note': 'ok',
        'lines': [
          {'lineId': 'l1', 'approvedMinor': 90000, 'reason': 'Return fare only'},
        ],
      });
      await repo.approve('c1');
      expect(api.requests.last.body, <String, dynamic>{}, reason: 'a plain approval sends nothing but is still a valid body');
      await repo.reject('c1', note: ' Not for the school ');
      expect(api.find('POST', '/claims/c1/reject')!.body, {'note': 'Not for the school'});
      await repo.returnClaim('c1', note: 'Add the bill');
      expect(api.find('POST', '/claims/c1/return')!.body, {'note': 'Add the bill'});
    });

    test('pay: bank takes a day and a reference; with salary takes the month and no day', () async {
      api.on('POST /claims/c1/pay', claimDetailJson(status: 'paid'));
      await repo.pay('c1', ClaimPayInput(mode: ClaimPayMode.bank, paidOn: DateTime(2026, 11, 20), reference: ' UTR123 '));
      expect(api.find('POST', '/claims/c1/pay')!.body, {'mode': 'bank', 'paidOn': '2026-11-20', 'reference': 'UTR123'});
      await repo.pay('c1', ClaimPayInput(mode: ClaimPayMode.withSalary, paidOn: DateTime(2026, 11, 20), month: '2026-12'));
      expect(api.requests.last.body, {'mode': 'with_salary', 'month': '2026-12'});
      await repo.pay('c1', ClaimPayInput(mode: ClaimPayMode.cash, paidOn: DateTime(2026, 11, 20), month: '2026-12'));
      expect(api.requests.last.body, {'mode': 'cash', 'paidOn': '2026-11-20'}, reason: 'a month only means something with the salary');
    });

    test('bulk pay sends the ids with the payment; unschedule takes it off the salary', () async {
      api.on('POST /claims/bulk-pay', {'paid': 2, 'scheduled': 0, 'skipped': <Object>[]});
      api.on('POST /claims/c1/unschedule', claimDetailJson(status: 'approved'));
      final r = await repo.bulkPay(['c1', 'c2'], ClaimPayInput(mode: ClaimPayMode.cheque, paidOn: DateTime(2026, 11, 20), reference: '000123'));
      expect(r.paid, 2);
      expect(api.find('POST', '/claims/bulk-pay')!.body, {'mode': 'cheque', 'paidOn': '2026-11-20', 'reference': '000123', 'ids': ['c1', 'c2']});
      await repo.unschedule('c1');
      expect(api.count('POST', '/claims/c1/unschedule'), 1);
    });

    test('a receipt is uploaded first with the purpose claim_receipt', () async {
      api.on('POST /files', {'id': 'f-new', 'name': 'bill.jpg', 'mimeType': 'image/jpeg', 'sizeBytes': 3});
      final file = tempFile('bill.jpg', [1, 2, 3]);
      final a = await FilesRepository(clientFor(api)).upload(file.path, name: 'bill.jpg', purpose: 'claim_receipt');
      expect(api.find('POST', '/files')!.query['purpose'], 'claim_receipt');
      expect(a.fileId, 'f-new');
      expect(a.mimeType, 'image/jpeg');
    });

    test('server errors keep their code', () async {
      api.on('POST /claims/c1/approve', {'title': 'Forbidden', 'code': 'OWN_CLAIM', 'status': 403, 'detail': 'You cannot decide your own claim.'}, status: 403);
      await expectLater(repo.approve('c1'), throwsA(isA<AppException>().having((e) => e.code, 'code', 'OWN_CLAIM').having((e) => e.kind, 'kind', ErrorKind.forbidden)));
    });
  });
}
