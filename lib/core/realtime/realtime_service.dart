import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'realtime_socket.dart';

/// The topics the server announces (`apps/api/src/core/realtime/topics.ts`). Unknown words are fine: they mean "refresh what is on screen".
const realtimeTopics = <String>{
  'homework',
  'attendance',
  'marks',
  'exams',
  'fees',
  'timetable',
  'announcements',
  'events',
  'calendar',
  'meetings',
  'leave',
  'tasks',
  'materials',
  'people',
  'academics',
  'chat',
  'notifications',
  'dashboard',
  'transport',
  'library',
  'documents',
  'claims',
  'complaints',
  'inventory',
  'activities',
  'payroll',
  'accounting',
  'other',
};

/// Not a server word: "refresh everything that is on screen" (after a (re)connect, when the app comes back to the foreground, or when
/// the server sent a topic nobody maps).
const allTopics = '*';

const _defaultPath = '/api/v1/realtime';

/// A single-use ticket from `POST /realtime/ticket` (valid ~30 s, so one is fetched for every (re)connect).
class RealtimeTicket {
  const RealtimeTicket({required this.ticket, this.path = _defaultPath, this.expiresIn = 30});
  final String ticket;
  final String path;
  final int expiresIn;
}

/// Where the school's API lives and which headers the HTTP client sends for tenant routing (`X-Tenant`).
class RealtimeEndpoint {
  const RealtimeEndpoint({required this.baseUrl, this.headers = const {}});

  /// Origin only, as in the saved school address: `https://school.example` or `http://10.0.2.2:4000` in development.
  final String baseUrl;
  final Map<String, String> headers;

  /// `wss://host/api/v1/realtime?ticket=...` (`ws://` when the API is plain http).
  Uri socketUri(RealtimeTicket t) {
    final base = Uri.parse(baseUrl);
    final path = t.path.startsWith('/') ? t.path : _defaultPath;
    return Uri(scheme: base.scheme == 'https' ? 'wss' : 'ws', host: base.host, port: base.hasPort ? base.port : null, path: path, queryParameters: {'ticket': t.ticket});
  }
}

class RealtimeConfig {
  const RealtimeConfig({
    this.coalesce = const Duration(milliseconds: 500),
    this.jitter = const Duration(seconds: 1),
    this.backoffMin = const Duration(seconds: 1),
    this.backoffMax = const Duration(seconds: 30),
    this.tooManyDelay = const Duration(seconds: 15),
    this.backgroundGrace = const Duration(seconds: 30),
    this.foregroundFallback = const Duration(seconds: 3),
    this.stableAfter = const Duration(seconds: 10),
    this.connectTimeout = const Duration(seconds: 15),
    this.defaultPing = const Duration(seconds: 25),
  });

  /// A burst of `change` frames is merged and delivered once, [coalesce] + a random 0..[jitter] after the first one, so a busy school
  /// never makes every phone refetch in the same instant.
  final Duration coalesce;
  final Duration jitter;

  /// Reconnect delay: [backoffMin] doubling up to [backoffMax], plus up to [jitter].
  final Duration backoffMin;
  final Duration backoffMax;

  /// Delay before reconnecting after `4008` (too many connections): reconnecting at once would only push another socket out.
  final Duration tooManyDelay;

  /// The socket is closed when the app has been in the background this long (battery); it is reopened on return.
  final Duration backgroundGrace;

  /// Back in the foreground with no socket yet: if it is still not open after this long, refresh anyway (a network that blocks
  /// WebSockets must not leave the screen stale).
  final Duration foregroundFallback;

  /// A connection that lasted at least this long was healthy: the next failure starts the backoff over.
  final Duration stableAfter;
  final Duration connectTimeout;

  /// App-level heartbeat when the server's `hello` does not say.
  final Duration defaultPing;
}

enum RealtimeState {
  /// Not started, signed out, or stopped for good by `4001`.
  stopped,

  /// A ticket or socket is being opened.
  connecting,

  /// Connected: changes arrive live.
  open,

  /// Wanted but not connected right now (waiting to retry, offline, or app in the background).
  waiting,
}

/// Live sync client: ticket -> WebSocket -> `change` hints.
///
/// The server never sends data, only "homework changed": [changes] emits the set of topics to refetch (after coalescing), or
/// [allTopics] when everything on screen should be refetched. Events sent while the phone was offline are not replayed, so every
/// (re)connect and every return to the foreground emits [allTopics] once.
///
/// Plain Dart on purpose (no Flutter, no Riverpod): the app wires it to the session, the network and the lifecycle in
/// `realtime_providers.dart`, and tests drive it with a fake [RealtimeConnector] under `fakeAsync`.
class RealtimeService {
  RealtimeService({required this._fetchTicket, required this._endpoint, required this._connector, this.config = const RealtimeConfig(), Random? random}) : _random = random ?? Random();

  final Future<RealtimeTicket> Function() _fetchTicket;
  final RealtimeEndpoint? Function() _endpoint;
  final RealtimeConnector _connector;
  final RealtimeConfig config;
  final Random _random;

  final _changes = StreamController<Set<String>>.broadcast();
  final _pending = <String>{};

  /// Coalesced topics to refetch. Broadcast: every listener sees every batch.
  Stream<Set<String>> get changes => _changes.stream;

  RealtimeState _state = RealtimeState.stopped;
  RealtimeState get state => _state;

  /// Failed attempts in a row (drives the backoff). Exposed for tests and diagnostics.
  int get failures => _failures;

  bool _wanted = false;
  bool _halted = false; // 4001: signed out, stay down until start()
  bool _online = true;
  bool _foreground = true;
  bool _backgroundClosed = false;
  bool _disposed = false;
  bool _connecting = false;
  int _gen = 0;
  int _failures = 0;

  RealtimeSocket? _socket;
  StreamSubscription<String>? _sub;
  Timer? _retry;
  Timer? _flush;
  Timer? _heartbeat;
  Timer? _bgTimer;
  Timer? _fgFallback;
  Timer? _stableTimer;
  bool _stable = false; // the open socket has lasted config.stableAfter
  bool _heard = true;

  // ------------------------------------------------------------------ control

  /// Start (or restart after `4001` / sign-out). Safe to call twice.
  void start() {
    if (_disposed) return;
    final was = _wanted && !_halted;
    _wanted = true;
    _halted = false;
    if (was) return;
    _failures = 0;
    _setState(RealtimeState.waiting);
    _ensureConnected();
  }

  /// Sign-out (or `dispose`): close the socket and forget everything pending. The next [start] begins afresh.
  void stop() {
    _wanted = false;
    _backgroundClosed = false;
    _failures = 0;
    _teardown();
    _retry?.cancel();
    _retry = null;
    _bgTimer?.cancel();
    _bgTimer = null;
    _fgFallback?.cancel();
    _fgFallback = null;
    _flush?.cancel();
    _flush = null;
    _pending.clear();
    _setState(RealtimeState.stopped);
  }

  /// The device network came or went. Offline: close quietly and wait; back online: connect at once.
  void setOnline(bool online) {
    if (online == _online) return;
    _online = online;
    if (!online) {
      _retry?.cancel();
      _retry = null;
      _teardown();
      if (_wanted && !_halted) _setState(RealtimeState.waiting);
    } else if (_wanted && !_halted) {
      _failures = 0;
      _ensureConnected();
    }
  }

  /// The app went to the background / came back. After [RealtimeConfig.backgroundGrace] in the background the socket is closed;
  /// on return the socket reopens and everything on screen is refetched once.
  void setForeground(bool foreground) {
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (!_wanted || _halted) return;
    if (!foreground) {
      _flush?.cancel();
      _flush = null;
      _pending.clear(); // the refetch on return covers it
      _bgTimer?.cancel();
      _bgTimer = Timer(config.backgroundGrace, _closeForBackground);
      return;
    }
    _bgTimer?.cancel();
    _bgTimer = null;
    _fgFallback?.cancel();
    _fgFallback = null;
    if (_socket != null && _state == RealtimeState.open) {
      _queue(const {allTopics}, immediate: true);
      return;
    }
    // No live socket: reconnect now (its open refetches everything); if that is slow or blocked, refetch anyway.
    _backgroundClosed = false;
    _retry?.cancel();
    _retry = null;
    _failures = 0;
    _ensureConnected();
    _fgFallback = Timer(config.foregroundFallback, () {
      _fgFallback = null;
      if (_wanted && !_halted && _online && _foreground && _state != RealtimeState.open) _queue(const {allTopics}, immediate: true);
    });
  }

  Future<void> dispose() async {
    if (_disposed) return;
    stop();
    _disposed = true;
    await _changes.close();
  }

  // ------------------------------------------------------------------ connecting

  bool get _canConnect => _wanted && !_halted && _online && !_backgroundClosed && !_disposed && _socket == null && !_connecting && _retry == null;

  void _ensureConnected() {
    if (!_canConnect) return;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final gen = ++_gen;
    _connecting = true;
    _setState(RealtimeState.connecting);
    RealtimeSocket? socket;
    try {
      final endpoint = _endpoint();
      if (endpoint == null) throw StateError('no school address');
      final ticket = await _fetchTicket().timeout(config.connectTimeout);
      if (gen != _gen) return;
      final pending = _connector.connect(endpoint.socketUri(ticket), endpoint.headers);
      try {
        socket = await pending.timeout(config.connectTimeout);
      } on TimeoutException {
        // the late socket must not leak
        unawaited(pending.then((s) => s.close(1000, 'timeout'), onError: (Object _) {}));
        rethrow;
      }
      if (gen != _gen) {
        unawaited(socket.close(1000, 'stale'));
        return;
      }
    } catch (_) {
      if (gen != _gen) return;
      _connecting = false;
      _scheduleRetry(_backoff());
      return;
    }
    _connecting = false;
    _socket = socket;
    _stable = false;
    _stableTimer = Timer(config.stableAfter, () => _stable = true);
    _heard = true;
    _setState(RealtimeState.open);
    _sub = socket.frames.listen((raw) => _onFrame(gen, raw), onError: (Object _) => _onClosed(gen), onDone: () => _onClosed(gen), cancelOnError: true);
    _startHeartbeat(config.defaultPing);
    _fgFallback?.cancel();
    _fgFallback = null;
    // events sent before this moment are not replayed: refetch what is on screen
    if (_foreground) _queue(const {allTopics});
  }

  void _onFrame(int gen, String raw) {
    if (gen != _gen) return;
    _heard = true;
    final Object? msg;
    try {
      msg = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (msg is! Map) return;
    switch (msg['t']) {
      case 'hello':
        final ping = msg['ping'];
        if (ping is num && ping >= 5 && ping <= 300) _startHeartbeat(Duration(milliseconds: (ping * 1000).round()));
      case 'change':
        if (!_foreground) return; // refetched on return
        final topics = msg['topics'];
        final words = topics is List
            ? [
                for (final t in topics)
                  if (t is String && t.isNotEmpty) t,
              ]
            : const <String>[];
        _queue(words.isEmpty ? const {allTopics} : words.toSet());
      case 'pong':
        break; // heard is already set
    }
  }

  void _onClosed(int gen) {
    if (gen != _gen) return;
    final code = _socket?.closeCode;
    final healthy = _stable;
    _teardown();
    if (code == 4001) {
      _halted = true; // signed out on the server: only a new login (start) brings it back
      _setState(RealtimeState.stopped);
      return;
    }
    if (!_canScheduleRetry) return;
    _setState(RealtimeState.waiting);
    if (!_online || _backgroundClosed) return;
    if (healthy) _failures = 0;
    final Duration delay;
    if ((code == 4000 || code == 1001) && healthy) {
      _failures = 0;
      delay = Duration(milliseconds: _random.nextInt(config.jitter.inMilliseconds + 1)); // "reconnect now", spread out a little
    } else if (code == 4008) {
      _failures++;
      delay = config.tooManyDelay + Duration(milliseconds: _random.nextInt(config.jitter.inMilliseconds + 1));
    } else {
      delay = _backoff();
    }
    _scheduleRetry(delay);
  }

  bool get _canScheduleRetry => _wanted && !_halted && !_disposed;

  Duration _backoff() {
    final base = min(config.backoffMax.inMilliseconds, config.backoffMin.inMilliseconds * (1 << min(_failures, 16)));
    _failures++;
    return Duration(milliseconds: base + _random.nextInt(config.jitter.inMilliseconds + 1));
  }

  void _scheduleRetry(Duration delay) {
    if (!_canScheduleRetry) return;
    _setState(RealtimeState.waiting);
    _retry?.cancel();
    _retry = Timer(delay, () {
      _retry = null;
      _ensureConnected();
    });
  }

  void _closeForBackground() {
    _bgTimer = null;
    if (!_wanted || _foreground) return;
    _backgroundClosed = true;
    _retry?.cancel();
    _retry = null;
    _teardown();
    _setState(RealtimeState.waiting);
  }

  /// Drops the socket without scheduling anything; late callbacks of the old socket are ignored (generation check).
  void _teardown() {
    _gen++;
    _connecting = false;
    _heartbeat?.cancel();
    _heartbeat = null;
    unawaited(_sub?.cancel());
    _sub = null;
    final s = _socket;
    _socket = null;
    _stableTimer?.cancel();
    _stableTimer = null;
    _stable = false;
    if (s != null) unawaited(s.close(1000, 'client'));
  }

  // ------------------------------------------------------------------ heartbeat

  /// `{"t":"ping"}` every [every]; the server answers `{"t":"pong"}`. If a whole interval passes with no frame at all, the link is
  /// dead (a phone that changed network does not always get a close): drop it and reconnect.
  void _startHeartbeat(Duration every) {
    _heartbeat?.cancel();
    final gen = _gen;
    _heartbeat = Timer.periodic(every, (_) {
      if (gen != _gen) return;
      if (!_heard) {
        _onClosed(gen); // closeCode is null: ordinary failure, backoff
        return;
      }
      _heard = false;
      _socket?.send('{"t":"ping"}');
    });
  }

  // ------------------------------------------------------------------ coalescing

  void _queue(Set<String> topics, {bool immediate = false}) {
    if (_disposed) return;
    _pending.addAll(topics);
    if (immediate) {
      _flush?.cancel();
      _emit();
      return;
    }
    _flush ??= Timer(config.coalesce + Duration(milliseconds: _random.nextInt(config.jitter.inMilliseconds + 1)), _emit);
  }

  void _emit() {
    _flush = null;
    if (_pending.isEmpty || _changes.isClosed) return;
    final out = {..._pending};
    _pending.clear();
    _changes.add(out);
  }

  void _setState(RealtimeState s) => _state = s;
}
