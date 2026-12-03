import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/paged.dart';
import '../../core/util/external_launcher.dart';
import '../../core/util/format.dart';
import '../../data/models/notifications.dart';
import '../../data/repositories/notifications_repository.dart';
import '../../router/routes_shared.dart';
import 'inbox_providers.dart';
import 'notifications_providers.dart';

/// The notification inbox (every role). Tap to open what it is about; swipe or use the menu to delete.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();

  /// [items] split into runs of the same day, in the order given ("Today", "Yesterday", "Wed, 21 Oct", ...).
  /// Items without a date go under "Earlier".
  static List<(String, List<AppNotification>)> groupByDay(List<AppNotification> items) {
    final out = <(String, List<AppNotification>)>[];
    for (final n in items) {
      final label = n.createdAt == null ? 'Earlier' : relativeDay(n.createdAt!);
      if (out.isNotEmpty && out.last.$1 == label) {
        out.last.$2.add(n);
      } else {
        out.add((label, [n]));
      }
    }
    return out;
  }

  /// Icon and hue of a notification category (the hue comes from the validated chart palette; null = the school's brand).
  static (IconData, Color?) visualOf(String category, SchoolSyncTheme t) => switch (category) {
    'attendance' => (Icons.fact_check_outlined, t.chart[5]),
    'homework' => (Icons.assignment_outlined, t.chart[2]),
    'marks' => (Icons.workspace_premium_outlined, t.chart[4]),
    'fees' => (Icons.account_balance_wallet_outlined, t.chart[3]),
    'announcement' => (Icons.campaign_outlined, t.chart[1]),
    'event' => (Icons.event_outlined, t.chart[0]),
    'meeting' => (Icons.handshake_outlined, t.chart[2]),
    'leave' => (Icons.event_busy_outlined, t.chart[3]),
    'tasks' => (Icons.checklist_rounded, t.chart[5]),
    'chat' => (Icons.chat_bubble_outline_rounded, t.chart[0]),
    'document' => (Icons.description_outlined, t.chart[2]),
    'complaint' => (Icons.support_agent_outlined, t.chart[1]),
    'inventory' => (Icons.inventory_2_outlined, t.chart[3]),
    'activity' => (Icons.interests_outlined, t.chart[0]),
    'timetable' => (Icons.schedule_rounded, t.chart[4]),
    'material' => (Icons.folder_copy_outlined, t.chart[3]),
    _ => (Icons.notifications_none_rounded, null),
  };
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _unread = false;

  Future<void> _open(AppNotification n) async {
    final repo = ref.read(notificationsRepositoryProvider);
    if (!n.read) {
      ref.read(inboxProvider(_unread).notifier).edit((l) => [for (final x in l) x.id == n.id ? x.asRead() : x]);
      try {
        await repo.markRead(n.id);
      } catch (_) {}
      ref.invalidate(notificationsUnreadProvider);
    }
    final target = mapServerRoute(n.route, studentId: n.studentId);
    if (target != null && mounted) unawaited(context.push(target));
  }

  /// The https join link of an event or meeting reminder (never any other kind of link).
  static Uri? joinLinkOf(AppNotification n) => n.type == 'event.reminder' || n.type == 'meeting.reminder' ? httpsUri(n.joinUrl) : null;

  Future<void> _join(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(externalLauncherProvider).open(uri);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('The meeting link could not be opened.')));
  }

  Future<void> _markAll() async {
    try {
      await ref.read(notificationsRepositoryProvider).markAllRead();
      ref.invalidate(inboxProvider);
      ref.invalidate(notificationsUnreadProvider);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
    }
  }

  Future<void> _delete(AppNotification n) async {
    ref.read(inboxProvider(_unread).notifier).edit((l) => l.where((x) => x.id != n.id).toList());
    try {
      await ref.read(notificationsRepositoryProvider).delete(n.id);
      ref.invalidate(notificationsUnreadProvider);
    } catch (e) {
      ref.invalidate(inboxProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = inboxProvider(_unread);
    final v = ref.watch(provider);
    final t = context.tokens;
    Future<void> refresh() async {
      ref.invalidate(provider);
      ref.invalidate(notificationsUnreadProvider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(tooltip: 'Mark all as read', onPressed: _markAll, icon: const Icon(Icons.done_all_rounded)),
          IconButton(tooltip: 'Notification settings', onPressed: () => context.push(SharedRoutes.notificationSettings), icon: const Icon(Icons.tune_rounded)),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: Gaps.sm),
          FilterChips<bool>(options: const [false, true], selected: _unread, onSelected: (x) => setState(() => _unread = x), labelOf: (x) => x ? 'Unread' : 'All'),
          const SizedBox(height: Gaps.sm),
          Expanded(
            child: AsyncBody<CursorList<AppNotification>>(
              value: v,
              onRetry: refresh,
              loading: const _InboxSkeleton(),
              isEmpty: (l) => l.items.isEmpty,
              empty: EmptyState(illo: Illo.emptyNotifications, title: _unread ? 'Nothing unread' : 'No notifications yet', message: _unread ? 'You are all caught up.' : 'Attendance, homework, results, fee and school notices will show up here.'),
              data: (l) => RefreshScroll(
                onRefresh: refresh,
                children: [
                  ...Staggered.wrap(
                    [
                      for (final (label, group) in NotificationsScreen.groupByDay(l.items))
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SectionHeader(title: label, padding: const EdgeInsets.fromLTRB(4, Gaps.md, 4, Gaps.sm)),
                            AppCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                children: [
                                  for (final (i, n) in group.indexed) ...[
                                    if (i > 0) const Divider(height: 1, indent: Gaps.lg + 44 + Gaps.md),
                                    Dismissible(
                                      key: ValueKey(n.id),
                                      direction: DismissDirection.endToStart,
                                      background: Container(color: t.dangerTint, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: Gaps.xl), child: Icon(Icons.delete_outline_rounded, color: t.danger)),
                                      onDismissed: (_) => _delete(n),
                                      child: _NotificationTile(notification: n, onTap: () => _open(n), onJoin: joinLinkOf(n) == null ? null : () => _join(joinLinkOf(n)!)),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                    maxAnimated: 4,
                    once: 'inbox',
                  ),
                  CursorFooter(list: l, onMore: () => ref.read(provider.notifier).loadMore()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One inbox row: a tinted category icon, the title (heavier while unread), the message, the time, and an unread dot that pops
/// in when it appears and shrinks away when the item is read. Unread rows sit on a faint brand wash.
class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onTap, required this.onJoin});

  final AppNotification notification;
  final VoidCallback onTap;
  final VoidCallback? onJoin;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = notification;
    final (icon, hue) = NotificationsScreen.visualOf(n.category, t);
    final time = n.createdAt == null ? null : '${relativeDay(n.createdAt!)}, ${fmtTime(n.createdAt!)}';
    final duration = reduceMotion(context) ? Motion.reduced : Motion.base;
    return AnimatedContainer(
      duration: duration,
      color: n.read ? t.surface : t.brand.soft.withValues(alpha: t.dark ? .35 : .45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 72),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconTile(icon: icon, color: hue),
                    const SizedBox(width: Gaps.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: n.read ? FontWeight.w500 : FontWeight.w700)),
                          if (n.body.isNotEmpty || time != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    if (n.body.isNotEmpty) TextSpan(text: n.body),
                                    if (time != null) TextSpan(text: n.body.isEmpty ? time : '\n$time', style: context.text.caption.copyWith(color: t.textTertiary, height: 1.9)),
                                  ],
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Gaps.sm),
                    Padding(padding: const EdgeInsets.only(top: 6), child: _UnreadDot(unread: !n.read)),
                  ],
                ),
              ),
            ),
          ),
          if (onJoin != null)
            Padding(
              padding: const EdgeInsets.only(left: Gaps.lg + 44 + Gaps.md, bottom: Gaps.xs),
              child: TextButton.icon(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: onJoin, icon: const Icon(Icons.videocam_outlined, size: 18), label: const Text('Join online')),
            ),
        ],
      ),
    );
  }
}

/// The unread marker: pops in with a small overshoot, shrinks out when read. Reduce motion: a plain fade.
class _UnreadDot extends StatelessWidget {
  const _UnreadDot({required this.unread});
  final bool unread;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = reduceMotion(context);
    return SizedBox(
      width: 10,
      height: 10,
      child: AnimatedSwitcher(
        duration: reduce ? Motion.reduced : Motion.base,
        switchInCurve: Motion.pop,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, a) => reduce ? FadeTransition(opacity: a, child: child) : ScaleTransition(scale: a, child: child),
        child: unread
            ? Semantics(
                label: 'Unread',
                child: Container(key: const ValueKey('unread'), width: 10, height: 10, decoration: BoxDecoration(color: t.brand.solid, shape: BoxShape.circle)),
              )
            : const SizedBox.shrink(key: ValueKey('read')),
      ),
    );
  }
}

/// A placeholder with the shape of the inbox: a day label and a card of four rows (icon tile, two lines, a dot).
class _InboxSkeleton extends StatelessWidget {
  const _InboxSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, 0),
      child: ShimmerScope(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, Gaps.sm), child: Shimmer(child: SkeletonBox(width: 72, height: 16, radius: 8))),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: Gaps.lg + 44 + Gaps.md),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
                      child: Shimmer(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: 44, height: 44, radius: Radii.tile),
                            SizedBox(width: Gaps.md),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SkeletonBox(width: 180, height: 14), SizedBox(height: 8), SkeletonBox(height: 12), SizedBox(height: 6), SkeletonBox(width: 90, height: 10)])),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
