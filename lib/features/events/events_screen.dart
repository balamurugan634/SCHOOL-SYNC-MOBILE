import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/events.dart';
import '../../router/routes_shared.dart';
import '../learner/screen_frame.dart';
import 'date_badge.dart';
import 'events_providers.dart';

/// School events and holidays. Events that need a reply (registration or consent) are flagged.
class EventsScreen extends ConsumerStatefulWidget {
  const EventsScreen({super.key});

  @override
  ConsumerState<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends ConsumerState<EventsScreen> {
  bool _upcoming = true;

  @override
  Widget build(BuildContext context) {
    final provider = eventsProvider(_upcoming);
    final v = ref.watch(provider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return ScreenFrame(
      title: 'Events',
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
                  AppChip(label: 'Upcoming', icon: Icons.event_available_rounded, selected: _upcoming, onTap: () => setState(() => _upcoming = true)),
                  AppChip(label: 'Past', icon: Icons.history_rounded, selected: !_upcoming, onTap: () => setState(() => _upcoming = false)),
                ],
              ),
            ),
          ),
          Expanded(
            child: AsyncBody<PagedList<SchoolEvent>>(
              value: v,
              onRetry: refresh,
              loading: const _EventsSkeleton(),
              isEmpty: (p) => p.items.isEmpty,
              empty: EmptyState(
                illo: Illo.emptyEvents,
                title: _upcoming ? 'No upcoming events' : 'No past events',
                message: _upcoming ? 'Events and holidays will appear here when the school adds them.' : null,
              ),
              data: (p) => RefreshScroll(
                onRefresh: refresh,
                children: [
                  ...Staggered.wrap([
                    for (final e in p.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gaps.md),
                        child: EventRow(e),
                      ),
                  ], once: 'events-$_upcoming'),
                  LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Three card-shaped bones: the header band and the text under it.
class _EventsSkeleton extends StatelessWidget {
  const _EventsSkeleton();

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
            Padding(
              padding: EdgeInsets.only(bottom: Gaps.md),
              child: Shimmer(child: SkeletonBox(height: 176, radius: Radii.lg)),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: Gaps.md),
              child: Shimmer(child: SkeletonBox(height: 176, radius: Radii.lg)),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: Gaps.md),
              child: Shimmer(child: SkeletonBox(height: 176, radius: Radii.lg)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The hue and icon an event kind wears when it has no picture.
(Color, IconData) eventLook(SchoolSyncTheme t, SchoolEvent e) => switch (e.kind) {
  'holiday' => (t.success, Icons.beach_access_rounded),
  'working_day' => (t.infoBlue, Icons.event_available_rounded),
  'exam' => (t.warning, Icons.edit_note_rounded),
  'ptm' => (t.chart[3], Icons.groups_rounded),
  'sports' => (t.chart[1], Icons.sports_soccer_rounded),
  'event' => (t.brand.bright, Icons.celebration_rounded),
  _ => (t.chart[4], Icons.event_rounded),
};

/// An event card: a soft tinted header (date badge and a big category icon, as there is no picture), then title, when, where and chips.
class EventRow extends StatelessWidget {
  const EventRow(this.e, {super.key});
  final SchoolEvent e;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final multi = e.endDate.isAfter(e.startDate);
    final (hue, icon) = eventLook(t, e);
    final tint = Tint(hue);
    final when = multi ? '${fmtShort(e.startDate)} to ${fmtShort(e.endDate)}' : fmtDay(e.startDate);
    final time = !e.allDay && e.startTime != null ? formatTimeRange(e.startTime, e.endTime) : null;
    final online = e.onlineMeeting?.isScheduled ?? false;
    final label = [e.title, e.kindLabel, if (e.cancelled) 'Cancelled', when, ?time, ?e.location, if (e.needsResponse) 'Reply needed', if (online) 'Online'].join('. ');
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => context.push(SharedRoutes.eventDetail(e.id)),
      semanticLabel: label,
      child: ExcludeSemantics(
        child: Opacity(
          opacity: e.cancelled ? .8 : 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 76,
                padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      tint.soft(t),
                      Color.alphaBlend(hue.withValues(alpha: t.dark ? .22 : .2), tint.soft(t)),
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    DateBadge(date: e.startDate, color: hue, onTint: true, size: 52),
                    const Spacer(),
                    Icon(icon, size: 44, color: tint.strong(t).withValues(alpha: .55)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(decoration: e.cancelled ? TextDecoration.lineThrough : null),
                    ),
                    const SizedBox(height: Gaps.xs),
                    _Meta(icon: Icons.calendar_today_rounded, text: [when, ?time].join('  ·  ')),
                    if (e.location != null) _Meta(icon: Icons.place_outlined, text: e.location!),
                    const SizedBox(height: Gaps.sm),
                    Wrap(
                      spacing: Gaps.xs,
                      runSpacing: Gaps.xs,
                      children: [
                        if (e.cancelled)
                          const StatusChip('Cancelled', tone: StatusTone.danger)
                        else
                          StatusChip(
                            e.kindLabel,
                            tone: switch (e.kind) {
                              'holiday' => StatusTone.success,
                              'working_day' => StatusTone.info,
                              _ => StatusTone.neutral,
                            },
                          ),
                        if (e.needsResponse) const StatusChip('Reply needed', tone: StatusTone.accent),
                        if (online) const OnlineChip(),
                      ],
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

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(icon, size: 14, color: t.textTertiary),
          ),
          const SizedBox(width: Gaps.sm),
          Expanded(
            child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
          ),
        ],
      ),
    );
  }
}
