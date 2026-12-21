import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter/foundation.dart';

/// The launcher icon's unread count. Stock Android (Pixel) launchers have no
/// numeric badge and the plugin's call is a no-op there; Samsung/Oppo/Vivo
/// and iOS show the number. Never throws: a badge is not worth an error.
class AppBadge {
  AppBadge._();

  static bool? _supported;
  static int? _last;

  static Future<void> set(int count) async {
    if (kIsWeb) return;
    final n = count < 0 ? 0 : count;
    if (n == _last) return;
    try {
      _supported ??= await AppBadgePlus.isSupported();
      if (_supported != true) return;
      await AppBadgePlus.updateBadge(n);
      _last = n;
    } catch (e) {
      debugPrint('[badge] $e');
    }
  }

  /// `data.badge` on an FCM push, as a string.
  static Future<void> setFromPushData(Map<String, dynamic> data) async {
    final n = int.tryParse('${data['badge'] ?? ''}');
    if (n != null) await set(n);
  }
}
