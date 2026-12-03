import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../data/json.dart' show Attachment;
import '../workspace/workspace.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_repository.dart';
import 'inventory_routes.dart';
import 'inventory_widgets.dart';

/// "Request an item / report a problem": one form with two modes, a note and up to 3 photos.
class RequestFormScreen extends ConsumerStatefulWidget {
  const RequestFormScreen({super.key, this.kind = RequestKind.item, this.assetId});
  final RequestKind kind;
  final String? assetId;

  @override
  ConsumerState<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _RequestFormScreenState extends ConsumerState<RequestFormScreen> {
  late RequestKind _kind = widget.kind;
  final _note = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _itemText = TextEditingController();
  final _tag = TextEditingController();
  CatalogueItem? _item;
  String _itemQuery = '';
  String? _assetId;
  String? _assetLabel;
  ProblemKind? _problem;
  List<Attachment> _photos = const [];
  bool _uploading = false;
  bool _busy = false;
  bool _lookingUp = false;
  String? _error;
  String? _tagError;

  @override
  void initState() {
    super.initState();
    _assetId = widget.assetId;
  }

  @override
  void dispose() {
    _note.dispose();
    _qty.dispose();
    _itemText.dispose();
    _tag.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final tag = normaliseTag(_tag.text);
    if (tag == null) return;
    setState(() {
      _lookingUp = true;
      _tagError = null;
    });
    try {
      final a = await ref.read(inventoryRepositoryProvider).lookup(tag);
      if (mounted) {
        setState(() {
          _assetId = a.id;
          _assetLabel = '${a.tag}  ·  ${a.name}';
          _tag.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _tagError = 'No asset has the tag $tag. Check the label and try again.');
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  Future<void> _send() async {
    final problem = validateRequestDraft(kind: _kind, itemId: _item?.id, itemText: _itemText.text, quantity: parseQuantity(_qty.text), assetId: _assetId, problem: _problem, note: _note.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(inventoryRepositoryProvider);
    final photoIds = [for (final p in _photos) p.fileId];
    InvRequest? made;
    final ok = await runWrite(
      context,
      ref,
      () async => made = _kind == RequestKind.item
          ? await repo.createItemRequest(itemId: _item?.id, itemText: _itemText.text, quantity: parseQuantity(_qty.text)!, note: _note.text, photoFileIds: photoIds)
          : await repo.createProblemReport(assetId: _assetId!, problem: _problem!, note: _note.text, photoFileIds: photoIds),
      success: _kind == RequestKind.item ? 'Request sent to the store.' : 'Problem reported. The store has been told.',
      onError: (e) => setState(() => _error = friendlyError(e)),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && made != null) {
      refreshInventory(ref);
      context.pushReplacement(InventoryRoutes.request(made!.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canRequest) {
      return Scaffold(
        appBar: AppBar(title: const Text('Request')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role cannot raise requests to the store.'),
      );
    }
    final mine = ref.watch(myInventoryProvider).value;
    return StaffFrame(
      title: _kind == RequestKind.item ? 'Request an item' : 'Report a problem',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
        children: [
          const ReadOnlyBanner(),
          SegmentedButton<RequestKind>(
            segments: const [
              ButtonSegment(value: RequestKind.item, label: Text('An item'), icon: Icon(Icons.inventory_2_outlined)),
              ButtonSegment(value: RequestKind.problem, label: Text('A problem'), icon: Icon(Icons.report_problem_outlined)),
            ],
            selected: {_kind},
            onSelectionChanged: _busy
                ? null
                : (s) => setState(() {
                    _kind = s.first;
                    _error = null;
                  }),
          ),
          const SizedBox(height: Gaps.lg),
          if (_kind == RequestKind.item) ..._itemFields(context) else ..._problemFields(context, mine),
          const SizedBox(height: Gaps.lg),
          TextField(
            controller: _note,
            enabled: !_busy,
            minLines: 2,
            maxLines: 5,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: _kind == RequestKind.item ? 'What is it for?' : 'What happened?', alignLabelWithHint: true),
          ),
          const SizedBox(height: Gaps.sm),
          AttachmentEditor(
            purpose: 'inventory',
            label: 'Photos (optional)',
            max: 3,
            attachments: _photos,
            enabled: !_busy,
            onChanged: (v) => setState(() => _photos = v),
            onBusyChanged: (b) => setState(() => _uploading = b),
          ),
          if (_error != null) ...[
            const SizedBox(height: Gaps.md),
            Semantics(
              liveRegion: true,
              child: InfoBanner(tone: BannerTone.danger, message: _error!),
            ),
          ],
          const SizedBox(height: Gaps.lg),
          PrimaryButton(label: _kind == RequestKind.item ? 'Send request' : 'Send report', loading: _busy, onPressed: _uploading || _busy ? null : _send),
          const SizedBox(height: Gaps.sm),
          Text('The store is told at once, and you are told when it is decided.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
        ],
      ),
    );
  }

  List<Widget> _itemFields(BuildContext context) {
    final catalogue = ref.watch(inventoryCatalogueProvider(_itemQuery));
    return [
      AppSearchField(hint: 'Search the store catalogue', onChanged: (v) => setState(() => _itemQuery = v.trim())),
      const SizedBox(height: Gaps.sm),
      if (_item != null) StatusChip('${_item!.name} (${_item!.unit})', tone: StatusTone.brand, icon: Icons.check_rounded),
      catalogue.when(
        data: (list) => list.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                child: Text('Not in the catalogue? Type what you need below.', style: context.text.bodySmall),
              )
            : Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.xs,
                children: [
                  for (final i in list.take(12))
                    AppChip(
                      label: i.inStock ? i.name : '${i.name} (out of stock)',
                      selected: _item?.id == i.id,
                      onTap: () => setState(() {
                        _item = _item?.id == i.id ? null : i;
                        if (_item != null) _itemText.clear();
                      }),
                    ),
                ],
              ),
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.sm),
          child: LinearProgressIndicator(minHeight: 3),
        ),
        error: (_, _) => const Text('Could not load the catalogue. You can still type what you need.'),
      ),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _itemText,
        enabled: _item == null && !_busy,
        maxLength: 120,
        decoration: const InputDecoration(labelText: 'Or type what you need'),
      ),
      QuantityField(controller: _qty, label: 'How many${_item == null ? '' : ' (${_item!.unit})'}'),
    ];
  }

  List<Widget> _problemFields(BuildContext context, MyInventory? mine) {
    final assets = mine?.assets ?? const <MyAsset>[];
    return [
      Text('Which asset?', style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
      const SizedBox(height: Gaps.xs),
      if (assets.isNotEmpty)
        Wrap(
          spacing: Gaps.sm,
          runSpacing: Gaps.xs,
          children: [for (final a in assets) AppChip(label: '${a.tag} ${a.name}', selected: _assetId == a.id, onTap: () => setState(() => _assetId = _assetId == a.id ? null : a.id))],
        ),
      if (_assetLabel != null && !assets.any((a) => a.id == _assetId)) StatusChip(_assetLabel!, tone: StatusTone.brand, icon: Icons.check_rounded),
      const SizedBox(height: Gaps.sm),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _tag,
              textCapitalization: TextCapitalization.characters,
              onSubmitted: (_) => _lookup(),
              decoration: InputDecoration(labelText: 'Or type the tag on the label', hintText: 'AST-0001', errorText: _tagError),
            ),
          ),
          const SizedBox(width: Gaps.sm),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SecondaryButton(label: _lookingUp ? '...' : 'Find', onPressed: _lookingUp ? null : _lookup),
          ),
        ],
      ),
      const SizedBox(height: Gaps.md),
      Text('What is wrong?', style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
      const SizedBox(height: Gaps.xs),
      Wrap(
        spacing: Gaps.sm,
        runSpacing: Gaps.xs,
        children: [for (final p in ProblemKind.values) AppChip(label: p.label, selected: _problem == p, onTap: () => setState(() => _problem = _problem == p ? null : p))],
      ),
    ];
  }
}
