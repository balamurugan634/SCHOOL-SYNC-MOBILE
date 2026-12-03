import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_reset.dart';
import '../network/app_exception.dart';
import '../providers.dart';
import 'firebase_bootstrap.dart';
import 'local_notifications.dart';
import 'notification_route.dart';

/// A route requested by a notification tap, consumed once the app is ready.
class PendingRoute extends Notifier<String?> {
  @override
  String? build() => ref.read(bootRouteProvider);

  void set(String? route) => state = route;
}

final pendingRouteProvider = NotifierProvider<PendingRoute, String?>(PendingRoute.new);

/// The child's login (`data.recipientUserId`) a tapped notification is for. When it is not the signed-in child the app switches to that
/// child before it opens [pendingRouteProvider]'s screen (`app_router.dart`).
class PendingRecipient extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? userId) => state = userId;
}

final pendingRecipientProvider = NotifierProvider<PendingRecipient, String?>(PendingRecipient.new);

/// A user id as the API issues them (a UUID): letters, digits and dashes only, nothing odd that could end up in a request.
final _userIdPattern = RegExp(r'^[A-Za-z0-9-]{8,64}$');

bool isSafeUserId(String? id) => id != null && _userIdPattern.hasMatch(id);

/// Only same-app absolute paths are accepted from a push payload.
bool isSafeRoute(String? route) {
  if (route == null || route.isEmpty) return false;
  if (!route.startsWith('/') || route.startsWith('//')) return false;
  if (route.contains('://') || route.contains('\\')) return false;
  const blocked = {'/splash', '/intro', '/connect', '/login', '/locked', '/update'};
  final path = Uri.tryParse(route)?.path;
  return path != null && !blocked.contains(path);
}

/// Push registration for this device: permission, FCM token, `POST /devices`,
/// foreground display and tap-to-deep-link. Does nothing when Firebase is not
/// configured.
class PushService {
  PushService(this._ref);
  final Ref _ref;

  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _msgSub;
  StreamSubscription<RemoteMessage>? _openSub;
  String? _token;
  bool _started = false;

  /// The notification that launched the app is handled once per process: the app can start again inside it (a switch to another child of
  /// the family) and must not act on the same tap twice.
  static bool _launchHandled = false;

  bool get available => FirebaseBootstrap.ready;
  String? get token => _token;

  /// Attach listeners once Firebase is up. Idempotent.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await LocalNotifications.init(onTap: _handleTap);
    final firstStart = !_launchHandled;
    _launchHandled = true;
    final launch = firstStart ? await LocalNotifications.launchData() : null;
    if (launch != null) _handleTap(launch);
    if (!available) return;

    final fm = FirebaseMessaging.instance;
    await fm.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    _msgSub = FirebaseMessaging.onMessage.listen((m) {
      // iOS shows foreground notifications itself (presentation options above).
      if (defaultTargetPlatform == TargetPlatform.android) unawaited(LocalNotifications.showRemote(m));
    });
    _openSub = FirebaseMessaging.onMessageOpenedApp.listen((m) => _handleTap(PushData.fromMap(m.data.cast<String, dynamic>())));
    final initial = firstStart ? await fm.getInitialMessage() : null;
    if (initial != null) _handleTap(PushData.fromMap(initial.data.cast<String, dynamic>()));
    // Deprecated in firebase_messaging 17 in favour of Installation-ID based registration, but the
    // SchoolSync server sends through firebase-admin to classic FCM registration tokens, so we keep them.
    // ignore: deprecated_member_use
    _tokenSub = fm.onTokenRefresh.listen((t) {
      _token = t;
      unawaited(syncRegistration());
    });
  }

  void _handleTap(PushData data) {
    final route = withStudentContext(data.route, data.studentId);
    final recipient = data.recipientUserId;
    // Set the child first: the router acts when it sees either one and must know both.
    if (isSafeUserId(recipient)) _ref.read(pendingRecipientProvider.notifier).set(recipient);
    if (isSafeRoute(route)) _ref.read(pendingRouteProvider.notifier).set(route);
  }

  Future<bool> isPermissionGranted() => LocalNotifications.areEnabled();

  Future<bool> requestPermission() async {
    if (available && defaultTargetPlatform == TargetPlatform.iOS) {
      final s = await FirebaseMessaging.instance.requestPermission();
      return s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;
    }
    return LocalNotifications.requestPermission();
  }

  /// Registers (or refreshes) this device's FCM token with the API.
  /// Returns whether the server now has a token for this device.
  Future<bool> syncRegistration() async {
    if (!available) return false;
    final prefs = _ref.read(prefsProvider);
    if (!prefs.pushEnabled || !_ref.read(tokenManagerProvider).hasSession) return false;
    try {
      // ignore: deprecated_member_use
      final t = _token ?? await FirebaseMessaging.instance.getToken();
      if (t == null || t.length < 20) return false;
      _token = t;
      await _ref.read(authRepositoryProvider).registerDevice(device: _ref.read(deviceMetaProvider), pushToken: t);
      return true;
    } on AppException catch (e) {
      // Already registered (a family switch moves the device to the new session on the server): the server has the token, that is the goal.
      if (e.kind == ErrorKind.conflict) return true;
      if (kDebugMode) debugPrint('[push] token registration failed');
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('[push] token registration failed');
      return false;
    }
  }

  /// "Turn on notifications": ask the OS, then register. Returns the outcome.
  Future<bool> enable() async {
    final granted = await requestPermission();
    if (!granted) return false;
    await _ref.read(prefsProvider).setPushEnabled(true);
    await syncRegistration();
    return true;
  }

  Future<void> disable() async {
    await _ref.read(prefsProvider).setPushEnabled(false);
    await unregister(deleteToken: false);
  }

  /// Tells the API to stop pushing to this device. Best effort.
  Future<void> unregister({required bool deleteToken}) async {
    final t = _token;
    if (available) {
      try {
        if (t != null) await _ref.read(authRepositoryProvider).unregisterDevice(t);
      } catch (_) {}
      if (deleteToken) {
        try {
          // ignore: deprecated_member_use
          await FirebaseMessaging.instance.deleteToken();
        } catch (_) {}
        _token = null;
      }
    }
  }

  void dispose() {
    LocalNotifications.dropTapListener(_handleTap);
    unawaited(_tokenSub?.cancel());
    unawaited(_msgSub?.cancel());
    unawaited(_openSub?.cancel());
  }
}

final pushServiceProvider = Provider<PushService>((ref) {
  final s = PushService(ref);
  ref.onDispose(s.dispose);
  return s;
});
