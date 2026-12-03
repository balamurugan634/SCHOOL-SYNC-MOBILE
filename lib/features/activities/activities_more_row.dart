import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import 'activity_providers.dart';
import 'activity_routes.dart';

/// The "Activities and clubs" row of a staff More tab, with the requests waiting for a decision. Callers show it only when
/// `ActivitiesAccess.of(me).any`.
class ActivitiesMoreRow extends ConsumerWidget {
  const ActivitiesMoreRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(activitiesAccessProvider);
    if (!access.any) return const SizedBox.shrink();
    final waiting = access.canDecide ? (ref.watch(activitiesOverviewProvider).value?.pendingRequests ?? 0) : 0;
    return ListRow(
      title: 'Activities and clubs',
      subtitle: waiting > 0 ? '$waiting request${waiting == 1 ? '' : 's'} waiting' : (access.canManageSome ? 'Members, roll call, achievements and requests' : 'Clubs, teams and groups'),
      leading: Icons.interests_outlined,
      onTap: () => context.push(ActivityRoutes.home),
      trailing: waiting > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatusChip('$waiting', tone: StatusTone.warning),
                const Icon(Icons.chevron_right_rounded),
              ],
            )
          : null,
    );
  }
}
