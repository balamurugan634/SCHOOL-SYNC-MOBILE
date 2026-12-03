import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/paged.dart';
import '../../data/json.dart' show CursorPage;
import '../../data/models/me.dart';
import '../auth/session.dart';
import '../chat/chat_logic.dart' show newClientId;
import 'complaint_models.dart';
import 'complaint_repository.dart';

/// Who may do what with complaints. The API enforces every one of these; this only decides what is shown.
abstract final class ComplaintAccess {
  /// Raise a complaint (a student's login, or a staff member's query to management).
  static bool canRaise(Me? me) => me?.can('complaints:create') ?? false;

  /// See "my complaints" (raise or follow).
  static bool canFollow(Me? me) => me != null && me.canAny(const ['complaints:create', 'complaints:view']);

  /// The handler queue: `complaints:manage` at SCHOOL scope (principal, administrator, super administrator).
  static bool canHandle(Me? me) => me?.scopeOf('complaints:manage') == PermissionScope.school;

  /// "Help & complaints" for the family's login, "Contact management" for staff.
  static bool isFamily(Me? me) => me != null && (me.experience == Experience.student || me.experience == Experience.parent);

  static String screenTitle(Me? me) => isFamily(me) ? 'Help & complaints' : 'Contact management';
}

/// The signed-in account. Every complaints provider watches it, so nothing a complaint screen held for one account is ever shown to
/// the next (an account switch also restarts the whole app; this covers sign-out and sign-in in the same run).
final complaintsAccountProvider = Provider<String?>((ref) => ref.watch(sessionProvider.select((s) => s.signedIn ? s.me?.id : null)));

final canRaiseComplaintProvider = Provider<bool>((ref) => ComplaintAccess.canRaise(ref.watch(sessionProvider.select((s) => s.me))));
final canFollowComplaintsProvider = Provider<bool>((ref) => ComplaintAccess.canFollow(ref.watch(sessionProvider.select((s) => s.me))));
final canHandleComplaintsProvider = Provider<bool>((ref) => ComplaintAccess.canHandle(ref.watch(sessionProvider.select((s) => s.me))));

/// `GET /complaints/config`: the school switch, the categories, the limits and the service level.
final complaintConfigProvider = FutureProvider<ComplaintConfig>((ref) async {
  ref.watch(complaintsAccountProvider);
  return ref.watch(complaintsRepositoryProvider).config();
});

/// "My complaints": the two tabs.
enum ComplaintTab {
  active('Open'),
  done('Resolved');

  const ComplaintTab(this.label);
  final String label;
}

class MineNotifier extends CursorNotifier<ComplaintMineItem, ComplaintTab> {
  MineNotifier(super.arg);

  @override
  Future<CursorList<ComplaintMineItem>> build() {
    ref.watch(complaintsAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<ComplaintMineItem>> fetch(String? cursor) => ref.read(complaintsRepositoryProvider).mine(status: arg.name, cursor: cursor);
}

final complaintsMineProvider = AsyncNotifierProvider.family<MineNotifier, CursorList<ComplaintMineItem>, ComplaintTab>(MineNotifier.new);

class QueueNotifier extends CursorNotifier<ComplaintHandlerItem, ComplaintQueueFilter> {
  QueueNotifier(super.arg);

  @override
  Future<CursorList<ComplaintHandlerItem>> build() {
    ref.watch(complaintsAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<ComplaintHandlerItem>> fetch(String? cursor) => ref.read(complaintsRepositoryProvider).queue(arg, cursor: cursor);
}

final complaintQueueProvider = AsyncNotifierProvider.family<QueueNotifier, CursorList<ComplaintHandlerItem>, ComplaintQueueFilter>(QueueNotifier.new);

/// The cards on top of the queue (handlers only).
final complaintOverviewProvider = FutureProvider<ComplaintOverview>((ref) async {
  ref.watch(complaintsAccountProvider);
  return ref.watch(complaintsRepositoryProvider).overview();
});

/// One complaint with its thread, in the shape the server picked for the caller. Actions put the answer straight in with [prime].
class ComplaintDetailNotifier extends AsyncNotifier<ComplaintDetail> {
  ComplaintDetailNotifier(this.id);
  final String id;

  @override
  Future<ComplaintDetail> build() {
    ref.watch(complaintsAccountProvider);
    return ref.watch(complaintsRepositoryProvider).detail(id);
  }

  void prime(ComplaintDetail d) => state = AsyncData(d);
}

final complaintDetailProvider = AsyncNotifierProvider.family<ComplaintDetailNotifier, ComplaintDetail, String>(ComplaintDetailNotifier.new);

/// The staff picker of the "about" field: `(scope, q)`.
final complaintStaffProvider = FutureProvider.autoDispose.family<List<ComplaintStaffPick>, ({String scope, String q})>((ref, key) async {
  ref.watch(complaintsAccountProvider);
  return ref.watch(complaintsRepositoryProvider).staff(scope: key.scope, q: key.q);
});

/// Everything a person can DO to a complaint. Each action answers with the updated complaint, which is put straight into the open
/// screen, and the lists and cards that count complaints are refreshed.
class ComplaintActions {
  ComplaintActions(this._ref);
  final Ref _ref;

  ComplaintsRepository get _repo => _ref.read(complaintsRepositoryProvider);

  ComplaintDetail _applied(ComplaintDetail d) {
    _ref.read(complaintDetailProvider(d.id).notifier).prime(d);
    refreshLists();
    return d;
  }

  /// Lists and counts; the open detail is not touched (it was primed with the answer).
  void refreshLists() {
    _ref.invalidate(complaintsMineProvider);
    _ref.invalidate(complaintQueueProvider);
    _ref.invalidate(complaintOverviewProvider);
  }

  Future<ComplaintDetail> create({required String categoryId, required String subject, required String details, String? aboutStaffId, ComplaintPriority? priority, List<String> attachmentFileIds = const []}) async {
    final d = await _repo.create(categoryId: categoryId, subject: subject, details: details, aboutStaffId: aboutStaffId, priority: priority, attachmentFileIds: attachmentFileIds);
    _ref.invalidate(complaintsMineProvider);
    _ref.invalidate(complaintOverviewProvider);
    _ref.invalidate(complaintQueueProvider);
    return d;
  }

  Future<ComplaintDetail> reply(String id, {String body = '', List<String> attachmentFileIds = const [], String? clientId}) async => _applied(await _repo.reply(id, body: body, attachmentFileIds: attachmentFileIds, clientId: clientId ?? newClientId()));
  Future<ComplaintDetail> note(String id, {String body = '', List<String> attachmentFileIds = const [], String? clientId}) async => _applied(await _repo.note(id, body: body, attachmentFileIds: attachmentFileIds, clientId: clientId ?? newClientId()));
  Future<ComplaintDetail> patch(String id, {String? assigneeId, bool unassign = false, ComplaintStatus? status, ComplaintPriority? priority, String? categoryId, String? message}) async =>
      _applied(await _repo.patch(id, assigneeId: assigneeId, unassign: unassign, status: status, priority: priority, categoryId: categoryId, message: message));
  Future<ComplaintDetail> reopen(String id, String reason) async => _applied(await _repo.reopen(id, reason));
  Future<ComplaintDetail> close(String id, {int? rating, String? comment}) async => _applied(await _repo.close(id, rating: rating, comment: comment));
  Future<ComplaintDetail> rate(String id, int rating, {String? comment}) async => _applied(await _repo.rate(id, rating, comment: comment));
}

final complaintActionsProvider = Provider<ComplaintActions>(ComplaintActions.new);
