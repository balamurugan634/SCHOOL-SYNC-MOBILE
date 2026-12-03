import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../workspace/write_action.dart';
import 'complaint_models.dart';
import 'complaint_providers.dart';
import 'complaint_routes.dart';
import 'complaint_widgets.dart';

/// The handler queue (`complaints:manage` at school scope): the numbers on top, filters, and every complaint that is not about the viewer
/// and not raised by them. Anyone else who reaches this route is shown "No access" (the API answers 403 as well).
class ComplaintQueueScreen extends ConsumerStatefulWidget {
  const ComplaintQueueScreen({super.key});

  @override
  ConsumerState<ComplaintQueueScreen> createState() => _ComplaintQueueScreenState();
}

class _ComplaintQueueScreenState extends ConsumerState<ComplaintQueueScreen> {
  ComplaintQueueFilter _filter = ComplaintQueueFilter.initial;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _set(ComplaintQueueFilter f) => setState(() => _filter = f);

  void _typed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _set(_filter.copyWith(q: v.trim()));
    });
  }

  Future<void> _acknowledge(ComplaintHandlerItem c) async {
    await runWrite(
      context,
      ref,
      () async {
        await ref.read(complaintActionsProvider).patch(c.id, status: ComplaintStatus.acknowledged);
      },
      success: 'Acknowledged. The family has been told.',
      onError: (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(complaintError(e))));
      },
    );
  }

  Future<void> _moreFilters(List<ComplaintCategory> categories) async {
    final next = await showAppSheet<ComplaintQueueFilter>(context, builder: (_) => _FilterSheet(filter: _filter, categories: categories));
    if (next != null) _set(next);
  }

  @override
  Widget build(BuildContext context) {
    final canHandle = ref.watch(canHandleComplaintsProvider);
    if (!canHandle) {
      return Scaffold(
        appBar: AppBar(title: const Text('Complaints')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Handling complaints needs the principal or administrator role. Ask the school office if you think this is a mistake.'),
      );
    }
    final provider = complaintQueueProvider(_filter);
    final v = ref.watch(provider);
    final overview = ref.watch(complaintOverviewProvider);
    final config = ref.watch(complaintConfigProvider).value;
    Future<void> refresh() async {
      ref.invalidate(provider);
      ref.invalidate(complaintOverviewProvider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    final f = _filter;
    final list = v.value;
    final top = _Top(overview: overview, filter: f, onFilter: _set, onSearch: _typed, onMore: () => _moreFilters(config?.categories ?? const []));
    // The header stays mounted while the list under it changes (so the search box keeps its text and focus).
    final Widget body;
    if (list != null && list.items.isNotEmpty) {
      body = Column(
        key: const ValueKey('data'),
        children: [
          for (final c in list.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: ComplaintQueueCard(c, onAcknowledge: () => _acknowledge(c))),
          CursorFooter(list: list, onMore: () => ref.read(provider.notifier).loadMore()),
        ],
      );
    } else if (list != null) {
      body = EmptyState(
        key: const ValueKey('empty'),
        illo: f.narrowed ? Illo.noResults : Illo.emptyGeneric,
        compact: true,
        title: f.narrowed ? 'No complaints match these filters' : (f.status == 'active' ? 'Nothing is waiting for you' : 'No complaints here'),
        message: f.narrowed ? 'Try clearing a filter.' : (f.status == 'active' ? 'New complaints from students, families and staff appear here, and you are told when one arrives.' : 'Resolved and closed complaints appear here.'),
        actionLabel: f.narrowed ? 'Clear filters' : null,
        onAction: () => _set(ComplaintQueueFilter(status: f.status)),
      );
    } else if (v.hasError) {
      body = ErrorState(key: const ValueKey('error'), error: v.error!, onRetry: refresh, compact: true);
    } else {
      body = const SkeletonList(key: ValueKey('loading'), count: 4, padding: EdgeInsets.zero);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Complaints')),
      body: RefreshScroll(
        onRefresh: refresh,
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
        children: [top, const SizedBox(height: Gaps.sm), body],
      ),
    );
  }
}

/// The cards, the status switch and the quick filters above the list.
class _Top extends StatelessWidget {
  const _Top({required this.overview, required this.filter, required this.onFilter, required this.onSearch, required this.onMore});
  final AsyncValue<ComplaintOverview> overview;
  final ComplaintQueueFilter filter;
  final ValueChanged<ComplaintQueueFilter> onFilter;
  final ValueChanged<String> onSearch;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = overview.value;
    final f = filter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatRow(
          children: [
            StatTile(label: 'Open', numeric: o?.active, caption: o == null ? null : '${o.mine} with you', icon: Icons.inbox_outlined, color: t.chart[0], onTap: () => onFilter(const ComplaintQueueFilter())),
            StatTile(label: 'Not assigned', numeric: o?.unassigned, icon: Icons.person_off_outlined, color: t.chart[3], onTap: () => onFilter(const ComplaintQueueFilter(assignee: 'unassigned'))),
          ],
        ),
        const SizedBox(height: Gaps.sm),
        StatRow(
          children: [
            StatTile(label: 'Overdue', numeric: o?.overdue, caption: o == null ? null : (o.overdue > 0 ? '${o.overdueFirstResponse} need a first reply' : 'All on time'), icon: Icons.schedule_rounded, color: o != null && o.overdue > 0 ? t.danger : t.chart[1], onTap: () => onFilter(const ComplaintQueueFilter(overdue: true))),
            StatTile(label: 'Urgent', numeric: o?.urgent, icon: Icons.priority_high_rounded, color: t.danger, onTap: () => onFilter(const ComplaintQueueFilter(priority: ComplaintPriority.urgent))),
          ],
        ),
        if (o != null && (o.avgFirstResponseHours != null || o.satisfactionCount > 0))
          Padding(
            padding: const EdgeInsets.only(top: Gaps.sm),
            child: Text(
              [
                if (o.avgFirstResponseHours != null) 'First reply in ${_hours(o.avgFirstResponseHours!)} on average (90 days)',
                if (o.satisfactionAverage != null) 'Satisfaction ${o.satisfactionAverage!.toStringAsFixed(1)} / 5 (${plural(o.satisfactionCount, 'rating')})',
              ].join('  ·  '),
              style: context.text.bodySmall?.copyWith(color: t.textSecondary),
            ),
          ),
        const SizedBox(height: Gaps.md),
        AppSearchField(hint: 'Number or title', onChanged: onSearch),
        const SizedBox(height: Gaps.xs),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final (s, label) in const [('active', 'Open'), ('done', 'Resolved and closed'), ('all', 'All')]) Padding(padding: const EdgeInsets.only(right: Gaps.sm), child: AppChip(label: label, selected: f.status == s, onTap: () => onFilter(f.copyWith(status: s)))),
              Padding(padding: const EdgeInsets.only(right: Gaps.sm), child: AppChip(label: 'Mine', selected: f.assignee == 'me', onTap: () => onFilter(f.copyWith(assignee: f.assignee == 'me' ? null : 'me')))),
              Padding(padding: const EdgeInsets.only(right: Gaps.sm), child: AppChip(label: 'Overdue', icon: Icons.schedule_rounded, selected: f.overdue, onTap: () => onFilter(f.copyWith(overdue: !f.overdue)))),
              AppChip(label: 'Filters', icon: Icons.tune_rounded, selected: f.categoryId != null || f.priority != null || f.sortOldest || (f.assignee != null && f.assignee != 'me'), onTap: onMore),
            ],
          ),
        ),
      ],
    );
  }

  static String _hours(double h) => h < 1 ? '${(h * 60).round().clamp(1, 59)} min' : (h < 48 ? '${h.toStringAsFixed(1)} h' : '${(h / 24).toStringAsFixed(1)} days');
}

/// One complaint in the queue: what it is, who raised it, whose it is and how late it is. Open ones can be acknowledged in one tap.
class ComplaintQueueCard extends StatelessWidget {
  const ComplaintQueueCard(this.c, {super.key, this.onAcknowledge});
  final ComplaintHandlerItem c;
  final VoidCallback? onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final who = [c.raisedBy.label, c.number].join('  ·  ');
    final meta = [c.categoryName, if (c.about != null) 'About ${c.about!.name}', c.assignedTo == null ? 'Not assigned' : 'With ${c.assignedTo!.name}'].join('  ·  ');
    return AppCard(
      onTap: () => context.push(ComplaintRoutes.detail(c.id)),
      semanticLabel: '${c.subject}. ${c.statusLabel}. Open',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(c.subject, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium)),
              const SizedBox(width: Gaps.sm),
              ComplaintStatusChip(c),
            ],
          ),
          const SizedBox(height: 4),
          Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
          Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
          const SizedBox(height: Gaps.sm),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [ComplaintPriorityChip(c.priority), ComplaintSlaChip(c), if (c.when != null) Text('Updated ${relativeDay(c.when!)}', style: context.text.labelSmall?.copyWith(color: t.textSecondary))],
          ),
          if (c.needsAcknowledge && onAcknowledge != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: SecondaryButton(label: 'Acknowledge', icon: Icons.thumb_up_alt_outlined, onPressed: onAcknowledge)),
        ],
      ),
    );
  }
}

/// Priority, category, "handled by" and the order of the list.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.categories});
  final ComplaintQueueFilter filter;
  final List<ComplaintCategory> categories;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ComplaintQueueFilter _f = widget.filter;

  @override
  Widget build(BuildContext context) {
    final f = _f;
    return SheetFrame(
      title: 'Filters',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Priority', style: context.text.labelMedium),
          Wrap(
            spacing: Gaps.sm,
            children: [
              AppChip(label: 'Any', selected: f.priority == null, onTap: () => setState(() => _f = f.copyWith(priority: null))),
              for (final p in ComplaintPriority.values) AppChip(label: p.label, selected: f.priority == p, onTap: () => setState(() => _f = f.copyWith(priority: p))),
            ],
          ),
          if (widget.categories.isNotEmpty) ...[
            const SizedBox(height: Gaps.md),
            Text('Category', style: context.text.labelMedium),
            Wrap(
              spacing: Gaps.sm,
              children: [
                AppChip(label: 'Any', selected: f.categoryId == null, onTap: () => setState(() => _f = f.copyWith(categoryId: null))),
                for (final c in widget.categories) AppChip(label: c.name, selected: f.categoryId == c.id, onTap: () => setState(() => _f = f.copyWith(categoryId: c.id))),
              ],
            ),
          ],
          const SizedBox(height: Gaps.md),
          Text('Handled by', style: context.text.labelMedium),
          Wrap(
            spacing: Gaps.sm,
            children: [
              AppChip(label: 'Anyone', selected: f.assignee == null, onTap: () => setState(() => _f = f.copyWith(assignee: null))),
              AppChip(label: 'Me', selected: f.assignee == 'me', onTap: () => setState(() => _f = f.copyWith(assignee: 'me'))),
              AppChip(label: 'Nobody yet', selected: f.assignee == 'unassigned', onTap: () => setState(() => _f = f.copyWith(assignee: 'unassigned'))),
            ],
          ),
          const SizedBox(height: Gaps.md),
          Text('Order', style: context.text.labelMedium),
          Wrap(
            spacing: Gaps.sm,
            children: [
              AppChip(label: 'Latest activity', selected: !f.sortOldest, onTap: () => setState(() => _f = f.copyWith(sortOldest: false))),
              AppChip(label: 'Waiting longest', selected: f.sortOldest, onTap: () => setState(() => _f = f.copyWith(sortOldest: true))),
            ],
          ),
          const SizedBox(height: Gaps.lg),
          PrimaryButton(label: 'Show these', onPressed: () => Navigator.of(context).pop(_f)),
        ],
      ),
    );
  }
}
