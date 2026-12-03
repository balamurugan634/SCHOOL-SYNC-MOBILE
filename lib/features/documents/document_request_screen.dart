import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../data/models/documents.dart';
import '../../data/repositories/documents_repository.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import '../workspace/error_copy.dart';
import '../workspace/staff_context.dart';
import 'documents_providers.dart';

/// Ask the school for a document: pick the type, say why. The office approves it and issues it; the family is told.
class DocumentRequestScreen extends ConsumerStatefulWidget {
  const DocumentRequestScreen({super.key});

  @override
  ConsumerState<DocumentRequestScreen> createState() => _DocumentRequestScreenState();
}

class _DocumentRequestScreenState extends ConsumerState<DocumentRequestScreen> {
  final _purpose = TextEditingController();
  final _note = TextEditingController();
  String? _type;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _purpose.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _purpose.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _valid => _type != null && _purpose.text.trim().length >= 3;

  Future<void> _submit(String studentId) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(documentsRepositoryProvider).createRequest(studentId: studentId, docType: _type!, purpose: _purpose.text.trim(), note: _note.text);
      ref.invalidate(documentRequestsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Request sent. The school office will look at it.')));
      context.pop();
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
    final types = ref.watch(documentTypesProvider);
    final studentId = ref.watch(learnerStudentIdProvider);
    final name = ref.watch(learnerNameProvider);
    final isParent = ref.watch(isParentProvider);
    final readOnly = ref.watch(readOnlyProvider);
    final list = types.value ?? fallbackDocumentTypes;
    if (_type != null && !list.any((t) => t.docType == _type)) _type = null;

    return ScreenFrame(
      title: 'Request a document',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
        children: [
          if (studentId == null)
            const EmptyState(icon: Icons.person_off_outlined, title: 'No child selected', message: 'Link a child to your account first, then ask for a document.', compact: true)
          else ...[
            if (readOnly) const Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: InfoBanner(tone: BannerTone.warning, icon: Icons.event_busy_rounded, title: 'View-only mode', message: 'Your school\'s subscription has ended, so requests cannot be sent until it is renewed.')),
            if (isParent && name != null) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: Text('For $name', style: context.text.titleMedium)),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Which document?'),
              items: [for (final t in list) DropdownMenuItem(value: t.docType, child: Text(t.label, overflow: TextOverflow.ellipsis))],
              onChanged: _busy ? null : (v) => setState(() => _type = v),
            ),
            const SizedBox(height: Gaps.lg),
            TextField(
              controller: _purpose,
              enabled: !_busy,
              maxLength: 200,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What do you need it for?', hintText: 'For example: passport application', helperText: 'At least 3 characters', alignLabelWithHint: true),
            ),
            const SizedBox(height: Gaps.sm),
            TextField(
              controller: _note,
              enabled: !_busy,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Anything else the office should know (optional)', alignLabelWithHint: true),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
            const SizedBox(height: Gaps.lg),
            PrimaryButton(label: 'Send request', icon: Icons.send_rounded, loading: _busy, onPressed: _valid && !readOnly ? () => _submit(studentId) : null),
            const SizedBox(height: Gaps.md),
            Text('The office will approve or decline your request, and you will get a notification. Approved documents appear in My documents.', style: context.text.bodySmall),
          ],
        ],
      ),
    );
  }
}
