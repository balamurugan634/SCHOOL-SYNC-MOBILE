import 'dart:async';

/// A cancellable one-shot timer. Pure-Dart logic (poller, location uploader) takes a [Schedule] so tests can drive time by hand.
abstract class Cancelable {
  void cancel();
}

typedef Schedule = Cancelable Function(Duration after, void Function() run);
typedef Clock = DateTime Function();

class _RealTimer implements Cancelable {
  _RealTimer(Duration after, void Function() run) : _t = Timer(after, run);
  final Timer _t;
  @override
  void cancel() => _t.cancel();
}

/// The production [Schedule].
Cancelable realSchedule(Duration after, void Function() run) => _RealTimer(after, run);
