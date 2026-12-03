import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import 'complaint_providers.dart';
import 'complaint_routes.dart';

/// The handler's "Complaints" row of the management More tab: the queue, with what is open and how many are late. Shown only for
/// `complaints:manage` at school scope (the caller decides; this also stays quiet when the counts cannot be loaded).
class ComplaintQueueMoreRow extends ConsumerWidget {
  const ComplaintQueueMoreRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(complaintOverviewProvider).value;
    final late = o?.overdue ?? 0;
    final open = o?.active ?? 0;
    final subtitle = late > 0 ? '$late overdue, $open open' : (open > 0 ? '$open open' : 'Complaints and queries from students and staff');
    return ListRow(
      title: 'Complaints',
      subtitle: subtitle,
      leading: Icons.support_agent_outlined,
      onTap: () => context.push(ComplaintRoutes.queue),
      trailing: open > 0 ? Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: StatusChip('$open', tone: late > 0 ? StatusTone.danger : StatusTone.warning)), const Icon(Icons.chevron_right_rounded)]) : null,
    );
  }
}

/// "Contact management": a staff member raises a query with the school management and follows the answers.
class ComplaintContactRow extends StatelessWidget {
  const ComplaintContactRow({super.key});

  @override
  Widget build(BuildContext context) => ListRow(title: 'Contact management', subtitle: 'Raise a query and follow the reply', leading: Icons.forum_outlined, onTap: () => context.push(ComplaintRoutes.list));
}
