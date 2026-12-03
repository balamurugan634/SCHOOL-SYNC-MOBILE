import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../router/routes.dart';
import '../../router/routes_chat_docs.dart';
import '../../router/routes_shared.dart';
import '../auth/session.dart';
import '../chat/chat_entry.dart';
import '../chat/chat_providers.dart';
import '../activities/activity_logic.dart' show ActivitiesAccess;
import '../activities/activity_routes.dart' show ActivityRoutes;
import '../complaints/complaint_providers.dart' show ComplaintAccess;
import '../complaints/complaint_routes.dart' show ComplaintRoutes;
import '../exams/exams_screen.dart';
import '../exams/results_screen.dart';
import '../homework/homework_list_screen.dart';
import '../notifications/notifications_providers.dart';
import '../../data/models/exams.dart';
import '../exams/exams_providers.dart';
import '../shell/tab_screen.dart';
import 'segmented.dart';
import 'subject_style.dart';
import 'learner_access.dart';
import 'learner_context.dart';
import 'screen_frame.dart';

class _Link {
  const _Link(this.icon, this.title, this.subtitle, this.path);
  final IconData icon;
  final String title;
  final String subtitle;
  final String path;
}

/// A tinted hub tile: a soft wash of the hue, a glass icon disc, title and one line of help.
class _HubTile extends StatelessWidget {
  const _HubTile({required this.link, required this.color, this.onTap});
  final _Link link;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = Tint(color);
    return PressScale(
      onTap: onTap ?? () => context.push(link.path),
      scale: .96,
      haptic: true,
      semanticLabel: '${link.title}. ${link.subtitle}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 112),
        padding: const EdgeInsets.all(Gaps.md + 2),
        decoration: BoxDecoration(color: tint.soft(t), borderRadius: Radii.hero, border: Border.all(color: color.withValues(alpha: t.dark ? .25 : .14))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: 44, height: 44, decoration: BoxDecoration(color: t.surface.withValues(alpha: t.dark ? .5 : .75), borderRadius: BorderRadius.circular(14)), child: Icon(link.icon, size: 24, color: tint.strong(t))),
            const SizedBox(height: Gaps.md),
            Text(link.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: t.text)),
            const SizedBox(height: 2),
            Text(link.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
          ],
        ),
      ),
    );
  }
}

/// Tiles in rows of two (one at very large text, so nothing is squeezed).
class _HubGrid extends StatelessWidget {
  const _HubGrid({required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final cols = MediaQuery.textScalerOf(context).scale(14) / 14 > 1.6 ? 1 : 2;
    return Column(
      children: [
        for (var r = 0; r * cols < tiles.length; r++) ...[
          if (r > 0) const SizedBox(height: Gaps.md),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // a last tile on its own row takes the full width
                for (var c = 0; c < cols; c++)
                  if (r * cols + c < tiles.length) ...[
                    if (c > 0) const SizedBox(width: Gaps.md),
                    Expanded(child: tiles[r * cols + c]),
                  ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Links extends StatelessWidget {
  const _Links(this.links);
  final List<_Link> links;

  @override
  Widget build(BuildContext context) => RowGroup(children: [for (final l in links) ListRow(title: l.title, subtitle: l.subtitle, leading: l.icon, onTap: () => context.push(l.path))]);
}

/// Student "Learning" tab: a grid of tinted study destinations, a "My progress" card, and school-life links, gated by the school's features.
class LearningScreen extends ConsumerWidget {
  const LearningScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final me = ref.watch(sessionProvider.select((s) => s.me));
    final t = context.tokens;
    final study = <(_Link, Color, VoidCallback?)>[
      (const _Link(Icons.schedule_rounded, 'My classes', 'Timetable for the week', SharedRoutes.timetable), t.brand.solid, null),
      (const _Link(Icons.edit_note_rounded, 'Homework', 'Set by your teachers', SharedRoutes.homework), t.chart[2], null),
      (const _Link(Icons.folder_copy_rounded, 'Study material', 'Notes and links', SharedRoutes.materials), t.chart[3], null),
      (const _Link(Icons.quiz_rounded, 'Exams', 'Dates, times, rooms', SharedRoutes.exams), t.accent, null),
      (const _Link(Icons.workspace_premium_rounded, 'Results', 'Marks and report cards', SharedRoutes.results), t.chart[4], null),
      (const _Link(Icons.account_tree_rounded, 'Syllabus', 'What has been covered', SharedRoutes.syllabus), t.chart[5], null),
      (const _Link(Icons.checklist_rounded, 'My tasks', 'Homework and to-dos', ''), t.chart[1], () => context.go('/tab/1')),
    ];
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: PageHeader(title: 'Learning', subtitle: 'Study materials, syllabus and results.')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
          sliver: SliverToBoxAdapter(
            child: Staggered(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              once: 'learning-hub',
              children: [
                _HubGrid(tiles: [for (final s in study) _HubTile(link: s.$1, color: s.$2, onTap: s.$3)]),
                const SizedBox(height: Gaps.lg),
                const _ProgressCard(),
                const GroupLabel('School life'),
                _Links([
                  const _Link(Icons.fact_check_outlined, 'Attendance', 'Your presence and absences', SharedRoutes.attendance),
                  const _Link(Icons.campaign_outlined, 'Announcements', 'Notices from the school', SharedRoutes.announcements),
                  const _Link(Icons.event_outlined, 'Events', 'Trips, sports days and holidays', SharedRoutes.events),
                  const _Link(Icons.event_busy_outlined, 'Leave', 'Apply and track leave', SharedRoutes.leave),
                  if (LearnerAccess.canUseMeetings(me)) const _Link(Icons.handshake_outlined, 'Meetings with teachers', 'Request and track meetings', SharedRoutes.meetings),
                  if (info?.features.library ?? true) const _Link(Icons.local_library_outlined, 'Library', 'Books you have borrowed', SharedRoutes.library),
                  if ((info?.features.transport ?? true)) const _Link(Icons.directions_bus_outlined, 'School bus', 'Your route and timings', SharedRoutes.transport),
                  if ((info?.features.fees ?? true) && (me?.canAny(const ['fees:view', 'payments:view']) ?? false)) const _Link(Icons.account_balance_wallet_outlined, 'Fees and receipts', 'Invoices and payments', SharedRoutes.fees),
                ]),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// "My progress": the latest published result as a ring with its subject bars (hidden until there is a published result).
class _ProgressCard extends ConsumerWidget {
  const _ProgressCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(resultsProvider);
    final latest = v.value?.firstOrNull;
    final loading = !v.hasValue && !v.hasError;
    final Widget body;
    if (loading) {
      body = const SkeletonCard(lines: 2, leading: SkeletonLeading.circle);
    } else if (latest == null || latest.percent == null) {
      body = const SizedBox(width: double.infinity);
    } else {
      body = _ProgressBody(result: latest);
    }
    return FadeSwitcher(stateKey: loading ? 'loading' : (latest?.percent == null ? 'none' : 'data'), animateSize: true, child: body);
  }
}

class _ProgressBody extends StatelessWidget {
  const _ProgressBody({required this.result});
  final ExamResult result;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pct = result.percent ?? 0;
    final subjects = result.subjects.where((s) => s.percent != null && !s.isAbsent).take(4).toList();
    return AppCard(
      onTap: () => context.push(SharedRoutes.results),
      semanticLabel: 'My progress, ${pct.round()} percent in ${result.examName}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('My progress', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
              Icon(Icons.chevron_right_rounded, color: t.textTertiary),
            ],
          ),
          const SizedBox(height: Gaps.md),
          Row(
            children: [
              AnimatedRing(
                value: (pct / 100).clamp(0.0, 1.0),
                size: 92,
                strokeWidth: 9,
                color: t.brand.bright,
                trackColor: t.brand.soft,
                semanticLabel: '${pct.round()} percent',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [AnimatedCount(value: pct.round(), suffix: '%', style: figureStyle(context, size: 22)), Text(result.grade == null ? 'Overall' : 'Grade ${result.grade}', style: context.text.labelSmall)],
                ),
              ),
              const SizedBox(width: Gaps.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(result.examName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
                    const SizedBox(height: 6),
                    for (final s in subjects) _SubjectBar(name: s.subjectName, percent: s.percent!),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SubjectBar extends StatelessWidget {
  const _SubjectBar({required this.name, required this.percent});
  final String name;
  final double percent;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hue = subjectHue(t, name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelMedium)),
          const SizedBox(width: 6),
          Text('${percent.round()}%', style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// "My school" links shown at the top of the student Profile tab.
class MySchoolLinks extends ConsumerWidget {
  const MySchoolLinks({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(notificationsUnreadProvider).value ?? 0;
    final chatOn = ref.watch(chatAvailableProvider);
    final docsOn = ref.watch(sessionProvider.select((s) => s.me?.can('documents:view') ?? false));
    final meetingsOn = ref.watch(canUseMeetingsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const GroupLabel('My school'),
        RowGroup(
          children: [
            if (chatOn) const MessagesRow(subtitle: 'Write to your teachers'),
            if (docsOn) ListRow(title: 'My documents', subtitle: 'Certificates and report cards', leading: Icons.description_outlined, onTap: () => context.push(DocumentRoutes.list)),
            ListRow(title: 'My details', subtitle: 'Contact details and emergency contacts', leading: Icons.badge_outlined, onTap: () => context.push(SharedRoutes.profileDetails)),
            ListRow(title: 'Notifications', subtitle: unread > 0 ? '$unread unread' : 'Your inbox', leading: Icons.notifications_none_rounded, onTap: () => context.push(Routes.notifications)),
            ListRow(title: 'Leave', subtitle: 'Apply and track leave', leading: Icons.event_busy_outlined, onTap: () => context.push(SharedRoutes.leave)),
            if (meetingsOn) ListRow(title: 'Meetings with teachers', subtitle: 'Request and track meetings', leading: Icons.handshake_outlined, onTap: () => context.push(SharedRoutes.meetings)),
          ],
        ),
      ],
    );
  }
}

/// Parent "Academics" tab: homework, exams and results for the selected child (a gliding segmented switch), plus quick links.
class ParentAcademicsScreen extends ConsumerStatefulWidget {
  const ParentAcademicsScreen({super.key});

  @override
  ConsumerState<ParentAcademicsScreen> createState() => _ParentAcademicsScreenState();
}

enum _Part { homework, exams, results }

class _ParentAcademicsScreenState extends ConsumerState<ParentAcademicsScreen> {
  _Part _part = _Part.homework;

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'Academics',
      subtitle: 'Homework, exams and results.',
      embedded: true,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.sm),
            child: SegmentedTabs<_Part>(
              options: _Part.values,
              selected: _part,
              onChanged: (p) => setState(() => _part = p),
              labelOf: (p) => switch (p) { _Part.homework => 'Homework', _Part.exams => 'Exams', _Part.results => 'Results' },
            ),
          ),
          Expanded(
            child: FadeSwitcher(
              stateKey: _part,
              child: switch (_part) {
                _Part.homework => const HomeworkListScreen(bare: true),
                _Part.exams => const ExamsScreen(bare: true),
                _Part.results => const ResultsScreen(bare: true),
              },
            ),
          ),
          const _QuickLinks(),
        ],
      ),
    );
  }
}

class _QuickLinks extends StatelessWidget {
  const _QuickLinks();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget link(IconData icon, String label, Color color, String path) => Expanded(
      child: PressScale(
        onTap: () => context.push(path),
        scale: .95,
        semanticLabel: label,
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: Gaps.sm),
          decoration: BoxDecoration(color: Tint(color).soft(t), borderRadius: BorderRadius.circular(Radii.md + 2)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Icon(icon, size: 18, color: Tint(color).strong(t)), const SizedBox(width: 6), Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w600, color: t.text)))],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.sm),
      child: Row(
        children: [
          link(Icons.schedule_rounded, 'Timetable', t.brand.solid, SharedRoutes.timetable),
          const SizedBox(width: Gaps.sm),
          link(Icons.folder_copy_rounded, 'Materials', t.chart[3], SharedRoutes.materials),
          const SizedBox(width: Gaps.sm),
          link(Icons.account_tree_rounded, 'Syllabus', t.chart[5], SharedRoutes.syllabus),
        ],
      ),
    );
  }
}

/// The More tab for students and parents: account, notifications and everything else, with real destinations.
class LearnerMoreScreen extends ConsumerWidget {
  const LearnerMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider.select((s) => s.me));
    final info = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final isParent = ref.watch(isParentProvider);
    final unread = ref.watch(notificationsUnreadProvider).value ?? 0;
    final chatOn = ref.watch(chatAvailableProvider);
    if (me == null) return const SizedBox.shrink();
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: PageHeader(title: 'More', subtitle: 'Everything else, plus your account.')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
          sliver: SliverList.list(
            children: [
              AppCard(
                onTap: () => context.push(Routes.settings),
                child: Row(
                  children: [
                    UserAvatar(name: me.displayName, url: me.avatarUrl, size: 52, ringColor: context.tokens.roleTint(me.experience)),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(me.displayName, style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis), const SizedBox(height: 4), RoleChip(label: me.experience.label, tint: context.tokens.roleTint(me.experience))])),
                    Icon(Icons.chevron_right_rounded, color: context.tokens.textTertiary),
                  ],
                ),
              ),
              const GroupLabel('Account'),
              RowGroup(
                children: [
                  ListRow(title: 'Notifications', subtitle: unread > 0 ? '$unread unread' : 'Your inbox and push settings', leading: Icons.notifications_none_rounded, onTap: () => context.push(Routes.notifications)),
                  ListRow(title: 'My details', subtitle: 'Contact details and photo', leading: Icons.badge_outlined, onTap: () => context.push(SharedRoutes.profileDetails)),
                  ListRow(title: 'Settings and security', subtitle: 'Password, devices, app lock, theme', leading: Icons.settings_outlined, onTap: () => context.push(Routes.settings)),
                ],
              ),
              const GroupLabel('School'),
              RowGroup(
                children: [
                  if (chatOn) MessagesRow(subtitle: isParent ? 'Write to your child\'s teachers' : 'Write to your teachers'),
                  if (me.can('documents:view')) ListRow(title: 'My documents', subtitle: 'Certificates and report cards', leading: Icons.description_outlined, onTap: () => context.push(DocumentRoutes.list)),
                  ListRow(title: 'Announcements', subtitle: 'Circulars and notices', leading: Icons.campaign_outlined, onTap: () => context.push(SharedRoutes.announcements)),
                  ListRow(title: 'Events and holidays', subtitle: 'Registrations and permission forms', leading: Icons.event_outlined, onTap: () => context.push(SharedRoutes.events)),
                  ListRow(title: 'Calendar and timetable', subtitle: 'Classes, exams and deadlines', leading: Icons.calendar_month_outlined, onTap: () => context.push(SharedRoutes.calendar)),
                  if (LearnerAccess.canUseMeetings(me)) ListRow(title: 'Meetings with teachers', subtitle: 'Request and track meetings', leading: Icons.handshake_outlined, onTap: () => context.push(SharedRoutes.meetings)),
                  ListRow(title: 'Leave', subtitle: isParent ? 'Apply for leave for your child' : 'Apply and track leave', leading: Icons.event_busy_outlined, onTap: () => context.push(SharedRoutes.leave)),
                  if (ActivitiesAccess.of(me).canEnrol) ListRow(title: 'Activities and clubs', subtitle: 'Join clubs and teams, see your awards', leading: Icons.interests_outlined, onTap: () => context.push(ActivityRoutes.home)),
                  if (ComplaintAccess.canFollow(me)) ListRow(title: 'Help and complaints', subtitle: 'Raise a complaint or ask the school', leading: Icons.support_agent_outlined, onTap: () => context.push(ComplaintRoutes.list)),
                  ListRow(title: 'Study materials', subtitle: 'Notes and links from teachers', leading: Icons.folder_copy_outlined, onTap: () => context.push(SharedRoutes.materials)),
                  if (info?.features.library ?? true) ListRow(title: 'Library', subtitle: 'Books on loan and fines', leading: Icons.local_library_outlined, onTap: () => context.push(SharedRoutes.library)),
                  if (info?.features.transport ?? true) ListRow(title: 'School bus', subtitle: 'Route, stop and timings', leading: Icons.directions_bus_outlined, onTap: () => context.push(SharedRoutes.transport)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
