import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/util/format.dart';
import '../../data/models/birthdays.dart';
import '../../data/repositories/birthdays_repository.dart';

/// Birthdays in the next 7 days. Loaded only when the card is built (the home list builds it lazily), and `null` when the
/// person may not see birthdays (403) so the card simply is not there.
final birthdaysThisWeekProvider = FutureProvider.autoDispose<BirthdaysResponse?>((ref) async {
  try {
    return await ref.watch(birthdaysRepositoryProvider).thisWeek();
  } catch (e) {
    final k = AppException.from(e).kind;
    if (k == ErrorKind.forbidden || k == ErrorKind.notFound) return null;
    rethrow;
  }
});

/// "Birthdays this week" for the teacher and management homes. Hidden while loading, on any error, when the school turned
/// birthdays off and when nobody has one; shows only a name, a class or role and the day (never an age).
class BirthdaysCard extends ConsumerStatefulWidget {
  const BirthdaysCard({super.key, this.collapsedCount = 5});
  final int collapsedCount;

  @override
  ConsumerState<BirthdaysCard> createState() => _BirthdaysCardState();
}

class _BirthdaysCardState extends ConsumerState<BirthdaysCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(birthdaysThisWeekProvider).value;
    if (r == null || !r.enabled || r.items.isEmpty) return const SizedBox.shrink();
    final items = _all ? r.items : r.items.take(widget.collapsedCount).toList();
    final more = r.items.length - items.length;
    final todayCount = r.items.where((b) => b.isToday).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.md),
      child: Semantics(
        container: true,
        label: 'Birthdays this week. ${plural(r.items.length, 'birthday')}${todayCount > 0 ? ', $todayCount today' : ''}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'Birthdays this week', padding: EdgeInsets.fromLTRB(0, Gaps.xl, 0, Gaps.sm)),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, b) in items.indexed) ...[if (i > 0) const Divider(height: 1), _BirthdayRow(b)],
                  if (more > 0 || _all && r.items.length > widget.collapsedCount) ...[
                    const Divider(height: 1),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: context.tokens.brand.ink), onPressed: () => setState(() => _all = !_all), child: Text(_all ? 'Show fewer' : 'Show $more more')),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BirthdayRow extends StatelessWidget {
  const _BirthdayRow(this.b);
  final Birthday b;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final when = b.isToday ? 'Today' : relativeDay(b.date);
    return Semantics(
      container: true,
      label: '${b.name}${b.label == null ? '' : ', ${b.label}'}, birthday ${b.isToday ? 'today' : 'on ${fmtDayLong(b.date)}'}',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              IconTile(icon: Icons.cake_rounded, color: b.isToday ? t.accentBright : t.chart[4], size: 36, iconSize: 20),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                    if (b.label != null) Text(b.label!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              if (b.isToday) const StatusChip('Today', tone: StatusTone.accent) else Text(when, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
