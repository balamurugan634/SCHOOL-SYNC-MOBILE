import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/realtime_repository.dart';
import '../../features/auth/session.dart';
import '../config/env.dart';
import '../connectivity.dart';
import '../providers.dart';
import 'realtime_service.dart';
import 'realtime_socket.dart';
import 'topic_map.dart';

/// How sockets are opened. Tests override this with a fake.
final realtimeConnectorProvider = Provider<RealtimeConnector>((ref) => IoRealtimeConnector(pins: Env.pins, pinnedHostSuffixes: [Env.baseDomain.toLowerCase()]));

/// Timings of the live-sync client (coalescing, backoff, background grace). Tests override this with short ones.
final realtimeConfigProvider = Provider<RealtimeConfig>((ref) => const RealtimeConfig());

/// The live-sync client of this app. It talks to the same school the HTTP client talks to, with the same tenant header.
final realtimeServiceProvider = Provider<RealtimeService>((ref) {
  final service = RealtimeService(
    fetchTicket: () => ref.read(realtimeRepositoryProvider).ticket(),
    endpoint: () {
      final site = ref.read(clientContextProvider).site;
      if (site == null) return null;
      final d = ref.read(deviceMetaProvider);
      return RealtimeEndpoint(
        baseUrl: site.baseUrl,
        headers: {if (site.tenantCode != null) 'X-Tenant': site.tenantCode!, 'X-Client': 'schoolsync-mobile/${d.appVersion}+${d.buildNumber} (${d.platform})'},
      );
    },
    connector: ref.watch(realtimeConnectorProvider),
    config: ref.watch(realtimeConfigProvider),
  );
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// "Something changed" counters, per topic. A screen that must react in its own way (the open conversation merging new messages)
/// listens to one topic:
///
/// ```dart
/// ref.listen(realtimeTopicVersionProvider('chat'), (_, _) => notifier.poll());
/// ```
///
/// A refetch-everything batch (reconnect, back in the foreground, an unknown topic) bumps every topic.
@immutable
class RealtimeVersions {
  const RealtimeVersions({this.all = 0, this.topics = const {}});
  final int all;
  final Map<String, int> topics;
  int of(String topic) => all + (topics[topic] ?? 0);
}

class RealtimeChanges extends Notifier<RealtimeVersions> {
  @override
  RealtimeVersions build() => const RealtimeVersions();

  /// [everything]: the batch means "refetch whatever is on screen".
  void publish(Set<String> topics, {required bool everything}) {
    final cur = state;
    if (everything) {
      state = RealtimeVersions(all: cur.all + 1, topics: cur.topics);
      return;
    }
    final next = {...cur.topics};
    for (final t in topics) {
      next[t] = (next[t] ?? 0) + 1;
    }
    state = RealtimeVersions(all: cur.all, topics: next);
  }
}

final realtimeChangesProvider = NotifierProvider<RealtimeChanges, RealtimeVersions>(RealtimeChanges.new);

/// Changes whenever [topic] changed (or everything did). Listen to it; never watch it to rebuild a whole screen.
final realtimeTopicVersionProvider = Provider.family<int, String>((ref, topic) => ref.watch(realtimeChangesProvider.select((v) => v.of(topic))));

/// Connects the live-sync service to the session, the network and the app lifecycle, and applies what it hears to the data
/// layer (`topic_map.dart`). The app root watches it, so it runs for as long as the app does:
///
/// * signed in (login or session restore) -> start; signed out, school changed -> stop (and `4001` from the server ends it too)
/// * no network -> closed quietly; network back -> connect
/// * in the background for more than ~30 s -> closed; back in the foreground -> reopened, and the visible data refreshed once
///
/// A socket problem never reaches the person: every failure ends in a quiet retry with backoff.
class RealtimeBinding with WidgetsBindingObserver {
  RealtimeBinding(this._ref);
  final Ref _ref;
  StreamSubscription<Set<String>>? _changes;
  bool _attached = false;

  RealtimeService get _service => _ref.read(realtimeServiceProvider);

  void attach() {
    if (_attached) return;
    _attached = true;
    final service = _service;
    _changes = service.changes.listen(_onChanges, onError: (Object _) {});
    _ref.listen<bool>(onlineProvider, (_, online) => service.setOnline(online), fireImmediately: true);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    service.setForeground(lifecycle == null || lifecycle == AppLifecycleState.resumed || lifecycle == AppLifecycleState.inactive);
    WidgetsBinding.instance.addObserver(this);
    _ref.listen<bool>(sessionProvider.select((s) => s.signedIn), (_, signedIn) => signedIn ? service.start() : service.stop(), fireImmediately: true);
    // Another child of the family signed in on this phone (the signed-in state never dropped): the open socket belongs to the previous
    // child, so close it and connect again; the new connection asks for a ticket as the new user.
    _ref.listen<String?>(sessionProvider.select((s) => s.signedIn ? s.me?.id : null), (prev, next) {
      if (prev != null && next != null && prev != next) {
        service.stop();
        service.start();
      }
    });
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_changes?.cancel());
    _changes = null;
  }

  void _onChanges(Set<String> topics) {
    try {
      _ref.read(realtimeChangesProvider.notifier).publish(topics, everything: refreshesEverything(topics));
      applyRealtimeTopics(_ref, topics);
    } catch (_) {
      // never let a refresh problem surface
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _service.setForeground(true);
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
        _service.setForeground(false);
      case AppLifecycleState.inactive:
        break; // a system dialog or the biometric prompt: still on screen
    }
  }
}

final realtimeBindingProvider = Provider<RealtimeBinding>((ref) {
  final binding = RealtimeBinding(ref)..attach();
  ref.onDispose(binding.detach);
  return binding;
});
