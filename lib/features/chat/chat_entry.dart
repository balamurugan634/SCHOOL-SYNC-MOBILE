import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../router/routes_chat_docs.dart';
import 'chat_providers.dart';

/// "Messages" as a list row (More / Profile tabs), with the number of unread messages. Callers show it only when
/// `chatAvailableProvider` is true, so a school that switched messaging off never sees it.
class MessagesRow extends ConsumerWidget {
  const MessagesRow({super.key, this.subtitle = 'Write to your teachers'});
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(chatUnreadProvider);
    return ListRow(
      title: 'Messages',
      subtitle: unread > 0 ? '$unread unread' : subtitle,
      leading: Icons.chat_bubble_outline_rounded,
      onTap: () => context.push(ChatRoutes.inbox),
      trailing: unread > 0 ? StatusChip('$unread new', tone: StatusTone.accent) : null,
    );
  }
}

/// The Messages shortcut in the home header: a chat icon with the unread count. Not there when messaging is unavailable.
class MessagesHeaderButton extends ConsumerWidget {
  const MessagesHeaderButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(chatAvailableProvider)) return const SizedBox.shrink();
    final unread = ref.watch(chatUnreadProvider);
    final t = context.tokens;
    return IconButton(
      tooltip: unread > 0 ? 'Messages, $unread unread' : 'Messages',
      onPressed: () => context.push(ChatRoutes.inbox),
      icon: unread > 0 ? Badge.count(count: unread, backgroundColor: t.accent, textColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1C1A17) : Colors.white, child: const Icon(Icons.chat_bubble_outline_rounded)) : const Icon(Icons.chat_bubble_outline_rounded),
    );
  }
}
