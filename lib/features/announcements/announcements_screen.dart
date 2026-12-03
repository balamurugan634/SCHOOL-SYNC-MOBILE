import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/announcements.dart';
import '../../router/routes_shared.dart';
import '../learner/screen_frame.dart';
import 'announcements_providers.dart';

/// Notices from the school: newest first, grouped by day, filter to unread.
class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  ConsumerState<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  bool _unread = false;

  @override
  Widget build(BuildContext context) {
    final provider = announcementsProvider(_unread);
    final v = ref.watch(provider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return ScreenFrame(
      title: 'Announcements',
      showChild: false,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xs),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: Gaps.sm,
                children: [
                  AppChip(label: 'All', selected: !_unread, onTap: () => setState(() => _unread = false)),
                  AppChip(label: 'Unread', icon: Icons.mark_email_unread_outlined, selected: _unread, onTap: () => setState(() => _unread = true)),
                ],
              ),
            ),
          ),
          Expanded(
            child: AsyncBody<PagedList<Announcement>>(
              value: v,
              onRetry: refresh,
              loading: const _AnnouncementsSkeleton(),
              isEmpty: (p) => p.items.isEmpty,
              empty: EmptyState(illo: _unread ? Illo.noResults : Illo.emptyNotifications, title: _unread ? 'Nothing unread' : 'No announcements', message: _unread ? 'You have read everything.' : 'Notices from your school will appear here.'),
              data: (p) => RefreshScroll(
                onRefresh: refresh,
                children: [
                  ...Staggered.wrap(_grouped(p.items), once: 'announcements-$_unread'),
                  LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The cards with a small day header before each new day (the list is already newest first).
  static List<Widget> _grouped(List<Announcement> items) {
    final out = <Widget>[];
    String? last;
    for (final a in items) {
      final day = a.publishAt == null ? 'Earlier' : relativeDay(a.publishAt!.toLocal());
      if (day != last) {
        out.add(SectionHeader(title: day, padding: EdgeInsets.fromLTRB(4, out.isEmpty ? Gaps.xs : Gaps.lg, 4, Gaps.sm)));
        last = day;
      }
      out.add(Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: AnnouncementCard(a)));
    }
    return out;
  }
}

class _AnnouncementsSkeleton extends StatelessWidget {
  const _AnnouncementsSkeleton();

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
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonCard(lines: 2, leading: SkeletonLeading.tile)),
          ],
        ),
      ),
    ),
  );
}

/// One announcement: a tinted tile (red for urgent, amber for important), title with an unread dot, a two-line preview, who and when.
class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard(this.a, {super.key});
  final Announcement a;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hue = a.urgent ? t.danger : (a.important ? t.warning : t.brand.bright);
    final unread = !a.read;
    final preview = a.body.replaceAll(RegExp(r'\s+'), ' ').trim();
    final meta = [if (a.authorName != null) a.authorName!, if (a.publishAt != null) fmtTime(a.publishAt!.toLocal())].join('  ·  ');
    final label = [if (unread) 'Unread', a.title, if (a.urgent) 'Urgent' else if (a.important) 'Important', if (a.needsAck) 'Needs reply', preview, meta].join('. ');
    return AppCard(
      onTap: () => context.push(SharedRoutes.announcementDetail(a.id)),
      semanticLabel: label,
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon: a.urgent ? Icons.priority_high_rounded : Icons.campaign_rounded, color: hue),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: unread ? FontWeight.w700 : FontWeight.w600))),
                      if (unread) Padding(padding: const EdgeInsets.only(left: Gaps.sm, top: 6), child: Container(width: 9, height: 9, decoration: BoxDecoration(color: t.brand.solid, shape: BoxShape.circle))),
                    ],
                  ),
                  if (preview.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall)),
                  if (a.urgent || a.important || a.needsAck)
                    Padding(
                      padding: const EdgeInsets.only(top: Gaps.sm),
                      child: Wrap(
                        spacing: Gaps.xs,
                        runSpacing: Gaps.xs,
                        children: [
                          if (a.urgent) const StatusChip('Urgent', tone: StatusTone.danger) else if (a.important) const StatusChip('Important', tone: StatusTone.warning),
                          if (a.needsAck) const StatusChip('Needs reply', tone: StatusTone.accent),
                        ],
                      ),
                    ),
                  if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelSmall?.copyWith(color: t.textTertiary))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
