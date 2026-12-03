import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../data/models/chat.dart';
import '../../router/routes_chat_docs.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import '../workspace/error_copy.dart';
import '../workspace/staff_context.dart';
import '../workspace/staff_frame.dart' show PersonTile;
import 'chat_providers.dart';

/// "New message": a parent or student picks one of the child's teachers (and subject); a teacher picks a class and a student.
class ChatNewScreen extends ConsumerWidget {
  const ChatNewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfgAsync = ref.watch(chatConfigProvider);
    final cfg = cfgAsync.value;
    final Widget body;
    if (cfg == null) {
      body = cfgAsync.hasError
          ? ErrorState(
              error: cfgAsync.error!,
              onRetry: () => ref.invalidate(chatConfigProvider),
            )
          : const SkeletonList(count: 4);
    } else if (!cfg.canUse) {
      body = const EmptyState(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'Messages are not available',
        message: 'Your school has not turned messaging on for your account.',
      );
    } else {
      body = cfg.isTeacher ? const _TeacherPicker() : const _LearnerPicker();
    }
    return ScreenFrame(title: 'New message', body: body);
  }
}

// ───────────────────────────── parent / student ─────────────────────────────

class _LearnerPicker extends ConsumerWidget {
  const _LearnerPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studentId = ref.watch(learnerQueryIdProvider);
    final provider = chatLearnerContactsProvider(studentId);
    final v = ref.watch(provider);
    final isParent = ref.watch(isParentProvider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return AsyncBody<ChatLearnerContacts>(
      value: v,
      onRetry: refresh,
      isEmpty: (c) => c.teachers.isEmpty,
      empty: v.hasValue
          ? EmptyState(
              icon: Icons.person_search_outlined,
              title: 'No teachers to write to',
              message:
                  v.requireValue.reason ??
                  'The teachers of ${isParent ? 'your child' : 'your class'} will show up here once the timetable is set.',
            )
          : const SizedBox.shrink(),
      data: (c) => RefreshScroll(
        onRefresh: refresh,
        children: [
          if (!c.canStart)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: InfoBanner(
                tone: BannerTone.warning,
                icon: Icons.lock_outline_rounded,
                message: c.reason ?? 'You can read old conversations, but new ones cannot be started.',
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.sm),
            child: Text(
              isParent
                  ? 'Who do you want to write to about ${c.studentName.isEmpty ? 'your child' : c.studentName.split(' ').first}?'
                  : 'Who do you want to write to?',
              style: context.text.titleMedium,
            ),
          ),
          ...Staggered.wrap([
            for (final teacher in c.teachers)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.md),
                child: AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Gaps.lg,
                          Gaps.md,
                          Gaps.lg,
                          Gaps.xs,
                        ),
                        child: Row(
                          children: [
                            UserAvatar(
                              name: teacher.name,
                              url: teacher.photoUrl,
                              size: 48,
                            ),
                            const SizedBox(width: Gaps.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    teacher.name,
                                    style: context.text.titleSmall,
                                  ),
                                  if (teacher.designation != null)
                                    Text(
                                      teacher.designation!,
                                      style: context.text.bodySmall,
                                    ),
                                  if (teacher.isClassTeacher)
                                    const Padding(
                                      padding: EdgeInsets.only(top: Gaps.xs),
                                      child: StatusChip(
                                        'Class teacher',
                                        tone: StatusTone.brand,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(),
                      for (final topic in teacher.topics)
                        AppListTile(
                          card: false,
                          icon: topic.threadId != null
                              ? Icons.chat_bubble_rounded
                              : Icons.edit_outlined,
                          color: topic.threadId != null
                              ? context.tokens.chart[2]
                              : null,
                          title: topic.name,
                          subtitle: topic.threadId != null
                              ? 'Open your conversation'
                              : (c.canStart
                                    ? 'Start a conversation'
                                    : 'Not available'),
                          trailing: topic.unread > 0
                              ? StatusChip(
                                  '${topic.unread} new',
                                  tone: StatusTone.accent,
                                )
                              : null,
                          onTap: topic.threadId != null
                              ? () => context.pushReplacement(
                                  ChatRoutes.thread(topic.threadId!),
                                )
                              : (c.canStart
                                    ? () => _start(
                                        context,
                                        ref,
                                        teacherName: teacher.name,
                                        topic: topic,
                                        studentId: c.studentId.isEmpty
                                            ? studentId
                                            : c.studentId,
                                        staffId: teacher.staffId,
                                      )
                                    : null),
                        ),
                    ],
                  ),
                ),
              ),
          ], once: 'chat-new'),
        ],
      ),
    );
  }

  Future<void> _start(
    BuildContext context,
    WidgetRef ref, {
    required String teacherName,
    required ChatTopic topic,
    required String? studentId,
    required String staffId,
  }) async {
    final created = await showStartConversationSheet(
      context,
      title: 'Message $teacherName',
      subtitle: topic.name,
      studentId: studentId,
      staffId: staffId,
      subjectId: topic.subjectId,
    );
    if (created != null && context.mounted) context.pushReplacement(ChatRoutes.thread(created.thread.id));
  }
}

// ───────────────────────────── teacher ─────────────────────────────

class _TeacherPicker extends ConsumerStatefulWidget {
  const _TeacherPicker();

  @override
  ConsumerState<_TeacherPicker> createState() => _TeacherPickerState();
}

class _TeacherPickerState extends ConsumerState<_TeacherPicker> {
  String? _sectionId;
  String _q = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sectionsV = ref.watch(chatTeacherSectionsProvider);
    return AsyncBody<List<ChatSection>>(
      value: sectionsV,
      onRetry: () => ref.invalidate(chatTeacherSectionsProvider),
      isEmpty: (s) => s.isEmpty,
      empty: const EmptyState(
        icon: Icons.groups_outlined,
        title: 'No classes yet',
        message: 'The classes you teach or lead will show up here.',
      ),
      data: (sections) {
        final selected = sections.firstWhere(
          (s) => s.id == _sectionId,
          orElse: () => sections.first,
        );
        final studentsV = ref.watch(
          chatTeacherStudentsProvider((sectionId: selected.id, q: _q)),
        );
        return Column(
          children: [
            FilterChips<ChatSection>(
              options: sections,
              selected: selected,
              onSelected: (s) => setState(() => _sectionId = s.id),
              labelOf: (s) => s.label,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Gaps.page,
                Gaps.sm,
                Gaps.page,
                Gaps.sm,
              ),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (s) => setState(() => _q = s.trim()),
                decoration: InputDecoration(
                  hintText: 'Search students in ${selected.label}',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() {
                            _q = '';
                            _search.clear();
                          }),
                        ),
                ),
              ),
            ),
            Expanded(
              child: AsyncBody<List<ChatStudentContact>>(
                value: studentsV,
                onRetry: () => ref.invalidate(chatTeacherStudentsProvider),
                isEmpty: (l) => l.isEmpty,
                empty: EmptyState(
                  illo: _q.isEmpty ? Illo.emptyGeneric : Illo.noResults,
                  title: _q.isEmpty
                      ? 'No students'
                      : 'No student matches "$_q"',
                  message: _q.isEmpty
                      ? 'This class has no students yet.'
                      : null,
                  compact: true,
                ),
                data: (students) => RefreshScroll(
                  onRefresh: () async =>
                      ref.invalidate(chatTeacherStudentsProvider),
                  children: [
                    RowGroup(
                      children: [
                        for (final s in students)
                          PersonTile(
                            name: s.name,
                            leadingNumber: s.rollNo,
                            subtitle: s.guardians.isEmpty
                                ? 'No parent with an account yet'
                                : s.guardians.map((g) => g.label).join(', '),
                            onTap: () => _pick(selected, s),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _pick(ChatSection section, ChatStudentContact s) async {
    final created = await showModalBottomSheet<ChatThreadCreated>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TeacherStartSheet(section: section, student: s),
    );
    if (created != null && mounted) context.pushReplacement(ChatRoutes.thread(created.thread.id));
  }
}

class _TeacherStartSheet extends ConsumerStatefulWidget {
  const _TeacherStartSheet({required this.section, required this.student});
  final ChatSection section;
  final ChatStudentContact student;

  @override
  ConsumerState<_TeacherStartSheet> createState() => _TeacherStartSheetState();
}

class _TeacherStartSheetState extends ConsumerState<_TeacherStartSheet> {
  late ChatTopic? _topic = widget.section.topics.isEmpty
      ? null
      : widget.section.topics.first;
  final _body = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  ChatStudentThread? get _existing {
    final t = _topic;
    if (t == null) return null;
    for (final x in widget.student.threads) {
      if (x.subjectId == t.subjectId) return x;
    }
    return null;
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await startConversation(
        ref,
        studentId: widget.student.studentId,
        subjectId: _topic?.subjectId,
        body: _body.text.trim(),
      );
      if (mounted) Navigator.pop(context, created);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final existing = _existing;
    final readOnly = ref.watch(readOnlyProvider);
    final canSend =
        !_busy &&
        !readOnly &&
        _topic != null &&
        s.guardians.isNotEmpty &&
        _body.text.trim().isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Gaps.page,
          0,
          Gaps.page,
          Gaps.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Message the parents of ${s.name}',
                style: context.text.titleMedium,
              ),
              const SizedBox(height: Gaps.xs),
              Text(
                s.guardians.isEmpty
                    ? 'No parent with an app account is linked to this student yet.'
                    : 'To: ${s.guardians.map((g) => g.label).join(', ')}${s.studentCanChat ? ' (the student can see it too)' : ''}',
                style: context.text.bodySmall,
              ),
              const SizedBox(height: Gaps.md),
              Text('About', style: context.text.labelMedium),
              const SizedBox(height: Gaps.xs),
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.sm,
                children: [
                  for (final t in widget.section.topics)
                    ChoiceChip(
                      label: Text(t.name),
                      selected: identical(_topic, t),
                      onSelected: (_) => setState(() => _topic = t),
                    ),
                ],
              ),
              const SizedBox(height: Gaps.md),
              if (existing != null)
                InfoBanner(
                  message:
                      'You already have a conversation about ${_topic?.name ?? 'this'} with this family${existing.unread > 0 ? ' (${existing.unread} new)' : ''}.',
                  action: 'Open it',
                  onAction: () {
                    Navigator.pop(context);
                    context.pushReplacement(ChatRoutes.thread(existing.id));
                  },
                )
              else ...[
                TextField(
                  controller: _body,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Your message',
                    alignLabelWithHint: true,
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: Text(
                      _error!,
                      style: context.text.bodySmall?.copyWith(
                        color: context.tokens.danger,
                      ),
                    ),
                  ),
                if (readOnly)
                  const Padding(
                    padding: EdgeInsets.only(bottom: Gaps.sm),
                    child: Text(
                      'Your school is in view-only mode, so messages cannot be sent right now.',
                    ),
                  ),
                PrimaryButton(
                  label: 'Send message',
                  icon: Icons.send_rounded,
                  loading: _busy,
                  onPressed: canSend ? _send : null,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────────── shared: first message for a parent / student ─────────────────────────────

/// A bottom sheet with a text box; sends `POST /chat/threads` and returns the created (or existing) thread.
Future<ChatThreadCreated?> showStartConversationSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  String? studentId,
  required String staffId,
  String? subjectId,
}) {
  return showModalBottomSheet<ChatThreadCreated>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LearnerStartSheet(
      title: title,
      subtitle: subtitle,
      studentId: studentId,
      staffId: staffId,
      subjectId: subjectId,
    ),
  );
}

class _LearnerStartSheet extends ConsumerStatefulWidget {
  const _LearnerStartSheet({
    required this.title,
    required this.subtitle,
    required this.studentId,
    required this.staffId,
    required this.subjectId,
  });
  final String title;
  final String subtitle;
  final String? studentId;
  final String staffId;
  final String? subjectId;

  @override
  ConsumerState<_LearnerStartSheet> createState() => _LearnerStartSheetState();
}

class _LearnerStartSheetState extends ConsumerState<_LearnerStartSheet> {
  final _body = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await startConversation(
        ref,
        studentId: widget.studentId,
        staffId: widget.staffId,
        subjectId: widget.subjectId,
        body: _body.text.trim(),
      );
      if (mounted) Navigator.pop(context, created);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final readOnly = ref.watch(readOnlyProvider);
    final hours = ref.watch(chatConfigProvider).value?.hours;
    final canSend = !_busy && !readOnly && _body.text.trim().isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Gaps.page,
          0,
          Gaps.page,
          Gaps.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: context.text.titleMedium),
              Text(
                'About ${widget.subtitle.toLowerCase() == 'class teacher' ? 'anything in class' : widget.subtitle}',
                style: context.text.bodySmall,
              ),
              const SizedBox(height: Gaps.md),
              TextField(
                controller: _body,
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Your message',
                  alignLabelWithHint: true,
                ),
              ),
              if (hours != null && hours.closedNow)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.sm),
                  child: Text(hours.notice!, style: context.text.bodySmall),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.sm),
                  child: Text(
                    _error!,
                    style: context.text.bodySmall?.copyWith(
                      color: context.tokens.danger,
                    ),
                  ),
                ),
              if (readOnly)
                const Padding(
                  padding: EdgeInsets.only(bottom: Gaps.sm),
                  child: Text(
                    'Your school is in view-only mode, so messages cannot be sent right now.',
                  ),
                ),
              PrimaryButton(
                label: 'Send message',
                icon: Icons.send_rounded,
                loading: _busy,
                onPressed: canSend ? _send : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
