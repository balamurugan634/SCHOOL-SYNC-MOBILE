import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';

/// Downloads payroll documents (payslip PDFs, the bank advice CSV) into one folder of the app's temporary storage.
///
/// The folder is emptied before every download, so at most one payroll file is kept on the phone and an old bank advice (it carries
/// full account numbers) never lingers. The files are opened with the system viewer or handed to the share sheet by the screens.
class PayrollFiles {
  PayrollFiles(this._api, {Future<Directory> Function()? tempDir}) : _tempDir = tempDir ?? getTemporaryDirectory;
  final ApiClient _api;
  final Future<Directory> Function() _tempDir;

  static const folderName = 'payroll';

  /// A name that is safe as a file name: letters, digits, dot, dash and underscore only.
  static String safeName(String name) {
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-').replaceAll(RegExp(r'-{2,}'), '-').replaceAll(RegExp(r'^[-.]+'), '');
    return safe.isEmpty ? 'payroll' : safe;
  }

  /// `GET`s [apiPath] (authenticated), saves it as [fileName] and returns the local path.
  Future<String> save(String apiPath, {required String fileName}) async {
    final bytes = await _api.download(apiPath);
    final base = await _tempDir();
    final dir = Directory('${base.path}/$folderName');
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // an old file that cannot be removed must not stop the new download
    }
    await dir.create(recursive: true);
    final path = '${dir.path}/${safeName(fileName)}';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }
}

final payrollFilesProvider = Provider<PayrollFiles>((ref) => PayrollFiles(ref.watch(apiClientProvider)));
