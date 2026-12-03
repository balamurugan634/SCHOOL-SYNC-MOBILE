import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/claims_repository.dart';
import '../../router/routes_claims.dart';
import '../workspace/workspace.dart';
import 'claim_line_editor.dart';
import 'claim_widgets.dart';
import 'claims_access.dart';
import 'claims_logic.dart';
import 'claims_providers.dart';

/// Raise a claim (`/claims/new`) or change a draft / returned one (`/claims/:id/edit`): a title, a date, and the expense lines with their
/// receipts. "Save draft" keeps it, "Send for approval" saves and submits in one step.
class ClaimFormScreen extends ConsumerWidget {
  const ClaimFormScreen({super.key, this.claimId});

  /// Null = a new claim.
  final String? claimId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(staffMeProvider);
    if (me == null) return const SizedBox.shrink();
    if (!ClaimsAccess.of(me).canRaise) {
      return Scaffold(appBar: AppBar(title: const Text('New claim')), body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role cannot raise expense claims. Ask your school office if you think this is a mistake.'));
    }
    final categories = ref.watch(claimCategoriesProvider);
    final id = claimId;
    final existing = id == null ? null : ref.watch(claimDetailProvider(id));
    final title = id == null ? 'New claim' : 'Edit claim';

    Widget message(Widget body) => Scaffold(appBar: AppBar(title: Text(title)), body: body);
    if (existing != null && !existing.hasValue) {
      return message(existing.hasError ? ErrorState(error: existing.error!, onRetry: () => ref.invalidate(claimDetailProvider(id!))) : const Center(child: CircularProgressIndicator()));
    }
    if (categories.value == null) {
      return message(categories.hasError ? ErrorState(error: categories.error!, onRetry: () => ref.invalidate(claimCategoriesProvider)) : const Center(child: CircularProgressIndicator()));
    }
    final detail = existing?.value;
    if (detail != null && !detail.can.edit) {
      return message(EmptyState(icon: Icons.edit_off_outlined, title: 'This claim cannot be edited', message: 'Only a draft, or a claim that was sent back to you, can be changed. Take a submitted claim back first.', actionLabel: 'Open the claim', onAction: () => context.pushReplacement(ClaimsRoutes.detail(detail.id))));
    }
    return _ClaimForm(claim: detail, categories: categories.value!);
  }
}

class _Slot {
  _Slot(this.key, this.draft);
  final int key;
  LineDraft draft;
}

class _ClaimForm extends ConsumerStatefulWidget {
  const _ClaimForm({required this.claim, required this.categories});
  final ClaimDetail? claim;
  final List<ClaimCategory> categories;

  @override
  ConsumerState<_ClaimForm> createState() => _ClaimFormState();
}

class _ClaimFormState extends ConsumerState<_ClaimForm> {
  late final TextEditingController _title = TextEditingController(text: widget.claim?.title ?? '');
  late final TextEditingController _event = TextEditingController(text: widget.claim?.event ?? '');
  final _scroll = ScrollController();
  late DateTime? _claimDate = widget.claim?.claimDate ?? _today();
  final List<_Slot> _slots = [];
  int _nextKey = 0;
  int? _open;
  final Set<int> _uploading = {};
  ClaimErrors _errors = const ClaimErrors();
  String? _formError;
  bool _saving = false;
  bool _dirty = false;

  static DateTime _today() {
    final n = appNow();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    final c = widget.claim;
    if (c != null) {
      for (final l in c.lines) {
        _slots.add(_Slot(_nextKey++, LineDraft.fromLine(l)));
      }
    }
    if (_slots.isEmpty) _slots.add(_Slot(_nextKey++, LineDraft(date: _today())));
    _open = _slots.length == 1 ? _slots.first.key : null;
  }

  @override
  void dispose() {
    _title.dispose();
    _event.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _currency => ref.read(currencyProvider);

  ClaimsSettings get _settings => ref.read(claimsSettingsProvider).value ?? const ClaimsSettings();

  /// The categories a line may use: the active ones, plus a retired one that an existing line still has (so it is shown, with its error).
  List<ClaimCategory> _choices(LineDraft d) => [
    for (final c in widget.categories)
      if (c.isActive || c.id == d.categoryId) c,
  ]..sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.name.compareTo(b.name));

  /// "Over the Travel limit: ₹6,000 of ₹5,000" for a line whose category is over its limit.
  String? _limitNote(LineDraft d, Map<String, int> overruns, String currency) {
    final sum = overruns[d.categoryId];
    if (sum == null) return null;
    final c = widget.categories.firstWhere((x) => x.id == d.categoryId);
    return 'Over the ${c.name} limit: ${formatMinor(sum, currency: currency)} claimed, ${formatMinor(c.limitMinor!, currency: currency)} allowed per claim';
  }

  ClaimDraft _draft() => ClaimDraft(title: _title.text, claimDate: _claimDate, event: _event.text, lines: [for (final s in _slots) s.draft]);

  void _touch() {
    if (!_dirty) _dirty = true;
  }

  void _setLine(_Slot s, LineDraft d) {
    setState(() {
      s.draft = d;
      _touch();
      // A fixed field stops being flagged as soon as it is edited.
      final i = _slots.indexOf(s);
      if (_errors.lines.containsKey(i)) _errors = ClaimErrors(fields: _errors.fields, lines: {..._errors.lines}..remove(i));
    });
  }

  void _addLine({LineDraft? copy}) {
    final last = _slots.isEmpty ? null : _slots.last.draft;
    final slot = _Slot(_nextKey++, copy ?? LineDraft(date: last?.date ?? _today()));
    setState(() {
      _slots.add(slot);
      _open = slot.key;
      _touch();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final to = _scroll.position.maxScrollExtent;
      reduceMotion(context) ? _scroll.jumpTo(to) : _scroll.animateTo(to, duration: Motion.base, curve: Motion.emphasized);
    });
  }

  void _removeLine(_Slot s) {
    setState(() {
      _slots.remove(s);
      if (_open == s.key) _open = null;
      _errors = const ClaimErrors(); // the indexes moved
      _touch();
    });
  }

  Future<void> _pickClaimDate() async {
    final t = _today();
    final d = await pickDay(context, initial: _claimDate ?? t, firstDate: DateTime(t.year - 1, t.month, t.day), lastDate: t, help: 'Date of the claim');
    if (d != null) {
      setState(() {
        _claimDate = d;
        _touch();
      });
    }
  }

  Future<void> _save({required bool submit}) async {
    if (_uploading.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A receipt is still uploading. Wait a moment and try again.')));
      return;
    }
    final categories = widget.categories;
    final draft = _draft();
    final errors = validateClaim(draft, categories: categories, settings: _settings, submit: submit, currency: _currency);
    setState(() {
      _errors = errors;
      _formError = null;
      final first = errors.firstLine;
      if (first != null && first < _slots.length) _open = _slots[first].key;
    });
    if (!errors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errors.count == 1 ? 'One thing needs fixing before this can be ${submit ? 'sent' : 'saved'}.' : '${errors.count} things need fixing before this can be ${submit ? 'sent' : 'saved'}.')));
      if (_scroll.hasClients && errors.fields.isNotEmpty) _scroll.jumpTo(0);
      return;
    }
    setState(() => _saving = true);
    final input = buildClaimInput(draft, submit: submit);
    final repo = ref.read(claimsRepositoryProvider);
    ClaimDetail? saved;
    final ok = await runWrite(
      context,
      ref,
      () async {
        final id = widget.claim?.id;
        saved = id == null ? await repo.create(input) : await repo.update(id, input);
      },
      onError: (e) {
        if (!mounted) return;
        setState(() => _formError = claimsError(e));
        if (isStaleClaimError(e) && widget.claim != null) refreshClaims(ref, id: widget.claim!.id);
        if (_scroll.hasClients) _scroll.animateTo(0, duration: Motion.base, curve: Motion.emphasized);
      },
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok || saved == null) return;
    final s = saved!;
    _dirty = false;
    refreshClaims(ref, id: s.id);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.status == ClaimStatus.submitted ? '${s.claimNo} was sent for approval.' : 'Saved as a draft, ${s.claimNo}.')));
    if (widget.claim == null) {
      context.pushReplacement(ClaimsRoutes.detail(s.id));
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _leave() async {
    if (!_dirty || _saving) {
      if (!_saving) Navigator.of(context).pop();
      return;
    }
    final discard = await confirmAction(context, title: 'Leave without saving?', message: 'What you entered on this claim will be lost.', confirmLabel: 'Discard', destructive: true);
    if (discard && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final readOnly = ref.watch(readOnlyProvider);
    final currency = ref.watch(currencyProvider);
    final settings = ref.watch(claimsSettingsProvider).value ?? const ClaimsSettings();
    final draft = _draft();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final overruns = limitOverruns(draft, widget.categories);
    final returnedNote = widget.claim?.status == ClaimStatus.returned ? widget.claim?.decisionNote : null;
    final busy = _saving || _uploading.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.claim == null ? 'New claim' : 'Edit claim ${widget.claim!.claimNo}')),
        body: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
          children: [
            const ReadOnlyBanner(),
            if (returnedNote != null && returnedNote.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: InfoBanner(tone: BannerTone.warning, icon: Icons.reply_rounded, title: 'Sent back for changes', message: returnedNote)),
            if (_formError != null) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: InfoBanner(tone: BannerTone.danger, message: _formError!)),
            if (_errors.fields.isNotEmpty || _errors.lines.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: InfoBanner(tone: BannerTone.danger, message: _errors.count == 1 ? 'One thing needs fixing. It is marked below.' : '${_errors.count} things need fixing. They are marked below.')),
            AppCard(
              padding: const EdgeInsets.all(Gaps.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _title,
                    enabled: !_saving,
                    onChanged: (_) => setState(() {
                      _touch();
                      if (_errors.fields.containsKey('title')) _errors = ClaimErrors(fields: {..._errors.fields}..remove('title'), lines: _errors.lines);
                    }),
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: 'Title', hintText: 'For example: Science fair travel', counterText: '', errorText: _errors.fields['title'], errorMaxLines: 3),
                  ),
                  const SizedBox(height: Gaps.sm),
                  ClaimDayField(label: 'Date of claim', value: _claimDate, error: _errors.fields['claimDate'], onTap: _saving ? null : _pickClaimDate),
                  const SizedBox(height: Gaps.md),
                  TextField(controller: _event, enabled: !_saving, onChanged: (_) => _touch(), maxLength: 200, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'Event or trip (optional)', counterText: '', errorText: _errors.fields['event'])),
                ],
              ),
            ),
            ClaimSectionTitle('Expenses', trailing: Text(plural(_slots.length, 'line'), style: context.text.bodySmall)),
            if (_errors.fields['lines'] != null) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: Text(_errors.fields['lines']!, style: context.text.bodySmall?.copyWith(color: t.danger))),
            for (final (i, s) in _slots.indexed) ...[
              ClaimLineEditor(
                key: ValueKey(s.key),
                index: i,
                draft: s.draft,
                categories: _choices(s.draft),
                currency: currency,
                expanded: _open == s.key,
                errors: _errors.lines[i] ?? const {},
                enabled: !_saving,
                onChanged: (d) => _setLine(s, d),
                onToggle: () => setState(() => _open = _open == s.key ? null : s.key),
                onBusy: (b) => setState(() => b ? _uploading.add(s.key) : _uploading.remove(s.key)),
                limitNote: _limitNote(s.draft, overruns, currency),
                onDuplicate: _slots.length >= 40 ? null : () => _addLine(copy: s.draft.copyWith(receipts: const [])),
                onRemove: _slots.length > 1 ? () => _removeLine(s) : null,
              ),
              const SizedBox(height: Gaps.sm),
            ],
            SecondaryButton(label: 'Add another expense', icon: Icons.add_rounded, onPressed: _saving || _slots.length >= 40 ? null : _addLine),
            for (final e in overruns.entries)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.md),
                child: Builder(
                  builder: (context) {
                    final c = widget.categories.firstWhere((x) => x.id == e.key);
                    return InfoBanner(
                      tone: settings.enforceLimits ? BannerTone.danger : BannerTone.warning,
                      icon: Icons.flag_outlined,
                      title: '${c.name} is over its limit',
                      message: '${formatMinor(e.value, currency: currency)} claimed, the limit is ${formatMinor(c.limitMinor!, currency: currency)} per claim. ${settings.enforceLimits ? 'It cannot be sent like this. Reduce it or split the claim.' : 'You can still send it, but your approver will see a note.'}',
                    );
                  },
                ),
              ),
            if (settings.maxClaimAgeDays > 0) Padding(padding: const EdgeInsets.only(top: Gaps.lg), child: Text('Expenses older than ${settings.maxClaimAgeDays} days cannot be claimed.', style: context.text.bodySmall)),
          ],
        ),
        bottomNavigationBar: keyboard
            ? null
            : SafeArea(
                top: false,
                child: Container(
                  decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.border))),
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('Total', style: context.text.bodyMedium?.copyWith(color: t.textSecondary))),
                          Text(formatMinor(draft.totalMinor, currency: currency), style: figureStyle(context, size: 20)),
                        ],
                      ),
                      const SizedBox(height: Gaps.sm),
                      Row(
                        children: [
                          Expanded(flex: 5, child: SecondaryButton(label: 'Save draft', onPressed: busy || readOnly ? null : () => _save(submit: false))),
                          const SizedBox(width: Gaps.md),
                          Expanded(flex: 6, child: PrimaryButton(label: _uploading.isNotEmpty ? 'Uploading receipt...' : 'Send for approval', loading: _saving, onPressed: busy || readOnly ? null : () => _save(submit: true))),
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
