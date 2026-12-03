import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../json.dart';
import '../models/documents.dart';

/// `/documents/*` for families (the vault and requests). Staff issue and revoke on the web.
class DocumentsRepository {
  DocumentsRepository(this._api, {Future<Directory> Function()? tempDir, Future<void> Function(String path, List<int> bytes)? writeFile}) : _tempDir = tempDir ?? getTemporaryDirectory, _write = writeFile ?? _writeToDisk;
  final ApiClient _api;
  final Future<Directory> Function() _tempDir;
  final Future<void> Function(String path, List<int> bytes) _write;

  static Future<void> _writeToDisk(String path, List<int> bytes) => File(path).writeAsBytes(bytes, flush: true);

  /// A parent names the child (`studentId`); a student is limited to themselves by the API.
  Future<Paged<IssuedDocument>> documents({String? studentId, int page = 1, int pageSize = 50}) async =>
      Paged.parse(await _api.get('/documents', query: {'page': page, 'pageSize': pageSize, 'studentId': ?studentId}), IssuedDocument.fromJson);

  Future<List<DocumentTypeInfo>> types() async {
    final body = jsonMap(await _api.get('/documents/types'));
    return jsonList(body['data']).map(DocumentTypeInfo.fromJson).where((t) => t.docType.isNotEmpty).toList(growable: false);
  }

  /// The requests this person sent.
  Future<Paged<DocumentRequest>> requests({String? studentId, int page = 1, int pageSize = 30}) async =>
      Paged.parse(await _api.get('/documents/requests', query: {'page': page, 'pageSize': pageSize, 'studentId': ?studentId}), DocumentRequest.fromJson);

  Future<DocumentRequest> createRequest({required String studentId, required String docType, required String purpose, String? note}) async => DocumentRequest.fromJson(
    jsonMap(await _api.post('/documents/requests', data: {'studentId': studentId, 'docType': docType, 'purpose': purpose, if (note != null && note.trim().isNotEmpty) 'note': note.trim()})),
  );

  /// Downloads the PDF (authenticated, audited by the server) into the app's temporary folder and returns its path.
  Future<String> downloadPdf(String documentId, {required String name}) async {
    final bytes = await _api.download('/documents/$documentId/file');
    final dir = await _tempDir();
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    final path = '${dir.path}/${safe.isEmpty ? 'document' : safe}.pdf';
    await _write(path, bytes);
    return path;
  }
}

final documentsRepositoryProvider = Provider<DocumentsRepository>((ref) => DocumentsRepository(ref.watch(apiClientProvider)));
