import 'dart:async';
import 'dart:io';

import '../network/cert_pinning.dart';

/// One open live-sync WebSocket, reduced to what [RealtimeService] needs: text frames in, text frames out, a close code at the end.
/// (Plain Dart, no Flutter: the service and its fake can run in `dart test` and in a `dart run` script.)
abstract class RealtimeSocket {
  /// Text frames from the server. Completes when the socket is closed; a transport error ends the stream too.
  Stream<String> get frames;

  /// Why the server (or the network) closed the socket; valid once [frames] has completed.
  int? get closeCode;
  String? get closeReason;

  void send(String text);

  /// Starts the close handshake. Never throws.
  Future<void> close([int? code, String? reason]);
}

/// Opens sockets. The app uses [IoRealtimeConnector]; tests pass a fake so nothing touches the network.
abstract class RealtimeConnector {
  Future<RealtimeSocket> connect(Uri url, Map<String, String> headers);
}

/// `dart:io` WebSocket. No `Origin` header is sent (the server only accepts a same-site Origin and the app has none). Hosts under
/// [pinnedHostSuffixes] use the same certificate pins as the HTTP client.
class IoRealtimeConnector implements RealtimeConnector {
  const IoRealtimeConnector({this.pins = const [], this.pinnedHostSuffixes = const []});

  final List<String> pins;
  final List<String> pinnedHostSuffixes;

  bool _isPinnedHost(String host) {
    final h = host.toLowerCase();
    return pins.isNotEmpty && pinnedHostSuffixes.any((s) => h == s || h.endsWith('.$s'));
  }

  @override
  Future<RealtimeSocket> connect(Uri url, Map<String, String> headers) async {
    final client = _isPinnedHost(url.host) ? pinnedHttpClient(pins) : null;
    try {
      final ws = await WebSocket.connect(url.toString(), headers: headers, customClient: client);
      // A custom client is ours to close; the socket itself has been detached from it.
      if (client != null) unawaited(ws.done.then<void>((_) => client.close(force: true), onError: (Object _) => client.close(force: true)));
      return _IoSocket(ws);
    } catch (_) {
      client?.close(force: true);
      rethrow;
    }
  }
}

class _IoSocket implements RealtimeSocket {
  _IoSocket(this._ws) : frames = _ws.where((e) => e is String).cast<String>();

  final WebSocket _ws;

  @override
  final Stream<String> frames;

  @override
  int? get closeCode => _ws.closeCode;

  @override
  String? get closeReason => _ws.closeReason;

  @override
  void send(String text) {
    try {
      _ws.add(text);
    } catch (_) {
      // a socket that is closing: the close path handles it
    }
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    try {
      await _ws.close(code, reason).timeout(const Duration(seconds: 3));
    } catch (_) {
      // best effort
    }
  }
}
