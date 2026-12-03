import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/bus.dart';
import 'driver_copy.dart';
import 'driver_providers.dart';
import 'location_gateway.dart';
import 'trip_uploader.dart';

/// "Location sharing is ON": shown on every driver screen for as long as this phone is collecting the bus position, and says
/// plainly when it is not working (offline, GPS off, permission removed, poor accuracy).
class SharingBanner extends ConsumerWidget {
  const SharingBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sharingControllerProvider);
    if (!s.sharing) return const SizedBox.shrink();
    final gateway = ref.read(locationGatewayProvider);
    final problem = s.problem;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (problem != null)
          InfoBanner(
            tone: BannerTone.danger,
            icon: Icons.location_off_rounded,
            title: locationProblemText(problem).title,
            message: locationProblemText(problem).message,
            action: problem == LocationProblem.unavailable ? null : 'Open settings',
            onAction: () => problem == LocationProblem.gpsOff ? gateway.openLocationSettings() : gateway.openAppSettings(),
          )
        else if (s.status == SharingStatus.offline)
          InfoBanner(tone: BannerTone.warning, icon: Icons.cloud_off_rounded, title: 'Location sharing is ON', message: 'No connection. ${plural(s.queued, 'position')} saved on this phone and sent when you are back online.')
        else
          const _SharingOn(),
        if (s.lowAccuracy && problem == null) ...[
          const SizedBox(height: Gaps.sm),
          InfoBanner(
            tone: BannerTone.warning,
            icon: Icons.gps_not_fixed_rounded,
            title: 'GPS accuracy is poor',
            message: 'The bus position is not being sent. Move to open sky, or allow Precise location for SchoolSync.',
            action: 'Open settings',
            onAction: gateway.openAppSettings,
          ),
        ],
      ],
    );
  }
}

/// The calm "all is well" state of the banner: a live dot beside the plain words (the words never change, the dot only pulses).
class _SharingOn extends StatelessWidget {
  const _SharingOn();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(Gaps.md + 2, Gaps.md, Gaps.md + 2, Gaps.md),
        decoration: BoxDecoration(color: t.successTint, borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: t.success.withValues(alpha: .22))),
        child: Row(
          children: [
            PulseDot(color: t.successBright, size: 10),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Location sharing is ON', style: context.text.titleSmall?.copyWith(color: t.success, fontWeight: FontWeight.w700)),
                  Text('Parents on this route can see the bus until the trip ends.', style: context.text.bodySmall?.copyWith(color: t.success)),
                ],
              ),
            ),
            const SizedBox(width: Gaps.sm),
            Icon(Icons.my_location_rounded, size: 22, color: t.success),
          ],
        ),
      ),
    );
  }
}

/// Explains what is shared, when and with whom, before the system permission dialog. Returns true for "Continue".
Future<bool> showLocationPrimer(BuildContext context) async {
  final go = await showAppSheet<bool>(context, builder: (_) => const _PrimerSheet());
  return go ?? false;
}

class _PrimerSheet extends StatelessWidget {
  const _PrimerSheet();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: Icons.my_location_rounded, color: t.chart[0], size: 56),
          const SizedBox(height: Gaps.md),
          Semantics(header: true, child: Text('Share the bus location', style: context.text.headlineSmall)),
          const SizedBox(height: Gaps.sm),
          Text('To show parents where the bus is, SchoolSync needs your phone\'s location while a trip is running.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
          const SizedBox(height: Gaps.lg),
          _PrimerPoint(Icons.my_location_rounded, t.chart[0], 'What is shared', 'The bus position from this phone\'s GPS, with its speed and direction. Nothing else from your phone.'),
          _PrimerPoint(Icons.timer_outlined, t.chart[3], 'Only during a trip', 'Sharing starts when you start a trip and stops when you end it, when the office ends it, or when you sign out. A "Sharing bus location" notification stays on screen the whole time.'),
          _PrimerPoint(Icons.family_restroom_outlined, t.chart[2], 'Who can see it', 'Only parents and students of children on this route, and school office staff who manage transport.'),
          const SizedBox(height: Gaps.sm),
          PrimaryButton(label: 'Continue', icon: Icons.check_rounded, haptic: true, onPressed: () => Navigator.of(context).pop(true)),
          const SizedBox(height: Gaps.sm),
          SizedBox(width: double.infinity, child: GhostButton(label: 'Not now', onPressed: () => Navigator.of(context).pop(false))),
        ],
      ),
    );
  }
}

class _PrimerPoint extends StatelessWidget {
  const _PrimerPoint(this.icon, this.color, this.title, this.text);
  final IconData icon;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gaps.sm),
    child: AppCard(
      tone: CardTone.subtle,
      padding: const EdgeInsets.all(Gaps.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: color, size: 40, iconSize: 22),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(text, style: context.text.bodyMedium?.copyWith(color: context.tokens.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

enum LocationBlock { denied, blocked, gpsOff }

/// What to do when the trip cannot start because location is not available.
Future<void> showLocationRecovery(BuildContext context, LocationBlock kind, LocationGateway gateway) {
  final (title, message, action) = switch (kind) {
    LocationBlock.denied => ('Location permission is needed', 'SchoolSync cannot show the bus to parents without location. Tap Start trip again and choose "While using the app".', null),
    LocationBlock.blocked => ('Location is blocked', 'Location is switched off for SchoolSync on this phone. Open Settings, then Permissions, then Location, and choose "Allow only while using the app". Then come back and start the trip.', 'Open settings'),
    LocationBlock.gpsOff => ('Switch location on', 'The phone\'s location (GPS) is off. Turn it on, then come back and start the trip.', 'Open location settings'),
  };
  return showAppSheet<void>(
    context,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: Icons.location_off_outlined, color: ctx.tokens.danger, size: 56),
          const SizedBox(height: Gaps.md),
          Semantics(header: true, child: Text(title, style: ctx.text.headlineSmall)),
          const SizedBox(height: Gaps.sm),
          Text(message, style: ctx.text.bodyMedium?.copyWith(color: ctx.tokens.textSecondary)),
          const SizedBox(height: Gaps.xl),
          if (action != null)
            PrimaryButton(
              label: action,
              icon: Icons.settings_outlined,
              onPressed: () async {
                Navigator.of(ctx).pop();
                await (kind == LocationBlock.gpsOff ? gateway.openLocationSettings() : gateway.openAppSettings());
              },
            ),
          SizedBox(width: double.infinity, child: GhostButton(label: action == null ? 'OK' : 'Not now', onPressed: () => Navigator.of(ctx).pop())),
        ],
      ),
    ),
  );
}

/// The calm confirmation before a trip ends: what happens, then "Keep going" (the safe choice, first) or "End trip".
/// Returns true only for "End trip".
Future<bool> showEndTripSheet(BuildContext context, {required String routeName, required String directionLabel}) async {
  final yes = await showAppSheet<bool>(
    context,
    builder: (ctx) {
      final t = ctx.tokens;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon: Icons.stop_circle_rounded, color: t.danger, size: 56),
            const SizedBox(height: Gaps.md),
            Semantics(header: true, child: Text('End this trip?', style: ctx.text.headlineSmall)),
            const SizedBox(height: Gaps.sm),
            Text('$routeName ($directionLabel) will be marked as finished and location sharing stops. Parents will no longer see the bus.', style: ctx.text.bodyMedium?.copyWith(color: t.textSecondary)),
            const SizedBox(height: Gaps.xl),
            SecondaryButton(label: 'Keep going', icon: Icons.directions_bus_rounded, onPressed: () => Navigator.of(ctx).pop(false)),
            const SizedBox(height: Gaps.sm),
            PressFeedback(
              child: FilledButton.icon(
                autofocus: false,
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(backgroundColor: t.danger, foregroundColor: t.dark ? t.bg : Colors.white, minimumSize: const Size.fromHeight(52)),
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('End trip'),
              ),
            ),
          ],
        ),
      );
    },
  );
  return yes ?? false;
}

/// "Pick-up" / "Drop-off" chip text for a run.
String directionTitle(DriverTrip t) => t.direction == TripDirection.pickup ? 'Pick-up' : 'Drop-off';

(String, StatusTone) driverStateChip(DriverTripState s) => switch (s) {
  DriverTripState.notStarted => ('Not started', StatusTone.neutral),
  DriverTripState.running => ('Running', StatusTone.success),
  DriverTripState.completed => ('Completed', StatusTone.info),
  DriverTripState.cancelled => ('Cancelled', StatusTone.warning),
};

/// One stop of a run with its status and, while the trip runs, an Arrived / Left button (48 dp) as the fallback for GPS.
/// A round marker on the left (number, check, bus) changes with a short fade as the stop moves from upcoming to at the stop to left.
class DriverStopRow extends StatelessWidget {
  const DriverStopRow({super.key, required this.stop, required this.total, required this.isNext, this.onArrive, this.onDepart, this.busy = false});
  final DriverStop stop;
  final int total;
  final bool isNext;
  final VoidCallback? onArrive;
  final VoidCallback? onDepart;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (icon, color, status) = switch (stop.status) {
      StopStatus.departed => (Icons.check_rounded, t.success, 'Left'),
      StopStatus.atStop => (Icons.directions_bus_rounded, t.brand.solid, 'At the stop'),
      StopStatus.skipped => (Icons.remove_rounded, t.textTertiary, 'Skipped'),
      StopStatus.next => (Icons.navigation_rounded, t.brand.solid, 'Next'),
      StopStatus.upcoming => (null, t.textTertiary, 'Upcoming'),
    };
    final time = stop.status == StopStatus.departed || stop.status == StopStatus.atStop
        ? (stop.arrivedAt == null ? '' : fmtTime(stop.arrivedAt!.toLocal()))
        : (stop.scheduledTime == null ? '' : 'due ${formatClock(stop.scheduledTime)}');
    final detail = [status, if (time.isNotEmpty) time, plural(stop.studentCount, 'student')].join('  ·  ');
    final done = stop.status == StopStatus.departed;
    final active = stop.status == StopStatus.atStop || isNext || stop.status == StopStatus.next;
    final reduce = reduceMotion(context);
    final d = reduce ? Duration.zero : Motion.base;
    final Widget? button = onDepart != null
        ? OutlinedButton.icon(key: const ValueKey('left'), onPressed: busy ? null : onDepart, icon: const Icon(Icons.logout_rounded, size: 18), label: Text('Left ${stop.name}', maxLines: 1, overflow: TextOverflow.ellipsis))
        : onArrive != null
        ? (isNext
              ? FilledButton.icon(key: const ValueKey('arrive-next'), onPressed: busy ? null : onArrive, icon: const Icon(Icons.login_rounded, size: 18), label: Text('Arrived at ${stop.name}', maxLines: 1, overflow: TextOverflow.ellipsis))
              : OutlinedButton.icon(key: const ValueKey('arrive'), onPressed: busy ? null : onArrive, icon: const Icon(Icons.login_rounded, size: 18), label: const Text('Arrived', maxLines: 1, overflow: TextOverflow.ellipsis)))
        : null;
    return Semantics(
      container: true,
      label: 'Stop ${stop.seq} of $total, ${stop.name}. $detail',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: AnimatedContainer(
                duration: d,
                curve: Motion.standard,
                width: 32,
                height: 32,
                decoration: BoxDecoration(shape: BoxShape.circle, color: done ? t.success : (active ? t.brand.solid : t.subtle), border: Border.all(color: done ? t.success : (active ? t.brand.solid : t.borderStrong), width: 1.5)),
                child: AnimatedSwitcher(
                  duration: d,
                  transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween<double>(begin: .6, end: 1).animate(a), child: c)),
                  child: icon != null
                      ? Icon(icon, key: ValueKey(stop.status), size: 18, color: (done || active) ? (t.dark && done ? t.bg : (done ? Colors.white : t.brand.onSolid)) : color)
                      : Center(key: ValueKey(stop.status), child: Text('${stop.seq}', style: context.text.labelMedium?.copyWith(color: t.textSecondary, fontWeight: FontWeight.w600, height: 1))),
                ),
              ),
            ),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(child: Text('${stop.seq}. ${stop.name}', style: context.text.bodyMedium?.copyWith(fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: done ? t.textSecondary : t.text))),
                  ExcludeSemantics(child: AnimatedSwitcher(duration: d, child: Text(detail, key: ValueKey(detail), style: context.text.bodySmall))),
                  AnimatedSize(
                    duration: d,
                    curve: Motion.emphasized,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: d,
                      layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
                      child: button == null ? const SizedBox(key: ValueKey('none'), width: double.infinity) : Padding(key: ValueKey('b-${button.key}'), padding: const EdgeInsets.only(top: Gaps.sm), child: SizedBox(width: double.infinity, child: button)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
