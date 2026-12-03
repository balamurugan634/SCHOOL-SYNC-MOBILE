import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../json.dart';
import '../models/claims.dart';

/// Expense claims: my own claims, the approvers' queue and accounts' payments (`/claims`).
class ClaimsRepository {
  ClaimsRepository(this._api);
  final ApiClient _api;

  // ── reference data ──
  Future<List<ClaimCategory>> categories() async => ClaimCategory.list(await _api.get('/claims/categories'));

  Future<ClaimsSettings> settings() async => ClaimsSettings.fromJson(jsonMap(await _api.get('/claims/settings')));

  Future<ClaimOverview> overview() async => ClaimOverview.fromJson(jsonMap(await _api.get('/claims/overview')));

  // ── lists ──
  /// My claims, newest first (drafts included).
  Future<CursorPage<ClaimSummary>> mine({ClaimStatus? status, String? q, String? cursor, int limit = 20}) async => CursorPage.parse(
    await _api.get('/claims', query: {'limit': limit, if (status != null) 'status': status.name, if (q != null && q.trim().isNotEmpty) 'q': q.trim(), 'cursor': ?cursor}),
    ClaimSummary.fromJson,
  );

  /// Everybody's submitted claims (never drafts, never my own). [status] is a claim status or `all`; [salary] (`none` | `scheduled`) narrows approved ones.
  Future<CursorPage<ClaimSummary>> queue({String status = 'submitted', String? salary, String? q, String? cursor, int limit = 20}) async => CursorPage.parse(
    await _api.get('/claims/queue', query: {'limit': limit, 'status': status, 'salary': ?salary, if (q != null && q.trim().isNotEmpty) 'q': q.trim(), 'cursor': ?cursor}),
    ClaimSummary.fromJson,
  );

  Future<ClaimDetail> detail(String id) async => ClaimDetail.fromJson(jsonMap(await _api.get('/claims/$id')));

  // ── the claimant ──
  Future<ClaimDetail> create(ClaimInput input) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims', data: input.toJson())));

  /// Edits a draft or returned claim; the lines sent REPLACE all lines.
  Future<ClaimDetail> update(String id, ClaimInput input) async => ClaimDetail.fromJson(jsonMap(await _api.patch('/claims/$id', data: input.toJson())));

  Future<void> delete(String id) async {
    await _api.delete('/claims/$id');
  }

  Future<ClaimDetail> submit(String id) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims/$id/submit')));

  Future<ClaimDetail> withdraw(String id) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims/$id/withdraw')));

  // ── approvers ──
  /// Approves in full, or line by line: lines that are not listed are approved in full.
  Future<ClaimDetail> approve(String id, {String? note, List<ClaimLineDecision> lines = const []}) async => ClaimDetail.fromJson(
    jsonMap(await _api.post('/claims/$id/approve', data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim(), if (lines.isNotEmpty) 'lines': [for (final l in lines) l.toJson()]})),
  );

  Future<ClaimDetail> reject(String id, {required String note}) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims/$id/reject', data: {'note': note.trim()})));

  Future<ClaimDetail> returnClaim(String id, {required String note}) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims/$id/return', data: {'note': note.trim()})));

  // ── accounts ──
  Future<ClaimDetail> pay(String id, ClaimPayInput input) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims/$id/pay', data: input.toJson())));

  Future<ClaimDetail> unschedule(String id) async => ClaimDetail.fromJson(jsonMap(await _api.post('/claims/$id/unschedule')));

  Future<ClaimBulkPayResult> bulkPay(List<String> ids, ClaimPayInput input) async => ClaimBulkPayResult.fromJson(jsonMap(await _api.post('/claims/bulk-pay', data: {...input.toJson(), 'ids': ids})));

  // ── receipts ──
  /// The bytes of a receipt (`GET /files/:id`, authenticated).
  Future<Uint8List> receiptBytes(String fileId) => _api.download('/files/$fileId');
}

final claimsRepositoryProvider = Provider<ClaimsRepository>((ref) => ClaimsRepository(ref.watch(apiClientProvider)));
