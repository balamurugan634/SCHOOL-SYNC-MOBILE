import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_providers.dart';

StatusTone participantTone(ParticipantStatus s) => switch (s) {
  ParticipantStatus.active => StatusTone.success,
  ParticipantStatus.pending || ParticipantStatus.waitlisted => StatusTone.warning,
  ParticipantStatus.rejected || ParticipantStatus.removed => StatusTone.danger,
  ParticipantStatus.left => StatusTone.neutral,
};

StatusTone activityTone(ActivityStatus s) => switch (s) {
  ActivityStatus.open => StatusTone.success,
  ActivityStatus.running => StatusTone.info,
  ActivityStatus.draft => StatusTone.warning,
  ActivityStatus.closed => StatusTone.neutral,
};

IconData categoryIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('sport')) return Icons.sports_soccer_outlined;
  if (n.contains('music')) return Icons.music_note_outlined;
  if (n.contains('dance')) return Icons.nightlife_outlined;
  if (n.contains('art')) return Icons.palette_outlined;
  if (n.contains('science')) return Icons.science_outlined;
  if (n.contains('social')) return Icons.volunteer_activism_outlined;
  if (n.contains('scout') || n.contains('ncc')) return Icons.hiking_rounded;
  return Icons.interests_outlined;
}

/// The cover of an activity (fetched with the person's login), or the category icon when there is none.
class ActivityCover extends ConsumerWidget {
  const ActivityCover({super.key, required this.url, required this.category, this.size = 56});
  final String? url;
  final String category;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final fallback = IconTile(icon: categoryIcon(category), size: size);
    if (url == null || url!.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.md),
      child: SizedBox(
        width: size,
        height: size,
        child: ref
            .watch(activityImageProvider(url!))
            .when(
              data: (b) => Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback),
              loading: () => ColoredBox(color: t.sunken),
              error: (_, _) => fallback,
            ),
      ),
    );
  }
}

/// One activity in the catalogue.
class ActivityTile extends StatelessWidget {
  const ActivityTile({super.key, required this.card, this.onTap, this.showStaffCounts = false});
  final ActivityCard card;
  final VoidCallback? onTap;

  /// Staff: "3 waiting" next to the places.
  final bool showStaffCounts;

  @override
  Widget build(BuildContext context) {
    final a = card;
    final my = a.my;
    final tone = my?.status != null ? participantTone(my!.status!) : (a.full ? StatusTone.warning : activityTone(a.status));
    final places = a.unlimited ? '${a.enrolled} joined' : '${a.enrolled} of ${a.capacity} places';
    final sub = [a.categoryName, if (a.scheduleText.isNotEmpty) a.scheduleText].where((e) => e.isNotEmpty).join('  ·  ');
    return AppCard(
      onTap: onTap,
      semanticLabel: '${a.name}, $sub, ${cardStatusText(a)}',
      padding: const EdgeInsets.all(Gaps.md),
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
                if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                const SizedBox(height: Gaps.xs),
                Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusChip(cardStatusText(a), tone: tone),
                    Text(places, style: context.text.labelSmall),
                    if (a.feeMinor > 0) Text('Fee ${formatMinor(a.feeMinor)}', style: context.text.labelSmall),
                    if (showStaffCounts && (a.pendingCount ?? 0) > 0) StatusChip('${a.pendingCount} waiting', tone: StatusTone.warning, icon: Icons.hourglass_empty_rounded),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.tokens.textTertiary),
        ],
      ),
    );
  }
}

/// "Fri 28 Nov, 4:00 pm-5:00 pm, Ground" for a session.
String sessionLine(SessionBrief s) {
  final when = s.date == null ? '' : fmtDay(s.date!);
  final time = formatTimeRange(s.startTime, s.endTime);
  return [when, if (time.isNotEmpty) time, if (s.venue != null && s.venue!.isNotEmpty) s.venue!].join(', ');
}

/// One achievement.
class AchievementTile extends StatelessWidget {
  const AchievementTile({super.key, required this.achievement, this.onTap, this.showActivity = true, this.trailing});
  final Achievement achievement;
  final VoidCallback? onTap;
  final bool showActivity;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    final names = a.participants.map((p) => p.name).take(3).join(', ');
    final more = a.participantCount > 3 ? ' and ${a.participantCount - 3} more' : '';
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Gaps.md),
      semanticLabel: '${a.title}, ${a.level.label}${a.resultText.isEmpty ? '' : ', ${a.resultText}'}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: Icons.emoji_events_outlined, color: context.tokens.chart[3]),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                Text([if (showActivity && a.activityName.isNotEmpty) a.activityName, if (a.date != null) fmtShort(a.date!)].join('  ·  '), style: context.text.bodySmall),
                const SizedBox(height: Gaps.xs),
                Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  children: [
                    StatusChip(a.level.label, tone: StatusTone.info),
                    if (a.resultText.isNotEmpty) StatusChip(a.resultText, tone: StatusTone.success),
                    if (a.mine) const StatusChip('You', tone: StatusTone.brand),
                    if (a.announced) const StatusChip('Announced', tone: StatusTone.neutral),
                  ],
                ),
                if (names.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.xs),
                    child: Text('$names$more', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
