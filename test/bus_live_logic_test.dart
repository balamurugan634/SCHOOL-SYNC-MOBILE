import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/bus.dart';
import 'package:schoolsync/data/repositories/bus_repository.dart';
import 'package:schoolsync/features/bus/live_poller.dart';
import 'package:schoolsync/features/bus/live_view_model.dart';

import 'support/bus_support.dart';

BusLiveView view(Map<String, dynamic> json, {DateTime? now, Duration offset = Duration.zero}) => BusLiveView(BusLive.fromJson(json), phoneNow: now ?? busNow, serverOffset: offset);

void main() {
  group('arrival estimate text', () {
    test('is always labelled an estimate', () {
      String t(int m) => etaHeadline(BusEta(minutes: m, seconds: m * 60));
      expect(t(8), 'About 8 min (estimate)');
      expect(t(1), 'About 1 min (estimate)');
      expect(t(0), 'Less than a minute (estimate)');
      expect(t(60), 'About 1 h (estimate)');
      expect(t(75), 'About 1 h 15 min (estimate)');
    });

    test('ago text', () {
      expect(agoText(0), 'just now');
      expect(agoText(2), 'just now');
      expect(agoText(12), '12 s ago');
      expect(agoText(59), '59 s ago');
      expect(agoText(60), '1 min ago');
      expect(agoText(150), '2 min ago');
      expect(agoText(7300), '2 h ago');
      expect(agoText(-5), 'just now');
    });

    test('distance', () {
      expect(distanceText(950), '950 m');
      expect(distanceText(1620), '1.6 km');
    });
  });

  group('running view', () {
    test('headline, ETA card, next stop, your stop', () {
      final v = view(busLiveJson(), now: busNow.add(const Duration(seconds: 10)));
      expect(v.kind, BusScreenKind.live);
      expect(v.headline, 'On its way');
      expect(v.etaText, 'About 6 min (estimate)');
      expect(v.etaDetail, allOf(contains('Around'), contains('1.6 km away')));
      expect(v.etaUnavailable, isNull);
      expect(v.nextStopText, 'Next stop: Lakshmi Mills Junction  ·  1 stop before yours');
      expect(v.myStopText, 'Gandhipuram Bus Stand  ·  scheduled 7:15 am');
      expect(v.stale, isFalse);
    });

    test('"updated N s ago" counts from the fix on the SERVER clock, so a wrong phone clock does not matter', () {
      // The fix is 2 s older than serverTime; 10 s later on the server's clock it is 12 s old.
      expect(view(busLiveJson(), now: busNow.add(const Duration(seconds: 10))).updatedText, 'Updated 12 s ago');
      // The phone clock is 5 minutes fast; the offset taken at the last response corrects it.
      final fast = busNow.add(const Duration(minutes: 5, seconds: 10));
      expect(view(busLiveJson(), now: fast, offset: const Duration(minutes: -5)).updatedText, 'Updated 12 s ago');
      // Without the offset the wrong clock would claim 5 minutes:
      expect(view(busLiveJson(), now: fast).updatedText, 'Updated 5 min ago');
    });

    test('next stop that is the child\'s own', () {
      final j = busLiveJson()..['stopsAway'] = 0;
      expect(view(j).nextStopText, endsWith('that is your stop'));
      final several = busLiveJson()..['stopsAway'] = 3;
      expect(view(several).nextStopText, endsWith('3 stops before yours'));
    });

    test('the bus has already been to the stop', () {
      final v = view(busLiveJson(passed: true, withEta: false, etaUnavailable: 'passed'));
      expect(v.etaText, isNull);
      expect(v.etaUnavailable, 'The bus has already been to your stop.');
      expect(v.nextStopText, isNot(contains('before yours')));
    });

    test('no position yet', () {
      final v = view(busLiveJson(withPosition: false, withEta: false));
      expect(v.kind, BusScreenKind.noPositionYet);
      expect(v.headline, 'Trip started');
      expect(v.updatedText, isNull);
      expect(v.etaUnavailable, contains('first location'));
    });

    test('the reasons the server gives for a missing estimate', () {
      expect(view(busLiveJson(withEta: false, etaUnavailable: 'stop_has_no_location')).etaUnavailable, contains('no map location'));
      expect(view(busLiveJson(withEta: false, etaUnavailable: 'no_stop')).etaUnavailable, contains('not set'));
      expect(view(busLiveJson(withEta: false, etaUnavailable: 'something_new')).etaUnavailable, contains('No arrival estimate'));
    });
  });

  group('stale signal', () {
    test('the server flag turns the view into "signal lost" and removes the estimate', () {
      final v = view(busLiveJson(stale: true, ageSeconds: 130), now: busNow);
      expect(v.stale, isTrue);
      expect(v.kind, BusScreenKind.signalLost);
      expect(v.etaText, isNull);
      expect(v.staleText, 'Signal lost. Last seen 2 min ago.');
      expect(v.etaUnavailable, contains('signal was lost'));
    });

    test('a fix that grows older than 60 s while the screen sits there is stale before the next poll says so', () {
      final j = busLiveJson(ageSeconds: 5); // 5 s old when the server answered
      expect(view(j, now: busNow.add(const Duration(seconds: 40))).stale, isFalse); // 45 s old now
      expect(view(j, now: busNow.add(const Duration(seconds: 56))).stale, isTrue); // 61 s old now
      expect(view(j, now: busNow.add(const Duration(seconds: 56))).kind, BusScreenKind.signalLost);
    });

    test('exactly 60 s is not yet stale, 61 s is', () {
      final j = busLiveJson(ageSeconds: 0);
      expect(view(j, now: busNow.add(const Duration(seconds: 60))).stale, isFalse);
      expect(view(j, now: busNow.add(const Duration(seconds: 61))).stale, isTrue);
    });
  });

  group('the other states', () {
    test('no trip running shows the scheduled time of the next run', () {
      final v = view(busLiveJson(state: 'not_started', message: 'The pick-up run has not started yet.'));
      expect(v.kind, BusScreenKind.waiting);
      expect(v.headline, 'No trip running');
      expect(v.nextRunText, 'Next run: Pick-up at 6:45 am');
      expect(v.etaText, isNull);
      expect(v.updatedText, isNull);
      expect(v.etaUnavailable, isNull);
    });

    test('finished, cancelled, tracking off, no bus, unknown', () {
      expect(view(busLiveJson(state: 'completed')).kind, BusScreenKind.completed);
      expect(view(busLiveJson(state: 'cancelled')).headline, 'Trip cancelled');
      expect(view(busLiveJson(state: 'tracking_off', trackingEnabled: false)).headline, 'Live tracking is off');
      expect(view(busLiveJson(state: 'no_bus')).kind, BusScreenKind.noBus);
      expect(view(busLiveJson(state: 'brand_new')).kind, BusScreenKind.unknown);
      // No position is ever shown after the trip, even if a buggy server sent one.
      final j = busLiveJson(state: 'completed')..['position'] = {'lat': 11.0, 'lng': 76.9, 'recordedAt': busNow.toIso8601String(), 'ageSeconds': 1, 'stale': false};
      expect(view(j).updatedText, isNull);
      expect(view(j).stale, isFalse);
    });
  });

  group('stop timeline', () {
    test('passed / bus here / next / upcoming with times, and the child\'s stop marked', () {
      final j = busLiveJson();
      (j['stops'] as List)[2]['status'] = 'at_stop';
      (j['stops'] as List)[1]['status'] = 'skipped';
      final tl = view(j).timeline;
      expect(tl.map((e) => e.statusLabel), ['Passed', 'Skipped', 'Bus is here', 'Next stop', 'Upcoming']);
      expect(tl[0].timeLabel, isNotEmpty);
      expect(tl[3].timeLabel, '7:08 am');
      expect(tl.where((e) => e.isMine).single.stop.name, 'Gandhipuram Bus Stand');
    });

    test('the child\'s stop is found through myStop even when isMine is missing', () {
      final j = busLiveJson();
      for (final s in j['stops'] as List) {
        s['isMine'] = false;
      }
      expect(view(j).timeline.where((e) => e.isMine).single.stop.id, 's5');
    });
  });

  group('LivePoller (cadence, ETag, offline)', () {
    late ManualClock clock;
    late List<LiveSnapshot> snaps;
    late List<String?> etags;
    late FutureOr<LiveFetch> Function(String? etag) behaviour;
    late LivePoller poller;
    var n = 0;

    LiveFetch fresh({String? etag, int minutes = 6}) => LiveFetch.fresh(BusLive.fromJson(busLiveJson(etaMinutes: minutes)), etag: etag ?? 'W/"${++n}"', serverTime: clock.now.add(const Duration(seconds: 3)));

    setUp(() {
      n = 0;
      clock = ManualClock();
      snaps = [];
      etags = [];
      behaviour = (_) => fresh();
      poller = LivePoller(
        fetch: (etag) async {
          etags.add(etag);
          return behaviour(etag);
        },
        onChange: snaps.add,
        schedule: clock.schedule,
        now: clock.read,
      );
    });

    tearDown(() => poller.dispose());

    test('polls at once, then every 10 s in the foreground', () async {
      poller.start();
      await clock.advance(Duration.zero);
      expect(etags, hasLength(1));
      expect(snaps.last.live, isNotNull);
      expect(snaps.last.loading, isFalse);
      expect(poller.nextDelay, const Duration(seconds: 10));
      await clock.advance(const Duration(seconds: 9));
      expect(etags, hasLength(1));
      await clock.advance(const Duration(seconds: 1));
      expect(etags, hasLength(2));
      await clock.advance(const Duration(seconds: 30));
      expect(etags, hasLength(5));
    });

    test('in the background it polls every 60 s; coming back polls immediately and returns to 10 s', () async {
      poller.start();
      await clock.advance(Duration.zero);
      poller.setForeground(false);
      expect(poller.nextDelay, const Duration(seconds: 60));
      await clock.advance(const Duration(seconds: 59));
      expect(etags, hasLength(1));
      await clock.advance(const Duration(seconds: 1));
      expect(etags, hasLength(2));
      poller.setForeground(true);
      await clock.advance(Duration.zero);
      expect(etags, hasLength(3), reason: 'refresh on resume');
      expect(poller.nextDelay, const Duration(seconds: 10));
    });

    test('sends the last ETag; a 304 keeps the screen as it is and only moves the clocks', () async {
      poller.start();
      await clock.advance(Duration.zero);
      final first = snaps.last;
      expect(etags.last, isNull);
      behaviour = (e) => LiveFetch.notModified(etag: e, serverTime: clock.now.add(const Duration(seconds: 3)));
      await clock.advance(const Duration(seconds: 10));
      expect(etags.last, first.live == null ? null : 'W/"1"');
      final after = snaps.last;
      expect(after.live, same(first.live), reason: 'the payload is kept as it was');
      expect(after.fetchedAt, isNot(first.fetchedAt));
      expect(after.error, isNull);
      // The offset is server minus phone; with the +3 s fake it stays 3 s.
      expect(after.serverOffset, const Duration(seconds: 3));
    });

    test('nothing is requested while offline; the screen says paused; reconnecting refreshes at once', () async {
      poller.start();
      await clock.advance(Duration.zero);
      poller.setOnline(false);
      expect(snaps.last.paused, isTrue);
      expect(snaps.last.live, isNotNull, reason: 'the last position stays on screen');
      expect(poller.nextDelay, isNull);
      await clock.advance(const Duration(minutes: 5));
      expect(etags, hasLength(1));
      poller.setOnline(true);
      await clock.advance(Duration.zero);
      expect(etags, hasLength(2));
      expect(snaps.last.paused, isFalse);
    });

    test('starting offline never calls the API', () async {
      poller.setOnline(false);
      poller.start();
      await clock.advance(const Duration(minutes: 1));
      expect(etags, isEmpty);
      expect(snaps.last.paused, isTrue);
      expect(snaps.last.loading, isFalse);
    });

    test('failures keep the last data, back off 20 s / 40 s / 60 s and recover', () async {
      poller.start();
      await clock.advance(Duration.zero);
      behaviour = (_) => throw const AppException(kind: ErrorKind.network, code: 'NETWORK', message: 'x');
      await clock.advance(const Duration(seconds: 10));
      expect(snaps.last.error, isA<AppException>());
      expect(snaps.last.live, isNotNull);
      expect(poller.nextDelay, const Duration(seconds: 20));
      await clock.advance(const Duration(seconds: 20));
      expect(poller.nextDelay, const Duration(seconds: 40));
      await clock.advance(const Duration(seconds: 40));
      expect(poller.nextDelay, const Duration(seconds: 60));
      await clock.advance(const Duration(seconds: 60));
      expect(poller.nextDelay, const Duration(seconds: 60));
      behaviour = (_) => fresh();
      await clock.advance(const Duration(seconds: 60));
      expect(snaps.last.error, isNull);
      expect(poller.nextDelay, const Duration(seconds: 10));
    });

    test('a 404 / 403 / 422 stops polling (retrying cannot help); refreshNow tries again', () async {
      behaviour = (_) => throw const AppException(kind: ErrorKind.notFound, code: 'NOT_FOUND', message: 'x', status: 404);
      poller.start();
      await clock.advance(Duration.zero);
      expect(snaps.last.halted, isTrue);
      expect(poller.nextDelay, isNull);
      await clock.advance(const Duration(minutes: 3));
      expect(etags, hasLength(1));
      behaviour = (_) => fresh();
      await poller.refreshNow();
      expect(snaps.last.halted, isFalse);
      expect(snaps.last.live, isNotNull);
      expect(poller.nextDelay, const Duration(seconds: 10));
    });

    test('a refresh while a request is running waits for it and then polls once more', () async {
      final gate = Completer<LiveFetch>();
      behaviour = (_) => gate.future;
      poller.start();
      await clock.advance(Duration.zero);
      unawaited(poller.refreshNow());
      await clock.advance(Duration.zero);
      expect(etags, hasLength(1), reason: 'never two requests at once');
      behaviour = (_) => fresh();
      gate.complete(fresh());
      await clock.advance(Duration.zero);
      expect(etags, hasLength(2));
    });

    test('dispose cancels the timer and swallows a late answer', () async {
      final gate = Completer<LiveFetch>();
      behaviour = (_) => gate.future;
      poller.start();
      await clock.advance(Duration.zero);
      final before = snaps.length;
      poller.dispose();
      gate.complete(fresh());
      await clock.advance(const Duration(minutes: 2));
      expect(snaps.length, before);
      expect(clock.pending, 0);
      expect(etags, hasLength(1));
    });
  });
}
