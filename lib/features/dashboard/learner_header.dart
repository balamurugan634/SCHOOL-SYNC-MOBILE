import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/learner_dashboard.dart';
import '../../data/models/me.dart';
import '../../data/models/site_info.dart';
import '../../router/routes.dart';
import '../auth/session.dart';
import '../chat/chat_entry.dart';
import '../family/family_providers.dart';
import '../home/child_selector.dart';
import '../home/home_header.dart' show greetingFor;
import '../notifications/notifications_providers.dart';

/// The top of the student and parent homes, on the page background: avatar, "Good morning" + name, messages and the
/// notification bell with its badge; below it a class chip and the date (student) or the child switcher (parent).
class LearnerHeader extends ConsumerWidget {
  const LearnerHeader({super.key, required this.me, required this.info, this.overview = const []});

  final Me me;
  final SiteInfo? info;

  /// The per-child numbers of the parent dashboard (shown in the child sheet). Empty until loaded.
  final List<ChildOverview> overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final now = appNow();
    final parent = me.experience == Experience.parent;
    // One login per family: a dot on the avatar when another child has unread items (switch in Profile).
    final siblingUnread = ref.watch(otherChildUnreadProvider);
    final cls = [me.profile.gradeName, me.profile.sectionName].where((e) => e != null && e.isNotEmpty).join(' - ');
    return Padding(
      padding: EdgeInsets.fromLTRB(Gaps.page, MediaQuery.paddingOf(context).top + Gaps.md, Gaps.page, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PressScale(
                onTap: () => context.push(Routes.settings),
                semanticLabel: siblingUnread ? 'Settings and profile, another child has unread items' : 'Settings and profile',
                excludeSemantics: true,
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: Center(
                    child: BadgeOverlay(
                      count: siblingUnread ? 1 : 0,
                      dot: true,
                      borderColor: t.bg,
                      offset: const Offset(0, 0),
                      child: UserAvatar(name: me.displayName, url: me.avatarUrl, size: 48, ringColor: t.roleTint(me.experience)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${greetingFor(now)},', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                    Semantics(
                      header: true,
                      child: Text(me.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.headlineSmall),
                    ),
                  ],
                ),
              ),
              const MessagesHeaderButton(),
              const _Bell(),
            ],
          ),
          const SizedBox(height: Gaps.md),
          if (parent)
            _ChildSwitcher(overview: overview)
          else
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.xs,
              children: [
                if (cls.isNotEmpty) _Pill(icon: Icons.school_rounded, label: cls, strong: true),
                _Pill(icon: Icons.calendar_today_rounded, label: DateFormat('EEE, d MMM').format(now)),
              ],
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, this.strong = false});
  final IconData icon;
  final String label;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = strong ? t.brand.ink : t.textSecondary;
    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: strong ? t.brand.soft : t.surface,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: strong ? null : Border.all(color: t.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bell extends ConsumerWidget {
  const _Bell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final unread = ref.watch(notificationsUnreadProvider).value ?? 0;
    return PressScale(
      onTap: () => context.push(Routes.notifications),
      semanticLabel: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
      excludeSemantics: true,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: BadgeOverlay(
            count: unread,
            borderColor: t.bg,
            offset: const Offset(6, -6),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: t.surface,
                shape: BoxShape.circle,
                border: Border.all(color: t.border),
              ),
              child: Icon(Icons.notifications_none_rounded, size: 22, color: t.text),
            ),
          ),
        ),
      ),
    );
  }
}

/// Parent: the child the whole app is about. Tap opens the "My children" sheet when there is more than one.
class _ChildSwitcher extends ConsumerWidget {
  const _ChildSwitcher({required this.overview});
  final List<ChildOverview> overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final children = ref.watch(sessionProvider.select((s) => s.me?.profile.children)) ?? const <LinkedChild>[];
    final selected = ref.watch(selectedChildProvider);
    if (children.isEmpty || selected == null) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: StatusChip('No children linked yet', tone: StatusTone.warning),
      );
    }
    final many = children.length > 1;

    String subtitleOf(LinkedChild c) {
      ChildOverview? o;
      for (final x in overview) {
        if (x.student.id == c.studentId) o = x;
      }
      return [
        c.classLabel,
        if (o?.attendancePercentage != null) '${o!.attendancePercentage!.toStringAsFixed(0)}% attendance',
        if (o != null && o.outstandingMinor > 0) '${formatMinor(o.outstandingMinor)} due',
      ].join('  ·  ');
    }

    void open() => ChildSwitchSheet.show(
      context,
      selectedId: selected.studentId,
      onSelected: (id) => ref.read(selectedChildIdProvider.notifier).select(id),
      options: [for (final c in children) ChildOption(id: c.studentId, name: c.name, subtitle: subtitleOf(c), photoUrl: c.photoUrl)],
    );

    final row = Row(
      children: [
        UserAvatar(name: selected.name, url: selected.photoUrl, size: 44),
        const SizedBox(width: Gaps.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selected.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(selected.classLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
            ],
          ),
        ),
        if (many) ...[
          const SizedBox(width: Gaps.sm),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: t.brand.soft, shape: BoxShape.circle),
            child: Icon(Icons.unfold_more_rounded, size: 20, color: t.brand.ink),
          ),
        ],
      ],
    );
    return AppCard(
      onTap: many ? open : null,
      semanticLabel: many ? 'Showing ${selected.name}. Switch child' : 'Showing ${selected.name}',
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: FadeSwitcher(stateKey: selected.studentId, child: row),
      ),
    );
  }
}
