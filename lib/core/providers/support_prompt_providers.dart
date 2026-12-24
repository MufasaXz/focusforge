import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/support_prompt_service.dart';
import 'app_providers.dart';

final supportPromptServiceProvider = Provider<SupportPromptService>(
  (ref) => SupportPromptService(
    ref.watch(localStoreProvider),
    enabled: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  ),
);
