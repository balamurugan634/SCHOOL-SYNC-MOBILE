import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/polling.dart';
import '../../core/realtime/realtime_providers.dart';
import '../../data/models/family.dart';
import '../../data/repositories/family_repository.dart';
import '../auth/session.dart';

/// The children of this family (`GET /auth/family`), for the "Your children" section, the switcher and the dot on the avatar / Profile
/// tab when another child has something unread.
///
/// Only a student login has a family (a parent or staff account gets an empty one without a request). It is fetched when the app first
/// needs it and again when the app comes back to the foreground or live sync says the `notifications` topic changed, never on a timer.
/// The list that is on screen stays until the new one arrives, and a failed refresh keeps it.
class FamilyController extends AsyncNotifier<Family> {
  @override
  Future<Family> build() async {
    // Keyed on who is signed in, not on the profile object (that is replaced at every token refresh).
    final userId = ref.watch(sessionProvider.select((s) => s.signedIn && s.me?.userType == 'student' ? s.me!.id : null));
    if (userId == null) return Family.empty;
    // Refresh on resume (`appResumedProvider` turns true when the app is back in the foreground) and when the live-sync `notifications` topic fires.
    ref.listen<bool>(appResumedProvider, (_, resumed) {
      if (resumed) unawaited(refresh());
    });
    ref.listen<int>(realtimeTopicVersionProvider('notifications'), (_, _) => unawaited(refresh()));
    return ref.read(familyRepositoryProvider).list();
  }

  bool _refreshing = false;

  /// Quietly fetch the list again; keeps what is shown when the request fails. A refresh already on its way covers a second one
  /// (coming back to the foreground and the live-sync reconnect arrive together).
  Future<void> refresh() async {
    final me = ref.read(sessionProvider).me;
    if (_refreshing || me == null || me.userType != 'student') return;
    _refreshing = true;
    try {
      final next = await ref.read(familyRepositoryProvider).list();
      state = AsyncData(next);
    } catch (_) {
      // keep the list we have
    } finally {
      _refreshing = false;
    }
  }

  /// Link another child by its username and password. Throws an [AppException] on failure (see `describeFamilyFailure`).
  Future<Family> link({required String username, required String password}) async {
    final next = await ref.read(familyRepositoryProvider).link(username: username, password: password);
    state = AsyncData(next);
    return next;
  }

  /// Remove a child from the family.
  Future<Family> unlink(String userId) async {
    final next = await ref.read(familyRepositoryProvider).unlink(userId);
    state = AsyncData(next);
    return next;
  }
}

final familyProvider = AsyncNotifierProvider<FamilyController, Family>(FamilyController.new);

/// Another child of this family has unread notifications: the small dot on the avatar and the Profile tab.
final otherChildUnreadProvider = Provider<bool>((ref) => ref.watch(familyProvider).value?.othersUnread ?? false);
