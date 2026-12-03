import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Is the app in the foreground? Polling stops while it is not (nothing to see, battery and data matter).
class AppResumed extends Notifier<bool> with WidgetsBindingObserver {
  @override
  bool build() {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    ref.onDispose(() => binding.removeObserver(this));
    final s = binding.lifecycleState;
    return s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    this.state = state == AppLifecycleState.resumed;
  }
}

final appResumedProvider = NotifierProvider<AppResumed, bool>(AppResumed.new);

/// Runs [onTick] every [interval] **only while** the app is resumed, this screen is the one on top of the navigator and
/// it is not a hidden bottom-bar tab. When the screen becomes visible again, [onResume] runs once straight away
/// ("refetch on focus"). While hidden no timer fires a network call; in the background the timer is cancelled.
class PollWhileVisible extends StatefulWidget {
  const PollWhileVisible({super.key, required this.interval, required this.onTick, required this.child, this.onResume});

  final Duration interval;
  final FutureOr<void> Function() onTick;
  final FutureOr<void> Function()? onResume;
  final Widget child;

  @override
  State<PollWhileVisible> createState() => _PollWhileVisibleState();
}

class _PollWhileVisibleState extends State<PollWhileVisible> with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;
  bool _wasVisible = true;
  bool _running = false;
  ValueListenable<TickerModeData>? _tickers;

  bool get _visible {
    if (!_foreground || !mounted) return false;
    if (!(_tickers?.value.enabled ?? true)) return false;
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = WidgetsBinding.instance.lifecycleState;
    _foreground = s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
    _restart();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.getValuesNotifier(context);
    if (!identical(next, _tickers)) {
      _tickers?.removeListener(_onVisibility);
      _tickers = next..addListener(_onVisibility);
    }
  }

  @override
  void didUpdateWidget(PollWhileVisible old) {
    super.didUpdateWidget(old);
    if (old.interval != widget.interval) _restart();
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (!_foreground) return;
    _timer = Timer.periodic(widget.interval, (_) => _tick());
  }

  Future<void> _run(FutureOr<void> Function() f) async {
    if (_running) return;
    _running = true;
    try {
      await f();
    } catch (_) {
      // A failed poll is silent: the last data stays on screen.
    } finally {
      _running = false;
    }
  }

  void _tick() {
    final v = _visible;
    final back = v && !_wasVisible;
    _wasVisible = v;
    if (!v) return;
    unawaited(_run(back && widget.onResume != null ? widget.onResume! : widget.onTick));
  }

  void _onVisibility() {
    final v = _visible;
    if (v && !_wasVisible && widget.onResume != null) unawaited(_run(widget.onResume!));
    _wasVisible = v;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    if (fg == _foreground) return;
    _foreground = fg;
    if (fg) {
      _restart();
      final v = _visible;
      _wasVisible = v;
      if (v && widget.onResume != null) unawaited(_run(widget.onResume!));
    } else {
      _timer?.cancel();
      _timer = null;
      _wasVisible = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickers?.removeListener(_onVisibility);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
