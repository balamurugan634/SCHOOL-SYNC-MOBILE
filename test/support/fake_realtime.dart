import 'dart:async';
import 'dart:convert';

import 'package:schoolsync/core/realtime/realtime_socket.dart';

/// A socket the test drives: the "server" sends frames and closes with a code; the client's frames are recorded.
class FakeSocket implements RealtimeSocket {
  FakeSocket({this.autoPong = true});

  /// Answer every `{"t":"ping"}` with `{"t":"pong"}` like the server does.
  final bool autoPong;
  final _frames = StreamController<String>();
  final sent = <String>[];
  bool closedByClient = false;
  int? _code;

  @override
  Stream<String> get frames => _frames.stream;
  @override
  int? get closeCode => _code;
  @override
  String? get closeReason => null;

  @override
  void send(String text) {
    sent.add(text);
    if (autoPong && text.contains('"ping"') && !_frames.isClosed) _frames.add('{"t":"pong"}');
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closedByClient = true;
    _code = code;
    if (!_frames.isClosed) unawaited(_frames.close());
  }

  void serverSends(Object frame) => _frames.add(frame is String ? frame : jsonEncode(frame));

  /// The server (or the network) ends the connection.
  void serverCloses([int? code]) {
    _code = code;
    unawaited(_frames.close());
  }

  int get pings => sent.where((s) => s.contains('"ping"')).length;
}

class FakeConnector implements RealtimeConnector {
  final urls = <Uri>[];
  final headersSeen = <Map<String, String>>[];
  final sockets = <FakeSocket>[];

  /// The next N connection attempts fail (refused).
  int failNext = 0;

  /// New sockets answer pings (a healthy server); turn off to simulate a link that went silent.
  bool autoPong = true;

  /// While set, [connect] waits for it (a slow handshake).
  Completer<void>? gate;

  int get attempts => urls.length;
  FakeSocket get last => sockets.last;

  @override
  Future<RealtimeSocket> connect(Uri url, Map<String, String> headers) async {
    urls.add(url);
    headersSeen.add(headers);
    if (gate != null) await gate!.future;
    if (failNext > 0) {
      failNext--;
      throw StateError('connection refused');
    }
    final s = FakeSocket(autoPong: autoPong);
    sockets.add(s);
    return s;
  }
}
