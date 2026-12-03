import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/json.dart' show Attachment;
import '../workspace/workspace.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_providers.dart';
import 'activity_repository.dart';
import 'activity_widgets.dart';

/// The achievements of one activity for the staff in charge: the list, "Add an achievement", and one-tap announce to the school.
class AchievementsView extends ConsumerWidget {
  const AchievementsView({super.key, required this.card});
  final ActivityCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AchievementQuery q = (activityId: card.id, studentId: null);
    final list = ref.watch(achievementsProvider(q));
    final readOnly = ref.watch(readOnlyProvider);
    Future<void> add() async {
      final ok = await showAppSheet<bool>(context, builder: (_) => AchievementSheet(card: card));
      if (ok == true) refreshActivities(ref, activityId: card.id);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: readOnly ? null : add, icon: const Icon(Icons.add_rounded), label: const Text('Add an achievement')),
          ),
        ),
        Expanded(
          child: AsyncBody<CursorList<Achievement>>(
            value: list,
            onRetry: () => ref.invalidate(achievementsProvider(q)),
            isEmpty: (d) => d.items.isEmpty,
            empty: const EmptyState(icon: Icons.emoji_events_outlined, title: 'No achievements yet', message: 'Record a competition, performance or award.', compact: true),
            data: (d) => RefreshScroll(
              onRefresh: () async {
                ref.invalidate(achievementsProvider(q));
                try {
                  await ref.read(achievementsProvider(q).future);
                } catch (_) {}
              },
              children: [
                for (final a in d.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: AchievementTile(
                      achievement: a,
                      showActivity: false,
                      trailing: a.announced
                          ? null
                          : IconButton(
                              tooltip: 'Announce to the school',
                              onPressed: readOnly
                                  ? null
                                  : () async {
                                      final yes = await confirmAction(
                                        context,
                                        title: 'Announce "${a.title}"?',
                                        message: 'It is posted as an announcement and everyone at the school is told. All students can then see the names.',
                                        confirmLabel: 'Announce',
                                      );
                                      if (!yes || !context.mounted) return;
                                      final ok = await runWrite(context, ref, () async => await ref.read(activitiesRepositoryProvider).announce(card.id, a.id), success: 'Announced to the school.');
                                      if (ok) refreshActivities(ref, activityId: card.id);
                                    },
                              icon: const Icon(Icons.campaign_outlined),
                            ),
                    ),
                  ),
                CursorFooter(list: d, onMore: () => ref.read(achievementsProvider(q).notifier).loadMore()),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Record an achievement: title, level, date, result and position, the members who took part, optional photos, and "announce to the school".
class AchievementSheet extends ConsumerStatefulWidget {
  const AchievementSheet({super.key, required this.card});
  final ActivityCard card;
  @override
  ConsumerState<AchievementSheet> createState() => _AchievementSheetState();
}

class _AchievementSheetState extends ConsumerState<AchievementSheet> {
  final _title = TextEditingController();
  final _result = TextEditingController();
  final _position = TextEditingController();
  final _venue = TextEditingController();
  ActivityLevel _level = ActivityLevel.school;
  DateTime? _date = appNow();
  final Set<String> _students = {};
  bool _announce = false;
  List<Attachment> _photos = const [];
  bool _uploading = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _result.dispose();
    _position.dispose();
    _venue.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final problem = validateAchievement(title: _title.text, date: _date, participants: _students.length, position: _position.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await runWrite(
      context,
      ref,
      () async => await ref
          .read(activitiesRepositoryProvider)
          .createAchievement(
            widget.card.id,
            title: _title.text,
            level: _level,
            date: _date!,
            studentIds: _students.toList(),
            venue: _venue.text,
            result: _result.text,
            position: int.tryParse(_position.text.trim()),
            announce: _announce,
            photoFileIds: [for (final p in _photos) p.fileId],
          ),
      success: 'Achievement recorded. The families are told.',
      onError: (e) => setState(() => _error = friendlyError(e)),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final MembersQuery q = (activityId: widget.card.id, status: 'current');
    final members = ref.watch(membersProvider(q));
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SheetFrame(
        title: 'Add an achievement',
        subtitle: widget.card.name,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Gaps.sm),
            TextField(
              controller: _title,
              maxLength: 160,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What was it?', hintText: 'District inter-school chess'),
            ),
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.xs,
              children: [for (final l in ActivityLevel.values) AppChip(label: l.label, selected: _level == l, onTap: () => setState(() => _level = l))],
            ),
            const SizedBox(height: Gaps.md),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await pickDay(context, initial: _date, firstDate: DateTime(appNow().year - 2), lastDate: appNow());
                if (d != null) setState(() => _date = d);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text(_date == null ? 'Pick the date' : fmtDayLong(_date!)),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            ),
            const SizedBox(height: Gaps.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _result,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Result', hintText: 'Winner'),
                  ),
                ),
                const SizedBox(width: Gaps.sm),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _position,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Position'),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _venue,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Where (optional)'),
            ),
            const SizedBox(height: Gaps.sm),
            Text('Who took part? (${_students.length} chosen)', style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
            members.when(
              data: (d) => d.items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: Gaps.sm),
                      child: Text('The activity has no members yet.'),
                    )
                  : Column(
                      children: [
                        for (final p in d.items)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: _students.contains(p.studentId),
                            onChanged: (v) => setState(() => v == true ? _students.add(p.studentId) : _students.remove(p.studentId)),
                            title: Text(p.studentName),
                            subtitle: p.className.isEmpty ? null : Text(p.className),
                          ),
                      ],
                    ),
              loading: () => const LinearProgressIndicator(minHeight: 3),
              error: (_, _) => const Text('Could not load the members.'),
            ),
            const SizedBox(height: Gaps.sm),
            AttachmentEditor(
              purpose: 'activity',
              label: 'Photos (optional)',
              max: 6,
              allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
              attachments: _photos,
              enabled: !_busy,
              onChanged: (v) => setState(() => _photos = v),
              onBusyChanged: (b) => setState(() => _uploading = b),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Announce to the whole school'),
              subtitle: const Text('Posts an announcement and tells everyone'),
              value: _announce,
              onChanged: (v) => setState(() => _announce = v),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.sm),
                child: InfoBanner(tone: BannerTone.danger, message: _error!),
              ),
            const SizedBox(height: Gaps.md),
            PrimaryButton(label: 'Save achievement', loading: _busy, onPressed: _uploading ? null : _go),
          ],
        ),
      ),
    );
  }
}
