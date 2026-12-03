import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/staff/people.dart' show StaffMember;
import '../management/people/people_providers.dart' show staffDirectoryProvider;
import '../workspace/workspace.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';

StatusTone assetStatusTone(AssetStatus s) => switch (s) {
  AssetStatus.inUse => StatusTone.success,
  AssetStatus.inStore => StatusTone.neutral,
  AssetStatus.underRepair => StatusTone.warning,
  AssetStatus.lost => StatusTone.danger,
  AssetStatus.disposed => StatusTone.neutral,
};

StatusTone conditionTone(AssetCondition c) => switch (c) {
  AssetCondition.newer || AssetCondition.good => StatusTone.success,
  AssetCondition.fair => StatusTone.info,
  AssetCondition.poor => StatusTone.warning,
  AssetCondition.damaged => StatusTone.danger,
  AssetCondition.disposed => StatusTone.neutral,
};

StatusTone requestTone(RequestStatus s) => switch (s) {
  RequestStatus.pending => StatusTone.warning,
  RequestStatus.approved => StatusTone.info,
  RequestStatus.issued => StatusTone.success,
  RequestStatus.rejected => StatusTone.danger,
  RequestStatus.cancelled => StatusTone.neutral,
};

class AssetStatusChip extends StatelessWidget {
  const AssetStatusChip(this.status, {super.key});
  final AssetStatus status;
  @override
  Widget build(BuildContext context) => StatusChip(status.label, tone: assetStatusTone(status));
}

class RequestStatusChip extends StatelessWidget {
  const RequestStatusChip(this.status, {super.key});
  final RequestStatus status;
  @override
  Widget build(BuildContext context) => StatusChip(status.label, tone: requestTone(status), icon: status.open ? Icons.hourglass_empty_rounded : null);
}

/// "Due in 5 days", "Overdue by 2 days", "Due today" for a maintenance date; null without one.
({String text, StatusTone tone})? dueText(DateTime? due, [DateTime? now]) {
  final d = daysUntil(due, now ?? appNow());
  if (d == null) return null;
  if (d < 0) return (text: 'Overdue by ${plural(-d, 'day')}', tone: StatusTone.danger);
  if (d == 0) return (text: 'Due today', tone: StatusTone.warning);
  if (d <= 30) return (text: 'Due in ${plural(d, 'day')}', tone: d <= 7 ? StatusTone.warning : StatusTone.neutral);
  return (text: 'Due ${fmtShort(due!)}', tone: StatusTone.neutral);
}

String moneyText(WidgetRef ref, int minor) => formatMinor(minor, currency: ref.read(currencyProvider));

/// A photo of an asset or a request, fetched with the person's login and cached while shown.
class InvPhotoView extends ConsumerWidget {
  const InvPhotoView(this.photo, {super.key, this.size = 72, this.onTap});
  final InvPhoto photo;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final bytes = ref.watch(inventoryPhotoProvider(photo.fileId));
    final child = ClipRRect(
      borderRadius: BorderRadius.circular(Radii.md),
      child: SizedBox(
        width: size,
        height: size,
        child: bytes.when(
          data: (b) => Image.memory(
            b,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: t.textTertiary),
          ),
          loading: () => ColoredBox(color: t.sunken),
          error: (_, _) => ColoredBox(
            color: t.sunken,
            child: Icon(Icons.image_not_supported_outlined, color: t.textTertiary),
          ),
        ),
      ),
    );
    return Semantics(
      label: 'Photo ${photo.name}',
      image: true,
      button: onTap != null,
      child: onTap == null ? child : GestureDetector(onTap: onTap, child: child),
    );
  }
}

/// A row of photos; tapping one opens it full size.
class PhotoStrip extends StatelessWidget {
  const PhotoStrip(this.photos, {super.key});
  final List<InvPhoto> photos;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: Gaps.sm),
        itemBuilder: (_, i) => InvPhotoView(photos[i], size: 76, onTap: () => _open(context, photos[i])),
      ),
    );
  }

  void _open(BuildContext context, InvPhoto p) => showAppDialog<void>(
    context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(Gaps.md),
      child: Consumer(
        builder: (ctx, ref, _) => ref
            .watch(inventoryPhotoProvider(p.fileId))
            .when(
              data: (b) => InteractiveViewer(child: Image.memory(b)),
              loading: () => const SizedBox(height: 200, child: Center(child: CircularProgressIndicator())),
              error: (_, _) => const SizedBox(height: 120, child: Center(child: Text('Could not load the photo.'))),
            ),
      ),
    ),
  );
}

/// A label and a value line, for the facts of an asset or item. Hides itself when the value is empty.
class FactLine extends StatelessWidget {
  const FactLine(this.label, this.value, {super.key});
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    if (value == null || value!.trim().isEmpty) return const SizedBox.shrink();
    return FactRow(label, value!);
  }
}

/// The frame of a bottom-sheet form: title, [children], an error line, and the confirm button. [onSubmit] returns an error text or null
/// (the sheet closes with `true` on success).
class FormSheet extends ConsumerStatefulWidget {
  const FormSheet({super.key, required this.title, required this.children, required this.confirmLabel, required this.onSubmit, this.subtitle, this.destructive = false});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String confirmLabel;
  final bool destructive;

  /// Runs the call. Return a message to keep the sheet open with that message; throw to show the friendly error; return null on success.
  final Future<String?> Function() onSubmit;

  @override
  ConsumerState<FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends ConsumerState<FormSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    if (ref.read(readOnlyProvider)) {
      setState(() => _error = 'Your school is in view-only mode, so changes are switched off until the subscription is renewed.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final problem = await widget.onSubmit();
      if (!mounted) return;
      if (problem == null) {
        Navigator.pop(context, true);
      } else {
        setState(() {
          _busy = false;
          _error = problem;
        });
      }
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
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SheetFrame(
        title: widget.title,
        subtitle: widget.subtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Gaps.sm),
            ...widget.children,
            if (_error != null) ...[
              const SizedBox(height: Gaps.md),
              Semantics(
                liveRegion: true,
                child: InfoBanner(tone: BannerTone.danger, message: _error!),
              ),
            ],
            const SizedBox(height: Gaps.lg),
            widget.destructive
                ? FilledButton(
                    onPressed: _busy ? null : _go,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: t.dangerTint, foregroundColor: t.danger),
                    child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(widget.confirmLabel),
                  )
                : PrimaryButton(label: widget.confirmLabel, loading: _busy, onPressed: _go),
          ],
        ),
      ),
    );
  }
}

/// Opens [FormSheet] content in an app sheet; true when the call was saved.
Future<bool> showFormSheet(BuildContext context, WidgetBuilder builder) async => (await showAppSheet<bool>(context, builder: builder)) ?? false;

/// A whole-number text field for quantities.
class QuantityField extends StatelessWidget {
  const QuantityField({super.key, required this.controller, required this.label, this.onChanged, this.autofocus = false, this.helper});
  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final String? helper;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: TextInputType.number,
    onChanged: onChanged,
    decoration: InputDecoration(labelText: label, helperText: helper),
  );
}

/// A tap-to-choose staff field: opens a searchable list of the staff directory.
class StaffPickerField extends StatelessWidget {
  const StaffPickerField({super.key, required this.value, required this.onPicked, this.label = 'Staff member'});
  final StaffMember? value;
  final ValueChanged<StaffMember> onPicked;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(Radii.md),
    onTap: () async {
      final s = await showAppSheet<StaffMember>(context, builder: (_) => const _StaffPickerSheet());
      if (s != null) onPicked(s);
    },
    child: InputDecorator(
      decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.search_rounded)),
      child: Text(value == null ? 'Choose' : '${value!.name}${value!.employeeId.isEmpty ? '' : '  ·  ${value!.employeeId}'}', maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}

class _StaffPickerSheet extends ConsumerStatefulWidget {
  const _StaffPickerSheet();
  @override
  ConsumerState<_StaffPickerSheet> createState() => _StaffPickerSheetState();
}

class _StaffPickerSheetState extends ConsumerState<_StaffPickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(staffDirectoryProvider(_q));
    final height = MediaQuery.sizeOf(context).height * .7;
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SheetFrame(
        title: 'Choose a staff member',
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              AppSearchField(hint: 'Search by name', onChanged: (v) => setState(() => _q = v.trim())),
              const SizedBox(height: Gaps.sm),
              Expanded(
                child: AsyncBody(
                  value: list,
                  onRetry: () => ref.invalidate(staffDirectoryProvider(_q)),
                  isEmpty: (d) => d.items.isEmpty,
                  empty: const EmptyState(icon: Icons.person_search_outlined, title: 'Nobody found', message: 'Try another spelling.', compact: true),
                  data: (d) => ListView.builder(
                    itemCount: d.items.length,
                    itemBuilder: (_, i) => PersonTile(
                      name: d.items[i].name,
                      subtitle: [d.items[i].designation, d.items[i].employeeId].whereType<String>().where((e) => e.isNotEmpty).join('  ·  '),
                      photoUrl: d.items[i].photoUrl,
                      onTap: () => Navigator.pop(context, d.items[i]),
                    ),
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

/// A place chooser (rooms, stores, offices) fed by the inventory locations.
class LocationDropdown extends ConsumerWidget {
  const LocationDropdown({super.key, required this.value, required this.onChanged, this.label = 'Place', this.allowNone = false});
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  final bool allowNone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locations = ref.watch(inventoryLocationsProvider);
    return locations.when(
      data: (list) => DropdownButtonFormField<String?>(
        initialValue: list.any((l) => l.id == value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          if (allowNone) const DropdownMenuItem<String?>(value: null, child: Text('Keep as it is')),
          for (final l in list)
            DropdownMenuItem<String?>(
              value: l.id,
              child: Text(l.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      ),
      loading: () => const LinearProgressIndicator(minHeight: 3),
      error: (e, _) => Text('Could not load the places.', style: context.text.bodySmall?.copyWith(color: context.tokens.danger)),
    );
  }
}
