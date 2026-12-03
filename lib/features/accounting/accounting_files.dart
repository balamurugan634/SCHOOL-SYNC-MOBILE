import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';

/// Downloads a statement (PDF, Excel or CSV) into one folder of the app's temporary storage, the way the payroll documents are kept: the
/// folder is emptied before every download, so at most one file is on the phone, and it is opened with the system viewer or handed to the
/// share sheet by the screen.
class AccountingFiles {
  AccountingFiles(this._api, {Future<Directory> Function()? tempDir}) : _tempDir = tempDir ?? getTemporaryDirectory;
  final ApiClient _api;
  final Future<Directory> Function() _tempDir;

  static const folderName = 'accounting';

  /// A name that is safe as a file name: letters, digits, dot, dash and underscore only.
  static String safeName(String name) {
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-').replaceAll(RegExp(r'-{2,}'), '-').replaceAll(RegExp(r'^[-.]+'), '');
    return safe.isEmpty ? 'statement' : safe;
  }

  /// `GET`s [apiPath] with [query] (authenticated), saves it as [fileName] and returns the local path.
  Future<String> save(String apiPath, {Map<String, dynamic>? query, required String fileName}) async {
    final bytes = await _api.download(apiPath, query: query);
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

final accountingFilesProvider = Provider<AccountingFiles>((ref) => AccountingFiles(ref.watch(apiClientProvider)));
