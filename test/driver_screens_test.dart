import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/driver/driver_providers.dart';
import 'package:schoolsync/features/driver/trip_uploader.dart';
import 'package:schoolsync/features/driver/location_gateway.dart';
import 'package:schoolsync/features/driver/driver_widgets.dart';
import 'package:schoolsync/data/models/me.dart';

import 'support/bus_app.dart';
import 'support/bus_support.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

Me get _driver => loadMe('driver');

ManualClock _clock(WidgetTester tester) => ManualClock(null, () => tester.pump());

BusFakeApi _api({List<Map<String, dynamic>>? trips, bool tracking = true}) {
  final api = BusFakeApi();
  api.on('GET /transport/driver/today', driverTodayJson(trips: trips, trackingEnabled: tracking));
  api.on('GET /notifications/unread-count', {'unread': 0});
  return api;
}

Map<String, dynamic> _running({int reached = 1, int next = 2, String id = 'trip-1'}) => driverTripJson(tripId: id, state: 'running', reached: reached, nextSeq: next, canStart: false);

/// Opens the app as the driver; the first tab is the Trips screen.
Future<ProviderContainer> _open(WidgetTester tester, BusFakeApi api, {FakeGateway? gateway, MemoryPointStore? store, ManualClock? clock, double scale = 1, Brightness brightness = Brightness.light}) async {
  final c = await pumpRealApp(tester, api: api, me: _driver, gateway: gateway, store: store, clock: clock, textScale: scale, brightness: brightness);
  await settle(tester);
  return c;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  for (final scale in [1.0, 2.0]) {
    final pct = '${(scale * 100).round()}% text';

    group('driver home at $pct', () {
      testWidgets('today\'s runs with stops, rider counts and Start trip', (tester) async {
        final api = _api();
        await _open(tester, api, scale: scale);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Pick-up'), findsOneWidget);
        expect(find.text('Drop-off'), findsOneWidget);
        expect(find.text('Route 1 - Singanallur & Gandhipuram'), findsOneWidget, reason: 'the route hero names the route once; the two runs below it do not repeat it');
        expect(find.text('Start trip'), findsNWidgets(2));
        expect(find.textContaining('23 students'), findsNWidgets(2));
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start trip').first).onPressed, isNotNull);
        // the ordered stops with counts
        await tester.tap(find.text('Show 3 stops').first);
        await tester.pump();
        expect(find.textContaining('1. Ondipudur'), findsOneWidget);
        expect(find.textContaining('4 students'), findsWidgets);
        expect(find.textContaining('3. Race Course'), findsOneWidget);
        // a driver sees nothing of students, teachers or fees
        expect(find.text('Home'), findsNothing);
        expect(find.text('Attendance'), findsNothing);
        await leaveApp(tester);
      });

      testWidgets('live tracking switched off by the school: banner, Start disabled with the reason', (tester) async {
        await _open(tester, _api(tracking: false), scale: scale);
        expect(find.text('Live tracking is off'), findsOneWidget);
        expect(find.text('Live tracking is switched off by the school.'), findsWidgets);
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start trip').first).onPressed, isNull);
        await leaveApp(tester);
      });

      testWidgets('a run that cannot be started says why', (tester) async {
        await _open(tester, _api(trips: [driverTripJson(state: 'completed', canStart: false), driverTripJson(direction: 'drop', state: 'cancelled', canStart: false)]), scale: scale);
        expect(find.text('This run is finished for today.'), findsOneWidget);
        expect(find.text('The office cancelled this run.'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('Cancelled'), findsOneWidget);
        await leaveApp(tester);
      });

      testWidgets('no runs today', (tester) async {
        await _open(tester, _api(trips: []), scale: scale);
        expect(find.text('No trips today'), findsOneWidget);
        await leaveApp(tester);
      });

      testWidgets('offline / error with nothing loaded: friendly error and retry', (tester) async {
        final api = _api();
        api.offline = true;
        await _open(tester, api, scale: scale);
        expect(find.byType(ErrorState), findsOneWidget);
        api.offline = false;
        await tester.tap(find.text('Try again'));
        await settle(tester);
        expect(find.text('Start trip'), findsNWidgets(2));
        await leaveApp(tester);
      });

      testWidgets('a trip still running after the app was killed offers Continue or End', (tester) async {
        await _open(tester, _api(trips: [_running()]), scale: scale);
        expect(find.text('Running'), findsOneWidget);
        expect(find.text('Continue trip'), findsOneWidget);
        expect(find.text('End trip'), findsOneWidget);
        expect(find.text('Start trip'), findsNothing);
        expect(find.textContaining('1 of 3 reached'), findsOneWidget);
        await leaveApp(tester);
      });
    });
  }

  group('starting a trip', () {
    testWidgets('permission already granted: the trip starts, sharing is ON, the running screen opens', (tester) async {
      final gw = FakeGateway();
      final api = _api()..on('POST /transport/trips/start', _running(reached: 0, next: 1), status: 201);
      await _open(tester, api, gateway: gw);
      expect(gw.listens, 0, reason: 'nothing is collected before a trip is started');
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      expect(api.find('POST', '/transport/trips/start')!.body, {'routeId': 'route-1', 'direction': 'pickup'});
      expect(gw.listens, 1);
      expect(find.text('Trip running'), findsOneWidget);
      expect(find.text('Location sharing is ON'), findsWidgets);
      expect(find.text('Arrived at Ondipudur'), findsWidgets);
      await leaveApp(tester);
    });

    testWidgets('the primer explains what, when and who before the system dialog; "Not now" starts nothing', (tester) async {
      final gw = FakeGateway()..accessNow = LocationAccess.denied;
      final api = _api();
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      expect(find.text('Share the bus location'), findsOneWidget);
      expect(find.text('What is shared'), findsOneWidget);
      expect(find.text('Only during a trip'), findsOneWidget);
      expect(find.text('Who can see it'), findsOneWidget);
      expect(find.textContaining('parents and students of children on this route'), findsOneWidget);
      expect(gw.requests, 0, reason: 'the system dialog comes after the primer, not before');
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(gw.requests, 0);
      expect(api.count('POST', '/transport/trips/start'), 0);
      expect(gw.listens, 0);
      await leaveApp(tester);
    });

    testWidgets('primer, then the permission is granted: the trip starts', (tester) async {
      final gw = FakeGateway()..accessNow = LocationAccess.denied;
      final api = _api()..on('POST /transport/trips/start', _running(reached: 0, next: 1), status: 201);
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(gw.requests, 1);
      expect(api.count('POST', '/transport/trips/start'), 1);
      expect(find.text('Trip running'), findsOneWidget);
      await leaveApp(tester);
    });

    testWidgets('permission refused in the system dialog: a clear message, and the trip is NOT started', (tester) async {
      final gw = FakeGateway()
        ..accessNow = LocationAccess.denied
        ..afterRequest = LocationAccess.denied;
      final api = _api();
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.text('Location permission is needed'), findsOneWidget);
      expect(api.count('POST', '/transport/trips/start'), 0);
      expect(gw.listens, 0);
      await leaveApp(tester);
    });

    testWidgets('permission blocked for good: the way to Settings, and nothing starts', (tester) async {
      final gw = FakeGateway()..accessNow = LocationAccess.blocked;
      final api = _api();
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      expect(find.text('Location is blocked'), findsOneWidget);
      expect(find.textContaining('Allow only while using the app'), findsOneWidget);
      await tester.tap(find.text('Open settings'));
      await settle(tester);
      expect(gw.openedAppSettings, 1);
      expect(api.count('POST', '/transport/trips/start'), 0);
      expect(gw.listens, 0);
      await leaveApp(tester);
    });

    testWidgets('GPS switched off: asks to turn it on, and nothing starts', (tester) async {
      final gw = FakeGateway()..gps = false;
      final api = _api();
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      expect(find.text('Switch location on'), findsOneWidget);
      await tester.tap(find.text('Open location settings'));
      await settle(tester);
      expect(gw.openedLocationSettings, 1);
      expect(api.count('POST', '/transport/trips/start'), 0);
      expect(gw.listens, 0);
      await leaveApp(tester);
    });

    testWidgets('the server refuses the start (another driver\'s route): a plain message, no sharing', (tester) async {
      final gw = FakeGateway();
      final api = _api()..on('POST /transport/trips/start', problem(403, 'NOT_ASSIGNED_DRIVER'), status: 403);
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Start trip').first);
      await settle(tester);
      expect(find.text('This route is assigned to another driver. Ask the school office.'), findsOneWidget);
      expect(gw.listens, 0, reason: 'the GPS was never started');
      expect(find.text('Trip running'), findsNothing);
      await leaveApp(tester);
    });

    testWidgets('Continue after the app was killed: no second start, sharing resumes', (tester) async {
      final gw = FakeGateway();
      final api = _api(trips: [_running()]);
      await _open(tester, api, gateway: gw);
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      expect(api.count('POST', '/transport/trips/start'), 0);
      expect(gw.listens, 1);
      expect(find.text('Trip running'), findsOneWidget);
      await leaveApp(tester);
    });
  });

  for (final scale in [1.0, 2.0]) {
    final pct = '${(scale * 100).round()}% text';
    group('the running trip at $pct', () {
      Future<(ProviderContainer, BusFakeApi, FakeGateway, ManualClock)> running(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
        final gw = FakeGateway();
        final clock = _clock(tester);
        final api = _api(trips: [_running()]);
        final c = await _open(tester, api, gateway: gw, clock: clock, scale: scale, brightness: brightness);
        await tester.tap(find.text('Continue trip'));
        await settle(tester);
        return (c, api, gw, clock);
      }

      testWidgets('big status, next stop, stop list, sharing banner and End trip fit', (tester) async {
        await running(tester);
        expect(find.text('Trip running'), findsOneWidget);
        expect(find.text('Next stop'), findsOneWidget);
        expect(find.text('Singanallur'), findsWidgets);
        expect(find.textContaining('Stop 2 of 3'), findsOneWidget);
        expect(find.text('Location sharing is ON'), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.text('End trip'), 300, scrollable: find.byType(Scrollable).last);
        expect(find.text('End trip'), findsOneWidget);
        await leaveApp(tester);
      });

      testWidgets('dark mode', (tester) async {
        await running(tester, brightness: Brightness.dark);
        expect(find.text('Trip running'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await leaveApp(tester);
      });

      testWidgets('offline: the banner says positions are saved and will be sent', (tester) async {
        final (c, api, gw, clock) = await running(tester);
        api.on('POST /transport/trips/trip-1/positions', {'title': 'x', 'status': 503}, status: 503);
        gw.emit(fix(clock.now.add(const Duration(seconds: 1))));
      await tester.pump();
        await clock.advance(const Duration(seconds: 6));
        await settle(tester, 3);
        expect(find.textContaining('saved on this phone'), findsOneWidget);
        expect(find.text('Location sharing is ON'), findsWidgets);
        expect(c.read(sharingControllerProvider).status, SharingStatus.offline);
        await leaveApp(tester);
      });

      testWidgets('GPS switched off during the trip: a red banner with the way to fix it', (tester) async {
        final (_, _, gw, _) = await running(tester);
        gw.fail(const LocationProblemException(LocationProblem.gpsOff));
        await settle(tester, 3);
        expect(find.text('Location is switched off'), findsOneWidget);
        await tester.tap(find.text('Open settings'));
        await settle(tester, 2);
        expect(gw.openedLocationSettings, 1);
        await leaveApp(tester);
      });

      testWidgets('the office ends the trip: the next upload gets 409, sharing stops and the screen says so', (tester) async {
        final (c, api, gw, clock) = await running(tester);
        api.on('POST /transport/trips/trip-1/positions', problem(409, 'TRIP_NOT_RUNNING'), status: 409);
        gw.emit(fix(clock.now.add(const Duration(seconds: 1))));
      await tester.pump();
        await clock.advance(const Duration(seconds: 6));
        await settle(tester, 3);
        expect(c.read(sharingControllerProvider).status, SharingStatus.stopped);
        expect(gw.cancels, 1, reason: 'location updates (and the foreground service) are cancelled');
        expect(find.text('Location sharing stopped'), findsOneWidget);
        expect(find.textContaining('ended or was cancelled by the office'), findsOneWidget);
        expect(find.text('Location sharing is ON'), findsNothing);
        await leaveApp(tester);
      });
    });
  }

  group('stops, arrival and ending', () {
    testWidgets('Arrived then Left go to the server and update the list', (tester) async {
      final gw = FakeGateway();
      final api = _api(trips: [_running(reached: 1, next: 2)]);
      final atStop = driverTripJson(tripId: 'trip-1', state: 'running', reached: 1, nextSeq: 2, canStart: false, stops: [
        driverStopJson('s1', 'Ondipudur', 1, status: 'departed', arrivedAt: '2026-11-06T06:44:40.000Z'),
        driverStopJson('s2', 'Singanallur', 2, status: 'at_stop', time: '06:52', arrivedAt: '2026-11-06T06:52:00.000Z'),
        driverStopJson('s3', 'Race Course', 3, time: '07:02', students: 6),
      ]);
      api.on('POST /transport/trips/trip-1/stops/s2/arrive', atStop);
      api.on('POST /transport/trips/trip-1/stops/s2/depart', _running(reached: 2, next: 3));
      await _open(tester, api, gateway: gw, clock: _clock(tester));
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      await tester.tap(find.text('Arrived at Singanallur').first);
      await settle(tester);
      expect(api.count('POST', '/transport/trips/trip-1/stops/s2/arrive'), 1);
      expect(find.text('Left Singanallur'), findsWidgets);
      await tester.tap(find.text('Left Singanallur').first);
      await settle(tester);
      expect(api.count('POST', '/transport/trips/trip-1/stops/s2/depart'), 1);
      expect(find.textContaining('Stop 3 of 3'), findsOneWidget);
      await leaveApp(tester);
    });

    testWidgets('an arrival the GPS noticed is announced; the driver\'s own tap is not repeated', (tester) async {
      final api = _api(trips: [_running()]);
      final c = await _open(tester, api, gateway: FakeGateway(), clock: _clock(tester));
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      expect(find.byType(SnackBar), findsNothing);
      List<Map<String, dynamic>> stops(String source) => [
        driverStopJson('s1', 'Ondipudur', 1, status: 'departed', arrivedAt: '2026-11-06T06:44:40.000Z'),
        {...driverStopJson('s2', 'Singanallur', 2, status: 'at_stop', time: '06:52', arrivedAt: '2026-11-06T06:52:00.000Z'), 'source': source},
        driverStopJson('s3', 'Race Course', 3, time: '07:02', students: 6),
      ];
      api.on('GET /transport/driver/today', driverTodayJson(trips: [driverTripJson(tripId: 'trip-1', state: 'running', reached: 1, nextSeq: 2, canStart: false, stops: stops('auto'))]));
      unawaited(c.read(driverTodayProvider.notifier).refresh());
      await settle(tester, 3);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text('Arrived at Singanallur')), findsOneWidget);
      expect(find.text('Left Singanallur'), findsWidgets);
      await leaveApp(tester);

      // A stop the driver marked by hand does not pop up a message.
      final api2 = _api(trips: [_running()]);
      final c2 = await _open(tester, api2, gateway: FakeGateway(), clock: _clock(tester));
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      api2.on('GET /transport/driver/today', driverTodayJson(trips: [driverTripJson(tripId: 'trip-1', state: 'running', reached: 1, nextSeq: 2, canStart: false, stops: stops('driver'))]));
      unawaited(c2.read(driverTodayProvider.notifier).refresh());
      await settle(tester, 3);
      expect(find.byType(SnackBar), findsNothing);
      await leaveApp(tester);
    });

    testWidgets('End trip asks first (Keep going is the default), then ends, stops sharing and goes back', (tester) async {
      final gw = FakeGateway();
      final api = _api(trips: [_running()]);
      api.on('POST /transport/trips/trip-1/end', driverTripJson(tripId: 'trip-1', state: 'completed', reached: 3, nextSeq: 4, canStart: true));
      final c = await _open(tester, api, gateway: gw, clock: _clock(tester));
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      await tester.scrollUntilVisible(find.text('End trip'), 300, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('End trip'));
      await settle(tester);
      expect(find.text('End this trip?'), findsOneWidget);
      await tester.tap(find.text('Keep going'));
      await settle(tester);
      expect(api.count('POST', '/transport/trips/trip-1/end'), 0);
      expect(c.read(sharingControllerProvider).sharing, isTrue);

      await tester.tap(find.text('End trip'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'End trip'));
      await settle(tester);
      expect(api.count('POST', '/transport/trips/trip-1/end'), 1);
      expect(c.read(sharingControllerProvider).sharing, isFalse);
      expect(gw.cancels, 1);
      expect(find.text('Location sharing is ON'), findsNothing);
      expect(find.text('Today'), findsOneWidget, reason: 'back on the trips screen');
      await leaveApp(tester);
    });

    testWidgets('ending without a connection keeps the trip running and sharing on', (tester) async {
      final gw = FakeGateway();
      final api = _api(trips: [_running()]);
      final c = await _open(tester, api, gateway: gw, clock: _clock(tester));
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      api.offline = true;
      await tester.scrollUntilVisible(find.text('End trip'), 300, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('End trip'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'End trip'));
      await settle(tester);
      expect(find.textContaining('The trip is still running'), findsOneWidget);
      expect(c.read(sharingControllerProvider).sharing, isTrue);
      expect(gw.cancels, 0);
      await leaveApp(tester);
    });
  });

  group('signing out', () {
    testWidgets('stops sharing at once and deletes the queued points', (tester) async {
      final gw = FakeGateway();
      final store = MemoryPointStore();
      final clock = _clock(tester);
      final api = _api(trips: [_running()]);
      final c = await _open(tester, api, gateway: gw, store: store, clock: clock);
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      api.on('POST /transport/trips/trip-1/positions', {'title': 'x', 'status': 503}, status: 503);
      gw.emit(fix(clock.now.add(const Duration(seconds: 1))));
      await tester.pump();
      await clock.advance(const Duration(seconds: 6));
      await settle(tester, 3);
      expect(store.points, isNotEmpty);
      expect(c.read(sharingControllerProvider).sharing, isTrue);
      (c.read(sessionProvider.notifier) as HomeSession).signOut();
      await settle(tester);
      expect(c.read(sharingControllerProvider).status, SharingStatus.stopped);
      expect(c.read(sharingControllerProvider).stopReason, StopReason.signedOut);
      expect(gw.cancels, 1);
      expect(store.points, isEmpty);
      await leaveApp(tester);
    });
  });

  group('the persistent banner', () {
    testWidgets('is on every driver screen while sharing, including the Account tab', (tester) async {
      final api = _api(trips: [_running()]);
      await _open(tester, api, gateway: FakeGateway(), clock: _clock(tester));
      await tester.tap(find.text('Continue trip'));
      await settle(tester);
      GoRouter.of(tester.element(find.byType(Scaffold).first)).pop();
      await settle(tester);
      expect(find.text('Location sharing is ON'), findsOneWidget);
      await tester.tap(find.text('Account'));
      await settle(tester);
      expect(find.text('Location sharing is ON'), findsOneWidget);
      await leaveApp(tester);
    });

    testWidgets('is absent when nothing is being shared', (tester) async {
      await _open(tester, _api(), gateway: FakeGateway());
      expect(find.text('Location sharing is ON'), findsNothing);
      expect(find.byType(SharingBanner), findsNothing, reason: 'the shell only adds it while sharing');
      await leaveApp(tester);
    });
  });
}
