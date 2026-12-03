import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/bus.dart';
import '../../router/routes_driver.dart';
import '../shell/tab_screen.dart';
import '../workspace/staff_ui.dart';
import 'driver_flow.dart';
import 'driver_providers.dart';
import 'driver_widgets.dart';

/// The driver's home: today's runs (one per route and direction) with their stops and rider counts, and Start trip.
class DriverHomeScreen extends ConsumerStatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  ConsumerState<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends ConsumerState<DriverHomeScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the lock screen or from Settings: reload the runs and re-check location.
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(driverTodayProvider.notifier).refresh());
      unawaited(ref.read(sharingControllerProvider.notifier).recheckLocation());
    }
  }

  Future<void> _refresh() => ref.read(driverTodayProvider.notifier).refresh();

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(driverTodayProvider);
    return Column(
      children: [
        PageHeader(title: 'Today', subtitle: fmtDayLong(appNow())),
        Expanded(
          child: AsyncBody<DriverToday>(
            value: today,
            onRetry: () => unawaited(_refresh()),
            isEmpty: (d) => d.trips.isEmpty && d.trackingEnabled,
            empty: const EmptyState(illo: Illo.emptyGeneric, title: 'No trips today', message: 'No route is assigned to you for today. If that is a mistake, ask the school office.'),
            loading: const _DriverSkeleton(),
            data: (d) {
              final routes = d.trips.map((t) => t.routeId).toSet().length;
              return RefreshScroll(
                onRefresh: _refresh,
                children: Staggered.wrap(once: 'driver-home', [
                  if (!d.trackingEnabled)
                    const Padding(
                      padding: EdgeInsets.only(bottom: Gaps.md),
                      child: InfoBanner(
                        tone: BannerTone.warning,
                        icon: Icons.location_off_outlined,
                        title: 'Live tracking is off',
                        message: 'The school has switched live bus tracking off. You cannot start trips until it is switched back on.',
                      ),
                    ),
                  if (d.trips.isNotEmpty) _RouteHero(trips: d.trips),
                  if (d.trips.isNotEmpty) const SectionHeader(title: 'Today\'s trips', padding: EdgeInsets.fromLTRB(0, Gaps.xl, 0, Gaps.sm)),
                  ResponsiveColumns(
                    children: [
                      for (final t in d.trips)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Gaps.md),
                          child: _TripCard(trip: t, trackingEnabled: d.trackingEnabled, showRoute: routes > 1),
                        ),
                    ],
                  ),
                ]),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The footprint of the trips screen while it loads: the route hero, a header, then trip cards.
class _DriverSkeleton extends StatelessWidget {
  const _DriverSkeleton();

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    physics: NeverScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
    child: ShimmerScope(
      child: Column(
        children: [
          SkeletonHero(height: 132),
          SizedBox(height: Gaps.xl),
          Align(
            alignment: Alignment.centerLeft,
            child: Shimmer(child: SkeletonBox(width: 120, height: 16)),
          ),
          SizedBox(height: Gaps.md),
          SkeletonCard(lines: 3, leading: SkeletonLeading.tile),
          SizedBox(height: Gaps.md),
          SkeletonCard(lines: 3, leading: SkeletonLeading.tile),
        ],
      ),
    ),
  );
}

/// The route of the day: its name, the bus, and whether a trip is on the road. It follows the running trip, else the next run
/// that can start, else the first run.
class _RouteHero extends StatelessWidget {
  const _RouteHero({required this.trips});
  final List<DriverTrip> trips;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final running = trips.where((x) => x.isRunning).firstOrNull;
    final hero = running ?? trips.where((x) => x.canStart).firstOrNull ?? trips.first;
    final fg = t.brand.onSolid;
    return HeroCard(
      eyebrow: running != null ? 'On the road' : 'Your route today',
      title: hero.routeName,
      subtitle: hero.vehicleLabel,
      trailing: const HeroGlyph(icon: Icons.directions_bus_rounded),
      playOnceKey: 'driver-home-hero',
      bottom: Wrap(
        spacing: Gaps.sm,
        runSpacing: Gaps.xs,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: fg.withValues(alpha: .18), borderRadius: BorderRadius.circular(Radii.pill)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (running != null) ...[PulseDot(color: fg, size: 8), const SizedBox(width: 8)] else ...[Icon(Icons.schedule_rounded, size: 14, color: fg), const SizedBox(width: 6)],
                Flexible(
                  child: Text(
                    running != null ? 'Trip in progress' : '${plural(trips.length, 'trip')} today',
                    style: context.text.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TripCard extends ConsumerStatefulWidget {
  const _TripCard({required this.trip, required this.trackingEnabled, this.showRoute = false});
  final DriverTrip trip;
  final bool trackingEnabled;

  /// Name the route on the card (only when the driver has runs on more than one route; the hero names it otherwise).
  final bool showRoute;

  @override
  ConsumerState<_TripCard> createState() => _TripCardState();
}

class _TripCardState extends ConsumerState<_TripCard> {
  bool _stops = false;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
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
    final t = context.tokens;
    final trip = widget.trip;
    final sharing = ref.watch(sharingControllerProvider);
    final sharingHere = sharing.sharing && sharing.tripId == trip.tripId;
    final otherRunning = sharing.sharing && !sharingHere;
    final (stateLabel, tone) = driverStateChip(trip.state);

    String? why;
    if (!trip.isRunning) {
      if (!widget.trackingEnabled) {
        why = 'Live tracking is switched off by the school.';
      } else if (otherRunning) {
        why = 'Finish the trip that is running first.';
      } else if (!trip.canStart) {
        why = switch (trip.state) {
          DriverTripState.completed => 'This run is finished for today.',
          DriverTripState.cancelled => 'The office cancelled this run.',
          _ => 'This run cannot be started right now. Ask the school office.',
        };
      }
    }

    final pickup = trip.direction == TripDirection.pickup;
    final reduce = reduceMotion(context);
    final facts = <(IconData, String)>[
      (Icons.groups_rounded, plural(trip.studentCount, 'student')),
      (Icons.place_rounded, trip.isRunning ? '${trip.stopsReached} of ${trip.stopCount} reached' : plural(trip.stopCount, 'stop')),
      if (trip.startedAt != null)
        (Icons.play_circle_outline_rounded, 'Started ${fmtTime(trip.startedAt!.toLocal())}')
      else if (trip.scheduledStart != null)
        (Icons.schedule_rounded, 'Starts ${formatClock(trip.scheduledStart)}'),
    ];
    return AppCard(
      tone: trip.isRunning ? CardTone.tinted : CardTone.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: pickup ? Icons.wb_sunny_rounded : Icons.wb_twilight_rounded, color: pickup ? t.chart[3] : t.chart[4], size: 48),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(header: true, child: Text(directionTitle(trip), style: context.text.titleLarge)),
                    if (widget.showRoute) Text(trip.routeName, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Flexible(child: StatusChip(stateLabel, tone: tone)),
            ],
          ),
          const SizedBox(height: Gaps.md),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.sm,
            children: [
              for (final (icon, text) in facts)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: trip.isRunning ? t.surface : t.subtle, borderRadius: BorderRadius.circular(Radii.pill)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: t.textSecondary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(text, style: context.text.labelMedium?.copyWith(color: t.text)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          PressScale(
            onTap: () => setState(() => _stops = !_stops),
            scale: .98,
            semanticLabel: _stops ? 'Hide stops' : 'Show ${plural(trip.stops.length, 'stop')}',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_stops ? 'Hide stops' : 'Show ${plural(trip.stops.length, 'stop')}', style: context.text.labelLarge?.copyWith(color: t.brand.ink)),
                  ),
                  AnimatedRotation(
                    turns: _stops ? .5 : 0,
                    duration: reduce ? Duration.zero : Motion.base,
                    curve: Motion.emphasized,
                    child: Icon(Icons.expand_more_rounded, color: t.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : Motion.base,
            curve: Motion.emphasized,
            alignment: Alignment.topCenter,
            child: _stops
                ? Column(
                    children: [for (final s in trip.stops) DriverStopRow(stop: s, total: trip.stops.length, isNext: false)],
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: Gaps.sm),
          if (trip.isRunning) ...[
            PrimaryButton(
              label: sharingHere ? 'Open running trip' : 'Continue trip',
              icon: sharingHere ? Icons.open_in_new_rounded : Icons.play_arrow_rounded,
              loading: _busy,
              onPressed: () => _run(() async {
                if (sharingHere && trip.tripId != null) {
                  unawaited(context.push(DriverRoutes.trip(trip.tripId!)));
                } else {
                  await startOrContinueTrip(context, ref, trip);
                }
              }),
            ),
            const SizedBox(height: Gaps.sm),
            SecondaryButton(label: 'End trip', icon: Icons.stop_circle_outlined, onPressed: _busy ? null : () => _run(() async => endTripWithConfirmation(context, ref, trip))),
          ] else ...[
            PrimaryButton(
              label: trip.state == DriverTripState.notStarted ? 'Start trip' : 'Start again',
              icon: Icons.play_arrow_rounded,
              loading: _busy,
              haptic: true,
              onPressed: why != null || !trip.canStart ? null : () => _run(() async => startOrContinueTrip(context, ref, trip)),
            ),
            if (why != null)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.sm),
                child: Text(why, style: context.text.bodySmall),
              ),
          ],
        ],
      ),
    );
  }
}
