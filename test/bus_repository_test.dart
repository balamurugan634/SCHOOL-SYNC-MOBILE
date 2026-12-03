import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/bus.dart';
import 'package:schoolsync/data/repositories/bus_repository.dart';

import 'support/bus_support.dart';
import 'support/fake_api.dart';

void main() {
  late BusFakeApi api;
  late BusRepository repo;

  setUp(() {
    api = BusFakeApi();
    repo = BusRepository(clientFor(api));
  });

  group('live (ETag polling)', () {
    test('a parent asks for one child; the ETag and the server clock come from the headers', () async {
      api.on('GET /transport/live', busLiveJson());
      api.responseHeaders['GET /transport/live'] = {'ETag': 'W/"abc"', 'X-Server-Time': '2026-11-06T06:52:08.004Z'};
      final r = await repo.live(studentId: 'stu-1');
      expect(r.notModified, isFalse);
      expect(r.etag, 'W/"abc"');
      expect(r.serverTime, DateTime.utc(2026, 11, 6, 6, 52, 8, 4));
      expect(r.live!.state, BusLiveState.running);
      final req = api.find('GET', '/transport/live')!;
      expect(req.query, {'studentId': 'stu-1'});
      expect(req.headers.containsKey('If-None-Match'), isFalse);
    });

    test('a student sends no studentId, and the last ETag goes back as If-None-Match', () async {
      api.on('GET /transport/live', busLiveJson());
      await repo.live(etag: 'W/"abc"');
      final req = api.find('GET', '/transport/live')!;
      expect(req.query, isEmpty);
      expect(req.headers['If-None-Match'], 'W/"abc"');
    });

    test('304 means nothing changed: no payload, the ETag is kept, the server time still comes through', () async {
      api.on('GET /transport/live', null, status: 304);
      api.responseHeaders['GET /transport/live'] = {'X-Server-Time': '2026-11-06T06:52:18.000Z'};
      final r = await repo.live(studentId: 's', etag: 'W/"abc"');
      expect(r.notModified, isTrue);
      expect(r.live, isNull);
      expect(r.etag, 'W/"abc"');
      expect(r.serverTime, DateTime.utc(2026, 11, 6, 6, 52, 18));
    });

    test('404 (a child outside the caller\'s scope), 422 and a dead network are AppExceptions', () async {
      api.on('GET /transport/live', problem(404, 'NOT_FOUND'), status: 404);
      await expectLater(repo.live(studentId: 'x'), throwsA(isA<AppException>().having((e) => e.kind, 'kind', ErrorKind.notFound)));
      api.on('GET /transport/live', problem(422, 'STUDENT_REQUIRED'), status: 422);
      await expectLater(repo.live(), throwsA(isA<AppException>().having((e) => e.code, 'code', 'STUDENT_REQUIRED')));
      api.offline = true;
      await expectLater(repo.live(), throwsA(isA<AppException>().having((e) => e.isNetwork, 'isNetwork', isTrue)));
    });
  });

  group('driver', () {
    test('today', () async {
      api.on('GET /transport/driver/today', driverTodayJson());
      final d = await repo.driverToday();
      expect(d.trips, hasLength(2));
      expect(api.count('GET', '/transport/driver/today'), 1);
    });

    test('start sends the route and the direction and returns the running trip', () async {
      api.on('POST /transport/trips/start', driverTripJson(tripId: 't1', state: 'running'), status: 201);
      final t = await repo.startTrip(routeId: 'route-1', direction: TripDirection.drop);
      expect(api.find('POST', '/transport/trips/start')!.body, {'routeId': 'route-1', 'direction': 'drop'});
      expect(t.isRunning, isTrue);
      expect(t.tripId, 't1');
    });

    test('start refusals keep their codes', () async {
      api.on('POST /transport/trips/start', problem(403, 'NOT_ASSIGNED_DRIVER'), status: 403);
      await expectLater(repo.startTrip(routeId: 'r', direction: TripDirection.pickup), throwsA(isA<AppException>().having((e) => e.code, 'code', 'NOT_ASSIGNED_DRIVER')));
      api.on('POST /transport/trips/start', problem(403, 'TRACKING_DISABLED'), status: 403);
      await expectLater(repo.startTrip(routeId: 'r', direction: TripDirection.pickup), throwsA(isA<AppException>().having((e) => e.code, 'code', 'TRACKING_DISABLED')));
    });

    test('positions go to the trip, as {points:[...]} with the wire format, oldest first', () async {
      api.on('POST /transport/trips/t1/positions', positionsResultJson(accepted: 2));
      final pts = [
        TripPoint(lat: 11.0, lng: 76.9, recordedAt: DateTime.utc(2026, 11, 6, 6, 52, 1), speedKmh: 28, accuracyM: 7),
        TripPoint(lat: 11.1, lng: 76.9, recordedAt: DateTime.utc(2026, 11, 6, 6, 52, 6)),
      ];
      final r = await repo.uploadPositions('t1', pts);
      expect(r.accepted, 2);
      final body = api.find('POST', '/transport/trips/t1/positions')!.body as Map;
      final sent = body['points'] as List;
      expect(sent, hasLength(2));
      expect(sent.first['recordedAt'], '2026-11-06T06:52:01.000Z');
      expect(sent.first['accuracyM'], 7);
      expect((sent.last as Map).containsKey('speedKmh'), isFalse);
    });

    test('too fast: 429 carries Retry-After, ended: 409 TRIP_NOT_RUNNING', () async {
      api.on('POST /transport/trips/t1/positions', problem(429, 'POSITIONS_TOO_FAST'), status: 429);
      api.responseHeaders['POST /transport/trips/t1/positions'] = {'Retry-After': '3'};
      final p = [TripPoint(lat: 1, lng: 2, recordedAt: busNow)];
      await expectLater(repo.uploadPositions('t1', p), throwsA(isA<AppException>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 3)).having((e) => e.kind, 'kind', ErrorKind.rateLimited)));
      api.on('POST /transport/trips/t1/positions', problem(409, 'TRIP_NOT_RUNNING'), status: 409);
      await expectLater(repo.uploadPositions('t1', p), throwsA(isA<AppException>().having((e) => e.code, 'code', 'TRIP_NOT_RUNNING')));
    });

    test('arrive, depart and end are POSTs with an empty JSON body and return the trip', () async {
      api.on('POST /transport/trips/t1/stops/s2/arrive', driverTripJson(tripId: 't1', state: 'running', reached: 2, nextSeq: 3));
      api.on('POST /transport/trips/t1/stops/s2/depart', driverTripJson(tripId: 't1', state: 'running', reached: 2, nextSeq: 3));
      api.on('POST /transport/trips/t1/end', driverTripJson(tripId: 't1', state: 'completed', reached: 3, nextSeq: 4));
      expect((await repo.arrive('t1', 's2')).stopsReached, 2);
      expect((await repo.depart('t1', 's2')).nextStopSeq, 3);
      final ended = await repo.endTrip('t1');
      expect(ended.state, DriverTripState.completed);
      expect(api.find('POST', '/transport/trips/t1/end')!.body, <String, dynamic>{});
    });
  });
}
