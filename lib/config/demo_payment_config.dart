import 'package:flutter/foundation.dart';

const bool _demoPaymentsFlag = bool.fromEnvironment(
  'ENABLE_DEMO_PAYMENTS',
  defaultValue: false,
);

bool get demoPaymentsEnabled => demoPaymentsEnabledFor(
  debugBuild: kDebugMode,
  flagEnabled: _demoPaymentsFlag,
);

bool demoPaymentsEnabledFor({
  required bool debugBuild,
  required bool flagEnabled,
}) => debugBuild && flagEnabled;
