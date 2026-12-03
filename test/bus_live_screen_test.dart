import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/connectivity.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:schoolsync/data/models/bus.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/bus/live_bus_screen.dart';
import 'package:schoolsync/features/bus/live_map.dart';
import 'package:schoolsync/features/bus/live_providers.dart';

import 'support/bus_support.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

const _child1 = '01a15f30-0fbd-744b-ad80-6a39209c98d9';
const _child2 = '01a15f30-0fbd-744b-ad80-111111111111';

Me _parentWithTwoChildren() {
  final j = (jsonDecode(File('test/fixtures/me_parent.json').readAsStringSync()) as Map).cast<String, dynamic>();
  ((j['profile'] as Map)['children'] as List).add({'studentId': _child2, 'name': 'Meera Bose', 'admissionNo': 'GV20260002', 'grade': 'Grade 3', 'section': 'B', 'sectionId': null, 'photoUrl': null});
  return Me.fromJson(j);
}

Future<void> _settle(WidgetTester tester, [int steps = 8]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

BusFakeApi _api(Map<String, dynamic> live, {Map<String, String>? headers}) {
  final api = BusFakeApi()..fallback = serveFixtures;
  api.on('GET /transport/live', live);
  api.responseHeaders['GET /transport/live'] = headers ?? {'ETag': 'W/"v1"', 'X-Server-Time': busNow.toIso8601String()};
  return api;
}

Future<void> _pump(WidgetTester tester, BusFakeApi api, {Me? me, String role = 'parent', double scale = 1, Brightness brightness = Brightness.light, String? studentId, DateTime Function()? clock, List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    await appAround(api, me ?? loadMe(role), LiveBusScreen(studentId: studentId), textScale: scale, brightness: brightness, overrides: [
      busMapBuilderProvider.overrideWithValue(fakeBusMap),
      busClockProvider.overrideWithValue(clock ?? () => busNow),
      ...overrides,
    ]),
  );
  await _settle(tester);
}

/// The page's own (vertical) scroll view: parents also have the child selector's horizontal list above it.
final _page = find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical).first;

/// Scrolls the page until [finder] is built and on screen (a lazy list builds only what is near the viewport).
Future<void> _see(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: _page, maxScrolls: 60);
  await tester.pump();
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Map<String, dynamic> _live(Map<String, dynamic> base) => base..['studentId'] = _child1..['studentName'] = 'Ishaan Bose';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  for (final scale in [1.0, 2.0]) {
    final pct = '${(scale * 100).round()}% text';

    group('running at $pct', () {
      testWidgets('the ETA card, the map, the child\'s stop and the stop timeline', (tester) async {
        final api = _api(_live(busLiveJson()));
        await _pump(tester, api, scale: scale);
        expect(find.byType(ErrorState), findsNothing);
        expect(find.text('On its way'), findsOneWidget);
        expect(find.textContaining('About 6 min'), findsOneWidget);
        expect(find.textContaining('(estimate)'), findsOneWidget);
        expect(find.textContaining('Updated'), findsOneWidget);
        expect(find.textContaining('Next stop: Lakshmi Mills Junction'), findsOneWidget);
        await _see(tester, find.byKey(const Key('fake-bus-map')));
        expect(find.textContaining('bus=at stale=false stops=5 mine=s5'), findsOneWidget);
        // timeline
        await _see(tester, find.text('Stops'));
        await _see(tester, find.text('Your stop'));
        expect(find.text('Ondipudur'), findsOneWidget);
        expect(find.textContaining('Passed'), findsWidgets);
        expect(find.textContaining('Next stop'), findsWidgets);
        // static facts keep working next to the live part
        await _see(tester, find.text('Route and timings'));
        expect(find.text('Route and timings'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });

      testWidgets('signal lost: a warning, the bus greyed on the map, no estimate', (tester) async {
        final api = _api(_live(busLiveJson(stale: true, ageSeconds: 130)));
        await _pump(tester, api, scale: scale);
        expect(find.text('Signal lost'), findsWidgets);
        expect(find.textContaining('Last seen 2 min ago'), findsOneWidget);
        expect(find.textContaining('About'), findsNothing);
        await _see(tester, find.byKey(const Key('fake-bus-map')));
        expect(find.textContaining('stale=true'), findsOneWidget);
        await _leave(tester);
      });

      testWidgets('trip started but no position yet', (tester) async {
        final api = _api(_live(busLiveJson(withPosition: false, withEta: false, message: 'The bus has started. Waiting for its location.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('Trip started'), findsOneWidget);
        expect(find.textContaining('first location'), findsOneWidget);
        expect(find.textContaining('Updated'), findsNothing);
        await _see(tester, find.byKey(const Key('fake-bus-map')));
        expect(find.textContaining('bus=none'), findsOneWidget, reason: 'the stops are drawn, the bus is not');
        await _leave(tester);
      });

      testWidgets('the bus has passed the child\'s stop', (tester) async {
        final api = _api(_live(busLiveJson(passed: true, withEta: false, etaUnavailable: 'passed')));
        await _pump(tester, api, scale: scale);
        expect(find.textContaining('already been to your stop'), findsOneWidget);
        expect(find.textContaining('About'), findsNothing);
        await _leave(tester);
      });
    });

    group('other states at $pct', () {
      testWidgets('no trip running shows the scheduled time and no map', (tester) async {
        final api = _api(_live(busLiveJson(state: 'not_started', message: 'The pick-up run has not started yet.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('No trip running'), findsOneWidget);
        expect(find.text('Next run: Pick-up at 6:45 am'), findsOneWidget);
        expect(find.byKey(const Key('fake-bus-map')), findsNothing);
        await _see(tester, find.text('Ondipudur'));
        expect(find.text('Ondipudur'), findsOneWidget, reason: 'the stop list is still there');
        await _leave(tester);
      });

      testWidgets('finished: a summary of the stops, no map', (tester) async {
        final api = _api(_live(busLiveJson(state: 'completed', message: 'Today\'s trips are finished.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('Trip finished'), findsOneWidget);
        expect(find.byKey(const Key('fake-bus-map')), findsNothing);
        await _see(tester, find.text('Stops'));
        expect(find.textContaining('Passed'), findsWidgets);
        await _leave(tester);
      });

      testWidgets('cancelled', (tester) async {
        final api = _api(_live(busLiveJson(state: 'cancelled', message: 'Today\'s trip was cancelled.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('Trip cancelled'), findsOneWidget);
        expect(find.byKey(const Key('fake-bus-map')), findsNothing);
        await _leave(tester);
      });

      testWidgets('tracking switched off by the school: says so, keeps the route facts', (tester) async {
        final api = _api(_live(busLiveJson(state: 'tracking_off', trackingEnabled: false, message: 'Live tracking is switched off by the school.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('Live tracking is off'), findsOneWidget);
        expect(find.textContaining('switched off by the school'), findsWidgets);
        expect(find.byKey(const Key('fake-bus-map')), findsNothing);
        await _see(tester, find.text('Route and timings'));
        expect(find.text('Route and timings'), findsOneWidget);
        await _leave(tester);
      });

      testWidgets('no bus for this child', (tester) async {
        final api = _api(_live(busLiveJson(state: 'no_bus', message: 'No bus.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('Not on a school bus'), findsOneWidget);
        await _leave(tester);
      });

      testWidgets('unknown state from a newer server still shows its message', (tester) async {
        final api = _api(_live(busLiveJson(state: 'something_new', message: 'A sentence from the server.')));
        await _pump(tester, api, scale: scale);
        expect(find.text('A sentence from the server.'), findsOneWidget);
        expect(find.byType(ErrorState), findsNothing);
        await _leave(tester);
      });
    });

    group('errors and offline at $pct', () {
      testWidgets('offline with nothing loaded, then it works after Try again', (tester) async {
        final api = _api(_live(busLiveJson()));
        api.offline = true;
        await _pump(tester, api, scale: scale);
        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.text('You are offline'), findsOneWidget);
        api.offline = false;
        await tester.tap(find.text('Try again'));
        await _settle(tester);
        expect(find.byType(ErrorState), findsNothing);
        expect(find.textContaining('About 6 min'), findsOneWidget);
        await _leave(tester);
      });

      testWidgets('a server error shows the friendly error with a retry', (tester) async {
        final api = _api(_live(busLiveJson()));
        api.on('GET /transport/live', {'title': 'Boom', 'code': 'INTERNAL', 'status': 500}, status: 500);
        await _pump(tester, api, scale: scale);
        expect(find.byType(ErrorState), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
        await _leave(tester);
      });

      testWidgets('404 (a child outside the caller\'s scope) is "no bus information", not a crash', (tester) async {
        final api = _api(_live(busLiveJson()));
        api.on('GET /transport/live', {'title': 'Not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
        await _pump(tester, api, scale: scale);
        expect(find.text('No bus information'), findsOneWidget);
        expect(find.byType(ErrorState), findsNothing);
        await _leave(tester);
      });

      testWidgets('a poll that fails after data was shown keeps the last position and says it is offline', (tester) async {
        final api = _api(_live(busLiveJson()));
        await _pump(tester, api, scale: scale);
        expect(find.textContaining('About 6 min'), findsOneWidget);
        api.offline = true;
        await tester.pump(const Duration(seconds: 11));
        await _settle(tester);
        expect(find.textContaining('You are offline'), findsOneWidget);
        expect(find.textContaining('About 6 min'), findsOneWidget, reason: 'the last known estimate stays');
        await _see(tester, find.byKey(const Key('fake-bus-map')));
        await _leave(tester);
      });
    });
  }

  group('polling on screen', () {
    testWidgets('every 10 s with the last ETag; 304 keeps the screen; "updated N s ago" counts on', (tester) async {
      var phone = busNow;
      final api = _api(_live(busLiveJson()));
      await _pump(tester, api, clock: () => phone);
      expect(api.count('GET', '/transport/live'), 1);
      expect(api.requests.last.headers.containsKey('If-None-Match'), isFalse);
      expect(find.text('Updated just now'), findsOneWidget);

      api.on('GET /transport/live', null, status: 304);
      api.responseHeaders['GET /transport/live'] = {'ETag': 'W/"v1"', 'X-Server-Time': busNow.add(const Duration(seconds: 10)).toIso8601String()};
      phone = busNow.add(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      await _settle(tester, 3);
      expect(api.count('GET', '/transport/live'), 2);
      expect(api.requests.last.headers['If-None-Match'], 'W/"v1"');
      expect(find.textContaining('About 6 min'), findsOneWidget, reason: 'a 304 leaves the screen as it is');
      expect(find.text('Updated 12 s ago'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('leaving the screen stops the polling', (tester) async {
      final api = _api(_live(busLiveJson()));
      await _pump(tester, api);
      await _leave(tester);
      final n = api.count('GET', '/transport/live');
      await tester.pump(const Duration(minutes: 2));
      expect(api.count('GET', '/transport/live'), n);
    });

    testWidgets('offline pauses the polling and reconnecting refreshes at once', (tester) async {
      final api = _api(_live(busLiveJson()));
      await _pump(tester, api);
      expect(api.count('GET', '/transport/live'), 1);
      final element = tester.element(find.byType(LiveBusScreen));
      final container = ProviderScope.containerOf(element);
      (container.read(onlineProvider.notifier) as TestOnline).set(false);
      await _settle(tester, 3);
      expect(find.textContaining('You are offline'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(api.count('GET', '/transport/live'), 1, reason: 'no requests while offline');
      (container.read(onlineProvider.notifier) as TestOnline).set(true);
      await _settle(tester, 3);
      expect(api.count('GET', '/transport/live'), 2);
      expect(find.textContaining('You are offline'), findsNothing);
      await _leave(tester);
    });
  });

  group('whose bus', () {
    testWidgets('a student asks without a studentId', (tester) async {
      final api = _api(busLiveJson(studentName: 'Ishaan Bose'));
      await _pump(tester, api, role: 'student');
      expect(api.requests.firstWhere((r) => r.path == '/transport/live').query, isEmpty);
      expect(find.text('Ishaan'), findsNothing, reason: 'students have no child selector');
      await _leave(tester);
    });

    testWidgets('a parent asks for the selected child', (tester) async {
      final api = _api(_live(busLiveJson()));
      await _pump(tester, api);
      expect(api.requests.firstWhere((r) => r.path == '/transport/live').query, {'studentId': _child1});
      await _leave(tester);
    });

    testWidgets('a notification for another child opens that child\'s bus (and the selector follows)', (tester) async {
      final api = _api(busLiveJson(studentId: _child2, studentName: 'Meera Bose'));
      await _pump(tester, api, me: _parentWithTwoChildren(), studentId: _child2);
      final asked = api.requests.where((r) => r.path == '/transport/live').map((r) => r.query['studentId']).toSet();
      expect(asked, {_child2}, reason: 'the first request must already be for the right child');
      expect(find.text('Meera'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a studentId that is not one of the parent\'s children is ignored', (tester) async {
      final api = _api(_live(busLiveJson()));
      await _pump(tester, api, me: _parentWithTwoChildren(), studentId: 'not-my-child-0000');
      final asked = api.requests.where((r) => r.path == '/transport/live').map((r) => r.query['studentId']).toSet();
      expect(asked, {_child1});
      await _leave(tester);
    });

    testWidgets('switching the child on the selector loads that child\'s bus', (tester) async {
      final api = BusFakeApi()..fallback = serveFixtures;
      api.onFn('GET /transport/live', (r) => (200, r.query['studentId'] == _child2 ? busLiveJson(studentId: _child2, studentName: 'Meera Bose', state: 'not_started') : _live(busLiveJson())));
      await _pump(tester, api, me: _parentWithTwoChildren());
      expect(find.text('On its way'), findsOneWidget);
      await tester.tap(find.text('Meera'));
      await _settle(tester);
      expect(find.text('No trip running'), findsOneWidget);
      expect(api.requests.where((r) => r.path == '/transport/live').last.query, {'studentId': _child2});
      await _leave(tester);
    });
  });

  group('look', () {
    for (final state in ['running', 'not_started', 'tracking_off']) {
      testWidgets('$state in dark mode', (tester) async {
        final api = _api(_live(busLiveJson(state: state, trackingEnabled: state != 'tracking_off')));
        await _pump(tester, api, brightness: Brightness.dark);
        expect(find.byType(ErrorState), findsNothing);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('the ETA card reads as one phrase to a screen reader', (tester) async {
      final api = _api(_live(busLiveJson()));
      final handle = tester.ensureSemantics();
      await _pump(tester, api);
      expect(find.bySemanticsLabel(RegExp('About 6 min \\(estimate\\)')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('Lakshmi Mills Junction, Next stop')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Gandhipuram Bus Stand, Upcoming.*your stop')), findsOneWidget);
      handle.dispose();
      await _leave(tester);
    });
  });

  group('map data', () {
    test('only stops with coordinates are drawn; the bus joins the bounds; an empty map is not drawn', () {
      final j = busLiveJson();
      ((j['stops'] as List)[1] as Map)['lat'] = null;
      final live = BusLive.fromJson(j);
      final d = BusMapData(stops: live.stops, bus: live.position);
      expect(d.drawableStops, hasLength(4));
      expect(d.points, hasLength(5), reason: '4 stops and the bus');
      expect(d.canDraw, isTrue);
      expect(const BusMapData(stops: []).canDraw, isFalse);
      expect(BusMapData(stops: live.stops.where((s) => !s.hasLocation).toList()).canDraw, isFalse);
    });
  });
}
