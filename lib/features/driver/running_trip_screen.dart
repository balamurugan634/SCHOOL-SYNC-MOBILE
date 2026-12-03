import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/bus.dart';
import 'driver_copy.dart';
import 'driver_flow.dart';
import 'driver_providers.dart';
import 'driver_widgets.dart';
import 'trip_uploader.dart';

/// The running trip: a big status, the next stop with one big button, every stop with Arrived / Left, and End trip
/// (with a confirmation). Location sharing runs while this trip is running, whether or not this screen is open.
class RunningTripScreen extends ConsumerStatefulWidget {
  const RunningTripScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<RunningTripScreen> createState() => _RunningTripScreenState();
}

class _RunningTripScreenState extends ConsumerState<RunningTripScreen> with WidgetsBindingObserver {
  Timer? _refresh;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The office can end or cancel a trip, or the GPS can notice a stop: reload the stop list now and then.
    _refresh = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(ref.read(driverTodayProvider.notifier).refresh()));
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(driverTodayProvider.notifier).refresh());
      unawaited(ref.read(sharingControllerProvider.notifier).recheckLocation());
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(driverTripProvider(widget.tripId));
    final sharing = ref.watch(sharingControllerProvider);
    final today = ref.watch(driverTodayProvider);
    // The GPS noticed an arrival (the server's `events`): say it, like the contract asks. The driver's own taps are not repeated.
    ref.listen<DriverTrip?>(driverTripProvider(widget.tripId), (prev, next) {
      if (prev == null || next == null) return;
      for (final s in next.stops) {
        final before = prev.stops.where((p) => p.id == s.id).firstOrNull;
        if (before != null && before.status != StopStatus.atStop && s.status == StopStatus.atStop && s.source == 'auto') {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text('Arrived at ${s.name}')));
        }
      }
    });
    return Scaffold(
      appBar: AppBar(title: Text(trip?.routeName ?? 'Trip')),
      body: trip == null
          ? (today.isLoading ? const _RunningSkeleton() : EmptyState(illo: Illo.emptyGeneric, title: 'Trip not found', message: 'It may have been replaced by a new start. Go back to your trips.', actionLabel: 'Back to trips', onAction: () => context.pop()))
          : _content(context, trip, sharing),
    );
  }

  Widget _content(BuildContext context, DriverTrip trip, SharingState sharing) {
    final t = context.tokens;
    final running = trip.isRunning;
    final next = trip.nextStop;
    final allDone = trip.stopCount > 0 && trip.nextStopSeq > trip.stopCount;
    final stoppedWhileRunning = running && sharing.status == SharingStatus.stopped && sharing.tripId == trip.tripId && sharing.stopReason != null;
    return RefreshScroll(
      onRefresh: () => ref.read(driverTodayProvider.notifier).refresh(),
      children: [
        if (running) const SharingBanner(),
        if (stoppedWhileRunning) ...[
          const SizedBox(height: Gaps.sm),
          InfoBanner(
            tone: BannerTone.warning,
            icon: Icons.location_off_outlined,
            title: 'Location sharing stopped',
            message: stopReasonText(sharing.stopReason!),
            action: sharing.stopReason == StopReason.userStopped || sharing.stopReason == StopReason.signedOut ? 'Continue sharing' : null,
            onAction: () => _guard(() async {
              await startOrContinueTrip(context, ref, trip);
            }),
          ),
        ],
        const SizedBox(height: Gaps.md),
        _StatusHeader(trip: trip, running: running, live: running && sharing.sharing && sharing.problem == null),
        const SizedBox(height: Gaps.md),
        if (running && next != null)
          _NextStopCard(
            trip: trip,
            next: next,
            busy: _busy,
            onArrive: () => _guard(() => markStop(context, ref, trip, next, arrive: true)),
            onLeft: () => _guard(() => markStop(context, ref, trip, next, arrive: false)),
          )
        else if (running && allDone)
          const InfoBanner(tone: BannerTone.success, icon: Icons.flag_rounded, title: 'Every stop reached', message: 'End the trip when everyone is off the bus.'),
        const GroupLabel('Stops'),
        RowGroup(
          children: [
            for (final s in trip.stops)
              DriverStopRow(
                stop: s,
                total: trip.stopCount,
                isNext: next?.id == s.id,
                busy: _busy,
                onArrive: running && s.id != next?.id && s.status != StopStatus.departed && s.status != StopStatus.atStop ? () => _guard(() => markStop(context, ref, trip, s, arrive: true)) : null,
                onDepart: running && s.id != next?.id && s.status == StopStatus.atStop ? () => _guard(() => markStop(context, ref, trip, s, arrive: false)) : null,
              ),
          ],
        ),
        const SizedBox(height: Gaps.xl),
        if (running)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: t.danger, side: BorderSide(color: t.danger.withValues(alpha: .5)), minimumSize: const Size.fromHeight(52)),
            onPressed: _busy
                ? null
                : () => _guard(() async {
                    final ended = await endTripWithConfirmation(context, ref, trip);
                    if (ended && context.mounted) context.pop();
                  }),
            icon: const Icon(Icons.stop_circle_outlined),
            label: const Text('End trip'),
          )
        else
          PrimaryButton(label: 'Back to trips', icon: Icons.arrow_back_rounded, onPressed: () => context.pop()),
      ],
    );
  }
}

/// Big, calm status at the top: what the trip is doing, when it started, how far it has got (a thin bar), and which run it is.
class _StatusHeader extends StatelessWidget {
  const _StatusHeader({required this.trip, required this.running, required this.live});
  final DriverTrip trip;
  final bool running;

  /// This phone is sending the bus position right now (a pulsing "Sharing location" line).
  final bool live;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = t.brand.onSolid;
    final frac = trip.stopCount == 0 ? 0.0 : (trip.stopsReached / trip.stopCount).clamp(0.0, 1.0);
    final title = running ? 'Trip running' : (trip.state == DriverTripState.cancelled ? 'Trip cancelled' : 'Trip ended');
    return HeroCard(
      tone: running ? HeroTone.brand : HeroTone.soft,
      eyebrow: directionTitle(trip),
      title: title,
      subtitle: [if (trip.startedAt != null) 'Started ${fmtTime(trip.startedAt!.toLocal())}', '${trip.stopsReached} of ${trip.stopCount} stops reached', plural(trip.studentCount, 'student')].join('  \u00b7  '),
      playOnceKey: 'driver-running-hero',
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: frac),
              duration: reduceMotion(context) ? Duration.zero : Motion.slow,
              curve: Motion.emphasized,
              builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 8, color: running ? fg : t.brand.solid, backgroundColor: (running ? fg : t.brand.solid).withValues(alpha: .22)),
            ),
          ),
          if (live) ...[
            const SizedBox(height: Gaps.sm),
            Row(
              children: [
                PulseDot(color: fg, size: 8),
                const SizedBox(width: 8),
                Flexible(child: Text('Sharing location', style: context.text.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The stop to go to (or the one the bus is at) with the one big button that moves the trip along. When the stop changes the card
/// cross-fades instead of jumping.
class _NextStopCard extends StatelessWidget {
  const _NextStopCard({required this.trip, required this.next, required this.busy, required this.onArrive, required this.onLeft});
  final DriverTrip trip;
  final DriverStop next;
  final bool busy;
  final VoidCallback onArrive;
  final VoidCallback onLeft;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final atStop = next.status == StopStatus.atStop;
    final reduce = reduceMotion(context);
    return AppCard(
      tone: CardTone.raised,
      child: AnimatedSwitcher(
        duration: reduce ? Motion.reduced : Motion.base,
        switchInCurve: Motion.emphasized,
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topCenter, children: [...prev, ?cur]),
        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
        child: Column(
          key: ValueKey('${next.id}-${next.status.name}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconTile(icon: atStop ? Icons.directions_bus_rounded : Icons.navigation_rounded, color: atStop ? t.success : null, size: 40, iconSize: 22),
                const SizedBox(width: Gaps.md),
                Expanded(child: Text(atStop ? 'At the stop' : 'Next stop', style: context.text.labelLarge?.copyWith(color: t.textSecondary, fontWeight: FontWeight.w600))),
              ],
            ),
            const SizedBox(height: Gaps.md),
            Text(next.name, style: context.text.headlineSmall),
            const SizedBox(height: 2),
            Text(
              ['Stop ${next.seq} of ${trip.stopCount}', if (next.scheduledTime != null) 'due ${formatClock(next.scheduledTime)}', plural(next.studentCount, 'student')].join('  \u00b7  '),
              style: context.text.bodyMedium?.copyWith(color: t.textSecondary),
            ),
            const SizedBox(height: Gaps.lg),
            if (atStop)
              PrimaryButton(label: 'Left ${next.name}', icon: Icons.logout_rounded, loading: busy, haptic: true, onPressed: onLeft)
            else
              PrimaryButton(label: 'Arrived at ${next.name}', icon: Icons.login_rounded, loading: busy, haptic: true, onPressed: onArrive),
          ],
        ),
      ),
    );
  }
}

class _RunningSkeleton extends StatelessWidget {
  const _RunningSkeleton();

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    physics: NeverScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, 0),
    child: ShimmerScope(
      child: Column(
        children: [
          SkeletonHero(height: 156),
          SizedBox(height: Gaps.md),
          SkeletonCard(lines: 2, leading: SkeletonLeading.tile),
          SizedBox(height: Gaps.md),
          SkeletonTile(),
          SizedBox(height: Gaps.sm),
          SkeletonTile(),
        ],
      ),
    ),
  );
}
