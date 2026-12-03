import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../models/birthdays.dart';

class BirthdaysRepository {
  BirthdaysRepository(this._api);
  final ApiClient _api;

  /// `GET /birthdays?days=7` (students and parents get 403).
  Future<BirthdaysResponse> thisWeek({int days = 7}) async => BirthdaysResponse.fromJson(await _api.get('/birthdays', query: {'days': days}));
}

final birthdaysRepositoryProvider = Provider<BirthdaysRepository>((ref) => BirthdaysRepository(ref.watch(apiClientProvider)));
