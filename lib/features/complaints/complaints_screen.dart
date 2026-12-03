import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../auth/session.dart';
import 'complaint_models.dart';
import 'complaint_providers.dart';
import 'complaint_routes.dart';
import 'complaint_widgets.dart';

/// "Help & complaints" (the student's login: the whole family) and "Contact management" (staff): my complaints, open or resolved,
/// and a button to raise a new one. Nothing about who handles it, and nothing internal, is ever shown here.
class ComplaintsScreen extends ConsumerStatefulWidget {
  const ComplaintsScreen({super.key});

  @override
  ConsumerState<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends ConsumerState<ComplaintsScreen> {
  ComplaintTab _tab = ComplaintTab.active;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider.select((s) => s.me));
    if (!ComplaintAccess.canFollow(me)) {
      // Checked before anything is requested: a login without the permission would only get a 403.
      return Scaffold(
        appBar: AppBar(title: Text(ComplaintAccess.screenTitle(me))),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your login cannot raise complaints. Ask the school office if you think this is a mistake.'),
      );
    }
    final family = ComplaintAccess.isFamily(me);
    final provider = complaintsMineProvider(_tab);
    final v = ref.watch(provider);
    final config = ref.watch(complaintConfigProvider).value;
    final readOnlySite = ref.watch(sessionProvider.select((s) => s.siteInfo?.readOnly ?? false));
    final mayRaise = ComplaintAccess.canRaise(me) && !readOnlySite && (config?.enabled ?? true);
    final newLabel = family ? 'Raise a complaint' : 'New query';

    Future<void> refresh() async {
      ref.invalidate(provider);
      ref.invalidate(complaintConfigProvider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return Scaffold(
      appBar: AppBar(title: Text(ComplaintAccess.screenTitle(me))),
      floatingActionButton: mayRaise ? FloatingActionButton.extended(onPressed: () => context.push(ComplaintRoutes.newComplaint), icon: const Icon(Icons.add_rounded), label: Text(newLabel)) : null,
      body: Column(
        children: [
          if (config != null && !config.enabled)
            const Padding(
              padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
              child: InfoBanner(tone: BannerTone.warning, title: 'New complaints are switched off', message: 'You can still follow and answer the ones you already raised. For anything new, please speak to the school office.'),
            ),
          const SizedBox(height: Gaps.sm),
          FilterChips<ComplaintTab>(options: ComplaintTab.values, selected: _tab, onSelected: (t) => setState(() => _tab = t), labelOf: (t) => t.label),
          Expanded(
            child: AsyncBody<CursorList<ComplaintMineItem>>(
              value: v,
              onRetry: refresh,
              isEmpty: (l) => l.items.isEmpty,
              empty: RefreshScroll(
                onRefresh: refresh,
                children: [
                  EmptyState(
                    illo: Illo.emptyGeneric,
                    title: _tab == ComplaintTab.active ? (family ? 'Nothing open right now' : 'No open queries') : 'Nothing resolved yet',
                    message: _tab == ComplaintTab.active
                        ? (family ? 'If something is wrong or you have a question for the school, raise it here. It takes a minute and the school replies in the same place.' : 'Have a question or a problem to raise with management? Start a query and they will reply here.')
                        : 'Complaints the school has resolved will appear here.',
                    actionLabel: _tab == ComplaintTab.active && mayRaise ? newLabel : null,
                    onAction: () => context.push(ComplaintRoutes.newComplaint),
                  ),
                ],
              ),
              data: (l) => RefreshScroll(
                onRefresh: refresh,
                padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 96),
                children: [
                  ...Staggered.wrap([for (final c in l.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: ComplaintMineCard(c, config: config))], once: 'complaints-mine'),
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

/// One of my complaints in the list: the subject, the number, who it is about, the status and what to expect next.
class ComplaintMineCard extends StatelessWidget {
  const ComplaintMineCard(this.c, {super.key, this.config});
  final ComplaintMineItem c;
  final ComplaintConfig? config;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hint = respondByHint(c, config);
    final meta = [c.number, c.categoryName, if (c.about != null) 'About ${c.about!.name}'].where((e) => e.isNotEmpty).join('  ·  ');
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
          Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
          const SizedBox(height: Gaps.sm),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ComplaintPriorityChip(c.priority),
              if (c.schoolReplies > 0) StatusChip(plural(c.schoolReplies, 'reply', 'replies'), tone: StatusTone.brand, icon: Icons.chat_bubble_outline_rounded),
              if (c.status == ComplaintStatus.resolved && c.canClose) const StatusChip('Is it sorted?', tone: StatusTone.success, icon: Icons.check_circle_outline_rounded),
              if (c.status == ComplaintStatus.closed && c.canRate) const StatusChip('Rate it', tone: StatusTone.neutral, icon: Icons.star_outline_rounded),
              if (c.when != null) Text('Updated ${relativeDay(c.when!)}', style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
            ],
          ),
          if (hint != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text(hint, style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
        ],
      ),
    );
  }
}
