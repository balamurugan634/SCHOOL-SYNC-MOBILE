import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/util/file_actions.dart';
import '../workspace/error_copy.dart';

/// Downloads a payroll file with [download] (it returns the local path) and opens it with the system viewer.
/// When no app can open it, or opening fails, a message offers the share sheet instead. Returns whether a file was downloaded.
Future<bool> openPayrollFile(BuildContext context, WidgetRef ref, {required Future<String> Function() download, required String mimeType, String? subject}) async {
  final messenger = ScaffoldMessenger.of(context);
  final String path;
  try {
    path = await download();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyError(e)), duration: const Duration(seconds: 6)));
    return false;
  }
  final outcome = await ref.read(fileOpenerProvider).open(path, mimeType: mimeType);
  if (outcome == OpenOutcome.opened) return true;
  messenger.showSnackBar(
    SnackBar(
      content: Text(outcome == OpenOutcome.noApp ? 'No app on this phone can open this file. You can share it instead.' : 'The file could not be opened. You can share it instead.'),
      action: SnackBarAction(label: 'Share', onPressed: () => ref.read(shareServiceProvider).shareFile(path, mimeType: mimeType, subject: subject)),
      duration: const Duration(seconds: 8),
    ),
  );
  return true;
}

/// Downloads a payroll file and hands it to the system share sheet (save it to Files, send it by mail or WhatsApp).
/// Returns whether the share sheet was opened.
Future<bool> sharePayrollFile(BuildContext context, WidgetRef ref, {required Future<String> Function() download, required String mimeType, String? subject}) async {
  final messenger = ScaffoldMessenger.of(context);
  final origin = shareOrigin(context);
  final String path;
  try {
    path = await download();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyError(e)), duration: const Duration(seconds: 6)));
    return false;
  }
  try {
    await ref.read(shareServiceProvider).shareFile(path, mimeType: mimeType, subject: subject, origin: origin);
    return true;
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('The share sheet could not be opened.')));
    return false;
  }
}

const pdfMime = 'application/pdf';
const csvMime = 'text/csv';
