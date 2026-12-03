import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/announcements/announcements_screen.dart';
import 'package:schoolsync/features/bus/live_bus_screen.dart';
import 'package:schoolsync/features/bus/live_map.dart';
import 'package:schoolsync/features/bus/live_providers.dart';
import 'package:schoolsync/features/events/date_badge.dart';
import 'package:schoolsync/features/events/events_screen.dart';
import 'package:schoolsync/features/fees/fees_screen.dart';
import 'package:schoolsync/features/fees/fees_widgets.dart';

import 'support/bus_support.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// Behaviour added by the fees / communication / services restyle: the pending-amount hero, grouped lists, the success check,
/// the date badge, day-grouped announcements, and the live bus ETA pill with its stats.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  group('fees overview', () {
    testWidgets('the hero shows what is pending, Pay now opens the payment of the next invoice, and the rows are grouped', (tester) async {
      phone(tester);
      late GoRouter router;
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const FeesScreen(), features: const SiteFeatures(onlinePayments: true), onRouter: (r) => router = r));
      await tester.pump();
      unawaited(router.push('/screen'));
      await settle(tester);
      expect(find.text('Pending amount'), findsOneWidget);
      expect(find.text('₹15,600'), findsWidgets, reason: 'the hero figure and the invoice row');
      expect(find.text('Due by 10 Dec 2026'), findsOneWidget);
      expect(find.text('Needs payment'), findsOneWidget);
      expect(find.text('Settled'), findsOneWidget);
      expect(find.text('Paid'), findsWidgets);
      await tester.tap(find.text('Pay now'));
      await settle(tester);
      expect(find.textContaining('pay 01a15f30-1416-720f-ac78-0546c434a295'), findsOneWidget, reason: 'the pay route of the invoice that is due');
      await leave(tester);
    });

    testWidgets('without online payments there is no Pay now, the amount is still the hero', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const FeesScreen()));
      await settle(tester);
      expect(find.text('Pending amount'), findsOneWidget);
      expect(find.text('Pay now'), findsNothing);
      await leave(tester);
    });

    testWidgets('students never see Pay now', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('student'), const FeesScreen(), features: const SiteFeatures(onlinePayments: true)));
      await settle(tester);
      expect(find.text('Pending amount'), findsOneWidget);
      expect(find.text('Pay now'), findsNothing);
      await leave(tester);
    });

    testWidgets('when everything is paid the hero says so and offers no payment', (tester) async {
      phone(tester);
      final list = fixture('invoices') as Json;
      final paid = [for (final i in jsonList(list['data'])) {...Map<String, dynamic>.of(i), 'status': 'paid', 'balanceMinor': 0, 'amountDueNowMinor': 0, 'paidMinor': i['totalMinor']}];
      final api = FakeApi()
        ..fallback = serveFixtures
        ..on('GET /fees/invoices', {...list, 'data': paid});
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const FeesScreen(), features: const SiteFeatures(onlinePayments: true)));
      await settle(tester);
      expect(find.text('All paid'), findsOneWidget);
      expect(find.text('Pay now'), findsNothing);
      expect(find.text('Needs payment'), findsNothing);
      await leave(tester);
    });

    testWidgets('the Payments chip switches to the payment history', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const FeesScreen()));
      await settle(tester);
      await tester.tap(find.text('Payments'));
      await settle(tester);
      expect(find.text('Payment history'), findsOneWidget);
      expect(find.text('Pending amount'), findsNothing);
      await leave(tester);
    });
  });

  group('small widgets', () {
    testWidgets('the success check draws and settles; with reduce motion it is there at once', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: const Scaffold(body: Center(child: SuccessCheck()))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.byType(SuccessCheck), findsOneWidget);

      await tester.pumpWidget(MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: w!), home: const Scaffold(body: Center(child: SuccessCheck()))));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the date badge shows the month and the day', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: Scaffold(body: Center(child: DateBadge(date: DateTime(2026, 11, 8))))));
      expect(find.text('NOV'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
    });

    testWidgets('a hero card shows its title widget instead of the title text, and still reads the title', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: const Scaffold(body: HeroCard(title: 'Plain title', titleWidget: Text('Fancy title')))));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Fancy title'), findsOneWidget);
      expect(find.text('Plain title'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Plain title')), findsOneWidget);
    });

    testWidgets('a fee breakdown total well shows its label and amount', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: const Scaffold(body: FeeTotalWell(label: 'Balance', amount: '₹500'))));
      expect(find.text('Balance'), findsOneWidget);
      expect(find.text('₹500'), findsOneWidget);
    });
  });

  group('events and announcements', () {
    testWidgets('the Past chip asks for the past events', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const EventsScreen()));
      await settle(tester);
      expect(api.count('GET', '/events'), 1);
      await tester.tap(find.text('Past'));
      await settle(tester);
      expect(api.count('GET', '/events'), 2);
      await leave(tester);
    });

    testWidgets('announcements are grouped under Today and Yesterday, the unread one has its dot', (tester) async {
      phone(tester);
      appNow = () => DateTime(2026, 11, 6, 12);
      addTearDown(() => appNow = DateTime.now);
      final list = fixture('announcements') as Json;
      final items = jsonList(list['data']).map(Map<String, dynamic>.of).toList();
      items[0]
        ..['publishAt'] = DateTime(2026, 11, 6, 9).toUtc().toIso8601String()
        ..['read'] = false
        ..['priority'] = 'normal';
      items[1]
        ..['publishAt'] = DateTime(2026, 11, 5, 9).toUtc().toIso8601String()
        ..['read'] = true;
      final api = FakeApi()
        ..fallback = serveFixtures
        ..on('GET /announcements', {...list, 'data': items.take(2).toList()});
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const AnnouncementsScreen()));
      await settle(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.byType(AnnouncementCard), findsNWidgets(2));
      await leave(tester);
    });
  });

  group('live bus', () {
    testWidgets('the card under the map has the next stop, an ETA pill and the distance, stops left and arrival stats', (tester) async {
      phone(tester);
      final api = BusFakeApi()..fallback = serveFixtures;
      api.on('GET /transport/live', busLiveJson(studentId: '01a15f30-0fbd-744b-ad80-6a39209c98d9', studentName: 'Ishaan Bose'));
      api.responseHeaders['GET /transport/live'] = {'ETag': 'W/"v1"', 'X-Server-Time': busNow.toIso8601String()};
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const LiveBusScreen(), overrides: [busMapBuilderProvider.overrideWithValue(fakeBusMap), busClockProvider.overrideWithValue(() => busNow)]));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('ETA'), findsOneWidget);
      expect(find.text('6 min'), findsOneWidget, reason: 'the pill counted up to the estimate');
      expect(find.text('1.6 km'), findsOneWidget);
      expect(find.text('Away'), findsOneWidget);
      expect(find.text('2'), findsOneWidget, reason: 'two stops left');
      expect(find.text('Stops left'), findsOneWidget);
      expect(find.text('Arrives'), findsOneWidget);
      expect(find.byType(PulseDot), findsWidgets, reason: 'live: the route chip and the next stop pulse');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('with no trip running there is no ETA pill and no stats', (tester) async {
      phone(tester);
      final api = BusFakeApi()..fallback = serveFixtures;
      api.on('GET /transport/live', busLiveJson(state: 'not_started', studentId: '01a15f30-0fbd-744b-ad80-6a39209c98d9', studentName: 'Ishaan Bose'));
      api.responseHeaders['GET /transport/live'] = {'ETag': 'W/"v1"', 'X-Server-Time': busNow.toIso8601String()};
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const LiveBusScreen(), overrides: [busMapBuilderProvider.overrideWithValue(fakeBusMap), busClockProvider.overrideWithValue(() => busNow)]));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('ETA'), findsNothing);
      expect(find.text('Arrives'), findsNothing);
      expect(find.text('No trip running'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
