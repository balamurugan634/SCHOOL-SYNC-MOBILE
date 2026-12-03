import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/bus.dart';
import 'package:schoolsync/features/driver/trip_uploader.dart';

import 'support/bus_support.dart';

AppException http(int status, String code, {Map<String, List<String>>? headers}) => AppException.fromProblem(status, problem(status, code), headers: headers);

const network = AppException(kind: ErrorKind.network, code: 'NETWORK', message: 'offline');

PositionsResult ok({String status = 'running', int minIntervalMs = 3000, DateTime? server, List<Map<String, dynamic>> events = const []}) =>
    PositionsResult.fromJson(positionsResultJson(status: status, minIntervalMs: minIntervalMs, serverTime: server?.toIso8601String(), events: events));

/// Everything a test needs: a manual clock, a fake GPS, a fake API and an in-memory disk queue.
class Rig {
  Rig({DateTime? tripStart}) : tripStart = tripStart ?? busNow {
    up = TripUploader(
      upload: (id, pts) {
        uploadTimes.add(clock.now);
        uploads.add(List.of(pts));
        final h = handler;
        return h == null ? Future.value(ok()) : h(id, List.of(pts));
      },
      source: source,
      store: store,
      schedule: clock.schedule,
      now: clock.read,
      onState: states.add,
      onUploaded: results.add,
    );
  }

  final DateTime tripStart;
  final clock = ManualClock();
  final source = FakeLocationSource();
  final store = MemoryPointStore();
  final uploads = <List<TripPoint>>[];
  final uploadTimes = <DateTime>[];
  final states = <SharingState>[];
  final results = <PositionsResult>[];
  Future<PositionsResult> Function(String id, List<TripPoint> pts)? handler;
  late final TripUploader up;

  Future<bool> begin({String? tripId = 't1', bool running = true, UploadHints hints = const UploadHints()}) => up.begin(tripId: tripId, running: running, tripStartedAt: tripStart, hints: hints);

  /// One fix "taken now" (GPS time = clock), delivered to the uploader.
  Future<void> fixNow({double? acc = 7, double lat = 11.0, double lng = 76.97}) async {
    source.emit(fix(clock.now, acc: acc, lat: lat, lng: lng));
    await pumpEventQueue();
  }

  /// A fix every [every] for [total] (the clock advances first, so the timers run in between).
  Future<void> drive(Duration total, {Duration every = const Duration(seconds: 3)}) async {
    for (var t = Duration.zero; t < total; t += every) {
      await clock.advance(every);
      await fixNow();
    }
  }

  SharingState get state => up.state;
}

void main() {
  group('never collects without a running trip', () {
    test('no trip id, or a trip that is not running: nothing starts', () async {
      final r = Rig();
      expect(await r.begin(tripId: null), isFalse);
      expect(await r.begin(tripId: '', running: true), isFalse);
      expect(await r.begin(tripId: 't1', running: false), isFalse);
      expect(r.source.listens, 0, reason: 'the location source was never subscribed, so no GPS and no foreground service');
      expect(r.clock.pending, 0);
      expect(r.state.status, SharingStatus.idle);
      expect(r.up.running, isFalse);
    });

    test('fixes that arrive without a trip are ignored', () async {
      final r = Rig();
      await r.fixNow();
      expect(r.up.queued, isEmpty);
      expect(r.uploads, isEmpty);
    });

    test('a running trip subscribes once, shows ON, and starting the same trip again is a no-op', () async {
      final r = Rig();
      expect(await r.begin(), isTrue);
      expect(await r.begin(), isTrue);
      expect(r.source.listens, 1);
      expect(r.state.status, SharingStatus.active);
      expect(r.state.sharing, isTrue);
      expect(r.state.tripId, 't1');
      expect(r.clock.pendingDelays, [const Duration(seconds: 5)]);
    });
  });

  group('which fixes are kept', () {
    test('worse than 100 m, (0,0), impossible coordinates, the future and the far past are dropped', () async {
      final r = Rig();
      await r.begin();
      await r.fixNow(acc: 100.5);
      await r.fixNow(lat: 0, lng: 0);
      await r.fixNow(lat: 95);
      source(r, busNow.add(const Duration(minutes: 2))); // from the future
      source(r, busNow.subtract(const Duration(minutes: 3))); // before the trip started (minus the 2 minute grace)
      await pumpEventQueue();
      expect(r.up.queued, isEmpty);
      await r.fixNow(acc: 100);
      expect(r.up.queued, hasLength(1), reason: '100 m exactly is still accepted');
      source(r, busNow.subtract(const Duration(minutes: 1))); // older than the last fix we hold
      await pumpEventQueue();
      expect(r.up.queued, hasLength(1));
    });

    test('a fix up to 2 minutes before the trip start is fine (the server allows it)', () async {
      final r = Rig();
      await r.begin();
      source(r, busNow.subtract(const Duration(minutes: 1, seconds: 59)));
      await pumpEventQueue();
      expect(r.up.queued, hasLength(1));
    });

    test('the same fix twice, or one that is not newer than the last, is kept once', () async {
      final r = Rig();
      await r.begin();
      await r.fixNow();
      await r.fixNow();
      expect(r.up.queued, hasLength(1));
      await r.clock.advance(const Duration(seconds: 3));
      await r.fixNow();
      expect(r.up.queued, hasLength(2));
    });

    test('the points that go out carry the GPS time, in UTC, oldest first', () async {
      final r = Rig();
      await r.begin();
      await r.clock.advance(const Duration(seconds: 2));
      await r.fixNow();
      await r.clock.advance(const Duration(seconds: 2));
      await r.fixNow();
      await r.clock.advance(const Duration(seconds: 1));
      final sent = r.uploads.single;
      expect(sent.map((p) => p.recordedAt), [busNow.add(const Duration(seconds: 2)), busNow.add(const Duration(seconds: 4))]);
      expect(sent.every((p) => p.recordedAt.isUtc), isTrue);
    });
  });

  group('batching and cadence', () {
    test('a request every 5 s with whatever was collected, never an empty request', () async {
      final r = Rig();
      await r.begin();
      await r.clock.advance(const Duration(seconds: 20));
      expect(r.uploads, isEmpty, reason: 'nothing collected, nothing sent');
      await r.drive(const Duration(seconds: 15));
      expect(r.uploads.map((u) => u.length), [1, 2, 1], reason: 'ticks at 5, 10, 15 s; the fix taken at 15 s goes with the next one');
      for (var i = 1; i < r.uploadTimes.length; i++) {
        expect(r.uploadTimes[i].difference(r.uploadTimes[i - 1]), greaterThanOrEqualTo(const Duration(seconds: 3)));
      }
    });

    test('at most 20 points per request, oldest first, and a backlog is caught up at the 3 s minimum (never faster)', () async {
      final r = Rig();
      r.handler = (_, _) async => throw network; // collect 45 points offline first
      await r.begin();
      await r.drive(const Duration(seconds: 45), every: const Duration(seconds: 1));
      r.uploads.clear();
      r.uploadTimes.clear();
      r.handler = null; // back online
      await r.clock.advance(const Duration(seconds: 20));
      expect(r.uploads.map((u) => u.length), everyElement(lessThanOrEqualTo(20)));
      expect(r.uploads.first, hasLength(20));
      expect(r.uploads.fold<int>(0, (a, b) => a + b.length), greaterThanOrEqualTo(45));
      // oldest first across the whole catch-up
      final all = [for (final u in r.uploads) ...u];
      for (var i = 1; i < all.length; i++) {
        expect(all[i].recordedAt.isAfter(all[i - 1].recordedAt), isTrue);
      }
      for (var i = 1; i < r.uploadTimes.length; i++) {
        expect(r.uploadTimes[i].difference(r.uploadTimes[i - 1]), greaterThanOrEqualTo(const Duration(seconds: 3)));
      }
      expect(r.uploadTimes[1].difference(r.uploadTimes[0]), const Duration(seconds: 3), reason: 'still behind: next batch at the minimum');
      expect(r.up.queued.length, lessThan(20));
    });

    test('a smaller maxBatch from the server is honoured; the 3 s floor holds even if the server says less', () async {
      final r = Rig();
      r.handler = (_, _) async => throw network;
      await r.begin(hints: const UploadHints(maxBatch: 7, minIntervalSeconds: 1));
      await r.drive(const Duration(seconds: 20), every: const Duration(seconds: 1));
      r.handler = (_, _) async => ok(minIntervalMs: 500);
      r.uploads.clear();
      r.uploadTimes.clear();
      await r.clock.advance(const Duration(seconds: 30));
      expect(r.uploads.first, hasLength(7));
      for (var i = 1; i < r.uploadTimes.length; i++) {
        expect(r.uploadTimes[i].difference(r.uploadTimes[i - 1]), greaterThanOrEqualTo(const Duration(seconds: 3)));
      }
    });

    test('the server may ask for more spacing (minIntervalMs) and gets it', () async {
      final r = Rig();
      r.handler = (_, _) async => ok(minIntervalMs: 8000);
      await r.begin();
      await r.drive(const Duration(seconds: 40), every: const Duration(seconds: 1));
      for (var i = 1; i < r.uploadTimes.length; i++) {
        expect(r.uploadTimes[i].difference(r.uploadTimes[i - 1]), greaterThanOrEqualTo(const Duration(seconds: 8)));
      }
    });

    test('a request never starts while the previous one is still running', () async {
      final r = Rig();
      final gate = Completer<PositionsResult>();
      r.handler = (_, _) => gate.future;
      await r.begin();
      await r.drive(const Duration(seconds: 30));
      expect(r.uploads, hasLength(1));
      gate.complete(ok());
      await pumpEventQueue();
      await r.clock.advance(const Duration(seconds: 6));
      expect(r.uploads.length, greaterThanOrEqualTo(2));
    });

    test('stop events of the answers are passed on (the screen shows "Arrived at ...")', () async {
      final r = Rig();
      r.handler = (_, _) async => ok(events: [
        {'kind': 'arrived', 'stopId': 's3', 'seq': 3, 'at': busNow.toIso8601String(), 'source': 'auto'},
      ]);
      await r.begin();
      await r.drive(const Duration(seconds: 6));
      expect(r.results.first.events.single.arrived, isTrue);
    });
  });

  group('offline', () {
    test('points are kept and written to disk, tries back off 5/10/15 s, and everything arrives in order when the network returns', () async {
      final r = Rig();
      r.handler = (_, _) async => throw network;
      await r.begin();
      await r.drive(const Duration(seconds: 60), every: const Duration(seconds: 2));
      expect(r.state.status, SharingStatus.offline);
      expect(r.state.sharing, isTrue, reason: 'still ON, the banner says so');
      expect(r.state.queued, 30);
      expect(r.store.points, hasLength(greaterThan(0)));
      expect(r.store.tripId, 't1');
      final gaps = [for (var i = 1; i < r.uploadTimes.length; i++) r.uploadTimes[i].difference(r.uploadTimes[i - 1]).inSeconds];
      expect(gaps.take(4), [5, 10, 15, 15]);

      final sentOk = <TripPoint>[];
      r.handler = (_, pts) async {
        sentOk.addAll(pts);
        return ok();
      };
      await r.clock.advance(const Duration(seconds: 30));
      expect(sentOk, hasLength(30));
      for (var i = 1; i < sentOk.length; i++) {
        expect(sentOk[i].recordedAt.isAfter(sentOk[i - 1].recordedAt), isTrue);
      }
      expect(r.state.status, SharingStatus.active);
      expect(r.state.queued, 0);
      expect(r.store.points, isEmpty, reason: 'the file is removed once everything is sent');
    });

    test('server trouble (5xx) is treated like offline: nothing is lost', () async {
      final r = Rig();
      r.handler = (_, _) async => throw http(503, 'UNAVAILABLE');
      await r.begin();
      await r.drive(const Duration(seconds: 12));
      expect(r.state.status, SharingStatus.offline);
      expect(r.state.queued, greaterThan(0));
      expect(r.up.running, isTrue);
    });

    test('at most 200 points are held; the older ones are thinned to every 3rd, the newest 40 stay complete', () async {
      final r = Rig();
      r.handler = (_, _) async => throw network;
      await r.begin();
      for (var i = 0; i < 260; i++) {
        await r.clock.advance(const Duration(seconds: 1));
        await r.fixNow();
      }
      final q = r.up.queued;
      expect(q.length, lessThanOrEqualTo(TripUploader.maxBuffered));
      expect(q.length, greaterThan(100));
      for (var i = 1; i < q.length; i++) {
        expect(q[i].recordedAt.isAfter(q[i - 1].recordedAt), isTrue, reason: 'still in time order');
      }
      final tail = q.sublist(q.length - TripUploader.keepIntact);
      for (var i = 1; i < tail.length; i++) {
        expect(tail[i].recordedAt.difference(tail[i - 1].recordedAt), const Duration(seconds: 1));
      }
      expect(q.last.recordedAt, r.clock.now);
    });

    test('a 429 waits what the server says and sends the same points again, losing none', () async {
      final r = Rig();
      var calls = 0;
      r.handler = (_, pts) async {
        calls++;
        if (calls == 1) throw http(429, 'POSITIONS_TOO_FAST', headers: {'retry-after': ['7']});
        return ok();
      };
      await r.begin();
      await r.drive(const Duration(seconds: 3));
      await r.clock.advance(const Duration(seconds: 3)); // first request at ~5 s
      expect(r.uploads, hasLength(1));
      expect(r.state.status, SharingStatus.active, reason: 'rate limiting is not "offline"');
      await r.clock.advance(const Duration(seconds: 5));
      expect(r.uploads, hasLength(1), reason: 'Retry-After: 7 s has not passed');
      await r.clock.advance(const Duration(seconds: 3));
      expect(r.uploads, hasLength(2));
      expect(r.uploads[1].map((p) => p.recordedAt), r.uploads[0].map((p) => p.recordedAt));
    });

    test('a 429 without Retry-After waits the 3 s minimum', () async {
      final r = Rig();
      var calls = 0;
      r.handler = (_, _) async => ++calls == 1 ? throw http(429, 'POSITIONS_TOO_FAST') : ok();
      await r.begin();
      await r.drive(const Duration(seconds: 3));
      await r.clock.advance(const Duration(seconds: 3));
      final first = r.uploadTimes.first;
      await r.clock.advance(const Duration(seconds: 4));
      expect(r.uploadTimes.length, 2);
      expect(r.uploadTimes[1].difference(first), const Duration(seconds: 3));
    });

    test('points refused as invalid (422) are dropped so they cannot block the queue', () async {
      final r = Rig();
      var calls = 0;
      r.handler = (_, _) async => ++calls == 1 ? throw http(422, 'VALIDATION_ERROR') : ok();
      await r.begin();
      await r.drive(const Duration(seconds: 6));
      expect(r.up.queued.where((p) => r.uploads.first.contains(p)), isEmpty);
      expect(r.up.running, isTrue);
    });
  });

  group('it stops by itself', () {
    for (final c in [
      ('409 TRIP_NOT_RUNNING (ended or cancelled by the office)', () => http(409, 'TRIP_NOT_RUNNING'), StopReason.tripEnded),
      ('409 TRIP_CANCELLED', () => http(409, 'TRIP_CANCELLED'), StopReason.tripEnded),
      ('404 trip unknown', () => http(404, 'NOT_FOUND'), StopReason.tripEnded),
      ('403 TRACKING_DISABLED (the school switched it off)', () => http(403, 'TRACKING_DISABLED'), StopReason.trackingOff),
      ('403 NOT_TRIP_DRIVER (another login owns the trip)', () => http(403, 'NOT_TRIP_DRIVER'), StopReason.notDriver),
      ('403 FORBIDDEN', () => http(403, 'FORBIDDEN'), StopReason.rejected),
    ]) {
      test(c.$1, () async {
        final r = Rig();
        await r.begin();
        await r.drive(const Duration(seconds: 4));
        r.handler = (_, _) async => throw c.$2();
        await r.drive(const Duration(seconds: 6));
        expect(r.state.status, SharingStatus.stopped);
        expect(r.state.stopReason, c.$3);
        expect(r.state.sharing, isFalse);
        expect(r.up.running, isFalse);
        expect(r.source.cancels, 1, reason: 'the GPS subscription (and the Android foreground service) is cancelled');
        expect(r.clock.pending, 0);
        expect(r.store.tripId, isNull, reason: 'queued points are deleted');
        // nothing is collected or sent afterwards
        final sent = r.uploads.length;
        await r.fixNow();
        await r.clock.advance(const Duration(minutes: 2));
        expect(r.up.queued, isEmpty);
        expect(r.uploads.length, sent);
      });
    }

    test('an answer that says the trip is no longer running stops it too', () async {
      final r = Rig();
      r.handler = (_, _) async => ok(status: 'completed');
      await r.begin();
      await r.drive(const Duration(seconds: 6));
      expect(r.state.stopReason, StopReason.tripEnded);
      expect(r.source.cancels, 1);
    });

    test('stop() (trip ended by the driver, sign-out) cancels GPS and timers and deletes the queue', () async {
      final r = Rig();
      r.handler = (_, _) async => throw network;
      await r.begin();
      await r.drive(const Duration(seconds: 12));
      expect(r.store.points, isNotEmpty);
      await r.up.stop(StopReason.signedOut);
      expect(r.state.stopReason, StopReason.signedOut);
      expect(r.source.cancels, 1);
      expect(r.clock.pending, 0);
      expect(r.store.points, isEmpty);
      expect(r.up.queued, isEmpty);
      await r.up.stop(StopReason.signedOut); // calling it again is harmless
    });

    test('an answer that arrives after stop() is ignored', () async {
      final r = Rig();
      final gate = Completer<PositionsResult>();
      r.handler = (_, _) => gate.future;
      await r.begin();
      await r.drive(const Duration(seconds: 6));
      await r.up.stop(StopReason.userStopped);
      final states = r.states.length;
      gate.complete(ok());
      await r.clock.advance(const Duration(seconds: 30));
      expect(r.states.length, states);
      expect(r.clock.pending, 0);
    });

    test('a trip can be started again after it stopped', () async {
      final r = Rig();
      await r.begin();
      await r.up.stop(StopReason.tripEnded);
      expect(await r.begin(tripId: 't2'), isTrue);
      expect(r.source.listens, 2);
      expect(r.state.tripId, 't2');
    });
  });

  group('after the app was killed mid-trip', () {
    test('queued points of the same trip are restored and sent first; points of another trip are not', () async {
      final r = Rig();
      r.store
        ..tripId = 't1'
        ..points = [for (var i = 1; i <= 3; i++) TripPoint(lat: 11, lng: 76.9, recordedAt: busNow.add(Duration(seconds: i)))];
      await r.begin();
      expect(r.up.queued, hasLength(3));
      await r.clock.advance(const Duration(seconds: 5));
      expect(r.uploads.single, hasLength(3));

      final other = Rig();
      other.store
        ..tripId = 'old-trip'
        ..points = [TripPoint(lat: 11, lng: 76.9, recordedAt: busNow)];
      await other.begin(tripId: 't9');
      expect(other.up.queued, isEmpty);
    });

    test('restored points older than the trip start minus 2 minutes are dropped', () async {
      final r = Rig();
      r.store
        ..tripId = 't1'
        ..points = [
          TripPoint(lat: 11, lng: 76.9, recordedAt: busNow.subtract(const Duration(minutes: 5))),
          TripPoint(lat: 11, lng: 76.9, recordedAt: busNow.subtract(const Duration(minutes: 1))),
        ];
      await r.begin();
      expect(r.up.queued, hasLength(1));
      expect(r.up.queued.single.recordedAt, busNow.subtract(const Duration(minutes: 1)));
    });

    test('new fixes after a restore must be newer than the restored ones', () async {
      final r = Rig();
      r.store
        ..tripId = 't1'
        ..points = [TripPoint(lat: 11, lng: 76.9, recordedAt: busNow.add(const Duration(seconds: 30)))];
      await r.begin();
      await r.fixNow();
      expect(r.up.queued, hasLength(1));
    });
  });

  group('location problems', () {
    test('GPS switched off: the trip keeps running, the problem is reported, and it clears when fixes come back', () async {
      final r = Rig();
      await r.begin();
      r.source.fail(const LocationProblemException(LocationProblem.gpsOff));
      await pumpEventQueue();
      expect(r.state.problem, LocationProblem.gpsOff);
      expect(r.state.sharing, isTrue);
      r.up.retryLocation();
      expect(r.source.listens, 2, reason: 'subscribes again');
      expect(r.state.problem, isNull);
      await r.clock.advance(const Duration(seconds: 1));
      await r.fixNow();
      expect(r.up.queued, hasLength(1));
    });

    test('permission taken away mid-trip is reported as such; an unknown stream error is "no GPS signal"', () async {
      final r = Rig();
      await r.begin();
      r.source.fail(const LocationProblemException(LocationProblem.permissionDenied));
      await pumpEventQueue();
      expect(r.state.problem, LocationProblem.permissionDenied);
      r.source.fail(StateError('boom'));
      await pumpEventQueue();
      expect(r.state.problem, LocationProblem.unavailable);
    });

    test('many inaccurate fixes in a row raise the accuracy warning, a good one clears it', () async {
      final r = Rig();
      await r.begin();
      for (var i = 0; i < TripUploader.lowAccuracyAfter; i++) {
        await r.clock.advance(const Duration(seconds: 1));
        await r.fixNow(acc: 900);
      }
      expect(r.state.lowAccuracy, isTrue);
      expect(r.up.queued, isEmpty, reason: 'nothing inaccurate is ever queued');
      await r.clock.advance(const Duration(seconds: 1));
      await r.fixNow(acc: 8);
      expect(r.state.lowAccuracy, isFalse);
    });
  });

  group('the phone clock', () {
    test('the server\'s clock from the answers decides what is "in the future"', () async {
      final r = Rig();
      // The phone clock is 2 minutes behind the server.
      r.handler = (_, _) async => ok(server: r.clock.now.add(const Duration(minutes: 2)));
      await r.begin();
      await r.drive(const Duration(seconds: 6));
      expect(r.uploads, isNotEmpty);
      final before = r.up.queued.length;
      // A GPS time 100 s ahead of the phone is 20 s BEHIND the server's clock: accepted. 200 s ahead is 80 s ahead of the server: dropped.
      source(r, r.clock.now.add(const Duration(seconds: 100)));
      await pumpEventQueue();
      expect(r.up.queued, hasLength(before + 1));
      source(r, r.clock.now.add(const Duration(seconds: 200)));
      await pumpEventQueue();
      expect(r.up.queued, hasLength(before + 1));
    });
  });
}

void source(Rig r, DateTime t) => r.source.emit(fix(t));
