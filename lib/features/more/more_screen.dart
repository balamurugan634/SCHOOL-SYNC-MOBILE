import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../data/models/me.dart';
import '../../router/routes.dart';
import '../auth/session.dart';
import '../profile/account_widgets.dart';
import '../shell/tab_screen.dart';

class _Item {
  const _Item(this.icon, this.title, this.subtitle, {this.siteFeature, this.permissions = const []});
  final IconData icon;
  final String title;
  final String subtitle;
  final String? siteFeature;
  final List<String> permissions;
}

List<_Item> _itemsFor(Experience e) => switch (e) {
  Experience.parent => const [
    _Item(Icons.campaign_outlined, 'Announcements', 'Circulars and notices'),
    _Item(Icons.event_outlined, 'Calendar and events', 'Holidays, events, consent forms'),
    _Item(Icons.handshake_outlined, 'Parent-teacher meetings', 'Request and view meetings'),
    _Item(Icons.directions_bus_outlined, 'Transport', 'Route, stop and timings', siteFeature: 'transport'),
    _Item(Icons.local_library_outlined, 'Library', 'Issued books and due dates', siteFeature: 'library'),
  ],
  Experience.teacher => const [
    _Item(Icons.schedule_rounded, 'Timetable', 'Your weekly periods'),
    _Item(Icons.grading_rounded, 'Marks entry', 'Enter and review marks'),
    _Item(Icons.campaign_outlined, 'Announcements', 'Notices and class messages'),
    _Item(Icons.beach_access_outlined, 'My leave', 'Apply for and track leave'),
    _Item(Icons.handshake_outlined, 'Meetings', 'Parent-teacher meetings'),
  ],
  Experience.management => const [
    _Item(Icons.bar_chart_rounded, 'Reports', 'Attendance, results and fee reports', permissions: ['reports:view']),
    _Item(Icons.campaign_outlined, 'Announcements', 'Publish circulars and notices'),
    _Item(Icons.event_outlined, 'Calendar and events', 'Manage the school calendar'),
    _Item(Icons.directions_bus_outlined, 'Transport', 'Routes, vehicles and allocation', siteFeature: 'transport'),
    _Item(Icons.local_library_outlined, 'Library', 'Catalogue, issues and fines', siteFeature: 'library'),
    _Item(Icons.history_rounded, 'Audit log', 'Who changed what, and when', permissions: ['audit:view']),
  ],
  Experience.student => const [],
  Experience.driver => const [],
};

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();
    final t = context.tokens;
    final info = session.siteInfo;
    final items = _itemsFor(me.experience).where((i) {
      final siteOk = switch (i.siteFeature) {
        'transport' => info?.features.transport ?? true,
        'library' => info?.features.library ?? true,
        _ => true,
      };
      return siteOk && (i.permissions.isEmpty || me.canAny(i.permissions));
    }).toList();

    final blocks = <Widget>[
      AccountSummaryCard(me: me, onTap: () => context.push(Routes.settings)),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Account', padding: _headerPad),
          TileGroup(
            children: [
              AppListTile(card: false, icon: Icons.settings_outlined, color: t.chart[0], title: 'Settings and security', subtitle: 'Password, devices, app lock, theme', onTap: () => context.push(Routes.settings)),
              AppListTile(card: false, icon: Icons.notifications_none_rounded, color: t.chart[1], title: 'Notifications', subtitle: 'Your inbox and push settings', onTap: () => context.push(Routes.notifications)),
            ],
          ),
        ],
      ),
      if (items.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'Explore', padding: _headerPad),
            TileGroup(
              children: [
                for (final (n, i) in items.indexed) AppListTile(card: false, icon: i.icon, color: t.chart[(n + 2) % t.chart.length], title: i.title, subtitle: i.subtitle, trailing: const StatusChip('Soon')),
              ],
            ),
          ],
        ),
    ];

    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        const SliverToBoxAdapter(child: PageHeader(title: 'More', subtitle: 'Everything else, plus your account.')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, Gaps.huge),
          sliver: SliverList.list(children: Staggered.wrap(blocks, once: 'more')),
        ),
      ],
    );
  }
}

const _headerPad = EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm);
