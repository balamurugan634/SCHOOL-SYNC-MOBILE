import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../data/json.dart';
import '../chat/chat_logic.dart' show newClientId;
import '../workspace/attachment_editor.dart';
import 'complaint_models.dart';
import 'complaint_widgets.dart';

/// Writes a reply (or, for a handler, an internal note) with up to [maxFiles] photos or PDFs.
///
/// [onSend] gets the text, the uploaded file ids and a `clientId`. The same `clientId` is kept until the send succeeds, so pressing
/// Send again after a dropped connection can never post the message twice (the API answers a repeat with the original reply).
/// The text and files stay in the box when a send fails.
class ComplaintComposer extends ConsumerStatefulWidget {
  const ComplaintComposer({super.key, required this.label, required this.hint, required this.submitLabel, required this.onSend, required this.limits, this.note = false});

  final String label;
  final String hint;
  final String submitLabel;
  final ComplaintLimits limits;

  /// An internal note: tinted like the notes in the thread.
  final bool note;
  final Future<void> Function(String body, List<String> attachmentFileIds, String clientId) onSend;

  @override
  ConsumerState<ComplaintComposer> createState() => _ComplaintComposerState();
}

class _ComplaintComposerState extends ConsumerState<ComplaintComposer> {
  final _text = TextEditingController();
  List<Attachment> _files = [];
  String _clientId = newClientId();
  bool _uploading = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _empty => _text.text.trim().isEmpty && _files.isEmpty;

  Future<void> _send() async {
    if (_empty) {
      setState(() => _error = 'Write a message or attach a file.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSend(_text.text.trim(), [for (final f in _files) f.fileId], _clientId);
      if (!mounted) return;
      setState(() {
        _text.clear();
        _files = [];
        _clientId = newClientId();
        _sending = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = complaintError(e);
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(Gaps.md),
      decoration: BoxDecoration(
        color: widget.note ? t.warningTint : t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: widget.note ? t.warning.withValues(alpha: .35) : t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _text,
            enabled: !_sending,
            minLines: 2,
            maxLines: 6,
            maxLength: widget.limits.replyMax,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, alignLabelWithHint: true),
          ),
          const SizedBox(height: Gaps.sm),
          AttachmentEditor(
            purpose: 'complaint',
            label: 'Photos or a PDF (optional)',
            attachments: _files,
            max: widget.limits.maxAttachments,
            enabled: !_sending,
            allowedExtensions: widget.limits.pickerExtensions,
            onChanged: (l) => setState(() => _files = l),
            onBusyChanged: (b) {
              if (mounted) setState(() => _uploading = b);
            },
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
          const SizedBox(height: Gaps.md),
          PrimaryButton(label: _uploading ? 'Uploading files' : widget.submitLabel, loading: _sending, haptic: true, onPressed: _uploading ? null : _send),
        ],
      ),
    );
  }
}
