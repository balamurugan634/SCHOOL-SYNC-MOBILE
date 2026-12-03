import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/polling.dart';
import '../../core/realtime/realtime_providers.dart';
import '../../core/util/format.dart';
import '../../data/models/chat.dart';
import '../../router/routes_chat_docs.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import '../workspace/staff_context.dart';
import 'chat_logic.dart';
import 'chat_providers.dart';

/// "5 min" style timestamp for the right edge of an inbox row: the time today, else the short date.
String chatListTime(DateTime? at, [DateTime? now]) {
  if (at == null) return '';
  final n = now ?? appNow();
  if (sameDay(at, n)) return fmtTime(at);
  if (sameDay(at, n.subtract(const Duration(days: 1)))) return 'Yesterday';
  return fmtShort(at);
}

/// Your conversations, newest activity first. Parents see the selected child's conversations.
class ChatInboxScreen extends ConsumerStatefulWidget {
  const ChatInboxScreen({super.key});

  @override
  ConsumerState<ChatInboxScreen> createState() => _ChatInboxScreenState();
}

class _ChatInboxScreenState extends ConsumerState<ChatInboxScreen> {
  bool _unreadOnly = false;

  @override
  Widget build(BuildContext context) {
    final cfgAsync = ref.watch(chatConfigProvider);
    final cfg = cfgAsync.value;
    final args = (studentId: ref.watch(chatInboxChildProvider), unreadOnly: _unreadOnly);
    final provider = chatThreadsProvider(args);
    // Live sync: a `chat` change updates the list quietly (the poll below stays as the fallback).
    if (cfg?.canUse ?? false) ref.listen(realtimeTopicVersionProvider('chat'), (_, _) => unawaited(ref.read(provider.notifier).poll()));
    final readOnly = ref.watch(readOnlyProvider);
    final teacher = cfg?.isTeacher ?? false;

    Future<void> refresh() async {
      ref.invalidate(provider);
      ref.invalidate(chatConfigProvider);
      unawaited(ref.read(chatUnreadProvider.notifier).refresh());
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    final Widget body;
    if (cfgAsync.hasError && cfg == null) {
      body = ErrorState(error: cfgAsync.error!, onRetry: () => ref.invalidate(chatConfigProvider));
    } else if (cfg == null) {
      body = const _InboxSkeleton();
    } else if (!cfg.canUse) {
      body = EmptyState(icon: Icons.chat_bubble_outline_rounded, title: 'Messages are not available', message: switch (cfg.unavailableReason) {
        'students_disabled' => 'Your school has not turned messaging on for students.',
        'disabled' => 'Your school has turned messaging off.',
        _ => 'Your account cannot use messages.',
      });
    } else {
      // The list is only requested once the config says messaging is on for this person.
      final v = ref.watch(provider);
      body = PollWhileVisible(
        interval: cfg.threadPoll,
        onTick: ref.read(provider.notifier).poll,
        onResume: ref.read(provider.notifier).poll,
        child: Column(
          children: [
            FilterChips<bool>(options: const [false, true], selected: _unreadOnly, onSelected: (x) => setState(() => _unreadOnly = x), labelOf: (x) => x ? 'Unread' : 'All'),
            const SizedBox(height: Gaps.sm),
            Expanded(
              child: AsyncBody<CursorList<ChatThreadItem>>(
                value: v,
                onRetry: refresh,
                loading: const _InboxSkeleton(),
                isEmpty: (l) => l.items.isEmpty,
                empty: _Empty(unreadOnly: _unreadOnly, teacher: teacher, canWrite: !readOnly),
                data: (l) => RefreshScroll(
                  onRefresh: refresh,
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 96),
                  children: [
                    ...Staggered.wrap([for (final t in l.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: ChatThreadTile(thread: t, teacher: teacher, onTap: () => context.push(ChatRoutes.thread(t.id))))], once: 'chat-inbox'),
                    CursorFooter(list: l, onMore: () => ref.read(provider.notifier).loadMore()),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ScreenFrame(
      title: 'Messages',
      body: body,
      fab: (cfg?.canUse ?? false) && !readOnly ? FloatingActionButton.extended(onPressed: () => context.push(ChatRoutes.newMessage), icon: const Icon(Icons.edit_outlined), label: const Text('New message')) : null,
    );
  }
}

/// Avatar circle, two lines: the shape of an inbox row.
class _InboxSkeleton extends StatelessWidget {
  const _InboxSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 0),
        child: Column(
          children: [
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.circle)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.circle)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.circle)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.circle)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.circle)),
          ],
        ),
      ),
    ),
  );
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.unreadOnly, required this.teacher, required this.canWrite});
  final bool unreadOnly;
  final bool teacher;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) => EmptyState(
    illo: unreadOnly ? Illo.emptyNotifications : Illo.emptyGeneric,
    title: unreadOnly ? 'Nothing unread' : 'No messages yet',
    message: unreadOnly ? 'You are all caught up.' : (teacher ? 'Start a conversation with the parents of a student in your classes.' : (ref.watch(isParentProvider) ? 'Write to your child\'s teachers about homework, results or anything about school.' : 'Write to your teachers about homework, results or anything about school.')),
    actionLabel: unreadOnly || !canWrite ? null : 'New message',
    onAction: () => context.push(ChatRoutes.newMessage),
  );
}

/// A conversation in the inbox: who, what about, the last message, when and how many are new.
class ChatThreadTile extends StatelessWidget {
  const ChatThreadTile({super.key, required this.thread, required this.teacher, required this.onTap});
  final ChatThreadItem thread;
  final bool teacher;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final th = thread;
    final who = teacher ? 'Parents of ${th.studentName}' : th.teacherName;
    final preview = chatPreview(th);
    final unread = th.unread > 0;
    final scaled = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.35;
    final time = chatListTime(th.activityAt);
    final label = '$who, ${th.topic}${teacher || th.studentName.isEmpty ? '' : ', ${th.studentName}'}. ${unread ? '${th.unread} new. ' : ''}$preview';
    final nameStyle = context.text.bodyMedium?.copyWith(fontWeight: unread ? FontWeight.w700 : FontWeight.w600);

    final chips = Wrap(
      spacing: Gaps.xs,
      runSpacing: Gaps.xs,
      children: [
        StatusChip(th.topic, tone: StatusTone.neutral),
        if (teacher && th.sectionLabel != null) StatusChip(th.sectionLabel!, tone: StatusTone.neutral),
        if (!teacher && th.studentName.isNotEmpty) StatusChip(th.studentName.split(' ').first, tone: StatusTone.brand),
        if (th.closed) const StatusChip('Closed', tone: StatusTone.warning, icon: Icons.lock_outline_rounded),
        if (th.muted) const StatusChip('Muted', tone: StatusTone.neutral, icon: Icons.notifications_off_outlined),
      ],
    );

    return AppCard(
      onTap: onTap,
      semanticLabel: label,
      color: unread ? Color.alphaBlend(t.brand.soft.withValues(alpha: t.dark ? .35 : .45), t.surface) : null,
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UserAvatar(name: teacher ? th.studentName : th.teacherName, size: 48),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    scaled
                        ? Text(who, maxLines: 2, overflow: TextOverflow.ellipsis, style: nameStyle)
                        : Row(
                            children: [
                              Expanded(child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle)),
                              if (time.isNotEmpty) Padding(padding: const EdgeInsets.only(left: Gaps.sm), child: Text(time, style: context.text.labelSmall?.copyWith(color: unread ? t.brand.ink : t.textTertiary, fontWeight: unread ? FontWeight.w700 : null))),
                            ],
                          ),
                    const SizedBox(height: 2),
                    if (scaled && time.isNotEmpty) Text(time, style: context.text.labelSmall?.copyWith(color: unread ? t.brand.ink : t.textTertiary)),
                    chips,
                    if (preview.isNotEmpty || unread)
                      Padding(
                        padding: const EdgeInsets.only(top: Gaps.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: unread ? t.text : t.textSecondary))),
                            if (unread) Padding(padding: const EdgeInsets.only(left: Gaps.sm), child: AnimatedBadge(count: th.unread, borderColor: Colors.transparent)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
