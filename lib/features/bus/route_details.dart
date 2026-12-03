import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/learner_extras.dart';
import '../learning/learning_providers.dart';

/// The static facts about a child's bus (route, stop, morning and evening times, vehicle, driver, attendant).
class BusAllocationCard extends StatelessWidget {
  const BusAllocationCard({super.key, required this.b, this.showName = true});
  final BusAllocation b;
  final bool showName;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconTile(icon: Icons.route_rounded, color: context.tokens.chart[2], size: 44),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showName) Text(b.studentName, style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
                  Text(b.routeName ?? 'Route', style: context.text.titleMedium),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: Gaps.xl),
        if (b.stopName != null) FactRow('Stop', b.stopName!),
        if (b.pickupTime != null) FactRow('Morning pick-up', formatClock(b.pickupTime)),
        if (b.dropTime != null) FactRow('Evening drop', formatClock(b.dropTime)),
        if (b.vehicle != null && b.vehicle!.isNotEmpty) FactRow('Vehicle', b.vehicle!),
        if (b.driverName != null) FactRow('Driver', b.driverName!),
        if (b.attendantName != null) FactRow('Attendant', b.attendantName!),
        if (b.driverPhone != null) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: SecondaryButton(label: 'Call the driver', icon: Icons.call_outlined, onPressed: () => launchUrl(Uri(scheme: 'tel', path: b.driverPhone)))),
      ],
    ),
  );
}

/// "Route and timings" for the child on screen, from `GET /transport/my-bus`. It is supplementary: while it loads, or if it
/// fails, nothing is shown (the live part has its own loading and error states).
class BusRouteDetails extends ConsumerWidget {
  const BusRouteDetails({super.key, required this.studentId, required this.studentName});
  final String studentId;
  final String studentName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(myBusProvider).value;
    if (list == null) return const SizedBox.shrink();
    final allocated = list.where((b) => b.allocated).toList();
    final mine = allocated.where((b) => b.studentId != null ? b.studentId == studentId : b.studentName == studentName).toList();
    final shown = mine.isNotEmpty ? mine : (allocated.length == 1 ? allocated : const <BusAllocation>[]);
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [const SectionHeader(title: 'Route and timings', padding: EdgeInsets.fromLTRB(4, Gaps.lg, 4, Gaps.sm)), for (final b in shown) BusAllocationCard(b: b, showName: false)],
    );
  }
}
