import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/file_actions.dart';
import '../../core/util/format.dart';
import '../../data/models/documents.dart';
import '../../data/models/me.dart';
import '../../data/repositories/documents_repository.dart';
import '../../router/routes_chat_docs.dart';
import '../auth/session.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import '../security/secure_scope.dart';
import '../workspace/error_copy.dart';
import '../workspace/staff_context.dart';
import 'documents_providers.dart';

enum _Part { documents, requests }

/// "My documents": certificates and report cards the school issued for the child, each with its PDF and a link anyone can
/// use to check it is genuine; plus the requests the family sent. Families only (staff issue documents on the web).
class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key, this.initialRequests = false});
  final bool initialRequests;

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  late _Part _part = widget.initialRequests ? _Part.requests : _Part.documents;

  @override
  Widget build(BuildContext context) {
    final experience = ref.watch(sessionProvider.select((s) => s.me?.experience));
    final family = experience == Experience.student || experience == Experience.parent;
    if (!family) {
      return Scaffold(
        appBar: AppBar(title: const Text('Documents')),
        body: const EmptyState(icon: Icons.desktop_windows_outlined, title: 'Use SchoolSync on the web', message: 'Issuing, requests and revoking certificates are done in the web app. Families see their documents here.'),
      );
    }
    final studentId = ref.watch(learnerQueryIdProvider);
    final readOnly = ref.watch(readOnlyProvider);
    return SecureScope(
      secure: true,
      child: ScreenFrame(
        title: 'My documents',
        actions: [if (!readOnly) IconButton(tooltip: 'Request a document', icon: const Icon(Icons.note_add_outlined), onPressed: () => context.push(DocumentRoutes.request))],
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xs),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: Gaps.sm,
                  children: [
                    AppChip(label: 'Documents', icon: Icons.folder_open_rounded, selected: _part == _Part.documents, onTap: () => setState(() => _part = _Part.documents)),
                    AppChip(label: 'Requests', icon: Icons.pending_actions_rounded, selected: _part == _Part.requests, onTap: () => setState(() => _part = _Part.requests)),
                  ],
                ),
              ),
            ),
            Expanded(child: FadeSwitcher(stateKey: _part, child: _part == _Part.documents ? _DocumentList(studentId: studentId, readOnly: readOnly) : _RequestList(studentId: studentId, readOnly: readOnly))),
          ],
        ),
      ),
    );
  }
}

class _DocumentList extends ConsumerWidget {
  const _DocumentList({required this.studentId, required this.readOnly});
  final String? studentId;
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = documentsProvider(studentId);
    final v = ref.watch(provider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return AsyncBody<PagedList<IssuedDocument>>(
      value: v,
      onRetry: refresh,
      loading: const _DocsSkeleton(),
      isEmpty: (p) => p.items.isEmpty,
      empty: EmptyState(
        illo: Illo.emptyGeneric,
        title: 'No documents yet',
        message: 'Certificates and report cards issued by the school will appear here. You can ask the school for one.',
        actionLabel: readOnly ? null : 'Request a document',
        onAction: () => context.push(DocumentRoutes.request),
      ),
      data: (p) => RefreshScroll(
        onRefresh: refresh,
        children: [
          ...Staggered.wrap([for (final d in p.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: DocumentCard(document: d))], once: 'documents'),
          LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
          if (!readOnly) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: PrimaryButton(label: 'Request a document', icon: Icons.note_add_outlined, onPressed: () => context.push(DocumentRoutes.request))),
        ],
      ),
    );
  }
}

/// One issued document: type, serial, date, status (with a clear REVOKED banner), open and share.
class DocumentCard extends ConsumerStatefulWidget {
  const DocumentCard({super.key, required this.document});
  final IssuedDocument document;

  @override
  ConsumerState<DocumentCard> createState() => _DocumentCardState();
}

class _DocumentCardState extends ConsumerState<DocumentCard> {
  bool _busy = false;

  IssuedDocument get d => widget.document;

  Future<String?> _download() async {
    setState(() => _busy = true);
    try {
      return await ref.read(documentsRepositoryProvider).downloadPdf(d.id, name: d.serial.isEmpty ? d.docTypeLabel : d.serial);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open() async {
    final path = await _download();
    if (path == null || !mounted) return;
    final outcome = await ref.read(fileOpenerProvider).open(path, mimeType: 'application/pdf');
    if (!mounted || outcome == OpenOutcome.opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(outcome == OpenOutcome.noApp ? 'No app on this phone can open PDF files. You can share the file instead.' : 'The file could not be opened.'),
        action: SnackBarAction(label: 'Share', onPressed: () => ref.read(shareServiceProvider).shareFile(path, mimeType: 'application/pdf', name: '${d.serial.replaceAll('/', '-')}.pdf', subject: d.docTypeLabel)),
        duration: const Duration(seconds: 8),
      ),
    );
  }

  Future<void> _sharePdf() async {
    final origin = shareOrigin(context);
    final path = await _download();
    if (path == null || !mounted) return;
    try {
      await ref.read(shareServiceProvider).shareFile(path, mimeType: 'application/pdf', name: '${d.serial.replaceAll('/', '-')}.pdf', subject: d.docTypeLabel, origin: origin);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The share sheet could not be opened.')));
    }
  }

  Future<void> _shareLink() async {
    final url = d.verifyUrl;
    if (url == null) return;
    final origin = shareOrigin(context);
    try {
      await ref.read(shareServiceProvider).shareText('${d.docTypeLabel}${d.serial.isEmpty ? '' : ' ${d.serial}'}\nCheck that it is genuine: $url', subject: 'Verify ${d.docTypeLabel}', origin: origin);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The share sheet could not be opened.')));
    }
  }

  Future<void> _copyCode() async {
    final code = d.verifyCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Verification code copied')));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final multiChild = ref.watch(sessionProvider.select((s) => (s.me?.profile.children.length ?? 0) > 1));
    final date = d.date;
    final facts = [
      if (date != null) 'Issued ${fmtFull(date)}',
      if (d.academicYear != null) d.academicYear!,
      if (multiChild && d.studentName.isNotEmpty) d.studentName,
    ].join('  ·  ');
    final revoked = d.revoked;
    final hue = revoked ? t.danger : _docHue(t, d.docType);
    return Semantics(
      container: true,
      label: '${d.docTypeLabel}, ${d.serial}, ${revoked ? 'revoked' : 'valid'}',
      child: AppCard(
        padding: const EdgeInsets.all(Gaps.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (revoked) ...[
              InfoBanner(
                tone: BannerTone.danger,
                icon: Icons.gpp_bad_outlined,
                title: 'Revoked',
                message: d.revokedAt == null ? 'The school withdrew this document. It is no longer valid.' : 'The school withdrew this document on ${fmtFull(d.revokedAt!)}. It is no longer valid.',
              ),
              const SizedBox(height: Gaps.md),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconTile(icon: _docIcon(d.docType), color: hue),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.docTypeLabel, style: context.text.titleMedium),
                      if (d.serial.isNotEmpty) SelectableText(d.serial, style: context.text.bodySmall?.copyWith(color: t.textSecondary, fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.tabularFigures()])),
                      if (facts.isNotEmpty) Text(facts, style: context.text.bodySmall),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More for ${d.docTypeLabel}',
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (s) => s == 'pdf' ? _sharePdf() : _copyCode(),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'pdf', height: 48, child: Text('Share the PDF')),
                    if (d.verifyCode != null) const PopupMenuItem(value: 'code', height: 48, child: Text('Copy verification code')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: Gaps.md),
            Wrap(
              spacing: Gaps.xs,
              runSpacing: Gaps.xs,
              children: [
                revoked ? const StatusChip('Revoked', tone: StatusTone.danger, icon: Icons.block_rounded) : const StatusChip('Valid', tone: StatusTone.success, icon: Icons.verified_outlined),
                if (d.isDuplicate) const StatusChip('Duplicate copy', tone: StatusTone.neutral),
                if (d.validUntil != null) StatusChip('Valid until ${fmtShort(d.validUntil!)}', tone: StatusTone.neutral),
              ],
            ),
            if (d.purpose != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text('For: ${d.purpose}', style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
            if (d.verifyCode != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Verification code ${d.verifyCode}', style: context.text.bodySmall?.copyWith(color: t.textSecondary, fontFeatures: const [FontFeature.tabularFigures()]))),
            const SizedBox(height: Gaps.md),
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.sm,
              children: [
                PrimaryButton(label: 'Open PDF', icon: Icons.download_rounded, loading: _busy, onPressed: _open),
                if (d.verifyUrl != null) SecondaryButton(label: 'Share link', icon: Icons.share_outlined, onPressed: _shareLink),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

IconData _docIcon(String type) {
  final k = type.toLowerCase();
  if (k.contains('report')) return Icons.assignment_turned_in_outlined;
  if (k.contains('transfer')) return Icons.swap_horiz_rounded;
  if (k.contains('character') || k.contains('conduct')) return Icons.workspace_premium_outlined;
  if (k.contains('bonafide')) return Icons.badge_outlined;
  return Icons.description_outlined;
}

Color _docHue(SchoolSyncTheme t, String type) {
  final k = type.toLowerCase();
  if (k.contains('report')) return t.chart[2];
  if (k.contains('transfer')) return t.chart[4];
  if (k.contains('character') || k.contains('conduct')) return t.chart[1];
  return t.brand.bright;
}

class _DocsSkeleton extends StatelessWidget {
  const _DocsSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(
          children: [
            Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: SkeletonCard(lines: 3, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: SkeletonCard(lines: 3, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: SkeletonCard(lines: 3, leading: SkeletonLeading.tile)),
          ],
        ),
      ),
    ),
  );
}

// ───────────────────────────── requests ─────────────────────────────

class _RequestList extends ConsumerWidget {
  const _RequestList({required this.studentId, required this.readOnly});
  final String? studentId;
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = documentRequestsProvider(studentId);
    final v = ref.watch(provider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return AsyncBody<PagedList<DocumentRequest>>(
      value: v,
      onRetry: refresh,
      loading: const _DocsSkeleton(),
      isEmpty: (p) => p.items.isEmpty,
      empty: EmptyState(
        illo: Illo.emptyGeneric,
        title: 'No requests yet',
        message: 'Ask the school for a bonafide, character or other certificate and follow its progress here.',
        actionLabel: readOnly ? null : 'Request a document',
        onAction: () => context.push(DocumentRoutes.request),
      ),
      data: (p) => RefreshScroll(
        onRefresh: refresh,
        children: [
          if (!readOnly) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: PrimaryButton(label: 'Request a document', icon: Icons.note_add_outlined, onPressed: () => context.push(DocumentRoutes.request))),
          ...Staggered.wrap([for (final r in p.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: RequestCard(request: r))], once: 'document-requests'),
          LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
        ],
      ),
    );
  }
}

/// A request the family sent, with where it stands and, once issued, the PDF.
class RequestCard extends ConsumerStatefulWidget {
  const RequestCard({super.key, required this.request});
  final DocumentRequest request;

  @override
  ConsumerState<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<RequestCard> {
  bool _busy = false;

  Future<void> _open() async {
    final r = widget.request;
    setState(() => _busy = true);
    try {
      final path = await ref.read(documentsRepositoryProvider).downloadPdf(r.issuedDocumentId!, name: r.issuedSerial ?? r.docTypeLabel);
      final outcome = await ref.read(fileOpenerProvider).open(path, mimeType: 'application/pdf');
      if (mounted && outcome != OpenOutcome.opened) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(outcome == OpenOutcome.noApp ? 'No app on this phone can open PDF files.' : 'The file could not be opened.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final t = context.tokens;
    final (label, tone, icon) = switch (r.status) {
      'approved' => ('Approved', StatusTone.info, Icons.check_rounded),
      'rejected' => ('Not approved', StatusTone.danger, Icons.close_rounded),
      'issued' => ('Issued', StatusTone.success, Icons.verified_outlined),
      _ => ('Waiting for the school', StatusTone.warning, Icons.hourglass_empty_rounded),
    };
    final hue = switch (r.status) { 'approved' => t.brand.bright, 'rejected' => t.danger, 'issued' => t.success, _ => t.warning };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: icon, color: hue),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.docTypeLabel, style: context.text.titleMedium),
                    const SizedBox(height: Gaps.xs),
                    Wrap(spacing: Gaps.xs, runSpacing: Gaps.xs, children: [StatusChip(label, tone: tone, icon: icon)]),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          Text('For: ${r.purpose}', style: context.text.bodyMedium),
          if (r.requestedAt != null) Text('Requested ${fmtFull(r.requestedAt!)}${r.studentName.isEmpty ? '' : ' for ${r.studentName}'}', style: context.text.bodySmall),
          if (r.decisionNote != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text('The school wrote: ${r.decisionNote}', style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
          if (r.issued) ...[
            if (r.issuedSerial != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text(r.issuedSerial!, style: context.text.bodySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
            const SizedBox(height: Gaps.md),
            Align(alignment: Alignment.centerLeft, child: PrimaryButton(label: 'Open PDF', icon: Icons.download_rounded, loading: _busy, onPressed: _open)),
          ],
        ],
      ),
    );
  }
}
