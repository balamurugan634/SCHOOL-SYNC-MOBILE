import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/bus.dart';
import '../../data/repositories/bus_repository.dart';
import '../auth/session.dart';
import '../bus/live_providers.dart';
import 'location_gateway.dart';
import 'point_store.dart';
import 'trip_uploader.dart';

/// Overridden in tests with a fake; the app uses geolocator.
final locationGatewayProvider = Provider<LocationGateway>((ref) => GeolocatorGateway());
final pointStoreProvider = Provider<PointStore>((ref) => FilePointStore());

/// `GET /transport/driver/today`: today's runs with their stops and counts.
class DriverTodayNotifier extends AsyncNotifier<DriverToday> {
  @override
  Future<DriverToday> build() => ref.watch(busRepositoryProvider).driverToday();

  /// Reloads without blanking the screen: while it loads (and if it fails) the old data stays, the way every list does.
  Future<void> refresh() async {
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {}
  }

  /// Replaces one run with the version the server just returned (start, arrive, depart, end).
  void applyTrip(DriverTrip trip) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.withTrip(trip));
  }
}

final driverTodayProvider = AsyncNotifierProvider<DriverTodayNotifier, DriverToday>(DriverTodayNotifier.new);

/// One run of today by trip id (null once it is no longer listed).
final driverTripProvider = Provider.family<DriverTrip?, String>((ref, tripId) => ref.watch(driverTodayProvider).value?.tripById(tripId));

/// Location sharing for the running trip. Wraps the pure [TripUploader]; it stops by itself when the trip ends or is cancelled
/// (the server's 4xx answers), and when the person signs out.
class SharingController extends Notifier<SharingState> {
  TripUploader? _uploader;
  StreamSubscription<bool>? _service;
  bool _disposed = false;

  @override
  SharingState build() {
    final up = TripUploader(
      upload: (id, points) => ref.read(busRepositoryProvider).uploadPositions(id, points),
      source: ref.read(locationGatewayProvider),
      store: ref.read(pointStoreProvider),
      schedule: ref.read(busScheduleProvider),
      now: ref.read(busClockProvider),
      onState: (s) {
        if (_disposed) return;
        if (s.status == SharingStatus.stopped) {
          unawaited(_service?.cancel());
          _service = null;
        }
        state = s;
      },
      onUploaded: (r) {
        // An arrival or departure was detected: reload the stop list.
        if (!_disposed && r.events.isNotEmpty) unawaited(ref.read(driverTodayProvider.notifier).refresh());
      },
    );
    _uploader = up;
    ref.onDispose(() {
      _disposed = true;
      unawaited(_service?.cancel());
      unawaited(up.stop(StopReason.userStopped));
    });
    // Signing out (or switching user) ends sharing and deletes any queued points.
    ref.listen<String?>(sessionProvider.select((s) => s.me?.id), (prev, next) {
      if (prev != next) unawaited(up.stop(StopReason.signedOut));
    });
    return const SharingState();
  }

  /// Starts collecting for a **running** trip only.
  Future<bool> begin(DriverTrip trip, UploadHints hints) async {
    final started = await _uploader!.begin(tripId: trip.tripId, running: trip.isRunning, tripStartedAt: trip.startedAt, hints: hints);
    if (started) {
      // GPS switched back on: pick the location stream up again without the driver doing anything.
      unawaited(_service?.cancel());
      _service = ref.read(locationGatewayProvider).serviceStatusChanges().listen((on) {
        if (on) _uploader?.retryLocation();
      }, onError: (Object _) {});
    }
    return started;
  }

  Future<void> stop(StopReason reason) async {
    unawaited(_service?.cancel());
    _service = null;
    await _uploader!.stop(reason);
  }

  /// After the driver fixed permission / GPS: subscribe to location again.
  void retryLocation() => _uploader?.retryLocation();

  /// On return from Settings: if location works again, resume the stream. Does nothing when no trip is sharing.
  Future<void> recheckLocation() async {
    if (state.problem == null || !state.sharing) return;
    final gateway = ref.read(locationGatewayProvider);
    if (await gateway.access() == LocationAccess.granted && await gateway.serviceEnabled()) retryLocation();
  }
}

final sharingControllerProvider = NotifierProvider<SharingController, SharingState>(SharingController.new);

/// True while this phone is sharing a bus location (drives the persistent in-app banner).
final sharingActiveProvider = Provider<bool>((ref) => ref.watch(sharingControllerProvider.select((s) => s.sharing)));
