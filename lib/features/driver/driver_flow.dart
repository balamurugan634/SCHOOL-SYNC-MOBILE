import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/app_exception.dart';
import '../../data/models/bus.dart';
import '../../data/repositories/bus_repository.dart';
import '../../router/routes_driver.dart';
import 'driver_copy.dart';
import 'driver_providers.dart';
import 'driver_widgets.dart';
import 'location_gateway.dart';
import 'trip_uploader.dart';

/// Makes sure location can be used, asking in a clear order: the primer (what, when, who), then the system permission, then
/// the GPS switch. Returns true only when a trip can safely start. Nothing is collected here.
Future<bool> ensureLocationReady(BuildContext context, LocationGateway gateway) async {
  var access = await gateway.access();
  if (access == LocationAccess.denied) {
    if (!context.mounted) return false;
    final go = await showLocationPrimer(context);
    if (!go || !context.mounted) return false;
    access = await gateway.requestAccess();
  }
  if (!context.mounted) return false;
  if (access == LocationAccess.denied) {
    await showLocationRecovery(context, LocationBlock.denied, gateway);
    return false;
  }
  if (access == LocationAccess.blocked) {
    await showLocationRecovery(context, LocationBlock.blocked, gateway);
    return false;
  }
  if (!await gateway.serviceEnabled()) {
    if (!context.mounted) return false;
    await showLocationRecovery(context, LocationBlock.gpsOff, gateway);
    return false;
  }
  // The "Sharing bus location" notice needs notification permission on Android 13+. Without it sharing still works (the
  // in-app banner stays), so this never blocks the trip.
  if (!await gateway.notificationsEnabled()) await gateway.requestNotifications();
  return true;
}

void _say(ScaffoldMessengerState messenger, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Start (or continue) a run: location checks first, then `POST /transport/trips/start`, then sharing, then the running screen.
/// Returns whether the trip is now running on this phone.
Future<bool> startOrContinueTrip(BuildContext context, WidgetRef ref, DriverTrip trip) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final gateway = ref.read(locationGatewayProvider);
  if (!await ensureLocationReady(context, gateway) || !context.mounted) return false;
  var running = trip;
  if (!trip.isRunning) {
    try {
      running = await ref.read(busRepositoryProvider).startTrip(routeId: trip.routeId, direction: trip.direction);
    } catch (e) {
      _say(messenger, busErrorMessage(e));
      if (AppException.from(e).code == 'TRACKING_DISABLED') unawaited(ref.read(driverTodayProvider.notifier).refresh());
      return false;
    }
    ref.read(driverTodayProvider.notifier).applyTrip(running);
  }
  final hints = ref.read(driverTodayProvider).value?.upload ?? const UploadHints();
  final began = await ref.read(sharingControllerProvider.notifier).begin(running, hints);
  if (!began) {
    _say(messenger, 'The trip is running, but location sharing could not start. Open the trip and try Continue.');
    return false;
  }
  final id = running.tripId;
  if (id != null) unawaited(router.push<void>(DriverRoutes.trip(id)));
  return true;
}

/// Asks, then `POST /transport/trips/:id/end` and stops sharing. Returns true when the trip ended.
Future<bool> endTripWithConfirmation(BuildContext context, WidgetRef ref, DriverTrip trip) async {
  final id = trip.tripId;
  if (id == null) return false;
  final messenger = ScaffoldMessenger.of(context);
  final yes = await showEndTripSheet(context, routeName: trip.routeName, directionLabel: directionTitle(trip));
  if (!yes || !context.mounted) return false;
  try {
    final ended = await ref.read(busRepositoryProvider).endTrip(id);
    ref.read(driverTodayProvider.notifier).applyTrip(ended);
  } catch (e) {
    final code = AppException.from(e).code;
    if (code == 'TRIP_CANCELLED' || code == 'TRIP_NOT_RUNNING' || code == 'TRIP_ALREADY_ENDED') {
      // The office already closed it: nothing left to end, only to stop.
      await ref.read(sharingControllerProvider.notifier).stop(StopReason.tripEnded);
      unawaited(ref.read(driverTodayProvider.notifier).refresh());
      _say(messenger, busErrorMessage(e));
      return true;
    }
    // Could not reach the server: sharing goes on (the trip is still running for the parents) and the driver can try again.
    _say(messenger, '${busErrorMessage(e)} The trip is still running.');
    return false;
  }
  await ref.read(sharingControllerProvider.notifier).stop(StopReason.tripEnded);
  return true;
}

/// Manual arrival / departure at a stop (the fallback when the GPS did not notice).
Future<void> markStop(BuildContext context, WidgetRef ref, DriverTrip trip, DriverStop stop, {required bool arrive}) async {
  final id = trip.tripId;
  if (id == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(busRepositoryProvider);
  try {
    final updated = arrive ? await repo.arrive(id, stop.id) : await repo.depart(id, stop.id);
    ref.read(driverTodayProvider.notifier).applyTrip(updated);
  } catch (e) {
    final code = AppException.from(e).code;
    if (code == 'TRIP_NOT_RUNNING') {
      await ref.read(sharingControllerProvider.notifier).stop(StopReason.tripEnded);
      unawaited(ref.read(driverTodayProvider.notifier).refresh());
    }
    _say(messenger, busErrorMessage(e));
  }
}
