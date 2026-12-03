import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/files_repository.dart';
import 'claims_logic.dart';
import 'claims_providers.dart';

/// The most receipts one line may carry.
const maxReceiptsPerLine = 5;

/// A small square for a receipt: its picture (from the phone when it was just picked, else downloaded once), or a PDF tile.
/// With [onRemove] a corner button takes it off.
class ReceiptThumb extends ConsumerWidget {
  const ReceiptThumb({super.key, this.fileId, this.localPath, required this.name, this.isImage = false, this.isPdf = false, this.onTap, this.onRemove, this.size = 72});

  /// The stored file (downloaded for the picture) ...
  final String? fileId;

  /// ... or a file on this phone (used right after picking, so nothing is downloaded).
  final String? localPath;
  final String name;
  final bool isImage;
  final bool isPdf;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    Widget tile(Widget child) => SizedBox(width: size, height: size, child: child);
    Widget placeholder(IconData icon, {String? label}) => tile(
      DecoratedBox(
        decoration: BoxDecoration(color: t.subtle, borderRadius: BorderRadius.circular(Radii.md), border: Border.all(color: t.border)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: t.textSecondary),
            if (label != null) Text(label, style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
          ],
        ),
      ),
    );

    Widget body;
    if (isImage && localPath != null) {
      body = Image.file(File(localPath!), width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3).round(), errorBuilder: (_, _, _) => placeholder(Icons.broken_image_outlined));
    } else if (isImage && fileId != null) {
      body = ref
          .watch(claimReceiptBytesProvider(fileId!))
          .when(
            skipLoadingOnReload: true,
            loading: () => tile(DecoratedBox(decoration: BoxDecoration(color: t.subtle), child: const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))),
            error: (_, _) => placeholder(Icons.broken_image_outlined),
            data: (bytes) => Image.memory(bytes, width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3).round(), errorBuilder: (_, _, _) => placeholder(Icons.broken_image_outlined)),
          );
    } else {
      body = placeholder(isPdf ? Icons.picture_as_pdf_outlined : Icons.insert_drive_file_outlined, label: isPdf ? 'PDF' : null);
    }

    return Semantics(
      button: onTap != null,
      label: 'Receipt $name${onTap == null ? '' : '. Open'}',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.md),
                child: InkWell(onTap: onTap, child: body),
              ),
            ),
            if (onRemove != null)
              Positioned(
                top: 0,
                right: 0,
                child: Semantics(
                  button: true,
                  label: 'Remove receipt $name',
                  excludeSemantics: true,
                  child: InkResponse(
                    onTap: onRemove,
                    radius: 22,
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.all(4),
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: t.surface.withValues(alpha: .92), shape: BoxShape.circle, border: Border.all(color: t.border)),
                        child: Padding(padding: const EdgeInsets.all(2), child: Icon(Icons.close_rounded, size: 16, color: t.text)),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A full-screen picture of a receipt that can be pinched and dragged; swipe sideways for the other pictures of the line.
class ReceiptViewerScreen extends ConsumerStatefulWidget {
  const ReceiptViewerScreen({super.key, required this.receipts, this.initial = 0});
  final List<ClaimReceipt> receipts;
  final int initial;

  @override
  ConsumerState<ReceiptViewerScreen> createState() => _ReceiptViewerScreenState();
}

class _ReceiptViewerScreenState extends ConsumerState<ReceiptViewerScreen> {
  late final PageController _page = PageController(initialPage: widget.initial.clamp(0, widget.receipts.isEmpty ? 0 : widget.receipts.length - 1));
  late int _index = widget.initial;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.receipts.length;
    final current = n == 0 ? null : widget.receipts[_index.clamp(0, n - 1)];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(current == null ? 'Receipt' : (n > 1 ? '${_index + 1} of $n  ·  ${current.name}' : current.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium?.copyWith(color: Colors.white)),
      ),
      body: PageView.builder(
        controller: _page,
        itemCount: n,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) => _ReceiptPage(receipt: widget.receipts[i]),
      ),
    );
  }
}

class _ReceiptPage extends ConsumerWidget {
  const _ReceiptPage({required this.receipt});
  final ClaimReceipt receipt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(claimReceiptBytesProvider(receipt.fileId));
    return bytes.when(
      loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(Gaps.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.broken_image_outlined, color: Colors.white70, size: 40),
              const SizedBox(height: Gaps.md),
              Text(claimsError(e), textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: Colors.white)),
              const SizedBox(height: Gaps.md),
              TextButton(onPressed: () => ref.invalidate(claimReceiptBytesProvider(receipt.fileId)), child: const Text('Try again')),
            ],
          ),
        ),
      ),
      data: (b) => InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Center(child: Image.memory(b, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white70, size: 40))),
      ),
    );
  }
}

/// The receipts of one line in the form: thumbnails, and "Add receipt" (camera, gallery or a PDF). Every file is uploaded as soon as it is
/// chosen (`POST /files?purpose=claim_receipt`); [onChanged] gets the list with the new file ids, and [onBusy] tells the form while uploads run so
/// it can wait before saving.
class ReceiptField extends ConsumerStatefulWidget {
  const ReceiptField({super.key, required this.receipts, required this.onChanged, this.onBusy, this.enabled = true, this.required = false, this.error});
  final List<ReceiptDraft> receipts;
  final ValueChanged<List<ReceiptDraft>> onChanged;
  final ValueChanged<bool>? onBusy;
  final bool enabled;

  /// The category of the line asks for a receipt.
  final bool required;
  final String? error;

  @override
  ConsumerState<ReceiptField> createState() => _ReceiptFieldState();
}

class _ReceiptFieldState extends ConsumerState<ReceiptField> {
  int _uploading = 0;
  String? _problem;

  // Receipts uploaded while the user keeps editing: the field's own list can be older than the form's, so uploads add to the latest one.
  late List<ReceiptDraft> _latest = widget.receipts;

  @override
  void didUpdateWidget(ReceiptField old) {
    super.didUpdateWidget(old);
    _latest = widget.receipts;
  }

  void _busy(int delta) {
    final before = _uploading > 0;
    _uploading += delta;
    if (mounted) setState(() {});
    final after = _uploading > 0;
    if (before != after) widget.onBusy?.call(after);
  }

  Future<void> _add() async {
    final choice = await showAppSheet<String>(
      context,
      isScrollControlled: false,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo of the bill'), onTap: () => Navigator.pop(ctx, 'camera')),
            ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose a photo'), onTap: () => Navigator.pop(ctx, 'gallery')),
            ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Choose a PDF'), onTap: () => Navigator.pop(ctx, 'pdf')),
            const SizedBox(height: Gaps.sm),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      final picked = <({String path, String name})>[];
      if (choice == 'pdf') {
        final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
        for (final f in res) {
          final path = f.path;
          if (path != null) picked.add((path: path, name: f.name));
        }
      } else if (choice == 'gallery') {
        // Several bills at once, up to what the line still has room for.
        final room = maxReceiptsPerLine - _latest.length;
        final imgs = await ImagePicker().pickMultiImage(maxWidth: 2400, imageQuality: 85, limit: room.clamp(1, maxReceiptsPerLine));
        for (final img in imgs.take(room)) {
          picked.add((path: img.path, name: img.name));
        }
      } else {
        final img = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2400, imageQuality: 85);
        if (img != null) picked.add((path: img.path, name: img.name));
      }
      for (final p in picked) {
        if (_latest.length >= maxReceiptsPerLine) break;
        await _upload(p.path, p.name);
      }
    } catch (e) {
      if (mounted) setState(() => _problem = claimsError(e));
    }
  }

  Future<void> _upload(String path, String name) async {
    _busy(1);
    if (mounted) setState(() => _problem = null);
    try {
      final a = await ref.read(filesRepositoryProvider).upload(path, name: name, purpose: 'claim_receipt');
      final r = ReceiptDraft(fileId: a.fileId, name: a.name.isEmpty ? name : a.name, mimeType: a.mimeType ?? _guessMime(name), sizeBytes: a.sizeBytes ?? 0, localPath: path);
      _latest = [..._latest, r];
      if (mounted) widget.onChanged(_latest);
    } catch (e) {
      if (mounted) setState(() => _problem = 'Could not upload $name. ${claimsError(e)}');
    } finally {
      _busy(-1);
    }
  }

  static String _guessMime(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final full = widget.receipts.length >= maxReceiptsPerLine;
    final error = widget.error ?? _problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(widget.required ? 'Receipts (needed)' : 'Receipts (optional)', style: context.text.labelMedium?.copyWith(color: t.textSecondary))),
            Text('${widget.receipts.length} of $maxReceiptsPerLine', style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
          ],
        ),
        const SizedBox(height: Gaps.sm),
        Wrap(
          spacing: Gaps.sm,
          runSpacing: Gaps.sm,
          children: [
            for (final r in widget.receipts)
              ReceiptThumb(
                fileId: r.fileId,
                localPath: r.localPath,
                name: r.name,
                isImage: r.isImage,
                isPdf: r.isPdf,
                onRemove: widget.enabled ? () => widget.onChanged([...widget.receipts]..remove(r)) : null,
              ),
            if (_uploading > 0)
              SizedBox(
                width: 72,
                height: 72,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: t.subtle, borderRadius: BorderRadius.circular(Radii.md)),
                  child: const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))),
                ),
              ),
            if (!full && widget.enabled)
              Semantics(
                button: true,
                label: 'Add a receipt',
                excludeSemantics: true,
                child: InkWell(
                  onTap: _uploading > 0 ? null : _add,
                  borderRadius: BorderRadius.circular(Radii.md),
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.md), border: Border.all(color: error != null ? t.danger : t.borderStrong)),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_outlined, color: t.brand.ink),
                        const SizedBox(height: 2),
                        Text('Add', style: context.text.labelSmall?.copyWith(color: t.brand.ink)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (widget.receipts.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text(widget.receipts.map((r) => r.sizeBytes > 0 ? '${r.name} (${fileSize(r.sizeBytes)})' : r.name).join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.labelSmall?.copyWith(color: t.textTertiary))),
        if (error != null) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text(error, style: context.text.bodySmall?.copyWith(color: t.danger))),
      ],
    );
  }
}
