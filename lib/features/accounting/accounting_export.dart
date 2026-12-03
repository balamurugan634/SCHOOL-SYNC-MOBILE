import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart' show appNow;
import '../payslips/payroll_files_ui.dart';
import 'accounting_repository.dart';

/// Download or share a statement as PDF, Excel or CSV (permission `ledger:export`). [filters] are the screen's own query parameters (the
/// period, the comparison, the date, the account) so the file holds what the screen shows. The download is audited by the server.
Future<void> showAccountingExportSheet(BuildContext context, {required ExportStatement statement, Map<String, dynamic> filters = const {}, String? subtitle}) => showAppSheet<void>(
  context,
  builder: (_) => _ExportSheet(statement: statement, filters: filters, subtitle: subtitle),
);

class _ExportSheet extends ConsumerStatefulWidget {
  const _ExportSheet({required this.statement, required this.filters, this.subtitle});
  final ExportStatement statement;
  final Map<String, dynamic> filters;
  final String? subtitle;

  @override
  ConsumerState<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<_ExportSheet> {
  ExportFormat? _busy;

  Future<void> _run(ExportFormat format, {required bool share}) async {
    setState(() => _busy = format);
    final repo = ref.read(accountingRepositoryProvider);
    Future<String> download() => repo.downloadStatement(widget.statement, format, filters: widget.filters, today: appNow());
    final subject = '${widget.statement.title} (${format.label})';
    if (share) {
      await sharePayrollFile(context, ref, download: download, mimeType: format.mime, subject: subject);
    } else {
      await openPayrollFile(context, ref, download: download, mimeType: format.mime, subject: subject);
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    const subtitles = {ExportFormat.pdf: 'To read, print or send', ExportFormat.xlsx: 'A spreadsheet with every row', ExportFormat.csv: 'Plain rows for any spreadsheet or accounting tool'};
    const icons = {ExportFormat.pdf: Icons.picture_as_pdf_outlined, ExportFormat.xlsx: Icons.grid_on_outlined, ExportFormat.csv: Icons.table_chart_outlined};
    Widget row(ExportFormat f) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
      child: Row(
        children: [
          IconTile(icon: icons[f]!, size: 36, iconSize: 20),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${widget.statement.title} (${f.label})', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                Text(subtitles[f]!, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
              ],
            ),
          ),
          if (_busy == f)
            const Padding(
              padding: EdgeInsets.all(Gaps.md),
              child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else ...[
            IconButton(tooltip: 'Open ${f.label}', onPressed: _busy == null ? () => _run(f, share: false) : null, icon: const Icon(Icons.open_in_new_rounded)),
            IconButton(tooltip: 'Share ${f.label}', onPressed: _busy == null ? () => _run(f, share: true) : null, icon: const Icon(Icons.ios_share_rounded)),
          ],
        ],
      ),
    );
    return SheetFrame(
      title: 'Download',
      subtitle: widget.subtitle ?? widget.statement.title,
      child: RowGroup(children: [for (final f in ExportFormat.values) row(f)]),
    );
  }
}

/// The app-bar button that opens the download sheet. Callers show it only when the person holds `ledger:export`.
class ExportAction extends StatelessWidget {
  const ExportAction({super.key, required this.statement, required this.filters, this.subtitle});
  final ExportStatement statement;
  final Map<String, dynamic> filters;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Download ${statement.title.toLowerCase()}',
    onPressed: () => showAccountingExportSheet(context, statement: statement, filters: filters, subtitle: subtitle),
    icon: const Icon(Icons.download_rounded),
  );
}
