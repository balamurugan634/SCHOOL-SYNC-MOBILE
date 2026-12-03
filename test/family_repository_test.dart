import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/family.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/data/repositories/auth_repository.dart';
import 'package:schoolsync/data/repositories/family_repository.dart';
import 'package:schoolsync/features/family/family_messages.dart';

import 'support/fake_api.dart';
import 'support/learner_harness.dart';

const _me = 'a1111111-1111-4111-8111-111111111111';
const _sib = 'b2222222-2222-4222-8222-222222222222';

Map<String, dynamic> _family({int unread = 3}) => {
  'currentUserId': _me,
  'members': [
    {'userId': _me, 'studentId': 's-1', 'name': 'Divya Sharma', 'admissionNo': 'GV1', 'className': 'Grade 6 A', 'active': true, 'unread': 0},
    {'userId': _sib, 'studentId': 's-2', 'name': 'Lakshmi Nair', 'admissionNo': 'GV2', 'className': null, 'active': true, 'unread': unread},
  ],
};

Map<String, dynamic> _switchAnswer() => {
  'accessToken': 'new-access',
  'refreshToken': 'new-refresh',
  'tokenType': 'Bearer',
  'expiresIn': 900,
  'sessionId': 'sess-2',
  'user': (loadMe('student_family').raw!)..['id'] = _sib,
};

void main() {
  group('family repository', () {
    test('GET /auth/family parses the members, the unread counts and who is signed in', () async {
      final api = FakeApi()..on('GET /auth/family', _family());
      final family = await FamilyRepository(clientFor(api)).list();
      expect(family.currentUserId, _me);
      expect(family.members.map((m) => m.name), ['Divya Sharma', 'Lakshmi Nair']);
      expect(family.others.single.userId, _sib);
      expect(family.others.single.unread, 3);
      expect(family.members.last.className, isNull);
      expect(family.isFamily, isTrue);
      expect(family.othersUnread, isTrue);
      expect(family.members.first.firstName, 'Divya');
    });

    test('a disabled sibling never counts as unread (it cannot be switched to)', () async {
      final f = Family.fromJson({
        'currentUserId': _me,
        'members': [
          {'userId': _me, 'name': 'A B', 'active': true, 'unread': 4},
          {'userId': _sib, 'name': 'C D', 'active': false, 'unread': 9},
        ],
      });
      expect(f.othersUnread, isFalse);
      expect(f.othersUnreadCount, 0);
    });

    test('a student who is not linked yet sees only themselves', () {
      final f = Family.fromJson({
        'currentUserId': _me,
        'members': [
          {'userId': _me, 'name': 'A B', 'unread': 2},
        ],
      });
      expect(f.isFamily, isFalse);
      expect(f.others, isEmpty);
      expect(f.othersUnread, isFalse, reason: 'the signed-in child own unread items are the bell, not the dot');
    });

    test('POST /auth/family/link sends the trimmed username and the password as typed, and answers the new list', () async {
      final api = FakeApi()..on('POST /auth/family/link', _family());
      final family = await FamilyRepository(clientFor(api)).link(username: '  gv20260032 ', password: ' Pa ss ');
      final sent = api.find('POST', '/auth/family/link')!.body as Map;
      expect(sent, {'username': 'gv20260032', 'password': ' Pa ss '});
      expect(family.members, hasLength(2));
    });

    test('DELETE /auth/family/:userId answers the new list', () async {
      final api = FakeApi()..on('DELETE /auth/family/$_sib', {'currentUserId': _me, 'members': <Object>[]});
      final family = await FamilyRepository(clientFor(api)).unlink(_sib);
      expect(api.count('DELETE', '/auth/family/$_sib'), 1);
      expect(family.members, isEmpty);
    });

    test('POST /auth/family/switch sends the user id and answers a normal login (tokens and user)', () async {
      final api = FakeApi()..on('POST /auth/family/switch', _switchAnswer());
      final res = await FamilyRepository(clientFor(api)).switchTo(_sib);
      expect(api.find('POST', '/auth/family/switch')!.body, {'userId': _sib});
      expect(res.tokens.accessToken, 'new-access');
      expect(res.tokens.refreshToken, 'new-refresh');
      expect(res.tokens.sessionId, 'sess-2');
      expect(res.user.id, _sib);
      expect(res.user.can('payments:create'), isTrue);
    });

    test('the previous session is ended with ITS token and no push token in the body', () async {
      final api = FakeApi()..on('POST /auth/logout', {'ok': true});
      await AuthRepository(clientFor(api)).revokeSessionOf('old-access');
      final r = api.find('POST', '/auth/logout')!;
      expect(r.headers['Authorization'], 'Bearer old-access');
      expect(r.body, isEmpty, reason: 'a push token here would switch off the device that now belongs to the new session');
    });
  });

  group('family errors', () {
    Future<AppException> errorFor(int status, String code, {Map<String, dynamic> extra = const {}}) async {
      final api = FakeApi()..on('POST /auth/family/link', {'type': 'about:blank', 'title': 'x', 'status': status, 'code': code, ...extra}, status: status);
      try {
        await FamilyRepository(clientFor(api)).link(username: 'u1', password: 'p');
      } on AppException catch (e) {
        return e;
      }
      throw TestFailure('expected an error');
    }

    test('a wrong username and a wrong password are one and the same message', () async {
      final a = describeFamilyFailure(await errorFor(401, 'INVALID_CREDENTIALS'));
      final b = describeFamilyFailure(await errorFor(401, 'INVALID_CREDENTIALS'));
      expect(a.message, b.message);
      expect(a.message.toLowerCase(), isNot(contains('exist')));
      expect(a.message.toLowerCase(), isNot(contains('not found')));
      expect(a.message.toLowerCase(), isNot(contains('no student')));
      expect(a.title, 'Could not add this child');
    });

    test('each documented code has its own plain sentence', () async {
      expect(describeFamilyFailure(await errorFor(409, 'ALREADY_LINKED_ELSEWHERE')).message, contains('another family'));
      expect(describeFamilyFailure(await errorFor(409, 'FAMILY_FULL')).message, contains('at most 10'));
      expect(describeFamilyFailure(await errorFor(422, 'FAMILY_SELF_LINK')).message, contains('signed in with'));
      expect(describeFamilyFailure(await errorFor(422, 'FAMILY_STUDENTS_ONLY')).message, contains('student login'));
      expect(describeFamilyFailure(await errorFor(403, 'ACCOUNT_DISABLED')).message, contains('disabled'));
      expect(describeFamilyFailure(await errorFor(403, 'NOT_IN_FAMILY')).message, contains('no longer part of your family'));
    });

    test('423 says how long to wait', () async {
      final f = describeFamilyFailure(await errorFor(423, 'ACCOUNT_LOCKED', extra: {'retryAfterSeconds': 300}));
      expect(f.lockedFor, const Duration(seconds: 300));
      expect(f.message, contains('5 minutes'));
    });

    test('offline and server trouble get their own words', () {
      expect(describeFamilyFailure(const AppException(kind: ErrorKind.network, code: 'NETWORK', message: 'x')).title, 'You seem to be offline');
      expect(describeFamilyFailure(const AppException(kind: ErrorKind.server, code: 'HTTP_500', message: 'x')).title, 'Server problem');
    });
  });

  group('site info', () {
    test('parentLogin comes from GET /site/info, and a server that does not send it keeps the old behaviour', () {
      Map<String, dynamic> base() => {'code': 'demo', 'name': 'Demo', 'primaryColor': '#0E5A63'};
      expect(SiteInfo.fromJson({...base(), 'parentLogin': false}).parentLogin, isFalse);
      expect(SiteInfo.fromJson({...base(), 'parentLogin': true}).parentLogin, isTrue);
      expect(SiteInfo.fromJson(base()).parentLogin, isTrue);
      expect(SiteInfo.fromJson(SiteInfo.fromJson({...base(), 'parentLogin': false}).toJson()).parentLogin, isFalse, reason: 'it survives the saved copy');
    });
  });
}
