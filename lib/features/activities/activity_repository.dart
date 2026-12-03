import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../data/json.dart';
import 'activity_models.dart';

/// The catalogue filter. A record, so equal filters are the same provider.
typedef ActivityQuery = ({String q, String? categoryId, ActivityStatus? status, bool mineOnly, bool inChargeOnly, bool joinableOnly});
const ActivityQuery emptyActivityQuery = (q: '', categoryId: null, status: null, mineOnly: false, inChargeOnly: false, joinableOnly: false);

/// Members of one activity: `(activityId, status)` where status is current | pending | waitlisted | all.
typedef MembersQuery = ({String activityId, String status});

/// Sessions of one activity: `(activityId, when)` where when is upcoming | past | all.
typedef SessionsQuery = ({String activityId, String when});

/// Achievements: of one activity, of one student (the student's own), or everything the caller may see.
typedef AchievementQuery = ({String? activityId, String? studentId});

/// `/activities/*`. Photos and certificates are uploaded first (`POST /files?purpose=activity`).
class ActivitiesRepository {
  ActivitiesRepository(this._api);
  final ApiClient _api;

  Future<Paged<ActivityCard>> list(ActivityQuery f, {int page = 1, int pageSize = 20}) async => Paged.parse(
    await _api.get(
      '/activities',
      query: {
        'page': page,
        'pageSize': pageSize,
        if (f.q.trim().isNotEmpty) 'q': f.q.trim(),
        'categoryId': ?f.categoryId,
        if (f.status != null) 'status': f.status!.code,
        if (f.mineOnly) 'mine': 'true',
        if (f.inChargeOnly) 'inCharge': 'true',
        if (f.joinableOnly) 'joinable': 'true',
      },
    ),
    ActivityCard.fromJson,
  );

  Future<ActivityDetail> detail(String id) async => ActivityDetail.fromJson(jsonMap(await _api.get('/activities/$id')));

  /// The student joins (the family's tap is the consent). The answer is the activity again: `my` shows the result.
  Future<ActivityDetail> join(String id) async => ActivityDetail.fromJson(jsonMap(await _api.post('/activities/$id/join')));
  Future<ActivityDetail> leave(String id) async => ActivityDetail.fromJson(jsonMap(await _api.post('/activities/$id/leave')));

  Future<MyActivities> mine({String? academicYearId}) async => MyActivities.fromJson(jsonMap(await _api.get('/activities/my', query: {'academicYearId': ?academicYearId})));
  Future<List<ActivityCategory>> categories() async => jsonList(jsonMap(await _api.get('/activities/categories'))['data']).map(ActivityCategory.fromJson).toList(growable: false);
  Future<ActivitiesOverview> overview() async => ActivitiesOverview.fromJson(jsonMap(await _api.get('/activities/overview')));

  /// Management: change an activity's status (open it for sign-up, run it, close it).
  Future<ActivityDetail> setStatus(String id, ActivityStatus status) async => ActivityDetail.fromJson(jsonMap(await _api.patch('/activities/$id', data: {'status': status.code})));

  // ── requests and members ─────────────────────────────────────────────────────

  Future<CursorPage<ActivityRequest>> requests({String status = 'pending', String? activityId, String? cursor}) async =>
      CursorPage.parse(await _api.get('/activities/requests', query: {'status': status, 'activityId': ?activityId, 'cursor': ?cursor, 'limit': 30}), ActivityRequest.fromJson);

  /// Approve: the student gets the place, or the waiting list when the activity is full. Answers the new participation status.
  Future<ParticipantStatus> approve(String activityId, String participationId, {String? note}) async =>
      ParticipantStatus.parse(jsonMap(await _api.post('/activities/$activityId/requests/$participationId/approve', data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()}))['status']);

  Future<ParticipantStatus> reject(String activityId, String participationId, {String? note}) async =>
      ParticipantStatus.parse(jsonMap(await _api.post('/activities/$activityId/requests/$participationId/reject', data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()}))['status']);

  Future<CursorPage<Participant>> participants(MembersQuery f, {String? cursor}) async =>
      CursorPage.parse(await _api.get('/activities/${f.activityId}/participants', query: {'status': f.status, 'cursor': ?cursor, 'limit': 50}), Participant.fromJson);

  Future<AddResult> addClasses(String activityId, List<String> sectionIds, {bool overCapacity = false}) async =>
      AddResult.fromJson(jsonMap(await _api.post('/activities/$activityId/participants', data: {'studentIds': <String>[], 'sectionIds': sectionIds, 'overCapacity': overCapacity})));

  Future<({int removed, int promoted})> remove(String activityId, List<String> studentIds, {String? reason}) async {
    final r = jsonMap(await _api.post('/activities/$activityId/participants/remove', data: {'studentIds': studentIds, if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()}));
    return (removed: jInt(r['removed']), promoted: jInt(r['promoted']));
  }

  // ── sessions and roll call ───────────────────────────────────────────────────

  Future<CursorPage<ActivitySession>> sessions(SessionsQuery f, {String? cursor}) async =>
      CursorPage.parse(await _api.get('/activities/${f.activityId}/sessions', query: {'when': f.when, 'cursor': ?cursor, 'limit': 30}), ActivitySession.fromJson);

  Future<ActivitySession> createSession(String activityId, {required DateTime date, String? startTime, String? endTime, String? topic, String? venue}) async => ActivitySession.fromJson(
    jsonMap(await _api.post('/activities/$activityId/sessions', data: {'date': isoDay(date), 'startTime': startTime, 'endTime': endTime, 'topic': _opt(topic), 'venue': _opt(venue)})),
  );

  Future<ActivitySession> cancelSession(String activityId, String sessionId) async =>
      ActivitySession.fromJson(jsonMap(await _api.patch('/activities/$activityId/sessions/$sessionId', data: {'cancelled': true})));
  Future<void> deleteSession(String activityId, String sessionId) async => _api.delete('/activities/$activityId/sessions/$sessionId');

  Future<Roster> roster(String activityId, String sessionId) async => Roster.fromJson(jsonMap(await _api.get('/activities/$activityId/sessions/$sessionId')));

  /// Saves the roll call; [body] comes from `attendanceBody`. Answers the sheet as it is now.
  Future<Roster> saveAttendance(String activityId, String sessionId, Map<String, Object?> body) async =>
      Roster.fromJson(jsonMap(await _api.put('/activities/$activityId/sessions/$sessionId/attendance', data: body)));

  // ── achievements ─────────────────────────────────────────────────────────────

  Future<CursorPage<Achievement>> achievements(AchievementQuery f, {String? cursor}) async => CursorPage.parse(
    await _api.get(f.activityId != null ? '/activities/${f.activityId}/achievements' : '/activities/achievements', query: {'studentId': ?f.studentId, 'cursor': ?cursor, 'limit': 30}),
    Achievement.fromJson,
  );

  Future<Achievement> createAchievement(
    String activityId, {
    required String title,
    required ActivityLevel level,
    required DateTime date,
    required List<String> studentIds,
    String? venue,
    String? result,
    int? position,
    String? description,
    bool announce = false,
    List<String> photoFileIds = const [],
  }) async => Achievement.fromJson(
    jsonMap(
      await _api.post(
        '/activities/$activityId/achievements',
        data: {
          'title': title.trim(),
          'level': level.code,
          'date': isoDay(date),
          'studentIds': studentIds,
          'venue': _opt(venue),
          'result': _opt(result),
          'position': position,
          'description': _opt(description),
          'announce': announce,
          'photoFileIds': photoFileIds,
        },
      ),
    ),
  );

  Future<Achievement> announce(String activityId, String achievementId) async => Achievement.fromJson(jsonMap(await _api.post('/activities/$activityId/achievements/$achievementId/announce')));

  /// The bytes of a cover or photo (authenticated). [url] is as the API gives it (`/api/v1/files/<id>`).
  Future<Uint8List> imageBytes(String url) => _api.download(url.startsWith('/api/v1') ? url.substring('/api/v1'.length) : url);

  static String? _opt(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
}

final activitiesRepositoryProvider = Provider<ActivitiesRepository>((ref) => ActivitiesRepository(ref.watch(apiClientProvider)));
