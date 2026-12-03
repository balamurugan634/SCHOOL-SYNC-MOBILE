import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/paged.dart';
import '../../data/json.dart';
import '../../data/models/documents.dart';
import '../../data/repositories/documents_repository.dart';

/// The vault of one child (null = the signed-in student).
class DocumentsNotifier extends PagedNotifier<IssuedDocument, String?> {
  DocumentsNotifier(super.arg);

  @override
  Future<Paged<IssuedDocument>> fetch(int page) => ref.read(documentsRepositoryProvider).documents(studentId: arg, page: page);
}

final documentsProvider = AsyncNotifierProvider.autoDispose.family<DocumentsNotifier, PagedList<IssuedDocument>, String?>(DocumentsNotifier.new);

class DocumentRequestsNotifier extends PagedNotifier<DocumentRequest, String?> {
  DocumentRequestsNotifier(super.arg);

  @override
  Future<Paged<DocumentRequest>> fetch(int page) => ref.read(documentsRepositoryProvider).requests(studentId: arg, page: page);
}

final documentRequestsProvider = AsyncNotifierProvider.autoDispose.family<DocumentRequestsNotifier, PagedList<DocumentRequest>, String?>(DocumentRequestsNotifier.new);

/// What can be requested. Falls back to the standard certificates if the catalogue cannot be loaded.
final documentTypesProvider = FutureProvider.autoDispose<List<DocumentTypeInfo>>((ref) async {
  try {
    final all = await ref.watch(documentsRepositoryProvider).types();
    final ok = all.where((t) => t.requestable).toList(growable: false);
    return ok.isEmpty ? fallbackDocumentTypes : ok;
  } catch (_) {
    return fallbackDocumentTypes;
  }
});
