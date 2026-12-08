import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Manages client-side performance and visual optimization settings.
class OptimizationService {
  OptimizationService._();

  static final OptimizationService instance = OptimizationService._();

  static const String _giftBubblesKey = 'portal_opt_gift_bubbles';

  /// Whether 3D orbiting gift bubbles around profile avatars are enabled.
  final ValueNotifier<bool> giftBubblesEnabled = ValueNotifier<bool>(true);

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      giftBubblesEnabled.value = prefs.getBool(_giftBubblesKey) ?? true;
    } catch (_) {
      giftBubblesEnabled.value = true;
    }
    _initialized = true;
  }

  Future<void> setGiftBubblesEnabled(bool enabled) async {
    if (giftBubblesEnabled.value == enabled) return;
    giftBubblesEnabled.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_giftBubblesKey, enabled);
    } catch (_) {}
  }
}

