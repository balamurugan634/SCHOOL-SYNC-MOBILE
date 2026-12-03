import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/paged.dart';
import '../../data/json.dart' show CursorPage, Paged;
import '../auth/session.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_repository.dart';

/// The signed-in account. Every activities provider watches it, so nothing one account loaded is shown to the next.
final activitiesAccountProvider = Provider<String?>((ref) => ref.watch(sessionProvider.select((s) => s.signedIn ? s.me?.id : null)));

final activitiesAccessProvider = Provider<ActivitiesAccess>((ref) => ActivitiesAccess.of(ref.watch(sessionProvider.select((s) => s.me))));

ActivitiesRepository _repo(Ref ref) {
  ref.watch(activitiesAccountProvider);
  return ref.watch(activitiesRepositoryProvider);
}

class ActivityListNotifier extends PagedNotifier<ActivityCard, ActivityQuery> {
  ActivityListNotifier(super.arg);

  @override
  Future<PagedList<ActivityCard>> build() {
    ref.watch(activitiesAccountProvider);
    return super.build();
  }

  @override
  Future<Paged<ActivityCard>> fetch(int page) => ref.read(activitiesRepositoryProvider).list(arg, page: page);
}

final activityListProvider = AsyncNotifierProvider.autoDispose.family<ActivityListNotifier, PagedList<ActivityCard>, ActivityQuery>(ActivityListNotifier.new);

final activityDetailProvider = FutureProvider.autoDispose.family<ActivityDetail, String>((ref, id) => _repo(ref).detail(id));

/// A student's own activities; the argument is the academic year (null = the current one).
final myActivitiesProvider = FutureProvider.autoDispose.family<MyActivities, String?>((ref, year) => _repo(ref).mine(academicYearId: year));

final activityCategoriesProvider = FutureProvider.autoDispose<List<ActivityCategory>>((ref) => _repo(ref).categories());

/// The cards of a teacher's or management's activities.
final activitiesOverviewProvider = FutureProvider.autoDispose<ActivitiesOverview>((ref) => _repo(ref).overview());

class MembersNotifier extends CursorNotifier<Participant, MembersQuery> {
  MembersNotifier(super.arg);

  @override
  Future<CursorList<Participant>> build() {
    ref.watch(activitiesAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<Participant>> fetch(String? cursor) => ref.read(activitiesRepositoryProvider).participants(arg, cursor: cursor);
}

final membersProvider = AsyncNotifierProvider.autoDispose.family<MembersNotifier, CursorList<Participant>, MembersQuery>(MembersNotifier.new);

/// The queue of join requests (status pending) or waiting lists (waitlisted) over the activities the caller decides for.
typedef RequestsQuery = ({String status, String? activityId});

class RequestsNotifier extends CursorNotifier<ActivityRequest, RequestsQuery> {
  RequestsNotifier(super.arg);

  @override
  Future<CursorList<ActivityRequest>> build() {
    ref.watch(activitiesAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<ActivityRequest>> fetch(String? cursor) => ref.read(activitiesRepositoryProvider).requests(status: arg.status, activityId: arg.activityId, cursor: cursor);
}

final activityRequestsProvider = AsyncNotifierProvider.autoDispose.family<RequestsNotifier, CursorList<ActivityRequest>, RequestsQuery>(RequestsNotifier.new);

class SessionsNotifier extends CursorNotifier<ActivitySession, SessionsQuery> {
  SessionsNotifier(super.arg);

  @override
  Future<CursorList<ActivitySession>> build() {
    ref.watch(activitiesAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<ActivitySession>> fetch(String? cursor) => ref.read(activitiesRepositoryProvider).sessions(arg, cursor: cursor);
}

final sessionsProvider = AsyncNotifierProvider.autoDispose.family<SessionsNotifier, CursorList<ActivitySession>, SessionsQuery>(SessionsNotifier.new);

/// The roll call sheet of one session: `(activityId, sessionId)`.
final rosterProvider = FutureProvider.autoDispose.family<Roster, ({String activityId, String sessionId})>((ref, k) => _repo(ref).roster(k.activityId, k.sessionId));

class AchievementsNotifier extends CursorNotifier<Achievement, AchievementQuery> {
  AchievementsNotifier(super.arg);

  @override
  Future<CursorList<Achievement>> build() {
    ref.watch(activitiesAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<Achievement>> fetch(String? cursor) => ref.read(activitiesRepositoryProvider).achievements(arg, cursor: cursor);
}

final achievementsProvider = AsyncNotifierProvider.autoDispose.family<AchievementsNotifier, CursorList<Achievement>, AchievementQuery>(AchievementsNotifier.new);

/// A cover or photo, kept while a screen shows it.
final activityImageProvider = FutureProvider.autoDispose.family<Uint8List, String>((ref, url) => _repo(ref).imageBytes(url));

/// Everything that shows activities, after a change made on this phone (the server also announces `activities` to every open screen).
void refreshActivities(WidgetRef ref, {String? activityId}) {
  ref.invalidate(activityListProvider);
  ref.invalidate(myActivitiesProvider);
  ref.invalidate(activitiesOverviewProvider);
  ref.invalidate(membersProvider);
  ref.invalidate(activityRequestsProvider);
  ref.invalidate(sessionsProvider);
  ref.invalidate(rosterProvider);
  ref.invalidate(achievementsProvider);
  if (activityId != null) {
    ref.invalidate(activityDetailProvider(activityId));
  } else {
    ref.invalidate(activityDetailProvider);
  }
}
