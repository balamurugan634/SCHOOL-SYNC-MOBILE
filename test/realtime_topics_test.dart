import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/realtime/realtime_providers.dart';
import 'package:schoolsync/core/realtime/realtime_service.dart';
import 'package:schoolsync/core/realtime/topic_map.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/dashboard/dashboard_providers.dart';
import 'package:schoolsync/features/homework/homework_providers.dart';
import 'package:schoolsync/features/notifications/notifications_providers.dart';

import 'support/fake_api.dart';
import 'support/learner_harness.dart';

/// A provider's `Ref`, to call `applyRealtimeTopics` the way the app does.
final _refProbe = Provider<Ref>((ref) => ref);

Future<void> _flush() => pumpEventQueue(times: 30);

int _fam1 = 0, _fam2 = 0;
final _fam = FutureProvider.family<int, int>((ref, id) async => id == 1 ? ++_fam1 : ++_fam2);

void main() {
  group('the topic table', () {
    test('every key is a topic the server sends, and every server topic but `other` has an entry', () {
      expect(realtimeTopicMap.keys.toSet().difference(realtimeTopics), isEmpty, reason: 'a key the server never sends is dead');
      expect(realtimeTopics.difference(realtimeTopicMap.keys.toSet()), {'other'}, reason: '`other` means "everything", so it has no list of its own');
    });

    test('every entry is a provider, a family, or a refresh action', () {
      for (final e in realtimeTopicMap.entries) {
        expect(e.value, isNotEmpty, reason: e.key);
        for (final t in e.value) {
          expect(t is ProviderOrFamily || t is RealtimeAction, isTrue, reason: '${e.key}: $t');
        }
      }
    });

    test('the screens the app promises are on the table', () {
      final byTopic = realtimeTopicMap;
      expect(byTopic['homework'], containsAll([homeworkListProvider, homeworkDetailProvider, homeworkSubmissionProvider]));
      expect(byTopic['dashboard'], containsAll([studentDashboardProvider, parentDashboardProvider]));
      expect(byTopic['notifications'], containsAll([notificationsUnreadProvider]));
    });

    test('the roll call in progress and the chat conversation are never invalidated (they hold what the person typed)', () {
      final all = realtimeTopicMap.values.expand((e) => e).map((e) => '$e').join(' ');
      expect(all, isNot(contains('rollCall')));
      expect(all, isNot(contains('chatConversation')));
    });

    test('which batches mean "refetch everything"', () {
      expect(refreshesEverything({allTopics}), isTrue);
      expect(refreshesEverything({'other'}), isTrue);
      expect(refreshesEverything({'homework', 'some-future-topic'}), isTrue);
      expect(refreshesEverything({'homework', 'dashboard', 'calendar'}), isFalse);
      expect(refreshesEverything({'chat'}), isFalse);
    });
  });

  group('applyRealtimeTopics', () {
    late ProviderContainer container;
    late int a, b, c, d, ran;
    late FutureProvider<int> pa, pb, pc, pd;
    late Map<String, List<Object>> table;

    setUp(() {
      a = b = c = d = ran = 0;
      _fam1 = _fam2 = 0;
      pa = FutureProvider<int>((ref) async => ++a);
      pb = FutureProvider<int>((ref) async => ++b);
      pc = FutureProvider<int>((ref) async => ++c);
      pd = FutureProvider<int>((ref) async => ++d); // nobody listens to it
      table = {
        'one': [pa, pb],
        'two': [pb, pc],
        'fam': [_fam],
        'unlistened': [pd],
        'act': [(Ref ref) => ran++],
        'boom': [(Ref ref) => throw StateError('x'), pa],
      };
      container = ProviderContainer();
      addTearDown(container.dispose);
      for (final p in [pa, pb, pc]) {
        container.listen(p, (_, _) {});
      }
      container.listen(_fam(1), (_, _) {});
      container.listen(_fam(2), (_, _) {});
    });

    void apply(Set<String> topics) => applyRealtimeTopics(container.read(_refProbe), topics, table: table);

    test('a topic refetches the providers listed for it, and only those', () async {
      await _flush();
      expect([a, b, c], [1, 1, 1]);
      apply({'one'});
      await _flush();
      expect([a, b, c], [2, 2, 1]);
    });

    test('a provider under two topics is refetched once per batch', () async {
      await _flush();
      apply({'one', 'two'});
      await _flush();
      expect([a, b, c], [2, 2, 2]);
    });

    test('a family is invalidated as a whole, every key that is being listened to', () async {
      await _flush();
      apply({'fam'});
      await _flush();
      expect([_fam1, _fam2], [2, 2]);
    });

    test('the screen keeps the old data while the new data loads (no spinner)', () async {
      await _flush();
      apply({'one'});
      final during = container.read(pa);
      expect(during.isLoading, isTrue);
      expect(during.hasValue, isTrue, reason: 'AsyncBody shows hasValue data, so nothing flashes');
      expect(during.value, 1);
      await _flush();
      expect(container.read(pa).value, 2);
    });

    test('a provider nobody is listening to is not fetched', () async {
      await _flush();
      apply({'unlistened', 'one'});
      await _flush();
      expect(d, 0);
      // it simply starts fresh when a screen opens it
      expect(await container.read(pd.future), 1);
    });

    test('an unknown topic, `other` or the refresh-all marker refetch every listened provider on the table', () async {
      await _flush();
      for (final topics in [
        {'some-future-topic'},
        {'other'},
        {allTopics},
      ]) {
        final before = [a, b, c, _fam1, _fam2, ran];
        apply(topics);
        await _flush();
        expect([a, b, c, _fam1, _fam2, ran], [for (final n in before) n + 1], reason: '$topics');
      }
      expect(d, 0, reason: 'still nobody listening to it');
    });

    test('an action runs for its topic', () async {
      apply({'act'});
      expect(ran, 1);
    });

    test('one failing entry does not stop the rest', () async {
      await _flush();
      apply({'boom'});
      await _flush();
      expect(a, 2);
    });

    test('no topic, nothing happens', () async {
      await _flush();
      apply({});
      await _flush();
      expect([a, b, c], [1, 1, 1]);
    });
  });

  group('the real table', () {
    late FakeApi api;
    late ProviderContainer c;
    const HomeworkQuery query = (studentId: null, status: null);

    setUp(() {
      api = FakeApi()
        ..on('GET /homework', fixture('homework_list'))
        ..on('GET /dashboard/student', fixture('dashboard_student'))
        ..on('GET /notifications/unread-count', {'unread': 3});
      c = containerFor(api, overrides: [sessionProvider.overrideWith(() => FixedSession(loadMe('student')))]);
      addTearDown(c.dispose);
      c.listen(homeworkListProvider(query), (_, _) {});
      c.listen(studentDashboardProvider, (_, _) {});
      c.listen(notificationsUnreadProvider, (_, _) {});
    });

    test('`homework` refetches the homework list and not the dashboard (the server names `dashboard` itself)', () async {
      await _flush();
      expect([api.count('GET', '/homework'), api.count('GET', '/dashboard/student'), api.count('GET', '/notifications/unread-count')], [1, 1, 1]);
      applyRealtimeTopics(c.read(_refProbe), {'homework'});
      await _flush();
      expect([api.count('GET', '/homework'), api.count('GET', '/dashboard/student'), api.count('GET', '/notifications/unread-count')], [2, 1, 1]);
    });

    test('`homework` + `dashboard` + `notifications`, as one change message brings them', () async {
      await _flush();
      applyRealtimeTopics(c.read(_refProbe), {'homework', 'dashboard', 'calendar', 'notifications'});
      await _flush();
      expect([api.count('GET', '/homework'), api.count('GET', '/dashboard/student'), api.count('GET', '/notifications/unread-count')], [2, 2, 2]);
    });

    test('an unknown topic refreshes what is being listened to, once each', () async {
      await _flush();
      applyRealtimeTopics(c.read(_refProbe), {'something-new'});
      await _flush();
      expect([api.count('GET', '/homework'), api.count('GET', '/dashboard/student'), api.count('GET', '/notifications/unread-count')], [2, 2, 2]);
    });

    test('providers that are not on screen cost no request', () async {
      await _flush();
      final before = api.requests.length;
      applyRealtimeTopics(c.read(_refProbe), {'fees', 'attendance', 'marks', 'timetable', 'tasks', 'documents', 'transport'});
      await _flush();
      expect(api.requests.length, before);
    });
  });

  group('topic versions (what the chat screens listen to)', () {
    test('a topic bumps its own counter; everything bumps all of them', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final seen = <int>[];
      c.listen(realtimeTopicVersionProvider('chat'), (_, n) => seen.add(n));
      final other = <int>[];
      c.listen(realtimeTopicVersionProvider('fees'), (_, n) => other.add(n));
      final changes = c.read(realtimeChangesProvider.notifier);
      changes.publish({'chat', 'notifications'}, everything: false);
      changes.publish({'homework'}, everything: false);
      await _flush();
      expect(seen, [1], reason: 'an unrelated topic does not wake the chat screen');
      expect(other, isEmpty);
      changes.publish({allTopics}, everything: true);
      await _flush();
      expect(seen, [1, 2]);
      expect(other, [1]);
    });
  });
}
