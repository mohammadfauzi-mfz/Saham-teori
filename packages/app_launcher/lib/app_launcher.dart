import 'package:flutter/services.dart';

/// Membuka aplikasi lain lewat nama paket (getLaunchIntentForPackage). Paket kosong = aplikasi ini sendiri.
class AppLauncher {
  static const _ch = MethodChannel('saham/app_launcher');

  /// true bila aplikasi berhasil dibuka.
  static Future<bool> open([String? package]) async {
    try {
      return (await _ch.invokeMethod<bool>('open', {'package': package ?? ''})) ?? false;
    } catch (_) {
      return false;
    }
  }
}
