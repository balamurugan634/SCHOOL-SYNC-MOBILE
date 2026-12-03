import '../../core/util/format.dart';
import '../../data/models/bus.dart';

/// A position older than this (server clock) is "stale": the screen warns instead of pretending the bus is there.
const busStaleAfterSeconds = 60;

/// What the parent / student screen shows, derived from one `GET /transport/live` payload.
enum BusScreenKind { live, noPositionYet, signalLost, waiting, completed, cancelled, trackingOff, noBus, unknown }

/// Compact "12 s ago" / "2 min ago" / "1 h ago" text.
String agoText(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  if (s < 3) return 'just now';
  if (s < 60) return '$s s ago';
  if (s < 3600) return '${s ~/ 60} min ago';
  return '${s ~/ 3600} h ago';
}

String distanceText(int metres) => metres >= 1000 ? '${(metres / 1000).toStringAsFixed(1)} km' : '$metres m';

/// `About 8 min (estimate)`. The arrival time is always labelled an estimate (contract section 7).
String etaHeadline(BusEta eta) {
  final m = eta.minutes;
  if (m <= 0) return 'Less than a minute (estimate)';
  if (m < 60) return 'About $m min (estimate)';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? 'About $h h (estimate)' : 'About $h h $r min (estimate)';
}

/// Why there is no ETA while a trip runs (`etaUnavailable` of the payload).
String etaUnavailableText(String? reason) => switch (reason) {
  'no_position_yet' => 'Waiting for the bus\'s first location.',
  'signal_lost' => 'The bus signal was lost, so there is no estimate right now.',
  'passed' => 'The bus has already been to your stop.',
  'stop_has_no_location' => 'Your stop has no map location, so there is no estimate.',
  'no_stop' => 'Your stop is not set yet. Ask the school office.',
  _ => 'No arrival estimate is available right now.',
};

class TimelineEntry {
  const TimelineEntry({required this.stop, required this.statusLabel, required this.timeLabel, required this.isMine});
  final LiveStop stop;

  /// "Passed", "Bus is here", "Next stop", "Upcoming", "Skipped": the status is always words as well as an icon.
  final String statusLabel;

  /// Actual time for stops already reached, scheduled time otherwise.
  final String timeLabel;
  final bool isMine;
}

/// Pure view-model. [phoneNow] is the phone clock, [serverOffset] is `serverTime - phoneClock` taken at the last response,
/// so "12 s ago" does not depend on the phone's clock being right (contract section 5).
class BusLiveView {
  const BusLiveView(this.live, {required this.phoneNow, this.serverOffset = Duration.zero});
  final BusLive live;
  final DateTime phoneNow;
  final Duration serverOffset;

  DateTime get serverNow => phoneNow.add(serverOffset);

  int? get positionAgeSeconds {
    final p = live.position;
    if (p == null) return null;
    final age = serverNow.difference(p.recordedAt).inSeconds;
    return age < 0 ? 0 : age;
  }

  bool get running => live.state == BusLiveState.running;
  bool get hasPosition => running && live.position != null;
  bool get stale => hasPosition && ((live.position!.stale) || (positionAgeSeconds ?? 0) > busStaleAfterSeconds);

  BusScreenKind get kind => switch (live.state) {
    BusLiveState.running => live.position == null ? BusScreenKind.noPositionYet : (stale ? BusScreenKind.signalLost : BusScreenKind.live),
    BusLiveState.notStarted => BusScreenKind.waiting,
    BusLiveState.completed => BusScreenKind.completed,
    BusLiveState.cancelled => BusScreenKind.cancelled,
    BusLiveState.trackingOff => BusScreenKind.trackingOff,
    BusLiveState.noBus => BusScreenKind.noBus,
    BusLiveState.unknown => BusScreenKind.unknown,
  };

  String get headline => switch (kind) {
    BusScreenKind.live => 'On its way',
    BusScreenKind.noPositionYet => 'Trip started',
    BusScreenKind.signalLost => 'Signal lost',
    BusScreenKind.waiting => 'No trip running',
    BusScreenKind.completed => 'Trip finished',
    BusScreenKind.cancelled => 'Trip cancelled',
    BusScreenKind.trackingOff => 'Live tracking is off',
    BusScreenKind.noBus => 'No school bus',
    BusScreenKind.unknown => 'School bus',
  };

  /// "Updated 12 s ago" (only while a position exists).
  String? get updatedText {
    final age = positionAgeSeconds;
    return age == null || !running ? null : 'Updated ${agoText(age)}';
  }

  /// "Signal lost. Last seen 2 min ago."
  String? get staleText {
    final age = positionAgeSeconds;
    return stale && age != null ? 'Signal lost. Last seen ${agoText(age)}.' : null;
  }

  /// "About 8 min (estimate)" while the bus is live, else null.
  String? get etaText => kind == BusScreenKind.live && !live.passed && live.eta != null ? etaHeadline(live.eta!) : null;

  /// "Around 7:05 am  ·  1.6 km away".
  String? get etaDetail {
    final e = live.eta;
    if (etaText == null || e == null) return null;
    final parts = <String>[if (e.arrivalAt != null) 'Around ${fmtTime(e.arrivalAt!.toLocal())}', if (e.distanceM > 0) '${distanceText(e.distanceM)} away'];
    return parts.isEmpty ? null : parts.join('  ·  ');
  }

  /// A sentence to show instead of the ETA while a trip runs but there is no estimate.
  String? get etaUnavailable {
    if (!running) return null;
    if (live.passed) return etaUnavailableText('passed');
    if (kind == BusScreenKind.signalLost) return etaUnavailableText('signal_lost');
    if (live.eta != null) return null;
    return etaUnavailableText(live.etaUnavailable);
  }

  /// "Next stop: Lakshmi Mills Junction  ·  1 stop before yours".
  String? get nextStopText {
    final next = live.nextStop;
    if (!running || next == null) return null;
    final away = live.stopsAway;
    final tail = live.passed || away == null
        ? ''
        : away == 0
        ? '  ·  that is your stop'
        : '  ·  ${plural(away, 'stop')} before yours';
    return 'Next stop: ${next.name}$tail';
  }

  /// "Next run: Pick-up at 6:45 am" when nothing is running yet.
  String? get nextRunText {
    final d = live.upcomingDirection;
    if (live.state != BusLiveState.notStarted || d == null) return null;
    final at = formatClock(live.upcomingStart);
    return at.isEmpty ? 'Next run: ${d.label}' : 'Next run: ${d.label} at $at';
  }

  /// "Your stop: Gandhipuram Bus Stand  ·  scheduled 7:15 am".
  String? get myStopText {
    final s = live.myStop;
    if (s == null) return null;
    final at = formatClock(s.scheduledTime);
    return at.isEmpty ? s.name : '${s.name}  ·  scheduled $at';
  }

  List<TimelineEntry> get timeline => [
    for (final s in live.stops)
      TimelineEntry(
        stop: s,
        isMine: s.isMine || (live.myStop != null && live.myStop!.id.isNotEmpty && live.myStop!.id == s.id),
        statusLabel: switch (s.status) {
          StopStatus.departed => 'Passed',
          StopStatus.atStop => 'Bus is here',
          StopStatus.skipped => 'Skipped',
          StopStatus.next => 'Next stop',
          StopStatus.upcoming => 'Upcoming',
        },
        timeLabel: _timeFor(s),
      ),
  ];

  static String _timeFor(LiveStop s) {
    if ((s.status == StopStatus.departed || s.status == StopStatus.atStop) && s.arrivedAt != null) return fmtTime(s.arrivedAt!.toLocal());
    return formatClock(s.scheduledTime);
  }
}
