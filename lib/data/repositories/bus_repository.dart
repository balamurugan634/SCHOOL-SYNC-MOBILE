import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../json.dart';
import '../models/bus.dart';

/// The outcome of one poll of `GET /transport/live`: either a fresh payload or "nothing changed" (304).
class LiveFetch {
  const LiveFetch.fresh(BusLive this.live, {this.etag, this.serverTime}) : notModified = false;
  const LiveFetch.notModified({this.etag, this.serverTime}) : live = null, notModified = true;
  final BusLive? live;
  final bool notModified;
  final String? etag;

  /// `X-Server-Time` of the response (the server's clock, used for "12 s ago").
  final DateTime? serverTime;
}

/// The live school bus API (parents / students poll, drivers upload). Only uses [ApiClient] and only throws `AppException`.
class BusRepository {
  BusRepository(this._api);
  final ApiClient _api;

  /// `GET /transport/live?studentId=` with `If-None-Match`. Students omit [studentId].
  Future<LiveFetch> live({String? studentId, String? etag}) async {
    final r = await _api.getResponse('/transport/live', query: {'studentId': ?studentId}, headers: {if (etag != null && etag.isNotEmpty) 'If-None-Match': etag});
    final tag = r.headers['etag'];
    final server = DateTime.tryParse(r.headers['x-server-time'] ?? '')?.toUtc();
    if (r.notModified) return LiveFetch.notModified(etag: tag ?? etag, serverTime: server);
    final live = BusLive.fromJson(jsonMap(r.data), fallbackServerTime: server);
    return LiveFetch.fresh(live, etag: tag, serverTime: server ?? live.serverTime);
  }

  Future<DriverToday> driverToday() async => DriverToday.fromJson(jsonMap(await _api.get('/transport/driver/today')));

  /// `201` (new) or `200` (already running, idempotent). The answer is the run with `state: running` and its `tripId`.
  Future<DriverTrip> startTrip({required String routeId, required TripDirection direction}) async =>
      DriverTrip.fromJson(jsonMap(await _api.post('/transport/trips/start', data: {'routeId': routeId, 'direction': direction.wire})));

  /// 1..20 points, oldest first. Throws `AppException` (409 `TRIP_NOT_RUNNING`, 429 `POSITIONS_TOO_FAST` with `retryAfter`, ...).
  Future<PositionsResult> uploadPositions(String tripId, List<TripPoint> points) async =>
      PositionsResult.fromJson(jsonMap(await _api.post('/transport/trips/$tripId/positions', data: {'points': [for (final p in points) p.toWire()]})));

  Future<DriverTrip> arrive(String tripId, String stopId) async => DriverTrip.fromJson(jsonMap(await _api.post('/transport/trips/$tripId/stops/$stopId/arrive')));

  Future<DriverTrip> depart(String tripId, String stopId) async => DriverTrip.fromJson(jsonMap(await _api.post('/transport/trips/$tripId/stops/$stopId/depart')));

  Future<DriverTrip> endTrip(String tripId) async => DriverTrip.fromJson(jsonMap(await _api.post('/transport/trips/$tripId/end')));
}

final busRepositoryProvider = Provider<BusRepository>((ref) => BusRepository(ref.watch(apiClientProvider)));
