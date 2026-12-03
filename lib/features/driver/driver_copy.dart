import '../../core/network/app_exception.dart';
import 'trip_uploader.dart';

/// Plain-language text for the problem codes a driver can hit (contract section 12). Unknown codes fall back to the API's own text.
const _copy = <String, String>{
  'NOT_ASSIGNED_DRIVER': 'This route is assigned to another driver. Ask the school office.',
  'TRACKING_DISABLED': 'Live bus tracking is switched off by the school, so trips cannot be started or shared.',
  'FEATURE_DISABLED': 'The school has turned the transport module off.',
  'ROUTE_HAS_NO_STOPS': 'This route has no stops yet. Ask the school office to add them.',
  'ROUTE_INACTIVE': 'This route is not active. Ask the school office.',
  'TRIP_CONFLICT': 'Another start was in progress. Please try again.',
  'TRIP_NOT_RUNNING': 'This trip has already ended or was cancelled by the office.',
  'TRIP_CANCELLED': 'The office cancelled this trip.',
  'TRIP_ALREADY_ENDED': 'This trip has already ended.',
  'NOT_TRIP_DRIVER': 'This trip was started with another login.',
  'STOP_NOT_ON_ROUTE': 'That stop is not on this route.',
};

String busErrorMessage(Object error) {
  final ex = AppException.from(error);
  final known = _copy[ex.code];
  if (known != null) return known;
  if (ex.isNetwork) return 'No connection. Try again when you are online.';
  return ex.displayMessage;
}

/// Why sharing stopped, as one sentence for the driver.
String stopReasonText(StopReason r) => switch (r) {
  StopReason.tripEnded => 'This trip has ended or was cancelled by the office. Location sharing has stopped.',
  StopReason.trackingOff => 'The school switched live tracking off. Location sharing has stopped.',
  StopReason.notDriver => 'This trip belongs to another login. Location sharing has stopped.',
  StopReason.rejected => 'The server refused the location updates. Location sharing has stopped.',
  StopReason.userStopped => 'Location sharing has stopped.',
  StopReason.signedOut => 'You signed out, so location sharing has stopped.',
};

/// A short title and the fix for a location problem that appears while a trip runs.
({String title, String message}) locationProblemText(LocationProblem p) => switch (p) {
  LocationProblem.gpsOff => (title: 'Location is switched off', message: 'Turn location back on. Until then the bus is not shown to parents.'),
  LocationProblem.permissionDenied => (title: 'Location permission was removed', message: 'Allow location for SchoolSync (While using the app) so parents can see the bus.'),
  LocationProblem.permissionBlocked => (title: 'Location is blocked for SchoolSync', message: 'Open Settings, then Permissions, then Location, and choose "Allow only while using the app".'),
  LocationProblem.unavailable => (title: 'No GPS signal', message: 'Move to open sky. Sharing continues as soon as the phone has a position.'),
};
