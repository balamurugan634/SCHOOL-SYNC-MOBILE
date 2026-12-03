import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;
import 'package:schoolsync/core/util/scheduler.dart';
import 'package:schoolsync/data/models/bus.dart';
import 'package:schoolsync/features/bus/live_map.dart';
import 'package:schoolsync/features/driver/location_gateway.dart';
import 'package:schoolsync/features/driver/trip_uploader.dart';

import 'fake_api.dart';

/// The instant all bus tests treat as "now" (the contract's example time).
final busNow = DateTime.utc(2026, 11, 6, 6, 52, 8);

/// A [FakeApi] that also sends response headers (`ETag`, `X-Server-Time`, `Retry-After`) and answers `304` with an empty body.
class BusFakeApi extends FakeApi {
  /// Headers per route key (`'GET /transport/live'`).
  final Map<String, Map<String, String>> responseHeaders = {};

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    if (offline) throw DioException(requestOptions: o, type: DioExceptionType.connectionError, error: const SocketException('Network is unreachable'));
    final path = o.path.replaceFirst('/api/v1', '');
    final rec = Recorded(o.method, path, Map<String, dynamic>.of(o.queryParameters), o.data, Map<String, dynamic>.of(o.headers));
    requests.add(rec);
    final key = '${o.method} $path';
    final hit = routes[key] ?? fallback;
    final (status, data) = hit == null ? (404, {'title': 'No such route', 'code': 'NOT_FOUND', 'status': 404}) : hit(rec);
    final headers = <String, List<String>>{
      Headers.contentTypeHeader: [status >= 400 ? 'application/problem+json' : 'application/json'],
      for (final e in (responseHeaders[key] ?? const <String, String>{}).entries) e.key.toLowerCase(): [e.value],
    };
    return ResponseBody.fromString(status == 304 ? '' : jsonEncode(data), status, headers: headers);
  }
}

Map<String, dynamic> liveStop(String id, String name, int seq, {String status = 'upcoming', double? lat, double? lng, String? time, String? arrivedAt, String? departedAt, bool mine = false}) => {
  'id': id,
  'name': name,
  'seq': seq,
  'ordinal': seq,
  'lat': lat,
  'lng': lng,
  'scheduledTime': time,
  'status': status,
  'arrivedAt': arrivedAt,
  'departedAt': departedAt,
  'isMine': mine,
};

/// A `GET /transport/live` payload shaped like the contract's example (route 1, the child boards at the 5th stop).
Map<String, dynamic> busLiveJson({
  String state = 'running',
  String message = 'The bus is on its way.',
  bool withPosition = true,
  bool stale = false,
  int ageSeconds = 2,
  bool withEta = true,
  int etaMinutes = 6,
  String? etaUnavailable,
  bool passed = false,
  bool trackingEnabled = true,
  String studentId = 'stu-aarav-0001',
  String studentName = 'Aarav Sharma',
  String? driverPhone = '9845012345',
  bool withStops = true,
}) {
  final running = state == 'running';
  return {
    'studentId': studentId,
    'studentName': studentName,
    'serverTime': busNow.toIso8601String(),
    'version': 'k3p9Qd1xZ0aBc7Lm',
    'state': state,
    'message': message,
    'trackingEnabled': trackingEnabled,
    if (state != 'no_bus') 'route': {'id': 'route-1', 'name': 'Route 1 - Singanallur & Gandhipuram'},
    if (state != 'no_bus') 'vehicle': {'registrationNo': 'KA-01-AB-1201', 'model': 'Tata Starbus 40-seater'},
    if (state != 'no_bus') 'driver': {'firstName': 'Ramesh', 'phone': driverPhone},
    'trip': running || state == 'completed' || state == 'cancelled'
        ? {'id': 'trip-1', 'direction': 'pickup', 'status': running ? 'running' : state, 'startedAt': '2026-11-06T06:44:02.000Z', 'endedAt': running ? null : '2026-11-06T07:40:00.000Z'}
        : null,
    'upcoming': state == 'not_started' ? {'direction': 'pickup', 'scheduledStart': '06:45'} : null,
    'myStop': state == 'no_bus' ? null : {'id': 's5', 'name': 'Gandhipuram Bus Stand', 'seq': 5, 'lat': 11.0183, 'lng': 76.9674, 'scheduledTime': '07:15'},
    'position': running && withPosition
        ? {
            'lat': 11.00352,
            'lng': 76.97701,
            'speedKmh': 28.4,
            'heading': 271,
            'accuracyM': 7,
            'recordedAt': busNow.subtract(Duration(seconds: ageSeconds)).toIso8601String(),
            'ageSeconds': ageSeconds,
            'stale': stale,
          }
        : null,
    'nextStop': running ? {'id': 's4', 'name': 'Lakshmi Mills Junction', 'seq': 4} : null,
    'stopsAway': running && !passed ? 1 : null,
    'passed': passed,
    'eta': running && withEta && !stale && !passed
        ? {'minutes': etaMinutes, 'seconds': etaMinutes * 60 - 8, 'arrivalAt': '2026-11-06T06:58:00.004Z', 'distanceM': 1620, 'speedKmh': 28.4, 'isEstimate': true}
        : null,
    'etaUnavailable': running && !withEta ? (etaUnavailable ?? 'no_position_yet') : (stale ? 'signal_lost' : null),
    'stops': !withStops || state == 'no_bus' || state == 'tracking_off'
        ? <dynamic>[]
        : [
            liveStop(
              's1',
              'Ondipudur',
              1,
              status: running || state == 'completed' ? 'departed' : 'upcoming',
              lat: 10.9984,
              lng: 77.0384,
              time: '06:45',
              arrivedAt: running || state == 'completed' ? '2026-11-06T06:44:40.000Z' : null,
            ),
            liveStop(
              's2',
              'Singanallur',
              2,
              status: running || state == 'completed' ? 'departed' : 'upcoming',
              lat: 11.0051,
              lng: 77.0231,
              time: '06:52',
              arrivedAt: running || state == 'completed' ? '2026-11-06T06:50:10.000Z' : null,
            ),
            liveStop(
              's3',
              'Race Course',
              3,
              status: running || state == 'completed' ? 'departed' : 'upcoming',
              lat: 11.0003,
              lng: 76.9812,
              time: '07:02',
              arrivedAt: running || state == 'completed' ? '2026-11-06T06:52:01.000Z' : null,
            ),
            liveStop('s4', 'Lakshmi Mills Junction', 4, status: running ? 'next' : (state == 'completed' ? 'departed' : 'upcoming'), lat: 11.0098, lng: 76.9716, time: '07:08'),
            liveStop('s5', 'Gandhipuram Bus Stand', 5, status: state == 'completed' ? 'departed' : 'upcoming', lat: 11.0183, lng: 76.9674, time: '07:15', mine: true),
          ],
  };
}

Map<String, dynamic> driverStopJson(
  String id,
  String name,
  int seq, {
  String status = 'upcoming',
  int students = 4,
  double? lat = 11.0,
  double? lng = 76.97,
  String? time = '06:45',
  String? arrivedAt,
}) => {
  'id': id,
  'name': name,
  'seq': seq,
  'ordinal': seq,
  'lat': lat,
  'lng': lng,
  'scheduledTime': time,
  'status': status,
  'arrivedAt': arrivedAt,
  'departedAt': null,
  'studentCount': students,
  'source': arrivedAt == null ? null : 'auto',
  'delayMinutes': null,
};

Map<String, dynamic> driverTripJson({
  String? tripId,
  String routeId = 'route-1',
  String routeName = 'Route 1 - Singanallur & Gandhipuram',
  String direction = 'pickup',
  String state = 'not_started',
  bool canStart = true,
  int reached = 0,
  int nextSeq = 1,
  List<Map<String, dynamic>>? stops,
}) {
  final list =
      stops ??
      [
        driverStopJson('s1', 'Ondipudur', 1, status: reached >= 1 ? 'departed' : (nextSeq == 1 ? 'next' : 'upcoming'), arrivedAt: reached >= 1 ? '2026-11-06T06:44:40.000Z' : null),
        driverStopJson('s2', 'Singanallur', 2, status: reached >= 2 ? 'departed' : (nextSeq == 2 ? 'next' : 'upcoming'), time: '06:52'),
        driverStopJson('s3', 'Race Course', 3, status: nextSeq == 3 ? 'next' : 'upcoming', time: '07:02', students: 6),
      ];
  return {
    'tripId': tripId,
    'routeId': routeId,
    'routeName': routeName,
    'direction': direction,
    'tripDate': '2026-11-06',
    'state': state,
    'scheduledStart': '06:45',
    'startedAt': state == 'running' ? '2026-11-06T06:44:02.000Z' : null,
    'endedAt': null,
    'vehicle': {'registrationNo': 'KA-01-AB-1201', 'model': 'Tata Starbus 40-seater'},
    'studentCount': 23,
    'stopCount': list.length,
    'stopsReached': reached,
    'nextStopSeq': nextSeq,
    'canStart': canStart,
    'stops': list,
  };
}

Map<String, dynamic> driverTodayJson({List<Map<String, dynamic>>? trips, bool trackingEnabled = true}) => {
  'date': '2026-11-06',
  'serverTime': '2026-11-06T06:41:07.220Z',
  'trackingEnabled': trackingEnabled,
  'upload': {'minIntervalSeconds': 3, 'recommendedIntervalSeconds': 5, 'maxBatch': 20, 'maxAccuracyM': 100, 'arrivalRadiusM': 120},
  'trips': trips ?? [driverTripJson(), driverTripJson(direction: 'drop', routeName: 'Route 1 - Singanallur & Gandhipuram', canStart: true)],
};

Map<String, dynamic> positionsResultJson({int accepted = 1, String status = 'running', List<Map<String, dynamic>> events = const [], int minIntervalMs = 3000, String? serverTime}) => {
  'accepted': accepted,
  'ignored': {'inaccurate': 0, 'outOfOrder': 0, 'duplicate': 0, 'outOfRange': 0},
  'trip': {'id': 'trip-1', 'status': status, 'nextStopSeq': 2, 'stopsReached': 1, 'lastPositionAt': '2026-11-06T06:52:06.000Z'},
  'events': events,
  'serverTime': serverTime ?? busNow.toIso8601String(),
  'minIntervalMs': minIntervalMs,
};

Map<String, dynamic> problem(int status, String code, [String title = 'Problem']) => {'title': title, 'code': code, 'status': status};

/// The map is replaced in widget tests: tiles cannot load there. The fake shows what the real one would be given.
Widget fakeBusMap(BuildContext context, BusMapData d) => Container(
  key: const Key('fake-bus-map'),
  height: 120,
  alignment: Alignment.center,
  child: Text('MAP bus=${d.bus == null ? 'none' : 'at'} stale=${d.busStale} stops=${d.drawableStops.length} mine=${d.myStopId}'),
);

/// Runs timers by hand: `advance(d)` fires everything due within `d`, in order, advancing [now].
class ManualClock {
  /// [flush] lets pending futures finish between timers. Plain tests use `pumpEventQueue`; inside `testWidgets` (fake async)
  /// that would wait forever, so widget tests pass `() => tester.pump()`.
  ManualClock([DateTime? start, this.flush]) : now = start ?? busNow;
  DateTime now;
  Future<void> Function()? flush;
  final List<_Timer> _timers = [];

  DateTime read() => now;

  Cancelable schedule(Duration after, void Function() run) {
    final t = _Timer(now.add(after), run);
    _timers.add(t);
    return t;
  }

  int get pending => _timers.where((t) => !t.cancelled).length;

  /// Delays of the pending timers, relative to now.
  List<Duration> get pendingDelays => [
    for (final t in _timers)
      if (!t.cancelled) t.due.difference(now),
  ];

  /// Fires timers due within [d]. Callbacks that start futures are given a chance to finish (microtasks) before the next one.
  Future<void> advance(Duration d) async {
    final end = now.add(d);
    while (true) {
      final due = _timers.where((t) => !t.cancelled && !t.due.isAfter(end)).toList()..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _timers.remove(t);
      if (t.due.isAfter(now)) now = t.due;
      t.run();
      await (flush?.call() ?? pumpEventQueue());
    }
    now = end;
  }
}

class _Timer implements Cancelable {
  _Timer(this.due, this.run);
  final DateTime due;
  final void Function() run;
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
}

class MemoryPointStore implements PointStore {
  String? tripId;
  List<TripPoint> points = [];
  int saves = 0;
  int clears = 0;

  @override
  Future<List<TripPoint>> load(String id) async => id == tripId ? List.of(points) : const [];

  @override
  Future<void> save(String id, List<TripPoint> p) async {
    tripId = id;
    points = List.of(p);
    saves++;
  }

  @override
  Future<void> clear() async {
    tripId = null;
    points = [];
    clears++;
  }
}

class FakeLocationSource implements LocationSource {
  StreamController<LocationFix>? _c;
  int listens = 0;
  int cancels = 0;
  bool get active => _c != null && !_c!.isClosed;

  @override
  Stream<LocationFix> fixes() {
    listens++;
    _c = StreamController<LocationFix>(onCancel: () => cancels++);
    return _c!.stream;
  }

  void emit(LocationFix f) => _c?.add(f);
  void fail(Object e) => _c?.addError(e);
}

class FakeGateway extends FakeLocationSource implements LocationGateway {
  LocationAccess accessNow = LocationAccess.granted;
  LocationAccess afterRequest = LocationAccess.granted;
  bool gps = true;
  bool notifications = true;
  int requests = 0;
  int openedAppSettings = 0;
  int openedLocationSettings = 0;
  final StreamController<bool> service = StreamController<bool>.broadcast();

  @override
  Future<LocationAccess> access() async => accessNow;
  @override
  Future<LocationAccess> requestAccess() async {
    requests++;
    accessNow = afterRequest;
    return afterRequest;
  }

  @override
  Future<bool> serviceEnabled() async => gps;
  @override
  Stream<bool> serviceStatusChanges() => service.stream;
  @override
  Future<void> openAppSettings() async => openedAppSettings++;
  @override
  Future<void> openLocationSettings() async => openedLocationSettings++;
  @override
  Future<bool> notificationsEnabled() async => notifications;
  @override
  Future<bool> requestNotifications() async => notifications = true;
}

LocationFix fix(DateTime t, {double lat = 11.0, double lng = 76.97, double? acc = 7}) => LocationFix(lat: lat, lng: lng, time: t, accuracyM: acc, speedKmh: 28, heading: 90);
