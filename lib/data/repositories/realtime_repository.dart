import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/app_exception.dart';
import '../../core/providers.dart';
import '../../core/realtime/realtime_service.dart';
import '../json.dart';

/// `POST /realtime/ticket`: a 30-second single-use ticket for opening the live-sync WebSocket.
class RealtimeRepository {
  RealtimeRepository(this._api);
  final ApiClient _api;

  Future<RealtimeTicket> ticket() async {
    final j = jsonMap(await _api.post('/realtime/ticket'));
    final ticket = jStrOr(j['ticket']);
    if (ticket.isEmpty) throw const AppException(kind: ErrorKind.server, code: 'BAD_RESPONSE', message: 'No ticket.');
    final path = jStrOr(j['path']);
    return RealtimeTicket(ticket: ticket, path: path.isEmpty ? '/api/v1/realtime' : path, expiresIn: jInt(j['expiresIn'], 30));
  }
}

final realtimeRepositoryProvider = Provider<RealtimeRepository>((ref) => RealtimeRepository(ref.watch(apiClientProvider)));
