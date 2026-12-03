import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/realtime/topic_map.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/claims/claim_detail_screen.dart';
import 'package:schoolsync/features/claims/claim_form_screen.dart';
import 'package:schoolsync/features/claims/claims_access.dart';
import 'package:schoolsync/features/claims/claims_entry.dart';
import 'package:schoolsync/features/claims/claims_providers.dart';
import 'package:schoolsync/features/claims/claims_screen.dart';
import 'package:schoolsync/features/notifications/notifications_providers.dart';
import 'package:schoolsync/router/routes_claims.dart';

import 'claims_support.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';
import 'support/routed_harness.dart';

final _refProbe = Provider<Ref>((ref) => ref);

Future<void> _open(WidgetTester tester, FakeApi api, String role, Widget screen) async {
  phone(tester);
  await tester.pumpWidget(const SizedBox.shrink()); // a fresh app (and providers) when a test opens two screens
  await tester.pumpWidget(await appAround(api, claimsMe(role), screen));
  await settle(tester);
}

Finder _inDialog(String text) => find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('the claims screen shows only what the role may use', () {
    testWidgets('plain staff: their own claims, a New claim button, and the approvers\' queue is never asked for', (tester) async {
      final api = claimsApi();
      await _open(tester, api, 'teacher', const ClaimsScreen());
      expect(find.text('Expense claims'), findsOneWidget);
      expect(find.text('Stationery for labs'), findsOneWidget);
      expect(find.text('New claim'), findsOneWidget);
      expect(find.text('To approve'), findsNothing);
      expect(find.text('To pay'), findsNothing);
      expect(api.count('GET', '/claims/queue'), 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a person with a deep link to a tab they do not have lands on their own claims', (tester) async {
      final api = claimsApi();
      await _open(tester, api, 'teacher', const ClaimsScreen(initialTab: ClaimsTab.approve));
      expect(find.text('Stationery for labs'), findsOneWidget);
      expect(api.count('GET', '/claims/queue'), 0);
    });

    testWidgets('an approver gets My claims and To approve (with the count), not To pay', (tester) async {
      final api = claimsApi(approver: true);
      await _open(tester, api, 'principal', const ClaimsScreen());
      expect(find.text('My claims'), findsOneWidget);
      expect(find.text('To approve'), findsOneWidget);
      expect(find.text('To pay'), findsNothing);
      expect(find.text('5'), findsOneWidget, reason: 'five claims wait for a decision');
      expect(api.count('GET', '/claims/queue'), 0, reason: 'the queue loads when its tab opens');

      await tester.tap(find.text('To approve'));
      await settle(tester);
      expect(api.find('GET', '/claims/queue')!.query['status'], 'submitted');
      expect(find.text('Science fair travel'), findsOneWidget);
      expect(find.textContaining('Ravi Kumar'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget, reason: 'one tap approves');
    });

    testWidgets('accounts gets To pay, and its first list is "approved, nothing arranged yet"', (tester) async {
      final api = claimsApi(accounts: true, queue: [claimRow(status: 'approved', approved: 125000)]);
      await _open(tester, api, 'accountant', const ClaimsScreen(initialTab: ClaimsTab.pay));
      expect(find.text('To pay'), findsOneWidget);
      expect(find.text('To approve'), findsNothing);
      final q = api.find('GET', '/claims/queue')!.query;
      expect(q['status'], 'approved');
      expect(q['salary'], 'none');
      expect(find.text('Ready to pay'), findsWidgets);
    });

    testWidgets('a student has no expense claims at all', (tester) async {
      final api = claimsApi();
      await _open(tester, api, 'student', const ClaimsScreen());
      expect(find.text('No access'), findsOneWidget);
      expect(api.count('GET', '/claims'), 0);
      expect(api.count('GET', '/claims/overview'), 0);
    });

    testWidgets('an empty list says what to do, and a failed list can be retried', (tester) async {
      final api = claimsApi(mine: []);
      await _open(tester, api, 'teacher', const ClaimsScreen());
      expect(find.text('No claims yet'), findsOneWidget);
      expect(find.text('Raise a claim'), findsOneWidget);

      final bad = claimsApi();
      bad.on('GET /claims', {'title': 'Server error', 'code': 'INTERNAL', 'status': 500}, status: 500);
      await _open(tester, bad, 'teacher', const ClaimsScreen());
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('approving and rejecting from the queue', () {
    testWidgets('one tap approves the whole claim after a confirmation', (tester) async {
      final api = claimsApi(approver: true);
      api.on('POST /claims/c1/approve', claimDetailJson(status: 'approved', approved: 125000));
      await _open(tester, api, 'principal', const ClaimsScreen(initialTab: ClaimsTab.approve));
      await tester.tap(find.text('Approve'));
      await settle(tester);
      expect(find.text('Approve EC-2026-0001?'), findsOneWidget);
      await tester.tap(_inDialog('Approve'));
      await settle(tester);
      final call = api.find('POST', '/claims/c1/approve')!;
      expect(call.body, <String, dynamic>{});
      expect(find.text('EC-2026-0001 was approved.'), findsOneWidget);
    });

    testWidgets('a claim with something to check says so in the quick dialog', (tester) async {
      final api = claimsApi(approver: true, queue: [claimRow(warnings: 2)]);
      await _open(tester, api, 'principal', const ClaimsScreen(initialTab: ClaimsTab.approve));
      expect(find.text('2 to check'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      await settle(tester);
      expect(find.textContaining('2 things to check'), findsOneWidget);
      expect(find.text('Check lines'), findsOneWidget);
    });

    testWidgets('swiping left rejects, and the reason is required', (tester) async {
      final api = claimsApi(approver: true);
      api.on('POST /claims/c1/reject', claimDetailJson(status: 'rejected'));
      await _open(tester, api, 'principal', const ClaimsScreen(initialTab: ClaimsTab.approve));
      await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
      await settle(tester);
      expect(find.text('Reject EC-2026-0001?'), findsOneWidget);
      await tester.tap(_inDialog('Reject'));
      await settle(tester);
      expect(find.textContaining('Write a short reason'), findsOneWidget);
      expect(api.count('POST', '/claims/c1/reject'), 0);
      await tester.enterText(find.byType(TextField).last, 'Not for the school');
      await tester.tap(_inDialog('Reject'));
      await settle(tester);
      expect(api.find('POST', '/claims/c1/reject')!.body, {'note': 'Not for the school'});
    });

    testWidgets('your own claim is never decided here: a server refusal stays in the dialog in plain words', (tester) async {
      final api = claimsApi(approver: true);
      api.on('POST /claims/c1/approve', {'title': 'Forbidden', 'code': 'OWN_CLAIM', 'status': 403}, status: 403);
      await _open(tester, api, 'principal', const ClaimsScreen(initialTab: ClaimsTab.approve));
      await tester.tap(find.text('Approve'));
      await settle(tester);
      await tester.tap(_inDialog('Approve'));
      await settle(tester);
      expect(find.text('You cannot approve or pay your own claim. Someone else has to do it.'), findsOneWidget);
    });
  });

  group('paying', () {
    testWidgets('one claim: how it is paid, then it is marked paid', (tester) async {
      final api = claimsApi(accounts: true, queue: [claimRow(status: 'approved', approved: 125000)]);
      api.on('POST /claims/c1/pay', claimDetailJson(status: 'paid'));
      await _open(tester, api, 'accountant', const ClaimsScreen(initialTab: ClaimsTab.pay));
      await tester.tap(find.text('Pay'));
      await settle(tester);
      expect(find.text('Pay EC-2026-0001'), findsOneWidget);
      expect(find.text('Bank transfer'), findsOneWidget);
      expect(find.text('Cheque'), findsOneWidget);
      expect(find.text('With salary'), findsOneWidget);
      await tester.tap(find.text('Mark paid'));
      await settle(tester);
      final body = api.find('POST', '/claims/c1/pay')!.body as Map;
      expect(body['mode'], 'bank');
      expect(body['paidOn'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    });

    testWidgets('with salary there is no date, and the month can be chosen', (tester) async {
      final api = claimsApi(accounts: true, queue: [claimRow(status: 'approved', approved: 125000)]);
      api.on('POST /claims/c1/pay', claimDetailJson(status: 'approved', salaryMonth: '2026-12'));
      await _open(tester, api, 'accountant', const ClaimsScreen(initialTab: ClaimsTab.pay));
      await tester.tap(find.text('Pay'));
      await settle(tester);
      await tester.tap(find.text('With salary'));
      await settle(tester);
      expect(find.text('Paid on'), findsNothing);
      expect(find.text('Next open payroll'), findsOneWidget);
      await tester.tap(find.text('Add to salary'));
      await settle(tester);
      expect((api.find('POST', '/claims/c1/pay')!.body as Map)['mode'], 'with_salary');
    });

    testWidgets('several claims are paid together and the ones that could not be done are listed', (tester) async {
      final api = claimsApi(accounts: true, queue: [claimRow(status: 'approved', approved: 125000), claimRow(id: 'c2', no: 'EC-2026-0002', status: 'approved', approved: 50000, who: 'Asha Rao')]);
      api.on('POST /claims/bulk-pay', {
        'paid': 1,
        'scheduled': 0,
        'skipped': [
          {'id': 'c2', 'claimNo': 'EC-2026-0002', 'code': 'NO_SALARY', 'message': 'Asha Rao has no salary set up yet'},
        ],
      });
      await _open(tester, api, 'accountant', const ClaimsScreen(initialTab: ClaimsTab.pay));
      expect(find.text('Select claims to pay them together'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first); // select all
      await settle(tester);
      expect(find.text('2 claims'), findsOneWidget);
      await tester.tap(find.text('Pay selected'));
      await settle(tester);
      expect(find.text('Pay 2 claims'), findsOneWidget);
      await tester.tap(find.text('Mark paid'));
      await settle(tester);
      expect((api.find('POST', '/claims/bulk-pay')!.body as Map)['ids'], ['c1', 'c2']);
      expect(find.text('Paid 1.'), findsOneWidget);
      expect(find.text('EC-2026-0002'), findsWidgets);
      expect(find.text('Asha Rao has no salary set up yet'), findsOneWidget);
    });
  });

  group('one claim: the buttons are exactly what `can` says', () {
    Future<void> open(WidgetTester tester, Json detail, {String role = 'teacher'}) async {
      final api = claimsApi(detail: detail);
      phone(tester);
      await tester.pumpWidget(await appAround(api, claimsMe(role), const ClaimDetailScreen(claimId: 'c1')));
      await settle(tester);
    }

    testWidgets('my draft: send is the main button, with edit and delete', (tester) async {
      await open(tester, claimDetailJson(status: 'draft', mine: true, can: {'edit': true, 'submit': true, 'delete': true}));
      expect(find.text('Send for approval'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete draft'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Pay'), findsNothing);
      expect(find.text('Take back'), findsNothing);
    });

    testWidgets('my submitted claim can only be taken back', (tester) async {
      await open(tester, claimDetailJson(mine: true, can: {'withdraw': true}));
      expect(find.text('Take back'), findsOneWidget);
      expect(find.text('Send for approval'), findsNothing);
      expect(find.text('Edit'), findsNothing);
    });

    testWidgets('an approver sees approve, send back and reject; the claimant\'s name and department show', (tester) async {
      await open(tester, claimDetailJson(can: {'approve': true, 'reject': true, 'return': true}), role: 'principal');
      expect(find.text('Approve'), findsOneWidget);
      expect(find.text('Send back'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Send for approval'), findsNothing);
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.textContaining('Science'), findsWidgets);
    });

    testWidgets('accounts sees pay; a claim on a salary can come off it', (tester) async {
      await open(tester, claimDetailJson(status: 'approved', approved: 125000, can: {'pay': true}), role: 'accountant');
      expect(find.text('Pay'), findsOneWidget);
      expect(find.text('Take off salary'), findsNothing);
      await open(tester, claimDetailJson(status: 'approved', approved: 125000, salaryMonth: '2026-12', payMode: 'with_salary', can: {'unschedule': true}), role: 'accountant');
      expect(find.text('Take off salary'), findsOneWidget);
      expect(find.text('Pay'), findsNothing);
      expect(find.textContaining('December 2026'), findsWidgets);
    });

    testWidgets('a decided claim nobody may change has no buttons at all', (tester) async {
      await open(tester, claimDetailJson(status: 'paid', approved: 125000, mine: true));
      for (final w in ['Send for approval', 'Edit', 'Take back', 'Delete draft', 'Approve', 'Reject', 'Send back', 'Pay', 'Take off salary']) {
        expect(find.text(w), findsNothing, reason: w);
      }
    });

    testWidgets('lines, receipts, warnings, the approver\'s note and the timeline are all there', (tester) async {
      await open(
        tester,
        claimDetailJson(
          status: 'returned',
          mine: true,
          decisionNote: 'Please add the bill for lunch',
          warnings: [
            {'code': 'DUPLICATE', 'message': 'Line 2 looks like a line already claimed', 'lineIndex': 1},
          ],
          can: {'edit': true, 'submit': true},
        ),
      );
      expect(find.text('Sent back for changes'), findsOneWidget);
      expect(find.textContaining('Please add the bill for lunch'), findsOneWidget);
      expect(find.text('Bus tickets to Chennai'), findsOneWidget);
      expect(find.text('Lunch for the team'), findsOneWidget);
      expect(find.text('Line 2 looks like a line already claimed'), findsOneWidget);
      expect(find.text('PDF'), findsOneWidget, reason: 'a PDF receipt is a tile, a photo is a thumbnail');
      await tester.dragUntilVisible(find.text('Sent for approval'), find.byType(Scrollable).first, const Offset(0, -200));
      expect(find.text('Sent for approval'), findsOneWidget);
    });

    testWidgets('sending asks first, then sends', (tester) async {
      final api = claimsApi(detail: claimDetailJson(status: 'draft', mine: true, can: {'edit': true, 'submit': true}));
      api.on('POST /claims/c1/submit', claimDetailJson(mine: true));
      phone(tester);
      await tester.pumpWidget(await appAround(api, claimsMe('teacher'), const ClaimDetailScreen(claimId: 'c1')));
      await settle(tester);
      await tester.tap(find.text('Send for approval'));
      await settle(tester);
      expect(find.text('Send EC-2026-0001 for approval?'), findsOneWidget);
      expect(api.count('POST', '/claims/c1/submit'), 0);
      await tester.tap(_inDialog('Send'));
      await settle(tester);
      expect(api.count('POST', '/claims/c1/submit'), 1);
    });

    testWidgets('a claim that needs a receipt is refused in plain words', (tester) async {
      final api = claimsApi(detail: claimDetailJson(status: 'draft', mine: true, can: {'edit': true, 'submit': true}));
      api.on('POST /claims/c1/submit', {'title': 'x', 'code': 'RECEIPT_REQUIRED', 'status': 422, 'detail': 'Line 2 (Food) needs a receipt. Attach a photo or PDF.'}, status: 422);
      phone(tester);
      await tester.pumpWidget(await appAround(api, claimsMe('teacher'), const ClaimDetailScreen(claimId: 'c1')));
      await settle(tester);
      await tester.tap(find.text('Send for approval'));
      await settle(tester);
      await tester.tap(_inDialog('Send'));
      await settle(tester);
      expect(find.text('Line 2 (Food) needs a receipt. Attach a photo or PDF.'), findsOneWidget);
    });

    testWidgets('someone else\'s claim is not found for a person who may not see it', (tester) async {
      final api = claimsApi();
      api.on('GET /claims/c1', {'title': 'Not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      phone(tester);
      await tester.pumpWidget(await appAround(api, claimsMe('teacher'), const ClaimDetailScreen(claimId: 'c1')));
      await settle(tester);
      expect(find.text('Not found'), findsOneWidget);
    });
  });

  group('the claim form', () {
    Future<GoRouter> openForm(WidgetTester tester, FakeApi api, {String role = 'teacher', String? claimId}) async {
      phone(tester);
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, claimsMe(role), routes: [GoRoute(path: '/screen', builder: (_, _) => ClaimFormScreen(claimId: claimId)), ...claimsRoutes], onRouter: (r) => router = r));
      await settle(tester);
      unawaited(router.push('/screen'));
      await settle(tester);
      return router;
    }

    testWidgets('an empty form shows what is missing and sends nothing', (tester) async {
      final api = claimsApi();
      await openForm(tester, api);
      expect(find.text('New claim'), findsOneWidget);
      await tester.tap(find.text('Send for approval'));
      await settle(tester);
      expect(find.textContaining('Give the claim a short title'), findsOneWidget);
      expect(find.text('Choose a category.'), findsOneWidget);
      expect(find.text('Say what it was for.'), findsOneWidget);
      expect(find.text('Enter the amount.'), findsOneWidget);
      expect(api.count('POST', '/claims'), 0);
    });

    testWidgets('a category that needs a receipt blocks SENDING without one, but the draft can be saved', (tester) async {
      final api = claimsApi();
      api.on('POST /claims', claimDetailJson(status: 'draft', mine: true), status: 201);
      await openForm(tester, api);
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Science fair travel');
      await tester.enterText(find.widgetWithText(TextField, 'What was it for?'), 'Bus tickets');
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '1,000');
      await tester.tap(find.text('Choose a category'));
      await settle(tester);
      await tester.tap(find.text('Travel'));
      await settle(tester);

      await tester.tap(find.text('Send for approval'));
      await settle(tester);
      expect(find.textContaining('Travel needs a receipt'), findsOneWidget);
      expect(api.count('POST', '/claims'), 0);

      await tester.tap(find.text('Save draft'));
      await settle(tester);
      final body = api.find('POST', '/claims')!.body as Map;
      expect(body.containsKey('submit'), isFalse);
      expect(body['title'], 'Science fair travel');
      final line = (body['lines'] as List).single as Map;
      expect(line['amountMinor'], 100000);
      expect(line['categoryId'], 'cat-travel');
      expect(line['receiptFileIds'], isEmpty);
      expect(find.text('EC-2026-0001'), findsWidgets, reason: 'after saving the claim opens');
    });

    testWidgets('a category without a receipt rule is sent for approval in one step', (tester) async {
      final api = claimsApi();
      api.on('POST /claims', claimDetailJson(mine: true), status: 201);
      await openForm(tester, api);
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Lab stationery');
      await tester.enterText(find.widgetWithText(TextField, 'What was it for?'), 'Markers and paper');
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '450.50');
      await tester.tap(find.text('Choose a category'));
      await settle(tester);
      await tester.tap(find.text('Other'));
      await settle(tester);
      await tester.tap(find.text('Send for approval'));
      await settle(tester);
      final body = api.find('POST', '/claims')!.body as Map;
      expect(body['submit'], isTrue);
      expect(((body['lines'] as List).single as Map)['amountMinor'], 45050);
    });

    testWidgets('going over a category limit warns (it is not a hard stop unless the school says so)', (tester) async {
      final api = claimsApi();
      await openForm(tester, api);
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '6000');
      await tester.tap(find.text('Choose a category'));
      await settle(tester);
      await tester.tap(find.text('Travel'));
      await settle(tester);
      expect(find.textContaining('Over the Travel limit'), findsOneWidget, reason: 'right under the category');
      await tester.scrollUntilVisible(find.text('Travel is over its limit'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('your approver will see a note'), findsOneWidget);
    });

    testWidgets('a person without the permission cannot raise a claim', (tester) async {
      final api = claimsApi();
      phone(tester);
      final me = claimsMe('teacher');
      final noCreate = me.copyWith(permissions: {'claims:view': PermissionScope.own});
      await tester.pumpWidget(await appAround(api, noCreate, const ClaimFormScreen()));
      await settle(tester);
      expect(find.text('No access'), findsOneWidget);
    });

    testWidgets('a claim that cannot be edited any more says so', (tester) async {
      final api = claimsApi(detail: claimDetailJson(mine: true, can: {'withdraw': true}));
      await openForm(tester, api, claimId: 'c1');
      expect(find.text('This claim cannot be edited'), findsOneWidget);
    });

    testWidgets('editing a returned claim fills the form from the claim and shows why it came back', (tester) async {
      final api = claimsApi(detail: claimDetailJson(status: 'returned', mine: true, decisionNote: 'Add the lunch bill', can: {'edit': true, 'submit': true}));
      await openForm(tester, api, claimId: 'c1');
      expect(find.text('Edit claim EC-2026-0001'), findsOneWidget);
      expect(find.text('Add the lunch bill'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Title'), findsOneWidget);
      expect(find.text('Expense 1'), findsNothing, reason: 'lines are named by their description');
      expect(find.text('Bus tickets to Chennai'), findsWidgets);
    });
  });

  group('home card, notifications and live updates', () {
    testWidgets('the home card tells an approver and accounts what waits, and stays away from everyone else', (tester) async {
      phone(tester);
      Future<void> show(String role, {bool approver = false, bool accounts = false}) async {
        final api = claimsApi(approver: approver, accounts: accounts);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(await appAround(api, claimsMe(role), const Scaffold(body: ClaimsHomeCard())));
        await settle(tester);
      }

      await show('principal', approver: true);
      expect(find.text('5 claims waiting for approval'), findsOneWidget);
      expect(find.textContaining('12,400'), findsOneWidget);
      await show('accountant', accounts: true);
      expect(find.text('3 claims ready to pay'), findsOneWidget);
      await show('admin', approver: true, accounts: true);
      expect(find.text('5 claims waiting for approval'), findsOneWidget);
      expect(find.text('3 claims ready to pay'), findsOneWidget);
      await show('teacher');
      expect(find.textContaining('claim'), findsNothing);
      await show('principal');
      expect(find.textContaining('waiting'), findsNothing, reason: 'nothing is waiting');
    });

    test('a tap on a claim notification opens the claim, in the inbox and from a push', () {
      expect(mapServerRoute('/claims/6f1c2d3e-0000-4000-8000-000000000001'), '/claims/6f1c2d3e-0000-4000-8000-000000000001');
      expect(isSafeRoute('/claims/6f1c2d3e-0000-4000-8000-000000000001'), isTrue);
      expect(mapServerRoute('/claims'), '/claims');
      expect(mapServerRoute('/claimsx/1'), isNull);
    });

    testWidgets('the path of a notification reaches the claim screen', (tester) async {
      final api = claimsApi(detail: claimDetailJson(can: {'approve': true, 'reject': true, 'return': true}));
      phone(tester);
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, claimsMe('principal'), routes: claimsRoutes, onRouter: (r) => router = r));
      await settle(tester);
      unawaited(router.push(mapServerRoute('/claims/c1')!));
      await settle(tester);
      expect(find.text('Science fair travel'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);
      expect(api.count('GET', '/claims/c1'), 1);
    });

    test('the claims topic refreshes the lists, the counts and an open claim', () {
      expect(realtimeTopicMap['claims'], containsAll([claimsOverviewProvider, myClaimsProvider, claimQueueProvider, claimDetailProvider]));
    });

    testWidgets('a claims change from the server updates the open list without a refresh', (tester) async {
      final api = claimsApi();
      await _open(tester, api, 'teacher', const ClaimsScreen());
      expect(find.text('Stationery for labs'), findsOneWidget);
      api.on('GET /claims', claimPage([claimRow(id: 'c9', no: 'EC-2026-0009', title: 'Stationery for labs', status: 'submitted', mine: true, total: 50000, lines: 1)]));
      final container = ProviderScope.containerOf(tester.element(find.byType(ClaimsScreen)));
      applyRealtimeTopics(container.read(_refProbe), {'claims'});
      await settle(tester);
      expect(api.count('GET', '/claims'), 2);
      expect(find.text('Waiting'), findsWidgets, reason: 'the draft became a submitted claim');
    });
  });
}
