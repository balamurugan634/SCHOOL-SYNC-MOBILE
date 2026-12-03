import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Throws away every provider of the app and starts it again from what is saved on the device (`lib/app_root.dart`).
///
/// Used when the person switches to another child of the family: the new child's tokens and profile are saved first, then this
/// runs, so nothing the previous child had on screen (lists, drafts, cached answers, the live-sync socket, the router) can leak into
/// the new session. [openRoute] is a screen to open once the new home is up (the notification that asked for the switch).
typedef AppReset = void Function({String? openRoute});

final appResetProvider = Provider<AppReset>((ref) => ({String? openRoute}) {});

/// Set in the app that starts after a reset: a route to open once the person is in the app.
final bootRouteProvider = Provider<String?>((ref) => null);

/// True in the app that starts after a reset: the session is restored from what was just saved (no splash delay, no network wait,
/// no app lock: the person is already inside).
final restartedProvider = Provider<bool>((ref) => false);
