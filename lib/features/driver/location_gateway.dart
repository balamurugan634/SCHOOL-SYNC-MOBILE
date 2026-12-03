import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/push/local_notifications.dart';
import 'trip_uploader.dart';

/// Where the app stands with location permission, in terms the driver screens need.
enum LocationAccess {
  /// "While using the app" (or better).
  granted,

  /// Not granted yet; the system dialog can still be shown.
  denied,

  /// Refused with "don't ask again": only the system settings can change it.
  blocked,
}

/// Everything platform-specific about location, so screens and the controller can be tested with a fake.
abstract class LocationGateway implements LocationSource {
  Future<LocationAccess> access();
  Future<LocationAccess> requestAccess();

  /// Is the device's GPS / location switch on?
  Future<bool> serviceEnabled();

  /// Emits `true` / `false` when the location switch changes.
  Stream<bool> serviceStatusChanges();
  Future<void> openAppSettings();
  Future<void> openLocationSettings();

  /// Android 13+ asks before a notification (including the foreground-service notice) may be shown.
  Future<bool> notificationsEnabled();
  Future<bool> requestNotifications();
}

/// `geolocator`: on Android the position stream runs inside geolocator's own **foreground service** with the persistent
/// "Sharing bus location" notification (no second plugin); on iOS it uses background location updates under "While Using the App"
/// with the blue status-bar indicator.
class GeolocatorGateway implements LocationGateway {
  GeolocatorGateway();

  /// A fix every ~4 s while moving (Android) and at least every 10 m.
  static const distanceFilterM = 10;

  /// When the bus stands still the distance filter sends nothing; ask for one fix this often so the parents' screen does not
  /// turn into "signal lost" at a long stop (contract: one fix per 10-15 s is enough while standing).
  static const idleFixAfter = Duration(seconds: 12);

  static LocationSettings settings() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilterM,
          intervalDuration: const Duration(seconds: 4),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Sharing bus location',
            notificationText: 'SchoolSync shares this bus\'s location with parents on the route until you end the trip.',
            notificationChannelName: 'Bus location sharing',
            notificationIcon: AndroidResource(name: 'ic_stat_schoolsync', defType: 'drawable'),
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
        return AppleSettings(
          accuracy: LocationAccuracy.high,
          activityType: ActivityType.automotiveNavigation,
          distanceFilter: distanceFilterM,
          pauseLocationUpdatesAutomatically: false,
          showBackgroundLocationIndicator: true,
          allowBackgroundLocationUpdates: true,
        );
      default:
        return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: distanceFilterM);
    }
  }

  static LocationAccess _map(LocationPermission p) => switch (p) {
    LocationPermission.whileInUse || LocationPermission.always => LocationAccess.granted,
    LocationPermission.deniedForever => LocationAccess.blocked,
    _ => LocationAccess.denied,
  };

  @override
  Future<LocationAccess> access() async => _map(await Geolocator.checkPermission());

  @override
  Future<LocationAccess> requestAccess() async => _map(await Geolocator.requestPermission());

  @override
  Future<bool> serviceEnabled() => Geolocator.isLocationServiceEnabled();

  @override
  Stream<bool> serviceStatusChanges() => Geolocator.getServiceStatusStream().map((s) => s == ServiceStatus.enabled);

  @override
  Future<void> openAppSettings() async {
    await Geolocator.openAppSettings();
  }

  @override
  Future<void> openLocationSettings() async {
    await Geolocator.openLocationSettings();
  }

  @override
  Future<bool> notificationsEnabled() => LocalNotifications.areEnabled();

  @override
  Future<bool> requestNotifications() => LocalNotifications.requestPermission();

  static LocationFix _fix(Position p) => LocationFix(
    lat: p.latitude,
    lng: p.longitude,
    time: p.timestamp.toUtc(),
    accuracyM: p.accuracy.isFinite && p.accuracy >= 0 ? p.accuracy : null,
    speedKmh: p.speed.isFinite && p.speed >= 0 ? p.speed * 3.6 : null,
    heading: p.heading.isFinite && p.heading >= 0 ? p.heading : null,
  );

  static Object _problem(Object e) {
    if (e is LocationServiceDisabledException) return const LocationProblemException(LocationProblem.gpsOff);
    if (e is PermissionDeniedException) return const LocationProblemException(LocationProblem.permissionDenied);
    return const LocationProblemException(LocationProblem.unavailable);
  }

  @override
  Stream<LocationFix> fixes() {
    late final StreamController<LocationFix> out;
    StreamSubscription<Position>? sub;
    Timer? idle;
    DateTime lastEmit = DateTime.now();
    var asking = false;

    void emit(Position p) {
      lastEmit = DateTime.now();
      if (!out.isClosed) out.add(_fix(p));
    }

    out = StreamController<LocationFix>(
      onListen: () {
        sub = Geolocator.getPositionStream(locationSettings: settings()).listen(emit, onError: (Object e, StackTrace s) {
          if (!out.isClosed) out.addError(_problem(e), s);
        });
        idle = Timer.periodic(const Duration(seconds: 4), (_) async {
          if (asking || DateTime.now().difference(lastEmit) < idleFixAfter) return;
          asking = true;
          try {
            emit(await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8))));
          } catch (_) {
            // A missed idle fix is not an error; the real stream reports permission and GPS problems.
          } finally {
            asking = false;
          }
        });
      },
      onCancel: () async {
        idle?.cancel();
        await sub?.cancel();
        await out.close();
      },
    );
    return out.stream;
  }
}
