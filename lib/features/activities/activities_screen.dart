import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_providers.dart';
import 'activity_repository.dart';
import 'activity_routes.dart';
import 'activity_widgets.dart';

/// Activities and clubs. The tabs follow the permissions: a student gets My activities, the catalogue and Achievements; a teacher in
/// charge gets "In my charge", the catalogue and the requests of their activities; management gets the whole catalogue and every request.
class ActivitiesScreen extends ConsumerStatefulWidget {
  const ActivitiesScreen({super.key, this.initialTab});
  final ActivitiesTab? initialTab;
  @override
  ConsumerState<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends ConsumerState<ActivitiesScreen> {
  ActivitiesTab? _tab;
  String _q = '';
  String? _category;
  ActivityStatus? _status;
  bool _joinable = false;
  String _requestStatus = 'pending';
  String? _year;
  bool _wholeSchool = false;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  ActivitiesTab _effective(List<ActivitiesTab> tabs) {
    final want = _tab ?? widget.initialTab;
    return want != null && tabs.contains(want) ? want : tabs.first;
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(activitiesAccessProvider);
    final tabs = ActivitiesTab.forAccess(access);
    if (!access.any || tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Activities')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role does not include activities and clubs.'),
      );
    }
    final tab = _effective(tabs);
    final overview = access.canManageSome ? ref.watch(activitiesOverviewProvider).value : null;
    return StaffFrame(
      title: access.isStudent ? 'Activities and clubs' : 'Activities',
      headerExtra: Column(
        children: [
          if (tabs.length > 1)
            FilterChips<ActivitiesTab>(
              options: tabs,
              selected: tab,
              onSelected: (t) => setState(() => _tab = t),
              labelOf: (t) => t == ActivitiesTab.requests && (overview?.pendingRequests ?? 0) > 0 ? '${t.label} (${overview!.pendingRequests})' : t.label,
            ),
          if (tab == ActivitiesTab.browse || tab == ActivitiesTab.inCharge)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs),
              child: AppSearchField(
                hint: 'Search activities',
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), () {
                    if (mounted) setState(() => _q = v.trim());
                  });
                },
              ),
            ),
          if (tab == ActivitiesTab.browse) _browseFilters(access),
        ],
      ),
      body: switch (tab) {
        ActivitiesTab.mine => _mine(),
        ActivitiesTab.inCharge => _catalogue(access, inCharge: true, overview: overview),
        ActivitiesTab.browse => _catalogue(access),
        ActivitiesTab.requests => _requests(),
        ActivitiesTab.achievements => _achievements(),
      },
    );
  }

  Widget _browseFilters(ActivitiesAccess access) {
    final cats = ref.watch(activityCategoriesProvider).value ?? const <ActivityCategory>[];
    return Column(
      children: [
        if (access.isManagement)
          FilterChips<ActivityStatus?>(
            options: const [null, ...ActivityStatus.values],
            selected: _status,
            onSelected: (s) => setState(() => _status = s),
            labelOf: (s) => s == null ? 'Any status' : s.label,
          ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
            children: [
              if (access.isStudent) ...[AppChip(label: 'Open to join', selected: _joinable, onTap: () => setState(() => _joinable = !_joinable)), const SizedBox(width: Gaps.sm)],
              AppChip(label: 'All types', selected: _category == null, onTap: () => setState(() => _category = null)),
              for (final c in cats) ...[const SizedBox(width: Gaps.sm), AppChip(label: c.name, selected: _category == c.id, onTap: () => setState(() => _category = _category == c.id ? null : c.id))],
            ],
          ),
        ),
      ],
    );
  }

  // ── student: my activities ───────────────────────────────────────────────────

  Widget _mine() {
    final value = ref.watch(myActivitiesProvider(_year));
    return AsyncBody<MyActivities>(
      value: value,
      onRetry: () => ref.invalidate(myActivitiesProvider(_year)),
      data: (d) => RefreshScroll(
        onRefresh: () async {
          ref.invalidate(myActivitiesProvider(_year));
          try {
            await ref.read(myActivitiesProvider(_year).future);
          } catch (_) {}
        },
        children: [
          if (d.years.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.sm),
              child: FilterChips<String?>(
                padding: EdgeInsets.zero,
                options: [null, for (final y in d.years) y.id],
                selected: _year,
                onSelected: (y) => setState(() => _year = y),
                labelOf: (y) => y == null ? 'This year' : d.years.firstWhere((e) => e.id == y).name,
              ),
            ),
          if (d.items.isEmpty)
            EmptyState(
              icon: Icons.interests_outlined,
              title: 'No activities yet',
              message: 'Browse the clubs and teams and join one.',
              actionLabel: 'Browse activities',
              onAction: () => setState(() => _tab = ActivitiesTab.browse),
              compact: true,
            )
          else ...[
            if (d.current.isNotEmpty) TileStack(children: [for (final m in d.current) _MineTile(item: m)]),
            if (d.past.isNotEmpty) ...[
              const SectionHeadRow(title: 'Earlier'),
              TileStack(children: [for (final m in d.past) _MineTile(item: m)]),
            ],
          ],
        ],
      ),
    );
  }

  // ── the catalogue ────────────────────────────────────────────────────────────

  Widget _catalogue(ActivitiesAccess access, {bool inCharge = false, ActivitiesOverview? overview}) {
    final ActivityQuery q = (q: _q, categoryId: inCharge ? null : _category, status: inCharge ? null : _status, mineOnly: false, inChargeOnly: inCharge, joinableOnly: !inCharge && _joinable);
    final list = ref.watch(activityListProvider(q));
    return AsyncBody<PagedList<ActivityCard>>(
      value: list,
      onRetry: () => ref.invalidate(activityListProvider(q)),
      isEmpty: (d) => d.items.isEmpty,
      empty: EmptyState(
        icon: Icons.interests_outlined,
        title: inCharge ? 'Nothing in your charge' : 'No activities found',
        message: inCharge ? 'Activities you are in charge of show up here.' : 'Try another search or clear a filter.',
        compact: true,
      ),
      data: (d) => RefreshScroll(
        onRefresh: () async {
          ref.invalidate(activityListProvider(q));
          ref.invalidate(activitiesOverviewProvider);
          try {
            await ref.read(activityListProvider(q).future);
          } catch (_) {}
        },
        children: [
          if (inCharge && overview != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: StatRow(
                children: [
                  StatTile(label: 'Activities', numeric: overview.total, icon: Icons.interests_outlined),
                  StatTile(label: 'Students', numeric: overview.students, icon: Icons.groups_outlined),
                  StatTile(label: 'Sessions this week', numeric: overview.sessionsThisWeek, icon: Icons.event_outlined),
                ],
              ),
            ),
          for (final a in d.items)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.sm),
              child: ActivityTile(card: a, showStaffCounts: access.canManageSome, onTap: () => context.push(ActivityRoutes.detail(a.id))),
            ),
          LoadMoreFooter(paged: d, onMore: () => ref.read(activityListProvider(q).notifier).loadMore()),
        ],
      ),
    );
  }

  // ── requests ─────────────────────────────────────────────────────────────────

  Widget _requests() {
    final RequestsQuery q = (status: _requestStatus, activityId: null);
    final list = ref.watch(activityRequestsProvider(q));
    return Column(
      children: [
        FilterChips<String>(
          options: const ['pending', 'waitlisted'],
          selected: _requestStatus,
          onSelected: (s) => setState(() => _requestStatus = s),
          labelOf: (s) => s == 'pending' ? 'Waiting for a decision' : 'Waiting lists',
        ),
        Expanded(
          child: AsyncBody<CursorList<ActivityRequest>>(
            value: list,
            onRetry: () => ref.invalidate(activityRequestsProvider(q)),
            isEmpty: (d) => d.items.isEmpty,
            empty: EmptyState(icon: Icons.inbox_outlined, title: _requestStatus == 'pending' ? 'No requests waiting' : 'Nobody is on a waiting list', compact: true),
            data: (d) => RefreshScroll(
              onRefresh: () async {
                ref.invalidate(activityRequestsProvider(q));
                try {
                  await ref.read(activityRequestsProvider(q).future);
                } catch (_) {}
              },
              children: [
                for (final r in d.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: RequestCard(
                      request: r,
                      onChanged: () => refreshActivities(ref, activityId: r.activityId),
                    ),
                  ),
                CursorFooter(list: d, onMore: () => ref.read(activityRequestsProvider(q).notifier).loadMore()),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── achievements ─────────────────────────────────────────────────────────────

  Widget _achievements() {
    const AchievementQuery q = (activityId: null, studentId: null);
    final list = ref.watch(achievementsProvider(q));
    return Column(
      children: [
        FilterChips<bool>(options: const [false, true], selected: _wholeSchool, onSelected: (v) => setState(() => _wholeSchool = v), labelOf: (v) => v ? 'Whole school' : 'Mine'),
        Expanded(
          child: AsyncBody<CursorList<Achievement>>(
            value: list,
            onRetry: () => ref.invalidate(achievementsProvider(q)),
            data: (d) {
              final shown = _wholeSchool ? d.items : d.items.where((a) => a.mine).toList();
              if (shown.isEmpty) {
                return EmptyState(
                  icon: Icons.emoji_events_outlined,
                  title: _wholeSchool ? 'Nothing announced yet' : 'No achievements yet',
                  message: _wholeSchool ? null : 'Awards and results from your activities show up here.',
                  compact: true,
                );
              }
              return RefreshScroll(
                onRefresh: () async {
                  ref.invalidate(achievementsProvider(q));
                  try {
                    await ref.read(achievementsProvider(q).future);
                  } catch (_) {}
                },
                children: [
                  for (final a in shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.sm),
                      child: AchievementTile(achievement: a, onTap: () => context.push(ActivityRoutes.detail(a.activityId))),
                    ),
                  CursorFooter(list: d, onMore: () => ref.read(achievementsProvider(q).notifier).loadMore()),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MineTile extends StatelessWidget {
  const _MineTile({required this.item});
  final MyActivity item;

  @override
  Widget build(BuildContext context) {
    final m = item;
    final a = m.activity;
    final next = m.nextSession;
    return AppCard(
      onTap: () => context.push(ActivityRoutes.detail(a.id)),
      padding: const EdgeInsets.all(Gaps.md),
      semanticLabel: '${a.name}, ${m.status.label}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ActivityCover(url: a.coverUrl, category: a.categoryName),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                Text([a.categoryName, a.scheduleText].where((e) => e.isNotEmpty).join('  ·  '), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                const SizedBox(height: Gaps.xs),
                Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  children: [
                    StatusChip(m.status == ParticipantStatus.waitlisted && m.waitlistPosition != null ? 'Waiting list: ${m.waitlistPosition}' : m.status.label, tone: participantTone(m.status)),
                    if (m.status == ParticipantStatus.active && m.sessionsMarked > 0) StatusChip('Attended ${m.sessionsAttended} of ${m.sessionsMarked}', tone: StatusTone.neutral),
                    if (m.achievementCount > 0) StatusChip(plural(m.achievementCount, 'award'), tone: StatusTone.accent, icon: Icons.emoji_events_outlined),
                  ],
                ),
                if (next != null && m.status == ParticipantStatus.active)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.xs),
                    child: Text('Next: ${sessionLine(next)}', style: context.text.bodySmall),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A join request or waiting-list row with its decision buttons. Approve and reject are the server's rules: a waiting list row has no buttons.
class RequestCard extends ConsumerWidget {
  const RequestCard({super.key, required this.request, required this.onChanged});
  final ActivityRequest request;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = request;
    final p = r.participant;
    final pending = p.status == ParticipantStatus.pending;
    Future<void> decide(bool approve) async {
      final repo = ref.read(activitiesRepositoryProvider);
      if (!approve) {
        final ok = await confirmAction(context, title: 'Reject ${p.studentName}?', message: 'The family is told it was not accepted, without a reason.', confirmLabel: 'Reject', destructive: true);
        if (!ok || !context.mounted) return;
      }
      ParticipantStatus? out;
      final ok = await runWrite(
        context,
        ref,
        () async => out = approve ? await repo.approve(r.activityId, p.id) : await repo.reject(r.activityId, p.id),
        success: approve ? null : '${p.studentName} was not accepted.',
      );
      if (ok) {
        if (approve && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(out == ParticipantStatus.waitlisted ? '${p.studentName} is on the waiting list: the activity is full.' : '${p.studentName} joined ${r.activityName}.')),
          );
        }
        onChanged();
      } else {
        onChanged();
      }
    }

    return AppCard(
      padding: const EdgeInsets.all(Gaps.md),
      onTap: () => context.push(ActivityRoutes.detail(r.activityId)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChipLine(
            chip: StatusChip(p.status == ParticipantStatus.waitlisted && p.waitlistPosition != null ? 'Number ${p.waitlistPosition}' : p.status.label, tone: participantTone(p.status)),
            child: Text(p.studentName, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
          ),
          Text([p.className, r.activityName, if (p.requestedAt != null) 'asked ${fmtShort(p.requestedAt!)}'].where((e) => e.isNotEmpty).join('  ·  '), style: context.text.bodySmall),
          Text(r.capacity == 0 ? '${r.enrolled} joined' : '${r.enrolled} of ${r.capacity} places taken', style: context.text.bodySmall),
          if (pending) ...[
            const SizedBox(height: Gaps.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => decide(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      foregroundColor: context.tokens.danger,
                      side: BorderSide(color: context.tokens.danger.withValues(alpha: .5)),
                    ),
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: Gaps.sm),
                Expanded(
                  child: PrimaryButton(label: 'Approve', onPressed: () => decide(true)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
