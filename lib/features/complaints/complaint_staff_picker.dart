import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import 'complaint_models.dart';
import 'complaint_providers.dart';

/// Opens the "who is it about" chooser and returns the staff member picked (null = closed without choosing).
/// A student may pick from the teachers of their class or search all staff; a staff member searches all staff.
Future<ComplaintStaffPick?> pickComplaintStaff(BuildContext context, {required bool family}) => showAppSheet<ComplaintStaffPick>(context, builder: (_) => _StaffPickerSheet(family: family));

class _StaffPickerSheet extends ConsumerStatefulWidget {
  const _StaffPickerSheet({required this.family});
  final bool family;

  @override
  ConsumerState<_StaffPickerSheet> createState() => _StaffPickerSheetState();
}

class _StaffPickerSheetState extends ConsumerState<_StaffPickerSheet> {
  late bool _mine = widget.family;
  String _q = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _typed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _q = v.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Two letters at least are searched; fewer shows the first people on the list.
    final key = (scope: _mine ? 'class' : 'all', q: !_mine && _q.length >= 2 ? _q : '');
    final v = ref.watch(complaintStaffProvider(key));
    final height = MediaQuery.sizeOf(context).height * .78;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.page, 0, 4, 0),
                child: Row(
                  children: [
                    Expanded(child: Semantics(header: true, child: Text('Who is it about?', style: context.text.headlineSmall))),
                    IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
              ),
              if (widget.family) FilterChips<bool>(options: const [true, false], selected: _mine, onSelected: (m) => setState(() => _mine = m), labelOf: (m) => m ? 'My teachers' : 'Anyone on the staff'),
              if (!_mine)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.sm),
                  child: AppSearchField(hint: 'Search staff by name', onChanged: _typed, autofocus: !widget.family),
                ),
              Expanded(
                child: AsyncBody<List<ComplaintStaffPick>>(
                  value: v,
                  onRetry: () => ref.invalidate(complaintStaffProvider(key)),
                  isEmpty: (l) => l.isEmpty,
                  empty: EmptyState(
                    icon: Icons.person_search_outlined,
                    compact: true,
                    title: _mine ? 'No teachers found' : 'Nobody found',
                    message: _mine ? 'We could not find the teachers of your class. Choose "Anyone on the staff" to search.' : 'Try another spelling.',
                  ),
                  data: (list) => ListView.separated(
                    padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xl),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: Gaps.sm),
                    itemBuilder: (_, i) {
                      final s = list[i];
                      return AppCard(
                        padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.md),
                        semanticLabel: '${s.name}. ${s.detail}. Choose',
                        onTap: () => Navigator.of(context).pop(s),
                        child: Row(
                          children: [
                            UserAvatar(name: s.name, size: 40),
                            const SizedBox(width: Gaps.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                                  if (s.detail.isNotEmpty) Text(s.detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
                                ],
                              ),
                            ),
                            if (s.teachesMyClass) const StatusChip('Your class', tone: StatusTone.brand),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
