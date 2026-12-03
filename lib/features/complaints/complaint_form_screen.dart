import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../data/json.dart';
import '../auth/session.dart';
import '../workspace/attachment_editor.dart';
import 'complaint_draft.dart';
import 'complaint_models.dart';
import 'complaint_providers.dart';
import 'complaint_routes.dart';
import 'complaint_staff_picker.dart';
import 'complaint_widgets.dart';

/// Raise a complaint (the student's login) or a query to management (staff), in one short form: what it is about (category chips),
/// who it is about, a title, what happened, photos or a PDF, and whether it is urgent.
class ComplaintFormScreen extends ConsumerStatefulWidget {
  const ComplaintFormScreen({super.key, this.initialFiles = const []});

  /// Files already attached when the screen opens (tests only: choosing files needs the platform pickers).
  final List<Attachment> initialFiles;

  @override
  ConsumerState<ComplaintFormScreen> createState() => _ComplaintFormScreenState();
}

class _ComplaintFormScreenState extends ConsumerState<ComplaintFormScreen> {
  final _subject = TextEditingController();
  final _details = TextEditingController();
  late List<Attachment> _files = List.of(widget.initialFiles);
  String? _categoryId;
  bool _aboutStaff = false;
  ComplaintStaffPick? _about;
  bool _urgent = false;
  bool _uploading = false;
  bool _sending = false;
  bool _tried = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _details.dispose();
    super.dispose();
  }

  ComplaintDraftErrors _check(ComplaintLimits limits) =>
      validateComplaintDraft(ComplaintDraft(categoryId: _categoryId, subject: _subject.text, details: _details.text, aboutStaff: _aboutStaff, aboutStaffId: _about?.id, attachmentCount: _files.length), limits);

  Future<void> _chooseStaff(bool family) async {
    final pick = await pickComplaintStaff(context, family: family);
    if (!mounted) return;
    setState(() {
      if (pick != null) {
        _about = pick;
        _aboutStaff = true;
      } else if (_about == null) {
        // closed without choosing: stay on "the school in general"
        _aboutStaff = false;
      }
    });
  }

  Future<void> _send(ComplaintConfig config) async {
    setState(() {
      _tried = true;
      _error = null;
    });
    if (_check(config.limits).any) return;
    setState(() => _sending = true);
    final category = config.categories.where((c) => c.id == _categoryId).firstOrNull;
    try {
      final d = await ref
          .read(complaintActionsProvider)
          .create(
            categoryId: _categoryId!,
            subject: _subject.text,
            details: _details.text,
            aboutStaffId: _aboutStaff ? _about?.id : null,
            // Only "urgent" is ever asked for; a category that is urgent already starts urgent.
            priority: _urgent && category?.defaultPriority != ComplaintPriority.urgent ? ComplaintPriority.urgent : null,
            attachmentFileIds: [for (final f in _files) f.fileId],
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sent. Your reference is ${d.number}.')));
      context.pushReplacement(ComplaintRoutes.detail(d.id));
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
    final me = ref.watch(sessionProvider.select((s) => s.me));
    final family = ComplaintAccess.isFamily(me);
    final cfg = ref.watch(complaintConfigProvider);
    final title = family ? 'Raise a complaint' : 'Contact management';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: AsyncBody<ComplaintConfig>(
        value: cfg,
        onRetry: () => ref.invalidate(complaintConfigProvider),
        data: (c) => _form(context, c, family),
      ),
      bottomNavigationBar: switch (cfg) {
        AsyncData(:final value) when value.enabled && value.canRaise => SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.md),
            decoration: BoxDecoration(color: context.tokens.bg, border: Border(top: BorderSide(color: context.tokens.border))),
            child: PrimaryButton(label: _uploading ? 'Uploading files' : 'Send', loading: _sending, haptic: true, onPressed: _uploading ? null : () => _send(value)),
          ),
        ),
        _ => null,
      },
    );
  }

  Widget _form(BuildContext context, ComplaintConfig config, bool family) {
    final t = context.tokens;
    if (!config.enabled) {
      return const EmptyState(icon: Icons.pause_circle_outline_rounded, title: 'Complaints are switched off', message: 'The school is not taking new complaints here right now. Please speak to the school office.');
    }
    if (!config.canRaise) {
      return const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your login cannot raise complaints. Ask the school office if you think this is a mistake.');
    }
    final limits = config.limits;
    final errors = _tried ? _check(limits) : const ComplaintDraftErrors();
    final chosen = config.categories.where((c) => c.id == _categoryId).firstOrNull;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
      children: [
        const InfoBanner(icon: Icons.lock_outline_rounded, message: 'Your name is never shown to the staff member this is about.'),
        if (_error != null) ...[const SizedBox(height: Gaps.md), InfoBanner(tone: BannerTone.danger, message: _error!)],
        const SizedBox(height: Gaps.lg),
        Text('What is it about?', style: context.text.titleSmall),
        const SizedBox(height: 2),
        Wrap(
          spacing: Gaps.sm,
          children: [for (final c in config.categories) AppChip(label: c.name, selected: _categoryId == c.id, onTap: () => setState(() => _categoryId = c.id))],
        ),
        if (errors.category != null) _FieldError(errors.category!),
        if (chosen?.defaultPriority == ComplaintPriority.urgent) Padding(padding: const EdgeInsets.only(top: 2), child: Text('This is treated as urgent: the school answers it first.', style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
        const SizedBox(height: Gaps.lg),
        Text('Who is it about?', style: context.text.titleSmall),
        const SizedBox(height: 2),
        Wrap(
          spacing: Gaps.sm,
          children: [
            AppChip(
              label: 'The school in general',
              selected: !_aboutStaff,
              onTap: () => setState(() {
                _aboutStaff = false;
                _about = null;
              }),
            ),
            AppChip(label: family ? 'A teacher or staff member' : 'A staff member', selected: _aboutStaff, onTap: () => _chooseStaff(family)),
          ],
        ),
        if (_aboutStaff && _about != null)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.xs),
            child: AppCard(
              tone: CardTone.subtle,
              padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.xs, Gaps.sm),
              child: Row(
                children: [
                  UserAvatar(name: _about!.name, size: 36),
                  const SizedBox(width: Gaps.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_about!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                        if (_about!.detail.isNotEmpty) Text(_about!.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                      ],
                    ),
                  ),
                  TextButton(onPressed: () => _chooseStaff(family), child: const Text('Change')),
                ],
              ),
            ),
          ),
        if (errors.about != null) _FieldError(errors.about!),
        const SizedBox(height: Gaps.lg),
        TextField(
          controller: _subject,
          maxLength: limits.subjectMax,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _tried ? setState(() {}) : null,
          decoration: InputDecoration(labelText: 'Title', helperText: 'A few words, for example "Homework is too much".', errorText: errors.subject),
        ),
        const SizedBox(height: Gaps.md),
        TextField(
          controller: _details,
          minLines: 4,
          maxLines: 8,
          maxLength: limits.detailsMax,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => _tried ? setState(() {}) : null,
          decoration: InputDecoration(labelText: 'What happened?', alignLabelWithHint: true, errorText: errors.details),
        ),
        const SizedBox(height: Gaps.md),
        AttachmentEditor(
          purpose: 'complaint',
          label: 'Photos or a PDF (optional, up to ${limits.maxAttachments})',
          attachments: _files,
          max: limits.maxAttachments,
          allowedExtensions: limits.pickerExtensions,
          onChanged: (l) => setState(() => _files = l),
          onBusyChanged: (b) {
            if (mounted) setState(() => _uploading = b);
          },
        ),
        if (errors.attachments != null) _FieldError(errors.attachments!),
        if (chosen != null && chosen.defaultPriority != ComplaintPriority.urgent) ...[
          const SizedBox(height: Gaps.sm),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _urgent,
            onChanged: (v) => setState(() => _urgent = v ?? false),
            title: Text('This is urgent', style: context.text.bodyMedium),
            subtitle: Text('Someone is at risk or it cannot wait.', style: context.text.bodySmall),
          ),
        ],
        const SizedBox(height: Gaps.md),
        Text(config.slaText, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
      ],
    );
  }
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gaps.xs),
    child: Text(message, style: context.text.bodySmall?.copyWith(color: context.tokens.danger)),
  );
}
