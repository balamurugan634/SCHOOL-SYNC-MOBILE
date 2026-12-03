import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/claims_repository.dart';
import '../../router/routes_claims.dart';
import '../workspace/workspace.dart';
import 'claim_decision_sheets.dart';
import 'claim_pay_sheet.dart';
import 'claim_widgets.dart';
import 'claims_access.dart';
import 'claims_logic.dart';
import 'claims_providers.dart';

/// Filters of "My claims": a status (null = all).
const List<(ClaimStatus?, String)> _mineFilters = [
  (null, 'All'),
  (ClaimStatus.draft, 'Drafts'),
  (ClaimStatus.submitted, 'Waiting'),
  (ClaimStatus.returned, 'Sent back'),
  (ClaimStatus.approved, 'Approved'),
  (ClaimStatus.paid, 'Paid'),
  (ClaimStatus.rejected, 'Rejected'),
];

/// Filters of the approvers' queue: the API `status`.
const List<(String, String)> _approveFilters = [('submitted', 'Waiting'), ('approved', 'Approved'), ('returned', 'Sent back'), ('rejected', 'Rejected'), ('paid', 'Paid'), ('all', 'All')];

/// Filters of accounts' queue: the API `status`, `salary`, and the label.
const List<(String, String?, String)> _payFilters = [('approved', 'none', 'Ready to pay'), ('approved', 'scheduled', 'On salary'), ('paid', null, 'Paid')];

/// Expense claims: my own claims, the claims waiting for my decision (approvers) and the claims to pay (accounts). The tabs shown follow
/// the permissions; the API still enforces every call.
class ClaimsScreen extends ConsumerStatefulWidget {
  const ClaimsScreen({super.key, this.initialTab});
  final ClaimsTab? initialTab;

  @override
  ConsumerState<ClaimsScreen> createState() => _ClaimsScreenState();
}

class _ClaimsScreenState extends ConsumerState<ClaimsScreen> {
  ClaimsTab? _tab;
  int _mine = 0;
  int _approve = 0;
  int _pay = 0;
  String _q = '';
  Timer? _debounce;
  final Set<String> _selected = {};

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  ClaimsTab _effective(ClaimsAccess a) {
    final want = _tab ?? widget.initialTab;
    return want != null && a.tabs.contains(want) ? want : a.tabs.first;
  }

  void _search(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _q = v.trim());
    });
  }

  void _switch(ClaimsTab t) => setState(() {
    _tab = t;
    _q = '';
    _selected.clear();
  });

  void _open(ClaimSummary c) => unawaited(context.push(ClaimsRoutes.detail(c.id)));

  // ── approvers ───────────────────────────────────────────────────────────────

  Future<void> _quickApprove(ClaimSummary c, String currency) async {
    if (claimsReadOnlyGuard(context, ref)) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showQuickApproveDialog(
      context,
      claim: c,
      currency: currency,
      onApprove: (note) async {
        try {
          await ref.read(claimsRepositoryProvider).approve(c.id, note: note);
        } catch (e) {
          if (isStaleClaimError(e)) refreshClaims(ref);
          rethrow;
        }
      },
      onReview: () => _open(c),
    );
    if (ok && mounted) {
      refreshClaims(ref);
      messenger.showSnackBar(SnackBar(content: Text('${c.claimNo} was approved.')));
    }
  }

  Future<void> _reject(ClaimSummary c) async {
    if (claimsReadOnlyGuard(context, ref)) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showClaimReasonDialog(
      context,
      title: 'Reject ${c.claimNo}?',
      message: 'The claim is closed and ${c.claimantName.split(' ').first} is told why.',
      confirmLabel: 'Reject',
      noteLabel: 'Reason',
      destructive: true,
      onSubmit: (note) async {
        try {
          await ref.read(claimsRepositoryProvider).reject(c.id, note: note);
        } catch (e) {
          if (isStaleClaimError(e)) refreshClaims(ref);
          rethrow;
        }
      },
    );
    if (ok && mounted) {
      refreshClaims(ref);
      messenger.showSnackBar(SnackBar(content: Text('${c.claimNo} was rejected.')));
    }
  }

  // ── accounts ────────────────────────────────────────────────────────────────

  Future<void> _payClaims(List<ClaimSummary> claims, String currency) async {
    if (claims.isEmpty || claimsReadOnlyGuard(context, ref)) return;
    final result = await showClaimPaySheet(context, claims: claims, currency: currency);
    if (result == null || !mounted) return;
    setState(_selected.clear);
    refreshClaims(ref);
    await showClaimPayResult(context, result);
  }

  // ── build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(staffMeProvider);
    if (me == null) return const SizedBox.shrink();
    final access = ClaimsAccess.of(me);
    if (!access.any) {
      return Scaffold(appBar: AppBar(title: const Text('Expense claims')), body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role does not include expense claims. Ask your school office if you think this is a mistake.'));
    }
    final tab = _effective(access);
    final currency = ref.watch(currencyProvider);
    final readOnly = ref.watch(readOnlyProvider);
    final overview = ref.watch(claimsOverviewProvider).value;

    final ClaimQueueQuery? queue = switch (tab) {
      ClaimsTab.mine => null,
      ClaimsTab.approve => (status: _approveFilters[_approve].$1, salary: null, q: _q),
      ClaimsTab.pay => (status: _payFilters[_pay].$1, salary: _payFilters[_pay].$2, q: _q),
    };
    final AsyncValue<CursorList<ClaimSummary>> list = tab == ClaimsTab.mine ? ref.watch(myClaimsProvider((status: _mineFilters[_mine].$1, q: _q))) : ref.watch(claimQueueProvider(queue!));

    Future<void> refresh() async {
      ref.invalidate(claimsOverviewProvider);
      if (tab == ClaimsTab.mine) {
        final p = myClaimsProvider((status: _mineFilters[_mine].$1, q: _q));
        ref.invalidate(p);
        try {
          await ref.read(p.future);
        } catch (_) {}
      } else {
        final p = claimQueueProvider(queue!);
        ref.invalidate(p);
        try {
          await ref.read(p.future);
        } catch (_) {}
      }
    }

    void more() => tab == ClaimsTab.mine ? ref.read(myClaimsProvider((status: _mineFilters[_mine].$1, q: _q)).notifier).loadMore() : ref.read(claimQueueProvider(queue!).notifier).loadMore();

    final items = list.value?.items ?? const <ClaimSummary>[];
    final selectedClaims = [
      for (final c in items)
        if (_selected.contains(c.id)) c,
    ];
    final readySelectable = tab == ClaimsTab.pay && _pay == 0 && !readOnly;

    return StaffFrame(
      title: 'Expense claims',
      headerExtra: access.tabs.length > 1 ? _TabChips(tabs: access.tabs, selected: tab, onSelected: _switch, counts: {ClaimsTab.approve: overview?.waiting?.count ?? 0, ClaimsTab.pay: overview?.ready?.count ?? 0}) : null,
      fab: tab == ClaimsTab.mine && access.canRaise ? FloatingActionButton.extended(onPressed: readOnly ? null : () => context.push(ClaimsRoutes.create), icon: const Icon(Icons.add_rounded), label: const Text('New claim'), tooltip: readOnly ? 'View-only mode' : 'Raise a claim') : null,
      bottom: selectedClaims.isEmpty
          ? null
          : _BulkBar(
              count: selectedClaims.length,
              amount: formatMinor(selectedClaims.fold(0, (a, c) => a + c.amountMinor), currency: currency),
              onClear: () => setState(_selected.clear),
              onPay: () => _payClaims(selectedClaims, currency),
            ),
      body: RefreshScroll(
        onRefresh: refresh,
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 96),
        children: [
          const ReadOnlyBanner(),
          ..._top(tab, overview, currency),
          Padding(
            padding: const EdgeInsets.only(top: Gaps.md, bottom: Gaps.xs),
            child: AppSearchField(key: ValueKey('search-${tab.name}'), hint: 'Search by title, number or name', onChanged: _search, onClear: () => _search('')),
          ),
          _FilterRow(
            labels: switch (tab) {
              ClaimsTab.mine => [for (final f in _mineFilters) f.$2],
              ClaimsTab.approve => [for (final f in _approveFilters) f.$2],
              ClaimsTab.pay => [for (final f in _payFilters) f.$3],
            },
            selected: switch (tab) {
              ClaimsTab.mine => _mine,
              ClaimsTab.approve => _approve,
              ClaimsTab.pay => _pay,
            },
            counts: switch (tab) {
              ClaimsTab.approve => {0: overview?.waiting?.count ?? 0},
              ClaimsTab.pay => {0: overview?.ready?.count ?? 0, 1: overview?.withSalary?.count ?? 0},
              _ => const {},
            },
            onSelected: (i) => setState(() {
              _selected.clear();
              switch (tab) {
                case ClaimsTab.mine:
                  _mine = i;
                case ClaimsTab.approve:
                  _approve = i;
                case ClaimsTab.pay:
                  _pay = i;
              }
            }),
          ),
          if (readySelectable && items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.xs),
              child: Row(
                children: [
                  Checkbox(
                    value: _selected.isEmpty ? false : (_selected.length == items.length ? true : null),
                    tristate: true,
                    onChanged: (_) => setState(() {
                      if (_selected.length == items.length) {
                        _selected.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(items.map((c) => c.id));
                      }
                    }),
                  ),
                  Expanded(child: Text(_selected.isEmpty ? 'Select claims to pay them together' : '${_selected.length} of ${items.length} selected', style: context.text.bodyMedium)),
                ],
              ),
            ),
          const SizedBox(height: Gaps.xs),
          ..._rows(tab, list, currency, readOnly: readOnly, readySelectable: readySelectable, refresh: refresh, more: more),
        ],
      ),
    );
  }

  /// The figures above the search: mine (all four totals), or what is waiting for the approver / accounts.
  List<Widget> _top(ClaimsTab tab, ClaimOverview? o, String currency) {
    final t = context.tokens;
    const none = ClaimAmount();
    switch (tab) {
      case ClaimsTab.mine:
        return [
          ClaimFigures(
            currency: currency,
            figures: [
              ClaimFigure(label: 'Drafts', amount: o?.drafts ?? none, color: t.chart[2], onTap: () => setState(() => _mine = 1)),
              ClaimFigure(label: 'Waiting', amount: o?.open ?? none, color: t.chart[1], onTap: () => setState(() => _mine = 2)),
              ClaimFigure(label: 'Approved', amount: o?.approved ?? none, color: t.chart[3], onTap: () => setState(() => _mine = 4)),
              ClaimFigure(label: 'Paid in ${appNow().year}', amount: o?.paid ?? none, color: t.chart[0], onTap: () => setState(() => _mine = 5)),
            ],
          ),
        ];
      case ClaimsTab.approve:
        return [
          ClaimFigures(currency: currency, figures: [ClaimFigure(label: 'Waiting for your decision', amount: o?.waiting ?? none, color: t.chart[1])]),
          if (_approve == 0 && (o?.waiting?.count ?? 0) > 0) const Padding(padding: EdgeInsets.only(top: Gaps.sm), child: QuietLine('Swipe a claim right to approve it, left to reject it. Tap one to check every line.', icon: Icons.swipe_rounded)),
        ];
      case ClaimsTab.pay:
        return [
          ClaimFigures(
            currency: currency,
            figures: [
              ClaimFigure(label: 'Ready to pay', amount: o?.ready ?? none, color: t.chart[3], onTap: () => setState(() => _pay = 0)),
              ClaimFigure(label: 'On salary', amount: o?.withSalary ?? none, color: t.chart[0], onTap: () => setState(() => _pay = 1)),
            ],
          ),
        ];
    }
  }

  List<Widget> _rows(ClaimsTab tab, AsyncValue<CursorList<ClaimSummary>> list, String currency, {required bool readOnly, required bool readySelectable, required Future<void> Function() refresh, required VoidCallback more}) {
    if (!list.hasValue) {
      if (list.hasError) return [ErrorState(error: list.error!, onRetry: () => unawaited(refresh()), compact: true)];
      return const [SkeletonList(count: 3, padding: EdgeInsets.zero)];
    }
    final data = list.requireValue;
    if (data.items.isEmpty) return [_empty(tab)];
    return [
      for (final c in data.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: _card(tab, c, currency, readOnly: readOnly, readySelectable: readySelectable)),
      CursorFooter(list: data, onMore: more),
    ];
  }

  Widget _empty(ClaimsTab tab) {
    final searching = _q.isNotEmpty;
    if (searching) return ClaimsEmpty(title: 'Nothing found', message: 'No claim matches "$_q".');
    final access = ClaimsAccess.of(ref.read(staffMeProvider));
    final readOnly = ref.read(readOnlyProvider);
    return switch (tab) {
      ClaimsTab.mine => _mine == 0
          ? ClaimsEmpty(title: 'No claims yet', message: 'Spent your own money for the school? Add the bills here and get it back.', actionLabel: access.canRaise && !readOnly ? 'Raise a claim' : null, onAction: access.canRaise && !readOnly ? () => context.push(ClaimsRoutes.create) : null)
          : ClaimsEmpty(title: 'No ${_mineFilters[_mine].$2.toLowerCase()} claims', message: 'Nothing matches this filter.'),
      ClaimsTab.approve => _approve == 0 ? const ClaimsEmpty(title: 'All caught up', message: 'No claim is waiting for your decision.') : ClaimsEmpty(title: 'No ${_approveFilters[_approve].$2.toLowerCase()} claims', message: 'Nothing matches this filter.'),
      ClaimsTab.pay => _pay == 0 ? const ClaimsEmpty(title: 'Nothing to pay', message: 'Approved claims that are not paid yet show up here.') : const ClaimsEmpty(title: 'Nothing here', message: 'No claim matches this filter.'),
    };
  }

  Widget _card(ClaimsTab tab, ClaimSummary c, String currency, {required bool readOnly, required bool readySelectable}) {
    final t = context.tokens;
    switch (tab) {
      case ClaimsTab.mine:
        return ClaimCard(claim: c, currency: currency, onTap: () => _open(c));
      case ClaimsTab.approve:
        final actionable = c.status == ClaimStatus.submitted && !c.mine && !readOnly;
        final card = ClaimCard(
          claim: c,
          currency: currency,
          showClaimant: true,
          onTap: () => _open(c),
          trailingAction: actionable
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(onPressed: () => _quickApprove(c, currency), icon: const Icon(Icons.check_rounded, size: 18), label: const Text('Approve'), style: FilledButton.styleFrom(minimumSize: const Size(48, 44))),
                )
              : null,
        );
        if (!actionable) return card;
        return Dismissible(
          key: ValueKey('claim-${c.id}'),
          confirmDismiss: (dir) async {
            // The row stays; the list is refreshed once the decision is saved.
            if (dir == DismissDirection.startToEnd) {
              unawaited(_quickApprove(c, currency));
            } else {
              unawaited(_reject(c));
            }
            return false;
          },
          background: _SwipeBackground(color: t.successTint, fg: t.success, icon: Icons.check_rounded, label: 'Approve', alignment: Alignment.centerLeft),
          secondaryBackground: _SwipeBackground(color: t.dangerTint, fg: t.danger, icon: Icons.close_rounded, label: 'Reject', alignment: Alignment.centerRight),
          child: card,
        );
      case ClaimsTab.pay:
        final ready = c.status == ClaimStatus.approved && !c.onSalary;
        return ClaimCard(
          claim: c,
          currency: currency,
          showClaimant: true,
          onTap: () => _open(c),
          leading: readySelectable && ready
              ? Checkbox(
                  value: _selected.contains(c.id),
                  onChanged: (v) => setState(() => v == true ? _selected.add(c.id) : _selected.remove(c.id)),
                )
              : null,
          trailingAction: c.onSalary
              ? Text('Added to the ${monthLabel(c.salaryMonth)} salary', style: context.text.bodySmall)
              : (ready && !readOnly ? Align(alignment: Alignment.centerLeft, child: FilledButton.tonalIcon(onPressed: () => _payClaims([c], currency), icon: const Icon(Icons.payments_outlined, size: 18), label: const Text('Pay'), style: FilledButton.styleFrom(minimumSize: const Size(48, 44)))) : null),
        );
    }
  }
}

/// The tabs of the screen: My claims / To approve / To pay, with a count where there is work waiting.
class _TabChips extends StatelessWidget {
  const _TabChips({required this.tabs, required this.selected, required this.onSelected, required this.counts});
  final List<ClaimsTab> tabs;
  final ClaimsTab selected;
  final ValueChanged<ClaimsTab> onSelected;
  final Map<ClaimsTab, int> counts;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
      itemCount: tabs.length,
      separatorBuilder: (_, _) => const SizedBox(width: Gaps.sm),
      itemBuilder: (_, i) {
        final t = tabs[i];
        final n = counts[t] ?? 0;
        return AppChip(label: t.label, selected: t == selected, count: n > 0 ? n : null, onTap: () => onSelected(t));
      },
    ),
  );
}

/// Filter chips (index based, with optional counts) inside the scrolling page.
class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.labels, required this.selected, required this.onSelected, this.counts = const {}});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final Map<int, int> counts;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: labels.length,
      separatorBuilder: (_, _) => const SizedBox(width: Gaps.sm),
      itemBuilder: (_, i) {
        final n = counts[i] ?? 0;
        return AppChip(label: labels[i], selected: i == selected, count: n > 0 ? n : null, onTap: () => onSelected(i));
      },
    ),
  );
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({required this.color, required this.fg, required this.icon, required this.label, required this.alignment});
  final Color color;
  final Color fg;
  final IconData icon;
  final String label;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.lg)),
    alignment: alignment,
    padding: const EdgeInsets.symmetric(horizontal: Gaps.xl),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: fg),
        const SizedBox(width: Gaps.sm),
        Text(label, style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700)),
      ],
    ),
  );
}

/// The bar that appears while claims are ticked for a joint payment.
class _BulkBar extends StatelessWidget {
  const _BulkBar({required this.count, required this.amount, required this.onClear, required this.onPay});
  final int count;
  final String amount;
  final VoidCallback onClear;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.border))),
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
        child: Row(
          children: [
            IconButton(tooltip: 'Clear selection', onPressed: onClear, icon: const Icon(Icons.close_rounded)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(plural(count, 'claim'), style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Text(amount, style: context.text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: Gaps.sm),
            SizedBox(width: 150, child: PrimaryButton(label: 'Pay selected', onPressed: onPay, haptic: true)),
          ],
        ),
      ),
    );
  }
}
