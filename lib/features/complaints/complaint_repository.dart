import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../data/json.dart';
import 'complaint_models.dart';

/// `/complaints/*`. The text of a complaint, a reply or a note is never logged or stored by this layer.
class ComplaintsRepository {
  ComplaintsRepository(this._api);
  final ApiClient _api;

  Future<ComplaintConfig> config() async => ComplaintConfig.fromJson(jsonMap(await _api.get('/complaints/config')));

  /// The "about" picker. `scope=class` = the teachers of my class (students only); `scope=all` = any staff member, searched by [q] (2+ letters).
  Future<List<ComplaintStaffPick>> staff({String scope = 'class', String? q}) async {
    final r = jsonMap(await _api.get('/complaints/staff', query: {'scope': scope, if (q != null && q.trim().isNotEmpty) 'q': q.trim()}));
    return jsonList(r['data']).map(ComplaintStaffPick.fromJson).where((s) => s.id.isNotEmpty).toList(growable: false);
  }

  /// My own complaints, newest first. [status] = `active` or `done` (null = all).
  Future<CursorPage<ComplaintMineItem>> mine({String? status, String? cursor, int limit = 20}) async =>
      CursorPage.parse(await _api.get('/complaints', query: {'status': ?status, 'cursor': ?cursor, 'limit': limit}), ComplaintMineItem.fromJson);

  /// The handler queue (`complaints:manage` at school scope).
  Future<CursorPage<ComplaintHandlerItem>> queue(ComplaintQueueFilter f, {String? cursor, int limit = 30}) async =>
      CursorPage.parse(await _api.get('/complaints/queue', query: {...f.toQuery(), 'cursor': ?cursor, 'limit': limit}), ComplaintHandlerItem.fromJson);

  Future<ComplaintOverview> overview() async => ComplaintOverview.fromJson(jsonMap(await _api.get('/complaints/overview')));

  Future<ComplaintDetail> detail(String id) async => parseComplaintDetail(await _api.get('/complaints/$id'));

  /// Raises one. The files were uploaded first (`POST /files?purpose=complaint`); [attachmentFileIds] are their ids.
  Future<ComplaintDetail> create({
    required String categoryId,
    required String subject,
    required String details,
    String? aboutStaffId,
    ComplaintPriority? priority,
    List<String> attachmentFileIds = const [],
  }) async => parseComplaintDetail(
    await _api.post('/complaints', data: {
      'categoryId': categoryId,
      'subject': subject.trim(),
      'details': details.trim(),
      'aboutStaffId': aboutStaffId,
      'priority': ?priority?.name,
      'attachmentFileIds': attachmentFileIds,
    }),
  );

  /// A public reply. The same [clientId] on a retry returns the original reply instead of posting twice.
  Future<ComplaintDetail> reply(String id, {String body = '', List<String> attachmentFileIds = const [], String? clientId}) async =>
      parseComplaintDetail(await _api.post('/complaints/$id/replies', data: {'body': body.trim(), 'attachmentFileIds': attachmentFileIds, 'clientId': ?clientId}));

  /// An internal note (handlers only; never shown to the family, no notification).
  Future<ComplaintDetail> note(String id, {String body = '', List<String> attachmentFileIds = const [], String? clientId}) async =>
      parseComplaintDetail(await _api.post('/complaints/$id/notes', data: {'body': body.trim(), 'attachmentFileIds': attachmentFileIds, 'clientId': ?clientId}));

  /// Handler: assign (or [unassign]), change status, priority or category, optionally with a public [message].
  Future<ComplaintDetail> patch(String id, {String? assigneeId, bool unassign = false, ComplaintStatus? status, ComplaintPriority? priority, String? categoryId, String? message}) async => parseComplaintDetail(
    await _api.patch('/complaints/$id', data: {
      if (unassign) 'assigneeId': null else 'assigneeId': ?assigneeId,
      if (status != null) 'status': status.code,
      if (priority != null) 'priority': priority.name,
      'categoryId': ?categoryId,
      if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
    }),
  );

  Future<ComplaintDetail> reopen(String id, String reason) async => parseComplaintDetail(await _api.post('/complaints/$id/reopen', data: {'reason': reason.trim()}));

  /// "It is sorted" (a resolved complaint, optionally with the 1-5 rating) or withdraw one that is still open.
  Future<ComplaintDetail> close(String id, {int? rating, String? comment}) async =>
      parseComplaintDetail(await _api.post('/complaints/$id/close', data: {'rating': ?rating, if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim()}));

  Future<ComplaintDetail> rate(String id, int rating, {String? comment}) async =>
      parseComplaintDetail(await _api.post('/complaints/$id/rate', data: {'rating': rating, if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim()}));
}

final complaintsRepositoryProvider = Provider<ComplaintsRepository>((ref) => ComplaintsRepository(ref.watch(apiClientProvider)));
