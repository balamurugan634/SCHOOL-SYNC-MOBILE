import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/data/models/bus.dart';

import 'support/bus_support.dart';

void main() {
  group('BusLive (GET /transport/live)', () {
    test('a running payload parses completely', () {
      final l = BusLive.fromJson(busLiveJson());
      expect(l.state, BusLiveState.running);
      expect(l.studentName, 'Aarav Sharma');
      expect(l.routeName, startsWith('Route 1'));
      expect(l.vehicleLabel, 'Tata Starbus 40-seater · KA-01-AB-1201');
      expect(l.driverFirstName, 'Ramesh');
      expect(l.driverPhone, '9845012345');
      expect(l.trip!.direction, TripDirection.pickup);
      expect(l.myStop!.name, 'Gandhipuram Bus Stand');
      expect(l.myStop!.hasLocation, isTrue);
      expect(l.position!.lat, closeTo(11.00352, 1e-9));
      expect(l.position!.stale, isFalse);
      expect(l.position!.ageSeconds, 2);
      expect(l.nextStop!.name, 'Lakshmi Mills Junction');
      expect(l.stopsAway, 1);
      expect(l.eta!.minutes, 6);
      expect(l.eta!.distanceM, 1620);
      expect(l.stops, hasLength(5));
      expect(l.stops.where((s) => s.isMine).single.name, 'Gandhipuram Bus Stand');
      expect(l.stops[3].status, StopStatus.next);
      expect(l.stops.first.status, StopStatus.departed);
      expect(l.stops.first.arrivedAt, isNotNull);
      expect(l.mappableStops, hasLength(5));
    });

    test('every state of the contract maps, an unknown one is kept as "unknown" (never a crash)', () {
      for (final (wire, state) in [
        ('running', BusLiveState.running),
        ('not_started', BusLiveState.notStarted),
        ('completed', BusLiveState.completed),
        ('cancelled', BusLiveState.cancelled),
        ('tracking_off', BusLiveState.trackingOff),
        ('no_bus', BusLiveState.noBus),
        ('from_the_future', BusLiveState.unknown),
      ]) {
        expect(BusLive.fromJson(busLiveJson(state: wire)).state, state, reason: wire);
      }
      expect(BusLiveState.parse(null), BusLiveState.unknown);
    });

    test('an empty or hostile object parses to a harmless default', () {
      final l = BusLive.fromJson({});
      expect(l.state, BusLiveState.unknown);
      expect(l.stops, isEmpty);
      expect(l.position, isNull);
      expect(l.eta, isNull);
      expect(l.trackingEnabled, isTrue);
      final weird = BusLive.fromJson({'state': 5, 'stops': 'nope', 'position': 'x', 'eta': [], 'driver': 7, 'route': null, 'passed': 'yes'});
      expect(weird.stops, isEmpty);
      expect(weird.position, isNull);
      expect(weird.passed, isFalse);
    });

    test('unknown extra fields are ignored and a stop with an unknown status is "upcoming"', () {
      final j = busLiveJson()..['somethingNew'] = {'a': 1};
      (j['stops'] as List)[0]['status'] = 'teleported';
      (j['stops'] as List)[0]['extra'] = true;
      final l = BusLive.fromJson(j);
      expect(l.stops.first.status, StopStatus.upcoming);
    });

    test('a position without usable coordinates is dropped instead of drawing the bus at the wrong place', () {
      expect(BusPosition.fromJson({'lat': 'x', 'lng': 1, 'recordedAt': '2026-11-06T06:52:06.000Z'}), isNull);
      expect(BusPosition.fromJson({'lat': 95, 'lng': 1, 'recordedAt': '2026-11-06T06:52:06.000Z'}), isNull);
      expect(BusPosition.fromJson({'lat': 11, 'lng': 76, 'recordedAt': 'not a date'}), isNull);
      expect(BusPosition.fromJson({'lat': 11, 'lng': 76, 'recordedAt': '2026-11-06T06:52:06.000Z'}), isNotNull);
    });

    test('stops come back in run order even when the server sends them shuffled', () {
      final j = busLiveJson();
      (j['stops'] as List).shuffle();
      expect(BusLive.fromJson(j).stops.map((s) => s.seq), [1, 2, 3, 4, 5]);
    });

    test('an eta needs minutes or seconds; seconds-only is rounded to minutes', () {
      expect(BusEta.fromJson({'distanceM': 5}), isNull);
      expect(BusEta.fromJson({'seconds': 125})!.minutes, 2);
    });

    test('missing serverTime falls back to the X-Server-Time header value', () {
      final fallback = DateTime.utc(2026, 11, 6, 7);
      expect(BusLive.fromJson({}, fallbackServerTime: fallback).serverTime, fallback);
    });
  });

  group('driver models', () {
    test('driver/today parses runs, stops and the upload hints', () {
      final d = DriverToday.fromJson(driverTodayJson(trips: [driverTripJson(tripId: 't1', state: 'running', reached: 1, nextSeq: 2)]));
      expect(d.trackingEnabled, isTrue);
      expect(d.upload.maxBatch, 20);
      expect(d.upload.recommendedIntervalSeconds, 5);
      final t = d.trips.single;
      expect(t.isRunning, isTrue);
      expect(t.direction, TripDirection.pickup);
      expect(t.stopCount, 3);
      expect(t.stopsReached, 1);
      expect(t.nextStop!.name, 'Singanallur');
      expect(t.stops.map((s) => s.studentCount), [4, 4, 6]);
      expect(t.vehicleLabel, 'KA-01-AB-1201 · Tata Starbus 40-seater');
      expect(d.tripById('t1'), same(t));
      expect(d.tripById('nope'), isNull);
    });

    test('a missing upload block uses the contract numbers, and a server batch size above 20 is capped at 20', () {
      final none = UploadHints.fromJson(null);
      expect([none.minIntervalSeconds, none.recommendedIntervalSeconds, none.maxBatch, none.maxAccuracyM, none.arrivalRadiusM], [3, 5, 20, 100, 120]);
      expect(UploadHints.fromJson({'maxBatch': 500}).maxBatch, 20);
      expect(UploadHints.fromJson({'maxBatch': 0, 'recommendedIntervalSeconds': -3}).maxBatch, 20);
      expect(UploadHints.fromJson({'maxBatch': 10}).maxBatch, 10);
    });

    test('a run is not running without a trip id, and an unknown state is "not started"', () {
      expect(DriverTrip.fromJson(driverTripJson(state: 'running')).isRunning, isFalse);
      expect(DriverTrip.fromJson(driverTripJson(state: 'mystery')).state, DriverTripState.notStarted);
      final empty = DriverTrip.fromJson({});
      expect(empty.stops, isEmpty);
      expect(empty.canStart, isFalse);
    });

    test('withTrip replaces only the same route and direction', () {
      final d = DriverToday.fromJson(driverTodayJson());
      final started = DriverTrip.fromJson(driverTripJson(tripId: 't9', state: 'running'));
      final next = d.withTrip(started);
      expect(next.trips[0].tripId, 't9');
      expect(next.trips[1].direction, TripDirection.drop);
      expect(next.trips[1].tripId, isNull);
    });
  });

  group('TripPoint wire format', () {
    final t = DateTime.utc(2026, 11, 6, 6, 52, 1, 123, 456);

    test('rounds coordinates, truncates to milliseconds, ends with Z', () {
      final w = TripPoint(lat: 11.003521999, lng: 76.977010001, recordedAt: t, speedKmh: 28.4, heading: 271, accuracyM: 7).toWire();
      expect(w['lat'], 11.003522);
      expect(w['lng'], 76.97701);
      expect(w['recordedAt'], '2026-11-06T06:52:01.123Z');
      expect(w['speedKmh'], 28.4);
    });

    test('keeps values inside the zod ranges and leaves out unknown ones', () {
      final w = TripPoint(lat: 1, lng: 2, recordedAt: t, speedKmh: 400, heading: -1, accuracyM: -5).toWire();
      expect(w['speedKmh'], 250);
      expect(w.containsKey('heading'), isFalse);
      expect(w.containsKey('accuracyM'), isFalse);
      expect(TripPoint(lat: 1, lng: 2, recordedAt: t, heading: 400).toWire()['heading'], 360);
      expect(TripPoint(lat: 1, lng: 2, recordedAt: t, speedKmh: double.nan).toWire().containsKey('speedKmh'), isFalse);
    });

    test('round trips through the disk format; garbage is skipped', () {
      final p = TripPoint(lat: 11.1, lng: 76.9, recordedAt: t, speedKmh: 10, heading: 90, accuracyM: 5);
      final back = TripPoint.fromWire(p.toWire())!;
      expect(back.lat, 11.1);
      expect(back.recordedAt, DateTime.utc(2026, 11, 6, 6, 52, 1, 123));
      expect(TripPoint.fromWire('x'), isNull);
      expect(TripPoint.fromWire({'lat': 1}), isNull);
    });
  });

  test('PositionsResult parses events and sums every kind of ignored point', () {
    final r = PositionsResult.fromJson({
      'accepted': 2,
      'ignored': {'inaccurate': 1, 'outOfOrder': 2, 'duplicate': 3, 'outOfRange': 4},
      'trip': {'id': 't', 'status': 'running', 'nextStopSeq': 4, 'stopsReached': 3},
      'events': [
        {'kind': 'arrived', 'stopId': 's3', 'seq': 3, 'at': '2026-11-06T06:52:01.000Z', 'source': 'auto'},
      ],
      'serverTime': '2026-11-06T06:52:07.510Z',
      'minIntervalMs': 3000,
    });
    expect(r.accepted, 2);
    expect(r.ignored, 10);
    expect(r.events.single.arrived, isTrue);
    expect(r.nextStopSeq, 4);
    expect(PositionsResult.fromJson({}).minIntervalMs, 3000);
  });
}
