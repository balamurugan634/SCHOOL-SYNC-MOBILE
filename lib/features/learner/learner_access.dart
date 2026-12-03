import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/me.dart';
import '../../data/models/site_info.dart';
import '../auth/session.dart';

/// What a learner login (a student, or a parent while the school keeps parent sign-ins) may do. Decided by the permissions of
/// `/auth/me` and the school's features, never by the account type: with "one login per family" the student's login holds
/// `payments:create`, `meetings:create` and `leave:edit` (scope own), and the very same screens serve a parent.
///
/// The API enforces every one of these; this only decides what is shown.
abstract final class LearnerAccess {
  /// Parent-teacher meetings: the list and the "request" action. Both rights are held by the family's login; a student of a school
  /// that keeps parent sign-ins holds `meetings:view` alone, and sees no meetings entry at all.
  static bool canUseMeetings(Me? me) => me != null && me.can('meetings:view') && me.can('meetings:create');

  /// May this login pay fees online at all (`payments:create`), whatever the school has switched on.
  static bool mayPayFees(Me? me) => me?.can('payments:create') ?? false;

  /// The Pay buttons: the permission, the school's fees feature with online payments on, and a subscription that is not lapsed.
  static bool canPayOnline(Me? me, SiteInfo? site) => mayPayFees(me) && (site?.features.fees ?? true) && (site?.features.onlinePayments ?? false) && !(site?.readOnly ?? false);

  /// Fees are shown: the school has fees on and the login may view them.
  static bool canSeeFees(Me? me, SiteInfo? site) => (site?.features.fees ?? true) && (me?.canAny(const ['fees:view', 'payments:view']) ?? false);

  /// "Apply for leave".
  static bool canApplyLeave(Me? me) => me?.can('leave:create') ?? false;

  /// "Withdraw" a pending leave request: the API takes the request back for `leave:edit` (the family's login) or `leave:create`.
  static bool canWithdrawLeave(Me? me) => me?.canAny(const ['leave:edit', 'leave:create']) ?? false;

  /// Answer a consent slip or an event registration.
  static bool canRespondToEvents(Me? me) => me?.can('event_responses:create') ?? false;
}

Me? _me(Ref ref) => ref.watch(sessionProvider.select((s) => s.me));

/// The meetings entries (home card, More / Profile row, the screens) are available.
final canUseMeetingsProvider = Provider<bool>((ref) => LearnerAccess.canUseMeetings(_me(ref)));

/// Pay buttons are shown: `payments:create`, fees and online payments on at the school, subscription active.
final canPayOnlineProvider = Provider<bool>((ref) => LearnerAccess.canPayOnline(_me(ref), ref.watch(sessionProvider.select((s) => s.siteInfo))));

final mayPayFeesProvider = Provider<bool>((ref) => LearnerAccess.mayPayFees(_me(ref)));

final canWithdrawLeaveProvider = Provider<bool>((ref) => LearnerAccess.canWithdrawLeave(_me(ref)));
