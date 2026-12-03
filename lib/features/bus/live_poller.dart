import 'dart:async';

import '../../core/network/app_exception.dart';
import '../../core/util/scheduler.dart';
import '../../data/models/bus.dart';
import '../../data/repositories/bus_repository.dart';

/// Everything the live screen needs to draw: the last good payload plus how the last poll went.
class LiveSnapshot {
  const LiveSnapshot({this.live, this.serverOffset = Duration.zero, this.fetchedAt, this.error, this.loading = true, this.paused = false, this.halted = false});

  /// The last good payload (kept on screen when a later poll fails).
  final BusLive? live;

  /// `serverTime - phoneClock` at the last response; add it to the phone clock to get the server's "now".
  final Duration serverOffset;

  /// Phone clock when the last good answer (200 or 304) arrived.
  final DateTime? fetchedAt;

  /// The last poll failed with this (cleared by the next success).
  final Object? error;

  /// First load in flight, nothing to show yet.
  final bool loading;

  /// The device is offline: polling is paused until it comes back.
  final bool paused;

  /// A failure that retrying will not fix (not found, forbidden, sign-in): polling stopped; pull to refresh retries.
  final bool halted;

  bool get hasData => live != null;
}

typedef LiveFetcher = Future<LiveFetch> Function(String? etag);

/// Polls `GET /transport/live` (pure Dart: time and fetching are injected, so the cadence is unit-tested).
///
///  * every [visibleEvery] while the app is in the foreground, every [hiddenEvery] otherwise,
///  * paused while offline, one immediate refresh when the network or the foreground comes back,
///  * `If-None-Match` with the last ETag; a `304` keeps the screen as is,
///  * failures back off (x2, at most [hiddenEvery]); not-found / forbidden / sign-in problems stop polling.
class LivePoller {
  LivePoller({
    required this.fetch,
    required this.onChange,
    this.schedule = realSchedule,
    this.now = DateTime.now,
    this.visibleEvery = const Duration(seconds: 10),
    this.hiddenEvery = const Duration(seconds: 60),
  });

  final LiveFetcher fetch;
  final void Function(LiveSnapshot snapshot) onChange;
  final Duration visibleEvery;
  final Duration hiddenEvery;
  final Schedule schedule;
  final Clock now;

  Cancelable? _timer;
  bool _started = false;
  bool _disposed = false;
  bool _foreground = true;
  bool _online = true;
  bool _inFlight = false;
  bool _again = false;
  int _failures = 0;
  String? _etag;
  LiveSnapshot _snap = const LiveSnapshot();

  LiveSnapshot get snapshot => _snap;
  bool get disposed => _disposed;

  /// Delay until the next poll with the current state (null = no poll is scheduled).
  Duration? get nextDelay => _delay();

  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(_poll());
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (foreground) {
      unawaited(refreshNow());
    } else {
      _reschedule();
    }
  }

  void setOnline(bool online) {
    if (_online == online) return;
    _online = online;
    if (online) {
      unawaited(refreshNow());
    } else {
      _timer?.cancel();
      _timer = null;
      _emit(_snap = _with(paused: true, loading: false));
    }
  }

  /// Poll now (pull to refresh, resume, reconnect). Clears a halted state.
  Future<void> refreshNow() {
    _snap = _with(halted: false);
    _failures = 0;
    return _poll();
  }

  Future<void> _poll() async {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_started) return;
    if (!_online) {
      _emit(_snap = _with(paused: true, loading: false));
      return;
    }
    if (_inFlight) {
      _again = true;
      return;
    }
    _inFlight = true;
    try {
      final r = await fetch(_etag);
      if (_disposed) return;
      final got = now();
      final live = r.notModified ? _snap.live : r.live;
      if (r.etag != null && r.etag!.isNotEmpty) _etag = r.etag;
      final server = r.serverTime ?? live?.serverTime;
      _failures = 0;
      _snap = LiveSnapshot(live: live, serverOffset: server == null ? _snap.serverOffset : server.difference(got), fetchedAt: got, loading: false);
    } catch (e) {
      if (_disposed) return;
      final ex = AppException.from(e);
      _failures++;
      _snap = LiveSnapshot(live: _snap.live, serverOffset: _snap.serverOffset, fetchedAt: _snap.fetchedAt, error: ex, loading: false, halted: _isTerminal(ex));
    } finally {
      _inFlight = false;
    }
    _emit(_snap);
    if (_again) {
      _again = false;
      unawaited(_poll());
      return;
    }
    _reschedule();
  }

  static bool _isTerminal(AppException e) => switch (e.kind) {
    ErrorKind.notFound || ErrorKind.forbidden || ErrorKind.validation || ErrorKind.unauthorized || ErrorKind.upgradeRequired || ErrorKind.subscriptionExpired => true,
    _ => false,
  };

  Duration? _delay() {
    if (_disposed || !_started || !_online || _snap.halted) return null;
    final base = _foreground ? visibleEvery : hiddenEvery;
    if (_failures == 0) return base;
    var d = base;
    for (var i = 0; i < _failures && d < hiddenEvery; i++) {
      d *= 2;
    }
    return d > hiddenEvery ? hiddenEvery : d;
  }

  void _reschedule() {
    _timer?.cancel();
    _timer = null;
    final d = _delay();
    if (d == null || _inFlight) return;
    _timer = schedule(d, () => unawaited(_poll()));
  }

  /// The current snapshot with some flags changed (the error stays as it was).
  LiveSnapshot _with({bool? loading, bool? paused, bool? halted}) => LiveSnapshot(
    live: _snap.live,
    serverOffset: _snap.serverOffset,
    fetchedAt: _snap.fetchedAt,
    error: _snap.error,
    loading: loading ?? _snap.loading,
    paused: paused ?? false,
    halted: halted ?? _snap.halted,
  );

  void _emit(LiveSnapshot s) {
    if (!_disposed) onChange(s);
  }
}
