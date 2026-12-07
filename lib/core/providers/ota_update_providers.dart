import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ota_update_service.dart';

final otaUpdateServiceProvider = Provider<OtaUpdateService>((ref) {
  final service = OtaUpdateService();
  ref.onDispose(service.dispose);
  return service;
});
