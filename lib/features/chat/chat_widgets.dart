import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/external_launcher.dart';
import '../../core/util/format.dart';
import '../../data/json.dart';
import '../../data/models/chat.dart';
import '../../data/repositories/files_repository.dart';
import '../workspace/attachment_editor.dart';
import '../workspace/error_copy.dart';
import 'chat_logic.dart';

/// Plain text of a message: selectable, never HTML or markdown. Only `https` links are tappable.
class ChatText extends ConsumerStatefulWidget {
  const ChatText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  ConsumerState<ChatText> createState() => _ChatTextState();
}

class _ChatTextState extends ConsumerState<ChatText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  Future<void> _open(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(externalLauncherProvider).open(uri);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('The link could not be opened.')));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    _disposeRecognizers();
    final base = widget.style ?? context.text.bodyMedium;
    final spans = <InlineSpan>[];
    for (final p in splitChatText(widget.text)) {
      final link = p.link;
      if (link == null) {
        spans.add(TextSpan(text: p.text));
      } else {
        final r = TapGestureRecognizer()..onTap = () => _open(link);
        _recognizers.add(r);
        spans.add(TextSpan(text: p.text, recognizer: r, style: TextStyle(color: t.brand.ink, decoration: TextDecoration.underline)));
      }
    }
    return SelectableText.rich(TextSpan(style: base, children: spans));
  }
}

/// A file attached to a message: a small card (type tile, name, size, download mark) that opens with the system viewer after
/// an authenticated download.
class ChatAttachmentTile extends ConsumerWidget {
  const ChatAttachmentTile({super.key, required this.attachment, this.onDark = false});
  final ChatAttachment attachment;
  final bool onDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final a = attachment;
    final hue = a.isImage ? t.chart[2] : t.danger;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
      child: PressScale(
        scale: .98,
        semanticLabel: 'Attachment ${a.name}${a.sizeBytes == null ? '' : ', ${fileSize(a.sizeBytes)}'}. Open',
        excludeSemantics: true,
        onTap: () async {
          final messenger = ScaffoldMessenger.of(context);
          try {
            await ref.read(filesRepositoryProvider).openFileId(a.fileId, name: a.name);
          } catch (e) {
            messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
          }
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: DecoratedBox(
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(Radii.md), border: Border.all(color: t.border)),
            child: Padding(
              padding: const EdgeInsets.all(Gaps.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconTile(icon: a.isImage ? Icons.image_outlined : Icons.picture_as_pdf_outlined, color: hue, size: 40, iconSize: 22),
                  const SizedBox(width: Gaps.sm),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: t.text, fontWeight: FontWeight.w600)),
                        if (a.sizeBytes != null) Text(fileSize(a.sizeBytes), style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
                      ],
                    ),
                  ),
                  const SizedBox(width: Gaps.sm),
                  Icon(Icons.download_rounded, size: 20, color: t.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One message bubble. Mine sit on the right in the brand tint, others on the left on the surface. The corner nearest the
/// sender is tighter. A message that is sending is slightly faded; one that failed gets a red edge (both ease in, never jump).
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.message, required this.showSender, this.onActions, this.onRetry, this.onDiscard});

  final ChatMessage message;
  final bool showSender;

  /// Opens the copy / report / delete sheet (null = no actions).
  final VoidCallback? onActions;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = message;
    final mine = m.mine;
    final failed = m.state == ChatSendState.failed;
    final sending = m.state == ChatSendState.sending;
    final bg = m.removed ? t.subtle : (mine ? t.brand.soft : t.surface);
    final border = failed ? t.danger.withValues(alpha: .6) : (mine ? t.brand.solid.withValues(alpha: .22) : t.border);
    final time = m.createdAt == null ? '' : fmtTime(m.createdAt!);
    const r = Radius.circular(18);
    const tight = Radius.circular(5);
    final shape = BorderRadius.only(topLeft: r, topRight: r, bottomLeft: mine ? r : tight, bottomRight: mine ? tight : r);

    final Widget content;
    if (m.removed) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.block_rounded, size: 16, color: t.textTertiary),
          const SizedBox(width: Gaps.xs),
          Flexible(child: Text(m.removedBy == 'moderator' ? 'Removed by the school' : 'Message removed', style: context.text.bodyMedium?.copyWith(color: t.textTertiary, fontStyle: FontStyle.italic))),
        ],
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.hasText) ChatText(m.body!),
          for (final a in m.attachments) ChatAttachmentTile(attachment: a),
        ],
      );
    }

    final meta = <Widget>[
      if (time.isNotEmpty && m.state == ChatSendState.sent) Text(time, style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
      if (sending) Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.schedule_rounded, size: 12, color: t.textTertiary), const SizedBox(width: 4), Text('Sending...', style: context.text.labelSmall?.copyWith(color: t.textTertiary))]),
      if (m.reported) Text('Reported', style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
    ];

    final bubble = AnimatedContainer(
      duration: Motion.base,
      curve: Motion.standard,
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
      decoration: BoxDecoration(color: bg, borderRadius: shape, border: Border.all(color: border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showSender && !mine) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(chatSenderLabel(m), style: context.text.labelMedium?.copyWith(color: t.brand.ink, fontWeight: FontWeight.w600))),
          content,
          if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Wrap(spacing: Gaps.sm, children: meta)),
        ],
      ),
    );

    final actions = onActions == null || m.removed || m.pending
        ? null
        : IconButton(tooltip: 'Message options', constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: Icon(Icons.more_horiz_rounded, color: t.textTertiary), onPressed: onActions);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (mine) ?actions,
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .8),
                  child: AnimatedOpacity(duration: Motion.base, opacity: sending ? .72 : 1, child: bubble),
                ),
              ),
              if (!mine) ?actions,
            ],
          ),
          AnimatedSize(
            duration: reduceMotion(context) ? Duration.zero : Motion.base,
            curve: Motion.emphasized,
            alignment: Alignment.topRight,
            child: failed
                ? Padding(
                    padding: const EdgeInsets.only(top: Gaps.xs),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Gaps.xs,
                      children: [
                        Icon(Icons.error_outline_rounded, size: 16, color: t.danger),
                        Text(m.error ?? 'Not sent', style: context.text.labelMedium?.copyWith(color: t.danger)),
                        TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: onRetry, child: const Text('Retry')),
                        TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: onDiscard, child: const Text('Delete')),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class ChatDateSeparator extends StatelessWidget {
  const ChatDateSeparator(this.day, {super.key});
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final label = relativeDay(day);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gaps.md),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 4),
            decoration: BoxDecoration(color: t.subtle, borderRadius: BorderRadius.circular(999)),
            child: Text(label, style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
          ),
        ),
      ),
    );
  }
}

class ChatNewMarker extends StatelessWidget {
  const ChatNewMarker({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      header: true,
      label: 'New messages',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gaps.md),
        child: Row(
          children: [
            Expanded(child: Divider(color: t.accent.withValues(alpha: .5))),
            const Padding(padding: EdgeInsets.symmetric(horizontal: Gaps.sm), child: StatusChip('New messages', tone: StatusTone.accent)),
            Expanded(child: Divider(color: t.accent.withValues(alpha: .5))),
          ],
        ),
      ),
    );
  }
}

/// The text box, attach button and send button at the bottom of a conversation.
class ChatComposer extends StatefulWidget {
  const ChatComposer({super.key, required this.config, required this.onSend, this.hint = 'Write a message'});

  final ChatConfig config;
  final void Function(String text, List<Attachment> attachments) onSend;
  final String hint;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _text = TextEditingController();
  List<Attachment> _files = const [];

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  int get _max => widget.config.maxBodyLength;
  bool get _tooLong => _text.text.trim().length > _max;
  bool get _canSend => (_text.text.trim().isNotEmpty || _files.isNotEmpty) && !_tooLong;

  void _send() {
    if (!_canSend) return;
    final body = _text.text.trim();
    final files = _files;
    _text.clear();
    setState(() => _files = const []);
    widget.onSend(body, files);
  }

  Future<void> _attach() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.lg + MediaQuery.viewInsetsOf(ctx).bottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AttachmentEditor(
                    purpose: 'chat',
                    label: 'Photos and PDF files (up to ${widget.config.maxAttachments})',
                    max: widget.config.maxAttachments,
                    allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'],
                    attachments: _files,
                    onChanged: (l) {
                      setState(() => _files = l);
                      setSheet(() {});
                    },
                  ),
                  const SizedBox(height: Gaps.md),
                  PrimaryButton(label: 'Done', onPressed: () => Navigator.pop(ctx)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final nearLimit = _text.text.length > _max * .9;
    final can = _canSend;
    final reduce = reduceMotion(context);
    OutlineInputBorder none() => OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none);
    return Material(
      color: t.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: t.border))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.sm, Gaps.sm, Gaps.sm, Gaps.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AnimatedSize(
                  duration: reduce ? Duration.zero : Motion.base,
                  curve: Motion.emphasized,
                  alignment: Alignment.topCenter,
                  child: _files.isEmpty
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(left: Gaps.sm, bottom: Gaps.xs),
                          child: Wrap(
                            spacing: Gaps.sm,
                            children: [
                              for (final f in _files)
                                InputChip(
                                  label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  avatar: const Icon(Icons.attach_file_rounded, size: 16),
                                  deleteButtonTooltipMessage: 'Remove ${f.name}',
                                  onDeleted: () => setState(() => _files = [..._files]..remove(f)),
                                ),
                            ],
                          ),
                        ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (widget.config.attachmentsOn) IconButton(tooltip: 'Attach a photo or PDF', constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: Icon(Icons.attach_file_rounded, color: t.textSecondary), onPressed: _attach),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        decoration: InputDecoration(
                          hintText: widget.hint,
                          isDense: true,
                          filled: true,
                          fillColor: t.subtle,
                          contentPadding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: 12),
                          border: none(),
                          enabledBorder: none(),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: t.brand.solid.withValues(alpha: .5), width: 1.5)),
                          errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: t.danger)),
                          focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: t.danger, width: 1.5)),
                          counterText: nearLimit ? '${_text.text.length}/$_max' : '',
                          errorText: _tooLong ? 'Too long: $_max characters at most' : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: Gaps.xs),
                    AnimatedScale(
                      scale: can || reduce ? 1 : .88,
                      duration: Motion.fast,
                      curve: can ? Motion.pop : Motion.standard,
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: can ? t.brand.solid : t.sunken),
                        child: IconButton(
                          tooltip: 'Send message',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          icon: AnimatedSwitcher(duration: Motion.fast, child: Icon(Icons.send_rounded, key: ValueKey(can), size: 22, color: can ? t.brand.onSolid : t.inkDisabled)),
                          onPressed: can ? _send : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
