import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart' show HapticFeedback;

bool? _enableFeedback;
bool get enableFeedback {
  if (_enableFeedback case final value?) {
    return value;
  }
  try {
    return _enableFeedback = Pref.feedBackEnable;
  } catch (_) {
    return false;
  }
}

set enableFeedback(bool value) => _enableFeedback = value;

void feedBack() {
  if (enableFeedback) {
    HapticFeedback.lightImpact();
  }
}
