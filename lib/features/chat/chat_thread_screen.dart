import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/polling.dart';
import '../../core/realtime/realtime_providers.dart';
import '../../data/json.dart';
import '../../data/models/chat.dart';
import '../workspace/staff_context.dart';
import '../workspace/write_action.dart';
import 'chat_logic.dart';
import 'chat_providers.dart';
import 'chat_widgets.dart';

/// One conversation: bubbles, date separators, a "New messages" marker, the composer, and the safety actions.
/// Polls for new messages every `pollSeconds.messages` while this screen is visible and the app is resumed.
class ChatThreadScreen extends ConsumerStatefulWidget {
  const ChatThreadScreen({super.key, required this.threadId});
  final String threadId;

  @override
  ConsumerState<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends ConsumerState<ChatThreadScreen> {
  ChatConversationNotifier get _notifier => ref.read(chatConversationProvider(widget.threadId).notifier);

  Future<void> _send(String text, List<Attachment> files) async {
    final r = await _notifier.send(text, attachments: [for (final f in files) ChatAttachment(fileId: f.fileId, name: f.name, mimeType: f.mimeType, sizeBytes: f.sizeBytes)]);
    if (!mounted || r == null) return;
    final notice = r.outsideHours ? r.hoursNotice : null;
    if (notice != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice), duration: const Duration(seconds: 6)));
  }

  Future<void> _actions(ChatMessage m, ChatConfig cfg) async {
    final canDelete = m.deletableAt(DateTime.now(), Duration(minutes: cfg.deleteWindowMinutes));
    final canReport = !m.mine && !m.reported;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.hasText) ListTile(minTileHeight: 56, leading: const Icon(Icons.copy_rounded), title: const Text('Copy text'), onTap: () => Navigator.pop(ctx, 'copy')),
            if (canReport) ListTile(minTileHeight: 56, leading: const Icon(Icons.flag_outlined), title: const Text('Report to the school'), onTap: () => Navigator.pop(ctx, 'report')),
            if (m.reported) const ListTile(minTileHeight: 56, leading: Icon(Icons.flag_rounded), title: Text('You reported this message')),
            if (canDelete) ListTile(minTileHeight: 56, leading: Icon(Icons.delete_outline_rounded, color: ctx.tokens.danger), title: Text('Delete message', style: TextStyle(color: ctx.tokens.danger)), subtitle: Text('Possible for ${cfg.deleteWindowMinutes} minutes after sending'), onTap: () => Navigator.pop(ctx, 'delete')),
            const SizedBox(height: Gaps.sm),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.body ?? ''));
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
      case 'report':
        await _report(m);
      case 'delete':
        final ok = await confirmAction(context, title: 'Delete this message?', message: 'It will be removed for everyone in this conversation. This cannot be undone.', confirmLabel: 'Delete', destructive: true);
        if (ok && mounted) await runWrite(context, ref, () => _notifier.deleteMessage(m.id), success: 'Message deleted');
    }
  }

  Future<void> _report(ChatMessage m) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _ReportDialog());
    if (reason == null || !mounted) return;
    await runWrite(context, ref, () => _notifier.report(m.id, reason), success: 'Reported. The school office will look at it.');
  }

  Future<void> _toggleMute(bool muted) => runWrite(context, ref, () => _notifier.setMuted(!muted), success: muted ? 'Notifications are back on for this conversation' : 'Muted: no notifications from this conversation');

  Future<void> _toggleBlock(ChatThreadDetail d) async {
    final blocked = d.iBlockedSomeone;
    final teacher = ref.read(chatConfigProvider).value?.isTeacher ?? false;
    final other = teacher ? 'the parents' : d.teacherName.isEmpty ? 'the teacher' : d.teacherName;
    if (!blocked) {
      final ok = await confirmAction(
        context,
        title: 'Block $other?',
        message: 'They can still read this conversation but can no longer send messages in it. You can unblock them later.${teacher ? ' The school office is told when a teacher blocks someone.' : ''}',
        confirmLabel: 'Block',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await runWrite(context, ref, () => _notifier.setBlocked(!blocked), success: blocked ? 'Unblocked' : 'Blocked');
  }

  @override
  Widget build(BuildContext context) {
    final provider = chatConversationProvider(widget.threadId);
    final v = ref.watch(provider);
    // Live sync: a `chat` change merges the new messages in at once (the poll below stays as the fallback).
    ref.listen(realtimeTopicVersionProvider('chat'), (_, _) => unawaited(_notifier.poll()));
    final cfg = ref.watch(chatConfigProvider).value ?? const ChatConfig();
    final conv = v.value;
    final item = conv?.detail.item;
    final parentWithManyKids = ref.watch(staffMeProvider.select((m) => m?.profile.children.length ?? 0)) > 1;
    final title = item == null ? 'Conversation' : (cfg.isTeacher ? 'Parents of ${item.studentName}' : item.teacherName);
    final subtitle = item == null ? null : [item.topic, if (cfg.isTeacher || parentWithManyKids) item.studentName, if (cfg.isTeacher && item.sectionLabel != null) item.sectionLabel!].join('  ·  ');

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            if (item != null) ...[UserAvatar(name: cfg.isTeacher ? item.studentName : item.teacherName, size: 36), const SizedBox(width: Gaps.md)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                  if (subtitle != null) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (conv != null)
            PopupMenuButton<String>(
              tooltip: 'More options',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (s) {
                if (s == 'mute') _toggleMute(conv.detail.item.muted);
                if (s == 'block') _toggleBlock(conv.detail);
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'mute', height: 48, child: Row(children: [Icon(conv.detail.item.muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined, size: 20), const SizedBox(width: Gaps.md), Text(conv.detail.item.muted ? 'Unmute' : 'Mute notifications')])),
                PopupMenuItem(value: 'block', height: 48, child: Row(children: [Icon(conv.detail.iBlockedSomeone ? Icons.lock_open_rounded : Icons.block_rounded, size: 20), const SizedBox(width: Gaps.md), Text(conv.detail.iBlockedSomeone ? 'Unblock' : 'Block')])),
              ],
            ),
        ],
      ),
      body: PollWhileVisible(
        interval: cfg.messagePoll,
        onTick: _notifier.poll,
        onResume: _notifier.poll,
        child: AsyncBody<ChatConversation>(
          value: v,
          onRetry: () => ref.invalidate(provider),
          data: (c) => _Conversation(conversation: c, config: cfg, onSend: _send, onActions: (m) => _actions(m, cfg)),
        ),
      ),
    );
  }
}

class _Conversation extends ConsumerWidget {
  const _Conversation({required this.conversation, required this.config, required this.onSend, required this.onActions});
  final ChatConversation conversation;
  final ChatConfig config;
  final void Function(String text, List<Attachment> files) onSend;
  final void Function(ChatMessage m) onActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = conversation;
    final item = c.detail.item;
    final notifier = ref.read(chatConversationProvider(item.id).notifier);
    final rows = buildChatRows(c.messages, markerSeq: c.markerSeq).reversed.toList();
    final extra = c.hasOlder ? 1 : 0;
    final readOnly = ref.watch(readOnlyProvider);
    final hoursHint = !config.isTeacher && config.hours.closedNow ? config.hours.notice : null;

    return Column(
      children: [
        if (config.isTeacher)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
            child: InfoBanner(message: c.detail.includesStudent ? 'Parents and the student can see this conversation.' : 'Parents can see this conversation.', icon: Icons.groups_outlined),
          ),
        if (item.muted) const Padding(padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0), child: QuietBanner(icon: Icons.notifications_off_outlined, text: 'Muted: no notifications from this conversation.')),
        Expanded(
          child: c.messages.isEmpty && !c.hasOlder
              ? const EmptyState(icon: Icons.chat_bubble_outline_rounded, title: 'No messages yet', message: 'Write the first message below.', compact: true)
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.sm, Gaps.sm),
                  itemCount: rows.length + extra,
                  itemBuilder: (context, i) {
                    if (i >= rows.length) return _LoadOlder(loading: c.loadingOlder, failed: c.olderError != null, onTap: notifier.loadOlder);
                    final row = rows[i];
                    return switch (row) {
                      ChatDateRow() => ChatDateSeparator(row.day),
                      ChatNewMarkerRow() => const ChatNewMarker(),
                      ChatMessageRow() => ChatBubble(
                        message: row.message,
                        showSender: row.showSender,
                        onActions: () => onActions(row.message),
                        onRetry: () => notifier.retry(row.message.clientId!),
                        onDiscard: () => notifier.discard(row.message.clientId!),
                      ),
                    };
                  },
                ),
        ),
        if (!item.canSend)
          Padding(
            padding: const EdgeInsets.all(Gaps.page),
            child: SafeArea(top: false, child: InfoBanner(tone: BannerTone.warning, icon: Icons.lock_outline_rounded, message: chatReadOnlyText(item.readOnlyReason))),
          )
        else ...[
          if (readOnly) const Padding(padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs), child: QuietBanner(icon: Icons.event_busy_rounded, text: 'Your school is in view-only mode, so messages cannot be sent right now.')),
          if (hoursHint != null) Padding(padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs), child: QuietBanner(icon: Icons.schedule_rounded, text: hoursHint)),
          ChatComposer(config: config, onSend: readOnly ? (_, _) {} : onSend),
        ],
      ],
    );
  }
}

class _LoadOlder extends StatelessWidget {
  const _LoadOlder({required this.loading, required this.failed, required this.onTap});
  final bool loading;
  final bool failed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
    child: Center(
      child: loading
          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))
          : TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: onTap, child: Text(failed ? 'Could not load. Try again' : 'Load earlier messages')),
    ),
  );
}

/// A one-line quiet note (muted, hours hint ...).
class QuietBanner extends StatelessWidget {
  const QuietBanner({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 16, color: t.textTertiary)),
          const SizedBox(width: Gaps.sm),
          Expanded(child: Text(text, style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
        ],
      ),
    );
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog();

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool get _valid => _reason.text.trim().length >= 3;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Report this message'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('The school office will be able to read this message and the reason you give. Nobody else is told.', style: context.text.bodySmall),
          const SizedBox(height: Gaps.md),
          TextField(controller: _reason, autofocus: true, maxLength: 500, maxLines: 4, minLines: 2, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'What is wrong?')),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: _valid ? () => Navigator.pop(context, _reason.text.trim()) : null, child: const Text('Report')),
    ],
  );
}
