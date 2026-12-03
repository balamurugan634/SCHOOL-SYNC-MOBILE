import 'dart:async';

import '../../core/network/app_exception.dart';
import '../../core/util/scheduler.dart';
import '../../data/models/bus.dart';

/// The location-sharing core of driver mode. Pure Dart: the GPS source, the API, the disk queue, the clock and the timers are
/// all injected, so batching, cadence, offline buffering and the stop rules are unit-tested without a phone.
///
/// Rules (contract `docs/FEATURE-BUS.md`, sections 6 and 10):
///  * nothing is collected unless a trip is **running** and has an id ([TripUploader.begin] refuses otherwise);
///  * fixes worse than `maxAccuracyM`, from the future, before the trip start (minus 2 min), or not newer than the last one are dropped;
///  * every `recommendedIntervalSeconds` (5 s) up to `maxBatch` (20) points go out in one request, oldest first,
///    never faster than the server's minimum (3 s); a backlog is caught up in batches of 20 at that minimum;
///  * offline: points are kept (and written to disk), up to 200, then the older ones are thinned to every 3rd;
///  * `409 TRIP_NOT_RUNNING` (ended or cancelled by the office), `403 TRACKING_DISABLED`, `403 NOT_TRIP_DRIVER` and `404` stop
///    everything and delete the queue; `429` waits `Retry-After`; sign-out stops it too (see the controller).

/// One GPS fix from the phone. [time] is when the **GPS** took it, not when we received it.
class LocationFix {
  const LocationFix({required this.lat, required this.lng, required this.time, this.accuracyM, this.speedKmh, this.heading});
  final double lat;
  final double lng;
  final DateTime time;
  final double? accuracyM;
  final double? speedKmh;
  final double? heading;

  bool get valid => lat.isFinite && lng.isFinite && lat.abs() <= 90 && lng.abs() <= 180 && !(lat == 0 && lng == 0);
}

/// Subscribing starts location updates (and, on Android, the foreground service with its notification); cancelling stops them.
abstract class LocationSource {
  Stream<LocationFix> fixes();
}

enum LocationProblem { permissionDenied, permissionBlocked, gpsOff, unavailable }

/// Thrown into the [LocationSource.fixes] stream when location stops working (permission revoked, GPS switched off).
class LocationProblemException implements Exception {
  const LocationProblemException(this.problem);
  final LocationProblem problem;
  @override
  String toString() => 'LocationProblemException(${problem.name})';
}

/// The offline queue on disk (so a crash or an app kill does not lose the points). Cleared when the trip ends.
abstract class PointStore {
  Future<List<TripPoint>> load(String tripId);
  Future<void> save(String tripId, List<TripPoint> points);
  Future<void> clear();
}

typedef UploadFn = Future<PositionsResult> Function(String tripId, List<TripPoint> points);

enum SharingStatus { idle, active, offline, stopped }

enum StopReason { tripEnded, trackingOff, notDriver, rejected, userStopped, signedOut }

class SharingState {
  const SharingState({this.status = SharingStatus.idle, this.tripId, this.queued = 0, this.problem, this.lowAccuracy = false, this.stopReason, this.lastSentAt});
  final SharingStatus status;
  final String? tripId;

  /// Points waiting to be sent.
  final int queued;

  /// Location itself is failing (permission revoked, GPS off): the trip is still running but nothing new is collected.
  final LocationProblem? problem;

  /// Many fixes in a row were too inaccurate to send (approximate location only, indoors).
  final bool lowAccuracy;
  final StopReason? stopReason;
  final DateTime? lastSentAt;

  /// "Location sharing is ON": a trip is running here and the phone is collecting.
  bool get sharing => status == SharingStatus.active || status == SharingStatus.offline;

  @override
  bool operator ==(Object other) => other is SharingState && other.status == status && other.tripId == tripId && other.queued == queued && other.problem == problem && other.lowAccuracy == lowAccuracy && other.stopReason == stopReason && other.lastSentAt == lastSentAt;

  @override
  int get hashCode => Object.hash(status, tripId, queued, problem, lowAccuracy, stopReason, lastSentAt);
}

class TripUploader {
  TripUploader({required this.upload, required this.source, required this.store, this.schedule = realSchedule, this.now = DateTime.now, this.onState, this.onUploaded});

  /// Most points kept while offline; beyond this the older ones are thinned to every 3rd (about 15 minutes at one fix per 4 s).
  static const maxBuffered = 200;

  /// The newest points that are never thinned.
  static const keepIntact = 40;

  /// The server rejects points older than the trip start minus this.
  static const startGrace = Duration(minutes: 2);

  /// The server rejects points more than 60 s in the future; stay well inside.
  static const futureTolerance = Duration(seconds: 55);

  /// Consecutive inaccurate fixes before the driver is told that accuracy is poor.
  static const lowAccuracyAfter = 8;

  final UploadFn upload;
  final LocationSource source;
  final PointStore store;
  final void Function(SharingState state)? onState;

  /// Every accepted batch (the controller uses the stop events to refresh the trip).
  final void Function(PositionsResult result)? onUploaded;
  final Schedule schedule;
  final Clock now;

  final List<TripPoint> _queue = [];
  StreamSubscription<LocationFix>? _sub;
  Cancelable? _timer;
  SharingState _state = const SharingState();
  UploadHints _hints = const UploadHints();
  String? _tripId;
  DateTime _tripStart = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  DateTime? _lastFix;
  Duration _offset = Duration.zero;
  bool _running = false;
  bool _inFlight = false;
  bool _offline = false;
  bool _persisted = false;
  int _failures = 0;
  int _inaccurate = 0;
  int _gen = 0;
  LocationProblem? _problem;
  DateTime? _lastSent;

  SharingState get state => _state;
  List<TripPoint> get queued => List.unmodifiable(_queue);
  bool get running => _running;

  DateTime get _serverNow => now().toUtc().add(_offset);

  /// Starts collecting for a **running** trip. Returns false (and collects nothing) without a trip id or when the trip is not running.
  Future<bool> begin({required String? tripId, required bool running, DateTime? tripStartedAt, UploadHints hints = const UploadHints()}) async {
    if (tripId == null || tripId.isEmpty || !running) return false;
    if (_running && _tripId == tripId) return true;
    if (_running) await stop(StopReason.userStopped);
    final gen = ++_gen;
    _tripId = tripId;
    _hints = hints;
    _tripStart = (tripStartedAt ?? now()).toUtc();
    _running = true;
    _offline = false;
    _failures = 0;
    _inaccurate = 0;
    _problem = null;
    _lastSent = null;
    _lastFix = null;
    _queue.clear();
    List<TripPoint> restored = const [];
    try {
      restored = await store.load(tripId);
    } catch (_) {}
    if (gen != _gen || !_running) return false;
    final floor = _tripStart.subtract(startGrace);
    _queue.addAll(restored.where((p) => !p.recordedAt.isBefore(floor)));
    _queue.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    if (_queue.isNotEmpty) _lastFix = _queue.last.recordedAt;
    _listen();
    _emit();
    _arm(Duration(seconds: _hints.recommendedIntervalSeconds));
    return true;
  }

  /// Subscribes again after the location stream failed (GPS back on, permission granted).
  void retryLocation() {
    if (!_running) return;
    _problem = null;
    _listen();
    _emit();
  }

  /// Stops collecting and uploading and (by default) deletes the queue. Safe to call at any time.
  ///
  /// The state flips to "stopped" first (so the "Location sharing is ON" banner goes away at once); cancelling the GPS
  /// subscription (which also stops Android's foreground service) is started, not awaited, so a slow platform channel can
  /// never keep a stop from completing.
  Future<void> stop(StopReason reason, {bool clearQueue = true}) async {
    final wasRunning = _running;
    _running = false;
    _gen++;
    _timer?.cancel();
    _timer = null;
    _inFlight = false;
    final sub = _sub;
    _sub = null;
    unawaited(sub?.cancel());
    if (clearQueue) {
      _queue.clear();
      _persisted = false;
    }
    if (wasRunning || _state.status != SharingStatus.idle) {
      _state = SharingState(status: SharingStatus.stopped, tripId: _tripId, queued: _queue.length, stopReason: reason, lastSentAt: _lastSent);
      onState?.call(_state);
    }
    if (clearQueue) {
      try {
        await store.clear();
      } catch (_) {}
    }
  }

  void _listen() {
    unawaited(_sub?.cancel());
    _sub = source.fixes().listen(_onFix, onError: _onSourceError);
  }

  void _onSourceError(Object error, StackTrace _) {
    if (!_running) return;
    _problem = error is LocationProblemException ? error.problem : LocationProblem.unavailable;
    _emit();
  }

  void _onFix(LocationFix f) {
    if (!_running || !f.valid) return;
    if (f.accuracyM != null && f.accuracyM! > _hints.maxAccuracyM) {
      if (++_inaccurate == lowAccuracyAfter) _emit();
      return;
    }
    final wasLow = _inaccurate >= lowAccuracyAfter;
    _inaccurate = 0;
    final t = f.time.toUtc();
    if (t.isAfter(_serverNow.add(futureTolerance))) return;
    if (t.isBefore(_tripStart.subtract(startGrace))) return;
    final last = _lastFix;
    if (last != null && !t.isAfter(last)) return;
    _lastFix = t;
    _queue.add(TripPoint(lat: f.lat, lng: f.lng, recordedAt: t, accuracyM: f.accuracyM, speedKmh: f.speedKmh, heading: f.heading));
    if (_queue.length > maxBuffered) _thin();
    if (_problem != null || wasLow || _queue.length == 1 || _offline) {
      _problem = null;
      _emit();
    }
  }

  /// Keep the newest [keepIntact] points, and every 3rd of the older ones.
  void _thin() {
    final cut = _queue.length - keepIntact;
    final older = _queue.sublist(0, cut);
    final kept = [for (var i = 0; i < older.length; i++) if (i % 3 == 0) older[i]];
    final tail = _queue.sublist(cut);
    _queue
      ..clear()
      ..addAll(kept)
      ..addAll(tail);
  }

  void _arm(Duration after) {
    _timer?.cancel();
    if (!_running) return;
    _timer = schedule(after, _tick);
  }

  void _tick() {
    _timer = null;
    if (!_running) return;
    final floor = _tripStart.subtract(startGrace);
    _queue.removeWhere((p) => p.recordedAt.isBefore(floor));
    final recommended = Duration(seconds: _hints.recommendedIntervalSeconds);
    if (_inFlight || _queue.isEmpty) {
      _arm(recommended);
      return;
    }
    final batch = _queue.take(_hints.maxBatch).toList(growable: false);
    final gen = _gen;
    _inFlight = true;
    upload(_tripId!, batch).then((r) => _onSuccess(gen, batch, r), onError: (Object e) => _onFailure(gen, batch, e));
  }

  void _removeSent(List<TripPoint> batch) {
    final sent = Set<TripPoint>.identity()..addAll(batch);
    _queue.removeWhere(sent.contains);
  }

  void _onSuccess(int gen, List<TripPoint> batch, PositionsResult r) {
    if (gen != _gen || !_running) return;
    _inFlight = false;
    _removeSent(batch);
    _failures = 0;
    _offline = false;
    _lastSent = now();
    final server = r.serverTime;
    if (server != null) _offset = server.toUtc().difference(now().toUtc());
    onUploaded?.call(r);
    if (r.tripStatus != null && r.tripStatus != 'running') {
      unawaited(stop(StopReason.tripEnded));
      return;
    }
    final minMs = [r.minIntervalMs, _hints.minIntervalSeconds * 1000, 3000].reduce((a, b) => a > b ? a : b);
    final catchingUp = _queue.length >= _hints.maxBatch;
    final next = catchingUp ? Duration(milliseconds: minMs) : Duration(milliseconds: [minMs, _hints.recommendedIntervalSeconds * 1000].reduce((a, b) => a > b ? a : b));
    _persist();
    _emit();
    _arm(next);
  }

  void _onFailure(int gen, List<TripPoint> batch, Object error) {
    if (gen != _gen || !_running) return;
    _inFlight = false;
    final ex = AppException.from(error);
    switch (ex.code) {
      case 'TRIP_NOT_RUNNING' || 'TRIP_CANCELLED' || 'TRIP_ALREADY_ENDED':
        unawaited(stop(StopReason.tripEnded));
        return;
      case 'TRACKING_DISABLED' || 'FEATURE_DISABLED':
        unawaited(stop(StopReason.trackingOff));
        return;
      case 'NOT_TRIP_DRIVER':
        unawaited(stop(StopReason.notDriver));
        return;
    }
    if (ex.kind == ErrorKind.notFound) {
      unawaited(stop(StopReason.tripEnded));
      return;
    }
    if (ex.kind == ErrorKind.forbidden) {
      unawaited(stop(StopReason.rejected));
      return;
    }
    final recommended = Duration(seconds: _hints.recommendedIntervalSeconds);
    if (ex.kind == ErrorKind.rateLimited) {
      // Not lost and not an error: wait what the server asks and send the same points again.
      final wait = ex.retryAfter ?? const Duration(seconds: 3);
      _arm(wait < const Duration(seconds: 3) ? const Duration(seconds: 3) : wait);
      return;
    }
    if (ex.kind == ErrorKind.validation) {
      // The server refused these points as invalid: sending them again would never work.
      _removeSent(batch);
      _emit();
      _arm(recommended);
      return;
    }
    // No network, a server hiccup, an expired token being refreshed: keep every point and try again with a short back-off.
    _failures++;
    _offline = true;
    _persist();
    _emit();
    _arm(recommended * (_failures >= 3 ? 3 : _failures));
  }

  /// Writes the queue to disk only while offline (that is when it matters); removes the file once everything is sent.
  void _persist() {
    final id = _tripId;
    if (id == null) return;
    if (_offline && _queue.isNotEmpty) {
      _persisted = true;
      unawaited(store.save(id, List.of(_queue)).catchError((Object _) {}));
    } else if (_persisted && _queue.isEmpty) {
      _persisted = false;
      unawaited(store.clear().catchError((Object _) {}));
    }
  }

  void _emit() {
    if (!_running) return;
    final next = SharingState(
      status: _offline ? SharingStatus.offline : SharingStatus.active,
      tripId: _tripId,
      queued: _queue.length,
      problem: _problem,
      lowAccuracy: _inaccurate >= lowAccuracyAfter,
      lastSentAt: _lastSent,
    );
    if (next == _state) return;
    _state = next;
    onState?.call(next);
  }
}
