import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/realtime/realtime_service.dart';
import 'package:schoolsync/core/realtime/topic_map.dart';
import 'package:schoolsync/features/activities/activities_screen.dart';
import 'package:schoolsync/features/activities/activity_detail_screen.dart';
import 'package:schoolsync/features/activities/activity_logic.dart';
import 'package:schoolsync/features/activities/roll_call_screen.dart';
import 'package:schoolsync/features/inventory/inventory_home_screen.dart';
import 'package:schoolsync/features/inventory/my_assets_screen.dart';
import 'package:schoolsync/features/inventory/requests_queue_screen.dart';
import 'package:schoolsync/features/inventory/stock_screen.dart';
import 'package:schoolsync/features/inventory/stocktake_screens.dart';
import 'package:schoolsync/features/notifications/notifications_providers.dart';

import 'claims_support.dart' show phone, settle;
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/inv_act_fixtures.dart';
import 'support/learner_harness.dart';

Future<void> _open(WidgetTester tester, FakeApi api, String role, Widget screen) async {
  phone(tester);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(await appAround(api, invMe(role), screen));
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('notification routing and live sync', () {
    test('inventory.* routes open their screens', () {
      expect(mapServerRoute('/inventory/requests/0198f6a0-aaaa'), '/inventory/requests/0198f6a0-aaaa');
      expect(mapServerRoute('/inventory/assets/0198f6a0-bbbb'), '/inventory/assets/0198f6a0-bbbb');
      expect(mapServerRoute('/inventory/items?lowStock=1'), '/inventory/items?low=1', reason: 'the low-stock notice opens the low-stock list');
      expect(mapServerRoute('/inventory/items'), '/inventory/items');
      expect(mapServerRoute('/inventory/my'), '/inventory/my');
    });

    test('activity.* routes open the activity', () {
      expect(mapServerRoute('/activities/0198f6a0-cccc'), '/activities/0198f6a0-cccc');
      expect(mapServerRoute('/activities'), '/activities');
    });

    test('look-alike paths do not match', () {
      expect(mapServerRoute('/inventoryx/1'), isNull);
      expect(mapServerRoute('/activitiesx'), isNull);
    });

    test('the two topics are known and refresh their screens', () {
      expect(realtimeTopics, containsAll(['inventory', 'activities']));
      expect(realtimeTopicMap.keys, containsAll(['inventory', 'activities']));
      expect(realtimeTopicMap['inventory'], isNotEmpty);
      expect(realtimeTopicMap['activities'], isNotEmpty);
      final all = realtimeTopicMap['activities']!.map((e) => '$e').join(' ');
      expect(all, isNot(contains('rosterProvider')), reason: 'the roll call in progress is never reset by a live refresh');
    });
  });

  group('inventory screens', () {
    testWidgets('a teacher sees their assets and requests and the two ways to ask', (tester) async {
      final api = inventoryApi();
      await _open(tester, api, 'teacher', const MyAssetsScreen());
      expect(find.text('Request an item'), findsOneWidget);
      expect(find.text('Report a problem'), findsWidgets);
      expect(find.text('Projector'), findsOneWidget);
      expect(find.text('Problem reported'), findsOneWidget, reason: 'a second report is not offered for an asset with an open one');
      expect(find.text('5 x Whiteboard markers'), findsOneWidget);
      expect(api.count('GET', '/inventory/overview'), 0, reason: 'a teacher never asks for the manager cards');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a teacher landing on /inventory gets their own assets, not the manager overview', (tester) async {
      final api = inventoryApi();
      await _open(tester, api, 'teacher', const InventoryHomeScreen());
      expect(find.text('Assigned to me'), findsOneWidget);
      expect(api.count('GET', '/inventory/overview'), 0);
    });

    testWidgets('a student has no access to the store', (tester) async {
      final api = inventoryApi();
      await _open(tester, api, 'student', const MyAssetsScreen());
      expect(find.text('No access'), findsOneWidget);
      expect(api.count('GET', '/inventory/my'), 0);
    });

    testWidgets('the store manager gets the overview cards and the work list', (tester) async {
      final api = inventoryApi();
      await _open(tester, api, 'store', const InventoryHomeScreen());
      expect(find.text('Inventory and assets'), findsOneWidget);
      expect(find.text('Waiting requests'), findsOneWidget);
      expect(find.text('Store requests'), findsOneWidget);
      expect(find.text('Stocktake'), findsOneWidget);
      expect(find.textContaining('2 assets overdue'), findsOneWidget);
    });

    testWidgets('stock: the manager gets Issue / Receive / Count on each item; a viewer does not', (tester) async {
      final api = inventoryApi();
      api.on('GET /inventory/items', {
        'data': [stockItemJson(quantity: 8), stockItemJson(id: 'i2', name: 'A4 paper', quantity: 100, reorder: 20, unit: 'reams')],
        'nextCursor': null,
      });
      await _open(tester, api, 'store', const StockScreen());
      expect(find.text('Whiteboard markers'), findsOneWidget);
      expect(find.text('Issue'), findsNWidgets(2));
      expect(find.text('Receive'), findsNWidgets(2));
      expect(find.text('Count'), findsNWidgets(2));
      expect(find.text('Low'), findsOneWidget, reason: '8 markers is below the reorder level 10; 100 reams is fine');

      final viewer = inventoryApi();
      await _open(tester, viewer, 'accountant', const StockScreen());
      expect(find.text('Whiteboard markers'), findsOneWidget);
      expect(find.text('Issue'), findsNothing);
    });

    testWidgets('the request queue lets a manager approve with one tap', (tester) async {
      final api = inventoryApi();
      api.on('POST /inventory/requests/r1/approve', requestJson(status: 'approved'));
      await _open(tester, api, 'store', const RequestsQueueScreen());
      expect(find.text('REQ-0001  ·  20 Nov'), findsOneWidget);
      await tester.tap(find.text('Approve').first);
      await settle(tester);
      expect(api.count('POST', '/inventory/requests/r1/approve'), 1);
      expect(find.text('REQ-0001 approved.'), findsOneWidget);
    });

    testWidgets('a teacher only sees their own requests and has no decision buttons', (tester) async {
      final api = inventoryApi();
      await _open(tester, api, 'teacher', const RequestsQueueScreen());
      expect(api.find('GET', '/inventory/requests')!.query['mine'], '1');
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Reject'), findsNothing);
    });

    testWidgets('the stocktake checklist ticks an asset and saves at once', (tester) async {
      final api = inventoryApi();
      api.on('POST /inventory/stocktakes/st1/count', {'stocktake': stocktakeJson(done: 2), 'updated': <Object>[]});
      await _open(tester, api, 'store', const StocktakeScreen(stocktakeId: 'st1'));
      expect(find.text('AST-0001  ·  Projector'), findsOneWidget);
      expect(find.textContaining('Expected 12'), findsOneWidget);
      await tester.tap(find.text('Found').first);
      await settle(tester);
      final body = api.find('POST', '/inventory/stocktakes/st1/count')!.body as Map;
      expect((body['lines'] as List).single, {'lineId': 'L1', 'result': 'found'});
      expect(find.textContaining('Close ('), findsOneWidget);
    });
  });

  group('activities screens', () {
    testWidgets('a student sees My activities first, with the next session, and no staff buttons', (tester) async {
      final api = activitiesApi();
      await _open(tester, api, 'student', const ActivitiesScreen());
      expect(find.text('My activities'), findsOneWidget);
      expect(find.text('Achievements'), findsOneWidget);
      expect(find.text('Requests'), findsNothing);
      expect(find.text('Chess club'), findsOneWidget);
      expect(find.textContaining('Next: '), findsOneWidget);
      expect(find.text('Earlier'), findsOneWidget);
      expect(find.text('Quiz team'), findsOneWidget);
      expect(api.count('GET', '/activities/requests'), 0);
    });

    testWidgets('the student\'s catalogue shows places and a waiting-list state', (tester) async {
      final api = activitiesApi(my: myJson());
      await _open(tester, api, 'student', const ActivitiesScreen(initialTab: ActivitiesTab.browse));
      expect(find.text('Chess club'), findsOneWidget);
      expect(find.text('6 left'), findsOneWidget);
      expect(find.text('Choir'), findsOneWidget);
      expect(find.text('Full'), findsOneWidget);
    });

    testWidgets('the student joins, and an approval-needed activity says it was requested', (tester) async {
      final api = activitiesApi(my: myJson(needsApproval: true));
      api.on('POST /activities/ac1/join', activityDetailJson(my: myJson(status: 'pending', canJoin: false, canLeave: true)));
      await _open(tester, api, 'student', const ActivityDetailScreen(activityId: 'ac1'));
      expect(find.text('Ask to join'), findsOneWidget);
      await tester.tap(find.text('Ask to join'));
      await settle(tester);
      expect(api.count('POST', '/activities/ac1/join'), 1);
      expect(find.text('Request sent. You will be told when it is decided.'), findsOneWidget);
    });

    testWidgets('a joined student can leave after a confirmation', (tester) async {
      final api = activitiesApi(my: myJson(status: 'active', canJoin: false, canLeave: true));
      api.on('POST /activities/ac1/leave', activityDetailJson(my: myJson()));
      await _open(tester, api, 'student', const ActivityDetailScreen(activityId: 'ac1'));
      expect(find.text('You have joined'), findsOneWidget);
      await tester.tap(find.text('Leave this activity'));
      await settle(tester);
      expect(find.text('Leave Chess club?'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Leave')));
      await settle(tester);
      expect(api.count('POST', '/activities/ac1/leave'), 1);
    });

    testWidgets('a student never sees the member list or roll call tabs', (tester) async {
      final api = activitiesApi(my: myJson(status: 'active', canJoin: false, canLeave: true));
      await _open(tester, api, 'student', const ActivityDetailScreen(activityId: 'ac1'));
      expect(find.text('Members'), findsNothing);
      expect(find.text('Sessions'), findsOneWidget, reason: 'a member sees their own marks per session');
      expect(api.count('GET', '/activities/ac1/participants'), 0);
    });

    testWidgets('a teacher in charge gets Members, Sessions and Achievements', (tester) async {
      final api = activitiesApi(can: {'manage': true});
      await _open(tester, api, 'teacher', const ActivityDetailScreen(activityId: 'ac1'));
      expect(find.text('Members'), findsOneWidget);
      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('Achievements'), findsWidgets);
      await tester.tap(find.text('Members'));
      await settle(tester);
      expect(find.text('Asha Rao'), findsOneWidget);
      expect(find.text('Waiting for approval'), findsWidgets);
      expect(find.text('Approve'), findsOneWidget);
    });

    testWidgets('a teacher in charge of nothing sees the same detail without the staff tabs', (tester) async {
      final api = activitiesApi();
      await _open(tester, api, 'teacher', const ActivityDetailScreen(activityId: 'ac1'));
      expect(find.text('Members'), findsNothing);
    });

    testWidgets('the requests queue approves from the list', (tester) async {
      final api = activitiesApi();
      api.on('POST /activities/ac1/requests/p7/approve', {'status': 'active'});
      await _open(tester, api, 'principal', const ActivitiesScreen(initialTab: ActivitiesTab.requests));
      expect(find.text('Esha K'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      await settle(tester);
      expect(api.count('POST', '/activities/ac1/requests/p7/approve'), 1);
      expect(find.text('Esha K joined Chess club.'), findsOneWidget);
    });

    testWidgets('the roll call starts everybody present; one tap marks absent; only the absentee is saved', (tester) async {
      final api = activitiesApi(can: {'manage': true});
      api.on('PUT /activities/ac1/sessions/se1/attendance', rosterJson(taken: true));
      await _open(tester, api, 'teacher', const RollCallScreen(activityId: 'ac1', sessionId: 'se1'));
      expect(find.text('4 present'), findsOneWidget);
      expect(find.text('0 absent'), findsOneWidget);
      await tester.tap(find.text('Bala Menon'));
      await settle(tester);
      expect(find.text('3 present'), findsOneWidget);
      expect(find.text('1 absent'), findsOneWidget);
      await tester.tap(find.text('Save roll call'));
      await settle(tester);
      final body = api.find('PUT', '/activities/ac1/sessions/se1/attendance')!.body as Map;
      expect(body['fillRest'], isTrue);
      expect(body['records'], [
        {'studentId': 'st1', 'status': 'absent'},
      ]);
    });
  });
}
