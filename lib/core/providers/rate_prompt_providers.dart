import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/rate_prompt_service.dart';
import 'app_providers.dart';

final ratePromptServiceProvider = Provider<RatePromptService>(
  (ref) => RatePromptService(
    ref.watch(localStoreProvider),
    enabled: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  ),
);
