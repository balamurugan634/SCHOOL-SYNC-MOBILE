import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connectivity.dart';
import '../../core/util/scheduler.dart';
import '../../data/repositories/bus_repository.dart';
import 'live_poller.dart';

/// Time and timers for the live screens; tests replace these to run the clock by hand.
final busClockProvider = Provider<Clock>((ref) => DateTime.now);
final busScheduleProvider = Provider<Schedule>((ref) => realSchedule);

/// The polling state for one child (`null` = a student's own bus). Auto-disposed with the screen, which stops the timers.
class LiveBusController extends Notifier<LiveSnapshot> {
  LiveBusController(this.studentId);
  final String? studentId;
  LivePoller? _poller;

  @override
  LiveSnapshot build() {
    final poller = LivePoller(
      fetch: (etag) => ref.read(busRepositoryProvider).live(studentId: studentId, etag: etag),
      onChange: (s) => state = s,
      schedule: ref.read(busScheduleProvider),
      now: ref.read(busClockProvider),
    );
    _poller = poller;
    ref.onDispose(poller.dispose);
    ref.listen<bool>(onlineProvider, (_, online) => poller.setOnline(online));
    final online = ref.read(onlineProvider);
    scheduleMicrotask(() {
      if (poller.disposed) return;
      poller.setOnline(online);
      poller.start();
    });
    return const LiveSnapshot();
  }

  /// The screen is in the foreground (10 s polling) or not (60 s).
  void setForeground(bool foreground) => _poller?.setForeground(foreground);

  /// Pull to refresh / Try again.
  Future<void> refresh() => _poller?.refreshNow() ?? Future<void>.value();
}

final liveBusProvider = NotifierProvider.autoDispose.family<LiveBusController, LiveSnapshot, String?>(LiveBusController.new);
