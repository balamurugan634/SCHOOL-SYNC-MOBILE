import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../json.dart';
import '../models/auth_models.dart';
import '../models/family.dart';

/// One login per family: the student logins of a family are linked, and the person who holds the phone switches between them.
/// All calls use the normal bearer token of the signed-in child (`apps/api/src/modules/auth/family.ts`).
class FamilyRepository {
  FamilyRepository(this._api);
  final ApiClient _api;

  /// `GET /auth/family`: the children of this family, the one signed in included, with the unread count of each.
  Future<Family> list() async => Family.fromJson(jsonMap(await _api.get('/auth/family')));

  /// `POST /auth/family/link`: add another child by proof of possession (its username and password).
  /// 401 `INVALID_CREDENTIALS`, 423 locked, 409 `ALREADY_LINKED_ELSEWHERE` / `FAMILY_FULL`, 422 `FAMILY_SELF_LINK` / `FAMILY_STUDENTS_ONLY`,
  /// 403 `ACCOUNT_DISABLED`. Answers with the new member list.
  Future<Family> link({required String username, required String password}) async =>
      Family.fromJson(jsonMap(await _api.post('/auth/family/link', data: {'username': username.trim(), 'password': password})));

  /// `DELETE /auth/family/:userId`: remove a child (the signed-in one included) from the family. Answers with the new member list.
  Future<Family> unlink(String userId) async => Family.fromJson(jsonMap(await _api.delete('/auth/family/${Uri.encodeComponent(userId)}')));

  /// `POST /auth/family/switch`: sign in as another child. A normal login answer (new tokens and `user`) for that child.
  /// 403 `NOT_IN_FAMILY` / `ACCOUNT_DISABLED`. The device and its push token carry over on the server.
  Future<TokenResponse> switchTo(String userId) async => TokenResponse.fromJson(jsonMap(await _api.post('/auth/family/switch', data: {'userId': userId})));
}

final familyRepositoryProvider = Provider<FamilyRepository>((ref) => FamilyRepository(ref.watch(apiClientProvider)));
