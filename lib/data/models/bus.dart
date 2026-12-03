import '../json.dart';

/// Live school bus models (contract: `docs/FEATURE-BUS.md` in the API repo, zod in `packages/shared/src/transport-live.ts`).
/// Hand-written and tolerant: a missing or unknown field never throws, an unknown enum value maps to a safe default.

DateTime? _instant(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toUtc();
double? _num(Object? v) => jDoubleN(v);

/// What the parent / student screen should show (`state` of `GET /transport/live`).
enum BusLiveState {
  trackingOff,
  noBus,
  notStarted,
  running,
  completed,
  cancelled,

  /// A state added by a newer server: show `message` and the static route facts.
  unknown;

  static BusLiveState parse(String? v) => switch (v) {
    'tracking_off' => trackingOff,
    'no_bus' => noBus,
    'not_started' => notStarted,
    'running' => running,
    'completed' => completed,
    'cancelled' => cancelled,
    _ => unknown,
  };
}

enum TripDirection {
  pickup,
  drop;

  static TripDirection parse(String? v) => v == 'drop' ? drop : pickup;
  String get wire => name;
  String get label => this == pickup ? 'Pick-up' : 'Drop-off';
}

/// How a stop looks on one trip's timeline.
enum StopStatus {
  departed,
  atStop,
  skipped,
  next,
  upcoming;

  static StopStatus parse(String? v) => switch (v) {
    'departed' => departed,
    'at_stop' => atStop,
    'skipped' => skipped,
    'next' => next,
    _ => upcoming,
  };
}

class BusPosition {
  const BusPosition({required this.lat, required this.lng, required this.recordedAt, this.speedKmh, this.heading, this.accuracyM, this.ageSeconds = 0, this.stale = false});
  final double lat;
  final double lng;
  final double? speedKmh;
  final double? heading;
  final double? accuracyM;

  /// When the phone took the fix.
  final DateTime recordedAt;

  /// Seconds between [recordedAt] and the moment the server produced the response.
  final int ageSeconds;

  /// Server says: no fix for more than 60 s.
  final bool stale;

  /// A position without usable coordinates is dropped (`null`) instead of drawing the bus at (0, 0).
  static BusPosition? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = jsonMap(raw);
    final lat = _num(j['lat']);
    final lng = _num(j['lng']);
    final at = _instant(j['recordedAt']);
    if (lat == null || lng == null || at == null || lat.abs() > 90 || lng.abs() > 180) return null;
    return BusPosition(lat: lat, lng: lng, recordedAt: at, speedKmh: _num(j['speedKmh']), heading: _num(j['heading']), accuracyM: _num(j['accuracyM']), ageSeconds: jInt(j['ageSeconds']), stale: jBool(j['stale']));
  }
}

class BusEta {
  const BusEta({required this.minutes, required this.seconds, this.arrivalAt, this.distanceM = 0, this.speedKmh});
  final int minutes;
  final int seconds;
  final DateTime? arrivalAt;
  final int distanceM;
  final double? speedKmh;

  static BusEta? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = jsonMap(raw);
    if (j['minutes'] == null && j['seconds'] == null) return null;
    final seconds = jInt(j['seconds'], jInt(j['minutes']) * 60);
    return BusEta(minutes: jInt(j['minutes'], (seconds / 60).round()), seconds: seconds, arrivalAt: _instant(j['arrivalAt']), distanceM: jInt(j['distanceM']), speedKmh: _num(j['speedKmh']));
  }
}

class BusStopRef {
  const BusStopRef({required this.id, required this.name, this.seq});
  final String id;
  final String name;
  final int? seq;

  static BusStopRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = jsonMap(raw);
    final name = jStr(j['name']);
    return name == null ? null : BusStopRef(id: jStrOr(j['id']), name: name, seq: jIntN(j['seq']));
  }
}

class BusMyStop {
  const BusMyStop({required this.id, required this.name, this.seq, this.lat, this.lng, this.scheduledTime});
  final String id;
  final String name;
  final int? seq;
  final double? lat;
  final double? lng;
  final String? scheduledTime;

  bool get hasLocation => lat != null && lng != null;

  static BusMyStop? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = jsonMap(raw);
    final name = jStr(j['name']);
    if (name == null) return null;
    return BusMyStop(id: jStrOr(j['id']), name: name, seq: jIntN(j['seq']), lat: _num(j['lat']), lng: _num(j['lng']), scheduledTime: jStr(j['scheduledTime']));
  }
}

/// A stop of the run as a parent sees it.
class LiveStop {
  const LiveStop({required this.id, required this.name, required this.seq, required this.status, this.lat, this.lng, this.scheduledTime, this.arrivedAt, this.departedAt, this.isMine = false});
  final String id;
  final String name;
  final int seq;
  final double? lat;
  final double? lng;
  final String? scheduledTime;
  final StopStatus status;
  final DateTime? arrivedAt;
  final DateTime? departedAt;
  final bool isMine;

  bool get hasLocation => lat != null && lng != null;

  factory LiveStop.fromJson(Json j) => LiveStop(
    id: jStrOr(j['id']),
    name: jStrOr(j['name'], 'Stop'),
    seq: jInt(j['seq']),
    lat: _num(j['lat']),
    lng: _num(j['lng']),
    scheduledTime: jStr(j['scheduledTime']),
    status: StopStatus.parse(jStr(j['status'])),
    arrivedAt: _instant(j['arrivedAt']),
    departedAt: _instant(j['departedAt']),
    isMine: jBool(j['isMine']),
  );
}

class BusTripRef {
  const BusTripRef({required this.id, required this.direction, required this.status, this.startedAt, this.endedAt});
  final String id;
  final TripDirection direction;
  final String status;
  final DateTime? startedAt;
  final DateTime? endedAt;

  static BusTripRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = jsonMap(raw);
    return BusTripRef(id: jStrOr(j['id']), direction: TripDirection.parse(jStr(j['direction'])), status: jStrOr(j['status']), startedAt: _instant(j['startedAt']), endedAt: _instant(j['endedAt']));
  }
}

/// `GET /transport/live` for one child.
class BusLive {
  const BusLive({
    required this.studentId,
    required this.studentName,
    required this.serverTime,
    required this.version,
    required this.state,
    required this.message,
    this.trackingEnabled = true,
    this.routeName,
    this.vehicleLabel,
    this.driverFirstName,
    this.driverPhone,
    this.trip,
    this.upcomingDirection,
    this.upcomingStart,
    this.myStop,
    this.position,
    this.nextStop,
    this.stopsAway,
    this.passed = false,
    this.eta,
    this.etaUnavailable,
    this.stops = const [],
  });

  final String studentId;
  final String studentName;
  final DateTime serverTime;
  final String version;
  final BusLiveState state;
  final String message;
  final bool trackingEnabled;
  final String? routeName;
  final String? vehicleLabel;
  final String? driverFirstName;
  final String? driverPhone;
  final BusTripRef? trip;
  final TripDirection? upcomingDirection;
  final String? upcomingStart;
  final BusMyStop? myStop;
  final BusPosition? position;
  final BusStopRef? nextStop;
  final int? stopsAway;
  final bool passed;
  final BusEta? eta;
  final String? etaUnavailable;
  final List<LiveStop> stops;

  /// Stops that can be drawn (have coordinates), in visiting order.
  List<LiveStop> get mappableStops => [for (final s in stops) if (s.hasLocation) s];

  factory BusLive.fromJson(Json j, {DateTime? fallbackServerTime}) {
    final route = jsonMap(j['route']);
    final vehicle = jsonMap(j['vehicle']);
    final driver = jsonMap(j['driver']);
    final upcoming = jsonMap(j['upcoming']);
    final model = jStr(vehicle['model']);
    final reg = jStr(vehicle['registrationNo']);
    return BusLive(
      studentId: jStrOr(j['studentId']),
      studentName: jStrOr(j['studentName']),
      serverTime: _instant(j['serverTime']) ?? fallbackServerTime ?? DateTime.now().toUtc(),
      version: jStrOr(j['version']),
      state: BusLiveState.parse(jStr(j['state'])),
      message: jStrOr(j['message']),
      trackingEnabled: j['trackingEnabled'] == null ? true : jBool(j['trackingEnabled'], true),
      routeName: jStr(route['name']),
      vehicleLabel: [model, reg].whereType<String>().where((e) => e.isNotEmpty).join(' · ').ifEmpty,
      driverFirstName: jStr(driver['firstName']),
      driverPhone: jStr(driver['phone']),
      trip: BusTripRef.fromJson(j['trip']),
      upcomingDirection: upcoming.isEmpty ? null : TripDirection.parse(jStr(upcoming['direction'])),
      upcomingStart: jStr(upcoming['scheduledStart']),
      myStop: BusMyStop.fromJson(j['myStop']),
      position: BusPosition.fromJson(j['position']),
      nextStop: BusStopRef.fromJson(j['nextStop']),
      stopsAway: jIntN(j['stopsAway']),
      passed: jBool(j['passed']),
      eta: BusEta.fromJson(j['eta']),
      etaUnavailable: jStr(j['etaUnavailable']),
      stops: jsonList(j['stops']).map(LiveStop.fromJson).toList(growable: false)..sort((a, b) => a.seq.compareTo(b.seq)),
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}

// ── driver ──────────────────────────────────────────────────────────────────────────────────────

/// The server's upload guidance (`upload` of `GET /transport/driver/today`). The defaults are the contract's numbers,
/// used only when the server leaves the block out.
class UploadHints {
  const UploadHints({this.minIntervalSeconds = 3, this.recommendedIntervalSeconds = 5, this.maxBatch = 20, this.maxAccuracyM = 100, this.arrivalRadiusM = 120});
  final int minIntervalSeconds;
  final int recommendedIntervalSeconds;
  final int maxBatch;
  final int maxAccuracyM;
  final int arrivalRadiusM;

  factory UploadHints.fromJson(Object? raw) {
    final j = jsonMap(raw);
    int pos(Object? v, int d) => jInt(v, d) > 0 ? jInt(v, d) : d;
    return UploadHints(
      minIntervalSeconds: pos(j['minIntervalSeconds'], 3),
      recommendedIntervalSeconds: pos(j['recommendedIntervalSeconds'], 5),
      // Never trust a server value above the contract's hard limit of 20 points per request.
      maxBatch: pos(j['maxBatch'], 20).clamp(1, 20),
      maxAccuracyM: pos(j['maxAccuracyM'], 100),
      arrivalRadiusM: pos(j['arrivalRadiusM'], 120),
    );
  }
}

enum DriverTripState {
  notStarted,
  running,
  completed,
  cancelled;

  static DriverTripState parse(String? v) => switch (v) {
    'running' => running,
    'completed' => completed,
    'cancelled' => cancelled,
    _ => notStarted,
  };
}

/// A stop as the driver sees it (counts only, never names of students).
class DriverStop {
  const DriverStop({required this.id, required this.name, required this.seq, required this.status, this.lat, this.lng, this.scheduledTime, this.arrivedAt, this.departedAt, this.studentCount = 0, this.source});
  final String id;
  final String name;
  final int seq;
  final double? lat;
  final double? lng;
  final String? scheduledTime;
  final StopStatus status;
  final DateTime? arrivedAt;
  final DateTime? departedAt;
  final int studentCount;
  final String? source;

  factory DriverStop.fromJson(Json j) => DriverStop(
    id: jStrOr(j['id']),
    name: jStrOr(j['name'], 'Stop'),
    seq: jInt(j['seq']),
    lat: _num(j['lat']),
    lng: _num(j['lng']),
    scheduledTime: jStr(j['scheduledTime']),
    status: StopStatus.parse(jStr(j['status'])),
    arrivedAt: _instant(j['arrivedAt']),
    departedAt: _instant(j['departedAt']),
    studentCount: jInt(j['studentCount']),
    source: jStr(j['source']),
  );
}

/// One run (route x direction) for today.
class DriverTrip {
  const DriverTrip({
    required this.routeId,
    required this.routeName,
    required this.direction,
    required this.state,
    this.tripId,
    this.tripDate,
    this.scheduledStart,
    this.startedAt,
    this.endedAt,
    this.vehicleLabel,
    this.studentCount = 0,
    this.stopCount = 0,
    this.stopsReached = 0,
    this.nextStopSeq = 1,
    this.canStart = false,
    this.stops = const [],
  });

  final String? tripId;
  final String routeId;
  final String routeName;
  final TripDirection direction;
  final String? tripDate;
  final DriverTripState state;
  final String? scheduledStart;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final String? vehicleLabel;
  final int studentCount;
  final int stopCount;
  final int stopsReached;
  final int nextStopSeq;
  final bool canStart;
  final List<DriverStop> stops;

  bool get isRunning => state == DriverTripState.running && tripId != null;

  /// The same run, whatever its trip id (a restarted run gets a new id).
  bool sameRun(DriverTrip o) => routeId == o.routeId && direction == o.direction;

  DriverStop? get nextStop {
    for (final s in stops) {
      if (s.seq == nextStopSeq && s.status != StopStatus.departed) return s;
    }
    for (final s in stops) {
      if (s.status == StopStatus.next || s.status == StopStatus.atStop) return s;
    }
    return null;
  }

  factory DriverTrip.fromJson(Json j) {
    final vehicle = jsonMap(j['vehicle']);
    final stops = jsonList(j['stops']).map(DriverStop.fromJson).toList(growable: false)..sort((a, b) => a.seq.compareTo(b.seq));
    final model = jStr(vehicle['model']);
    final reg = jStr(vehicle['registrationNo']);
    final label = [reg, model].whereType<String>().where((e) => e.isNotEmpty).join(' · ');
    return DriverTrip(
      tripId: jStr(j['tripId'] ?? j['id']),
      routeId: jStrOr(j['routeId']),
      routeName: jStrOr(j['routeName'], 'Route'),
      direction: TripDirection.parse(jStr(j['direction'])),
      tripDate: jStr(j['tripDate']),
      state: DriverTripState.parse(jStr(j['state'])),
      scheduledStart: jStr(j['scheduledStart']),
      startedAt: _instant(j['startedAt']),
      endedAt: _instant(j['endedAt']),
      vehicleLabel: label.isEmpty ? null : label,
      studentCount: jInt(j['studentCount']),
      stopCount: jInt(j['stopCount'], stops.length),
      stopsReached: jInt(j['stopsReached']),
      nextStopSeq: jInt(j['nextStopSeq'], 1),
      canStart: jBool(j['canStart']),
      stops: stops,
    );
  }
}

class DriverToday {
  const DriverToday({required this.date, required this.serverTime, required this.trackingEnabled, required this.upload, required this.trips});
  final String date;
  final DateTime serverTime;
  final bool trackingEnabled;
  final UploadHints upload;
  final List<DriverTrip> trips;

  DriverTrip? tripById(String id) {
    for (final t in trips) {
      if (t.tripId == id) return t;
    }
    return null;
  }

  DriverToday withTrip(DriverTrip updated) => DriverToday(date: date, serverTime: serverTime, trackingEnabled: trackingEnabled, upload: upload, trips: [for (final t in trips) t.sameRun(updated) ? updated : t]);

  factory DriverToday.fromJson(Json j) => DriverToday(
    date: jStrOr(j['date']),
    serverTime: _instant(j['serverTime']) ?? DateTime.now().toUtc(),
    trackingEnabled: j['trackingEnabled'] == null ? true : jBool(j['trackingEnabled'], true),
    upload: UploadHints.fromJson(j['upload']),
    trips: jsonList(j['trips']).map(DriverTrip.fromJson).toList(growable: false),
  );
}

/// One GPS point as it goes over the wire (and into the offline queue on disk).
class TripPoint {
  const TripPoint({required this.lat, required this.lng, required this.recordedAt, this.speedKmh, this.heading, this.accuracyM});
  final double lat;
  final double lng;
  final double? speedKmh;
  final double? heading;
  final double? accuracyM;

  /// When the phone took the fix (UTC).
  final DateTime recordedAt;

  static double _round6(double v) => (v * 1e6).roundToDouble() / 1e6;
  static DateTime _ms(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch, isUtc: true);

  /// Request body entry. Ranges follow the zod schema (speed 0..250, heading 0..360, accuracy >= 0).
  Json toWire() => {
    'lat': _round6(lat),
    'lng': _round6(lng),
    if (speedKmh != null && speedKmh!.isFinite) 'speedKmh': speedKmh!.clamp(0, 250),
    if (heading != null && heading!.isFinite && heading! >= 0) 'heading': heading!.clamp(0, 360),
    if (accuracyM != null && accuracyM!.isFinite && accuracyM! >= 0) 'accuracyM': accuracyM,
    'recordedAt': _ms(recordedAt).toIso8601String(),
  };

  static TripPoint? fromWire(Object? raw) {
    if (raw is! Map) return null;
    final j = jsonMap(raw);
    final lat = _num(j['lat']);
    final lng = _num(j['lng']);
    final at = _instant(j['recordedAt']);
    if (lat == null || lng == null || at == null) return null;
    return TripPoint(lat: lat, lng: lng, recordedAt: at, speedKmh: _num(j['speedKmh']), heading: _num(j['heading']), accuracyM: _num(j['accuracyM']));
  }
}

class StopEvent {
  const StopEvent({required this.kind, required this.stopId, required this.seq, this.at, this.source});
  final String kind;
  final String stopId;
  final int seq;
  final DateTime? at;
  final String? source;
  bool get arrived => kind == 'arrived';

  factory StopEvent.fromJson(Json j) => StopEvent(kind: jStrOr(j['kind']), stopId: jStrOr(j['stopId']), seq: jInt(j['seq']), at: _instant(j['at']), source: jStr(j['source']));
}

/// Answer of `POST /transport/trips/:id/positions`.
class PositionsResult {
  const PositionsResult({this.accepted = 0, this.ignored = 0, this.tripStatus, this.nextStopSeq, this.stopsReached, this.events = const [], this.serverTime, this.minIntervalMs = 3000});
  final int accepted;

  /// Points the server dropped (inaccurate, out of order, duplicates, out of range): never an error.
  final int ignored;
  final String? tripStatus;
  final int? nextStopSeq;
  final int? stopsReached;
  final List<StopEvent> events;
  final DateTime? serverTime;
  final int minIntervalMs;

  factory PositionsResult.fromJson(Json j) {
    final ign = jsonMap(j['ignored']);
    final trip = jsonMap(j['trip']);
    return PositionsResult(
      accepted: jInt(j['accepted']),
      ignored: ign.values.fold<int>(0, (a, b) => a + jInt(b)),
      tripStatus: jStr(trip['status']),
      nextStopSeq: jIntN(trip['nextStopSeq']),
      stopsReached: jIntN(trip['stopsReached']),
      events: jsonList(j['events']).map(StopEvent.fromJson).toList(growable: false),
      serverTime: _instant(j['serverTime']),
      minIntervalMs: jInt(j['minIntervalMs'], 3000),
    );
  }
}
