import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/util/format.dart';
import '../../core/util/scheduler.dart';
import '../../data/models/bus.dart';
import '../auth/session.dart';
import '../home/child_selector.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import 'live_map.dart';
import 'live_poller.dart';
import 'live_providers.dart';
import 'live_view_model.dart';
import 'route_details.dart';

/// "School bus" for students and parents. Polls `GET /transport/live` every 10 s while it is on screen and the app is open
/// (60 s otherwise, paused offline), and shows the map, the arrival estimate for the child's stop, the stop timeline and
/// every state in the contract: no trip running, tracking switched off, no bus, offline, error.
class LiveBusScreen extends ConsumerStatefulWidget {
  const LiveBusScreen({super.key, this.studentId});

  /// From a notification: the child the alert is about. Parents are switched to that child.
  final String? studentId;

  @override
  ConsumerState<LiveBusScreen> createState() => _LiveBusScreenState();
}

class _LiveBusScreenState extends ConsumerState<LiveBusScreen> with WidgetsBindingObserver {
  bool _ready = true;
  String? _childId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final want = widget.studentId;
    if (want != null && ref.read(isParentProvider) && ref.read(selectedChildIdProvider) != want) {
      _ready = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final linked = ref.read(sessionProvider).me?.profile.children.any((c) => c.studentId == want) ?? false;
        if (linked) unawaited(ref.read(selectedChildIdProvider.notifier).select(want));
        setState(() => _ready = true);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Foreground = 10 s polling with an immediate refresh on return; anything else = 60 s.
    ref.read(liveBusProvider(_childId).notifier).setForeground(state == AppLifecycleState.resumed);
  }

  @override
  Widget build(BuildContext context) {
    final parent = ref.watch(isParentProvider);
    final childId = ref.watch(learnerQueryIdProvider);
    _childId = childId;
    if (!_ready) return const ScreenFrame(title: 'School bus', body: _BusSkeleton());
    if (parent && childId == null) {
      return const ScreenFrame(title: 'School bus', body: EmptyState(illo: Illo.emptyGeneric, title: 'No child linked yet', message: 'When the school links your child to your account, their bus shows up here.'));
    }
    final snap = ref.watch(liveBusProvider(childId));
    final controller = ref.read(liveBusProvider(childId).notifier);
    return ScreenFrame(title: 'School bus', body: _Body(snap: snap, onRefresh: controller.refresh));
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.snap, required this.onRefresh});
  final LiveSnapshot snap;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (key, child) = _resolve(context, ref, ref.watch(isParentProvider));
    return FadeSwitcher(stateKey: key, child: child);
  }

  (String, Widget) _resolve(BuildContext context, WidgetRef ref, bool parent) {
    final live = snap.live;
    if (live == null) return _noData(snap, onRefresh, parent);
    final clock = ref.watch(busClockProvider);
    final offline = snap.paused || (snap.error != null && AppException.from(snap.error!).isNetwork);

    if (live.state == BusLiveState.noBus) {
      return ('state', EmptyState(illo: Illo.emptyGeneric, title: 'Not on a school bus', message: parent ? 'If your child should be on a route, ask the school office.' : 'If you should be on a route, ask the school office.'));
    }

    final sections = <Widget>[
      _Ticking(
        clock: clock,
        builder: (context, now) => _RouteChip(view: BusLiveView(live, phoneNow: now, serverOffset: snap.serverOffset), offline: offline),
      ),
      _MapSection(live: live, snap: snap, clock: clock),
      _Ticking(
        clock: clock,
        builder: (context, now) => _NextStopSheet(view: BusLiveView(live, phoneNow: now, serverOffset: snap.serverOffset)),
      ),
      _Timeline(view: BusLiveView(live, phoneNow: clock(), serverOffset: snap.serverOffset)),
      _Facts(live: live),
      BusRouteDetails(studentId: live.studentId, studentName: live.studentName),
    ];
    return (
      'content',
      RefreshScroll(
        onRefresh: onRefresh,
        children: [
          if (offline)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: _OfflineNote(snap: snap, clock: clock),
            )
          else if (snap.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: InfoBanner(tone: BannerTone.warning, icon: Icons.sync_problem_rounded, message: 'Could not refresh. Showing what was loaded last.', action: 'Try again', onAction: onRefresh),
            ),
          ...Staggered.wrap(sections, once: 'live-bus', maxAnimated: 4),
        ],
      ),
    );
  }

  static (String, Widget) _noData(LiveSnapshot snap, Future<void> Function() onRefresh, bool parent) {
    final err = snap.error == null ? null : AppException.from(snap.error!);
    if (err != null) {
      if (err.kind == ErrorKind.notFound) {
        return ('state', EmptyState(illo: Illo.emptyGeneric, title: 'No bus information', message: parent ? 'We could not find a school bus for this child. Ask the school office.' : 'We could not find a school bus for you. Ask the school office.'));
      }
      if (err.code == 'FEATURE_DISABLED') {
        return ('state', const EmptyState(icon: Icons.toggle_off_outlined, title: 'School bus is not turned on', message: 'Your school has not enabled this yet.'));
      }
      if (err.code == 'STUDENT_REQUIRED') {
        return ('state', const EmptyState(illo: Illo.emptyGeneric, title: 'Choose a child', message: 'Pick a child at the top to see their bus.'));
      }
      return ('state', ErrorState(error: err, onRetry: onRefresh));
    }
    if (snap.paused) {
      return ('state', ErrorState(error: const AppException(kind: ErrorKind.network, code: 'NETWORK', message: 'Cannot reach the server.'), onRetry: onRefresh));
    }
    return ('loading', const _BusSkeleton());
  }
}

/// The loading shape of the live screen: the route card, the map, the next-stop card and a few stops.
class _BusSkeleton extends StatelessWidget {
  const _BusSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(
          children: [
            SkeletonCard(lines: 1, leading: SkeletonLeading.tile),
            SizedBox(height: Gaps.md),
            Shimmer(child: SkeletonBox(height: busMapHeight, radius: Radii.lg)),
            SizedBox(height: Gaps.md),
            SkeletonCard(lines: 3),
            SizedBox(height: Gaps.md),
            SkeletonTile(),
            SizedBox(height: Gaps.sm),
            SkeletonTile(),
          ],
        ),
      ),
    ),
  );
}

/// Rebuilds [builder] every second with the phone clock, so "updated 12 s ago" keeps counting between polls.
class _Ticking extends StatefulWidget {
  const _Ticking({required this.clock, required this.builder});
  final Clock clock;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.clock());
}

class _OfflineNote extends StatelessWidget {
  const _OfflineNote({required this.snap, required this.clock});
  final LiveSnapshot snap;
  final Clock clock;

  @override
  Widget build(BuildContext context) {
    final at = snap.fetchedAt;
    final since = at == null ? '' : ' Last updated ${agoText(clock().difference(at).inSeconds)}.';
    return InfoBanner(tone: BannerTone.warning, icon: Icons.cloud_off_rounded, message: 'You are offline, so the bus position is paused.$since');
  }
}

Color _toneInk(SchoolSyncTheme t, StatusTone tone) => switch (tone) {
  StatusTone.success => t.success,
  StatusTone.warning => t.warning,
  StatusTone.danger => t.danger,
  StatusTone.brand || StatusTone.info => t.brand.ink,
  StatusTone.accent => t.accentInk,
  StatusTone.neutral => t.textSecondary,
};

/// The route chip at the top: bus tile, route name, and the live status with a pulsing dot while the bus is on its way.
class _RouteChip extends StatelessWidget {
  const _RouteChip({required this.view, required this.offline});
  final BusLiveView view;
  final bool offline;

  (StatusTone, IconData) get _chip => switch (view.kind) {
    BusScreenKind.live => (StatusTone.success, Icons.sensors_rounded),
    BusScreenKind.noPositionYet => (StatusTone.info, Icons.hourglass_top_rounded),
    BusScreenKind.signalLost => (StatusTone.warning, Icons.signal_wifi_off_rounded),
    BusScreenKind.waiting => (StatusTone.neutral, Icons.schedule_rounded),
    BusScreenKind.completed => (StatusTone.success, Icons.check_circle_outline_rounded),
    BusScreenKind.cancelled => (StatusTone.warning, Icons.cancel_outlined),
    BusScreenKind.trackingOff => (StatusTone.warning, Icons.location_off_outlined),
    BusScreenKind.noBus || BusScreenKind.unknown => (StatusTone.neutral, Icons.directions_bus_outlined),
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final live = view.live;
    final (tone, icon) = _chip;
    final ink = _toneInk(t, tone);
    final onRoute = view.kind == BusScreenKind.live && !offline;
    final updated = view.updatedText;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.md),
      child: AppCard(
        semanticLabel: 'Bus status. ${view.headline}${updated == null ? '' : '. $updated'}',
        child: Row(
          children: [
            IconTile(icon: Icons.directions_bus_rounded, color: t.brand.bright, size: 48, iconSize: 26),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(live.routeName ?? 'School bus', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: Gaps.sm,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onRoute) ...[PulseDot(color: t.successBright, size: 9), const SizedBox(width: 8)] else ...[Icon(icon, size: 16, color: ink), const SizedBox(width: 6)],
                          Flexible(child: Text(view.headline, style: context.text.labelLarge?.copyWith(color: ink, fontWeight: FontWeight.w600))),
                        ],
                      ),
                      if (updated != null) Text(offline ? '$updated (paused)' : updated, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
                    ],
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

/// The card under the map: next stop, the ETA pill, a stats row, and every "no estimate" sentence the contract has.
class _NextStopSheet extends StatelessWidget {
  const _NextStopSheet({required this.view});
  final BusLiveView view;

  static String _pill(double v) {
    final m = v.round();
    if (m <= 0) return '<1 min';
    if (m < 60) return '$m min';
    final h = m ~/ 60, r = m % 60;
    return r == 0 ? '$h h' : '$h h $r min';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final live = view.live;
    final etaText = view.etaText;
    final unavailable = view.etaUnavailable;
    final eta = live.eta;
    final next = live.nextStop;
    final remaining = view.timeline.where((e) => e.stop.status == StopStatus.upcoming || e.stop.status == StopStatus.next || e.stop.status == StopStatus.atStop).length;
    final nextText = view.nextStopText;
    final stats = <(IconData, String, String)>[
      if (etaText != null && eta != null && eta.distanceM > 0) (Icons.near_me_outlined, distanceText(eta.distanceM), 'Away'),
      if (view.running && remaining > 0) (Icons.pin_drop_outlined, '$remaining', remaining == 1 ? 'Stop left' : 'Stops left'),
      if (etaText != null && eta?.arrivalAt != null) (Icons.schedule_rounded, fmtTime(eta!.arrivalAt!.toLocal()), 'Arrives'),
    ];
    final plainExtras = [view.nextRunText].whereType<String>();
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.md),
      child: AppCard(
        tone: CardTone.raised,
        semanticLabel: 'Arrival. ${etaText ?? live.message}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: t.borderStrong, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Gaps.md),
            if (etaText != null) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: nextText == null
                        ? Text('Arrival estimate', style: context.text.titleMedium)
                        : Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: 'Next stop: ', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
                                TextSpan(text: next!.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                                TextSpan(text: nextText.substring('Next stop: ${next.name}'.length), style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
                              ],
                            ),
                          ),
                  ),
                  if (eta != null) ...[const SizedBox(width: Gaps.md), _EtaPill(minutes: eta.minutes, format: _pill)],
                ],
              ),
              const SizedBox(height: Gaps.sm),
              Text(etaText, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
            ] else ...[
              if (live.message.isNotEmpty) Text(live.message, style: context.text.titleMedium),
              if (unavailable != null && unavailable != live.message) Padding(padding: EdgeInsets.only(top: live.message.isNotEmpty ? 2 : 0), child: Text(unavailable, style: context.text.bodyMedium?.copyWith(color: t.textSecondary))),
              if (nextText != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text(nextText, style: context.text.bodyMedium)),
            ],
            if (view.staleText != null) ...[
              const SizedBox(height: Gaps.md),
              InfoBanner(tone: BannerTone.warning, icon: Icons.signal_wifi_off_rounded, message: '${view.staleText!} The map shows where the bus was.'),
            ],
            for (final line in plainExtras) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text(line, style: context.text.bodyMedium)),
            if (stats.isNotEmpty) ...[
              const SizedBox(height: Gaps.md),
              Divider(height: 1, color: t.border),
              const SizedBox(height: Gaps.md),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final s in stats) Expanded(child: _Stat(icon: s.$1, value: s.$2, label: s.$3))]),
            ],
            if (view.myStopText != null) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: Text('Your stop: ${view.myStopText!}', style: context.text.bodyMedium?.copyWith(color: t.textSecondary))),
          ],
        ),
      ),
    );
  }
}

class _EtaPill extends StatelessWidget {
  const _EtaPill({required this.minutes, required this.format});
  final int minutes;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text('ETA', style: context.text.labelSmall?.copyWith(color: t.textTertiary, letterSpacing: .6)),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: t.brand.soft, borderRadius: BorderRadius.circular(Radii.pill)),
          child: AnimatedCount(value: minutes, formatter: format, style: figureStyle(context, size: 20, color: t.brand.ink), semanticsLabel: '$minutes minutes'),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, required this.label});
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$value $label',
      child: Column(
        children: [
          Icon(icon, size: 20, color: t.brand.ink),
          const SizedBox(height: 4),
          Text(value, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
          Text(label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
        ],
      ),
    );
  }
}

class _MapSection extends ConsumerWidget {
  const _MapSection({required this.live, required this.snap, required this.clock});
  final BusLive live;
  final LiveSnapshot snap;
  final Clock clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tiles are only fetched while a trip runs (the map has nothing to show otherwise).
    if (live.state != BusLiveState.running) return const SizedBox.shrink();
    final view = BusLiveView(live, phoneNow: clock(), serverOffset: snap.serverOffset);
    final data = BusMapData(stops: live.stops, bus: live.position, busStale: view.stale, myStopId: live.myStop?.id);
    if (!data.canDraw) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: ref.watch(busMapBuilderProvider)(context, data));
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.view});
  final BusLiveView view;

  @override
  Widget build(BuildContext context) {
    final entries = view.timeline;
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Stops', padding: EdgeInsets.fromLTRB(4, Gaps.lg, 4, Gaps.sm)),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: Gaps.sm, horizontal: Gaps.sm),
          child: Column(
            children: [
              for (final (i, e) in entries.indexed)
                _TimelineRow(
                  entry: e,
                  first: i == 0,
                  last: i == entries.length - 1,
                  topDone: i > 0 && entries[i - 1].stop.status == StopStatus.departed,
                  bottomDone: e.stop.status == StopStatus.departed,
                  live: view.running,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, required this.first, required this.last, required this.topDone, required this.bottomDone, required this.live});
  final TimelineEntry entry;
  final bool first;
  final bool last;
  final bool topDone;
  final bool bottomDone;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = entry.stop;
    final here = s.status == StopStatus.next || s.status == StopStatus.atStop;
    final passed = s.status == StopStatus.departed || s.status == StopStatus.skipped;
    final time = entry.timeLabel;
    final node = switch (s.status) {
      StopStatus.departed => Container(width: 22, height: 22, decoration: BoxDecoration(color: t.successBright, shape: BoxShape.circle), child: const Icon(Icons.check_rounded, size: 15, color: Colors.white)),
      StopStatus.atStop => Container(width: 26, height: 26, decoration: BoxDecoration(color: t.brand.solid, shape: BoxShape.circle), child: Icon(Icons.directions_bus_rounded, size: 15, color: t.brand.onSolid)),
      StopStatus.next => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: t.brand.soft, shape: BoxShape.circle, border: Border.all(color: t.brand.solid, width: 2)),
        alignment: Alignment.center,
        child: PulseDot(color: t.brand.solid, size: 10, active: live),
      ),
      StopStatus.skipped => Container(width: 22, height: 22, decoration: BoxDecoration(color: t.subtle, shape: BoxShape.circle, border: Border.all(color: t.borderStrong)), child: Icon(Icons.remove_rounded, size: 14, color: t.textTertiary)),
      StopStatus.upcoming => Container(width: 22, height: 22, decoration: BoxDecoration(color: t.surface, shape: BoxShape.circle, border: Border.all(color: t.borderStrong, width: 2))),
    };
    final lineColor = t.brand.bright.withValues(alpha: .55);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${s.name}, ${entry.statusLabel}${time.isEmpty ? '' : ', $time'}${entry.isMine ? ', your stop' : ''}',
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 1),
        decoration: BoxDecoration(color: here || entry.isMine ? t.brand.soft.withValues(alpha: t.dark ? .8 : .7) : null, borderRadius: BorderRadius.circular(Radii.md)),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 40,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(child: CustomPaint(painter: _RailPainter(first: first, last: last, topColor: topDone ? lineColor : t.border, bottomColor: bottomDone ? lineColor : t.border))),
                    node,
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, style: context.text.bodyMedium?.copyWith(fontWeight: here || entry.isMine ? FontWeight.w700 : FontWeight.w500, color: passed ? t.textSecondary : t.text)),
                      Text(time.isEmpty ? entry.statusLabel : '${entry.statusLabel}  ·  $time', style: context.text.bodySmall?.copyWith(color: here ? t.brand.ink : null, fontWeight: here ? FontWeight.w600 : null)),
                    ],
                  ),
                ),
              ),
              if (entry.isMine) const Padding(padding: EdgeInsets.only(left: Gaps.sm, right: Gaps.sm), child: Align(alignment: Alignment.center, child: StatusChip('Your stop', tone: StatusTone.brand))) else const SizedBox(width: Gaps.sm),
            ],
          ),
        ),
      ),
    );
  }
}

/// The vertical line of the stop timeline: through the node, split in two so each half can show "done".
class _RailPainter extends CustomPainter {
  _RailPainter({required this.first, required this.last, required this.topColor, required this.bottomColor});
  final bool first;
  final bool last;
  final Color topColor;
  final Color bottomColor;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final mid = size.height / 2;
    final p = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    if (!first) canvas.drawLine(Offset(x, 0), Offset(x, mid), p..color = topColor);
    if (!last) canvas.drawLine(Offset(x, mid), Offset(x, size.height), p..color = bottomColor);
  }

  @override
  bool shouldRepaint(_RailPainter old) => old.first != first || old.last != last || old.topColor != topColor || old.bottomColor != bottomColor;
}

class _Facts extends StatelessWidget {
  const _Facts({required this.live});
  final BusLive live;

  @override
  Widget build(BuildContext context) {
    final hasAny = live.vehicleLabel != null || live.driverFirstName != null;
    if (!hasAny) return const SizedBox.shrink();
    final phone = live.driverPhone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'This bus', padding: EdgeInsets.fromLTRB(4, Gaps.lg, 4, Gaps.sm)),
        AppCard(
          child: Column(
            children: [
              if (live.vehicleLabel != null) FactRow('Vehicle', live.vehicleLabel!),
              if (live.driverFirstName != null) FactRow('Driver', live.driverFirstName!),
              if (phone != null && phone.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: SecondaryButton(label: 'Call the driver', icon: Icons.call_outlined, onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)))),
            ],
          ),
        ),
      ],
    );
  }
}
