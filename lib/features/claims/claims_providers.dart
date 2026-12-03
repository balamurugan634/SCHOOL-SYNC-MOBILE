import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/paged.dart';
import '../../data/json.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/claims_repository.dart';
import '../auth/session.dart';

/// The categories a claim line can use. The server adds the starter ones the first time this is asked.
final claimCategoriesProvider = FutureProvider.autoDispose<List<ClaimCategory>>((ref) => ref.watch(claimsRepositoryProvider).categories());

/// The school's claim rules (limits are a hard stop or a warning; how old an expense may be).
final claimsSettingsProvider = FutureProvider.autoDispose<ClaimsSettings>((ref) => ref.watch(claimsRepositoryProvider).settings());

/// My totals and, for approvers and accounts, what is waiting for them (the cards on the screen, the home card and the More badge).
final claimsOverviewProvider = FutureProvider.autoDispose<ClaimOverview>((ref) {
  if (!ref.watch(sessionProvider.select((s) => s.signedIn))) throw StateError('Not signed in');
  return ref.watch(claimsRepositoryProvider).overview();
});

/// Filter of "My claims": a status (null = all) and a search text.
typedef MyClaimsQuery = ({ClaimStatus? status, String q});

class MyClaimsNotifier extends CursorNotifier<ClaimSummary, MyClaimsQuery> {
  MyClaimsNotifier(super.arg);

  @override
  Future<CursorPage<ClaimSummary>> fetch(String? cursor) => ref.read(claimsRepositoryProvider).mine(status: arg.status, q: arg.q, cursor: cursor);
}

final myClaimsProvider = AsyncNotifierProvider.autoDispose.family<MyClaimsNotifier, CursorList<ClaimSummary>, MyClaimsQuery>(MyClaimsNotifier.new);

/// Filter of the approvers' / accounts' queue: a status (`submitted`, `approved`, ... or `all`), `salary` (`none` | `scheduled`, approved only) and a search text.
typedef ClaimQueueQuery = ({String status, String? salary, String q});

class ClaimQueueNotifier extends CursorNotifier<ClaimSummary, ClaimQueueQuery> {
  ClaimQueueNotifier(super.arg);

  @override
  Future<CursorPage<ClaimSummary>> fetch(String? cursor) => ref.read(claimsRepositoryProvider).queue(status: arg.status, salary: arg.salary, q: arg.q, cursor: cursor);
}

final claimQueueProvider = AsyncNotifierProvider.autoDispose.family<ClaimQueueNotifier, CursorList<ClaimSummary>, ClaimQueueQuery>(ClaimQueueNotifier.new);

/// One claim with lines, receipts, warnings, timeline and what the caller may do (`can`).
final claimDetailProvider = FutureProvider.autoDispose.family<ClaimDetail, String>((ref, id) => ref.watch(claimsRepositoryProvider).detail(id));

/// The bytes of one receipt, kept while a screen shows it.
final claimReceiptBytesProvider = FutureProvider.autoDispose.family<Uint8List, String>((ref, fileId) => ref.watch(claimsRepositoryProvider).receiptBytes(fileId));

/// Everything that shows a claim, after a change made on this phone (the server also announces `claims` to every open screen).
void refreshClaims(WidgetRef ref, {String? id}) {
  ref.invalidate(claimsOverviewProvider);
  ref.invalidate(myClaimsProvider);
  ref.invalidate(claimQueueProvider);
  if (id != null) {
    ref.invalidate(claimDetailProvider(id));
  } else {
    ref.invalidate(claimDetailProvider);
  }
}
