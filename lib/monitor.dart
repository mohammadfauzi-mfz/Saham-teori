import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'autoscan.dart';
import 'data.dart';
import 'signals.dart';
import 'store.dart';

/// Pemantau zona cepat: layanan latar depan (notifikasi tetap) yang memeriksa setup, sinyal dan zona
/// tiap 30 detik – 5 menit (bisa diatur), jauh lebih cepat dari alarm 15 menit. Memakai satu koneksi Deriv tetap.
class Monitor {
  static const intervals = [5, 10, 15, 30, 60, 120, 300];

  static Future<bool> on() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('mon_on') ?? false;
  }

  static Future<int> interval() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getInt('mon_iv') ?? 30;
  }

  /// Jeda per instrumen (detik) menurut kunci 'KODE|tf'; yang tidak ada mengikuti jeda umum.
  static Future<Map<String, int>> perKey() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    try {
      return {for (final e in (jsonDecode(p.getString('mon_ivs') ?? '{}') as Map).entries) e.key as String: (e.value as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  static Future<void> setPerKey(String key, int? sec) async {
    final m = await perKey();
    if (sec == null) {
      m.remove(key);
    } else {
      m[key] = sec;
    }
    await (await SharedPreferences.getInstance()).setString('mon_ivs', jsonEncode(m));
  }

  static Future<void> setInterval(int s) async => (await SharedPreferences.getInstance()).setInt('mon_iv', s);

  static Future<void> init() async {
    await FlutterBackgroundService().configure(
        androidConfiguration: AndroidConfiguration(
            onStart: monitorMain,
            autoStart: false,
            isForegroundMode: true,
            autoStartOnBoot: true,
            initialNotificationTitle: 'Pemantau zona aktif',
            initialNotificationContent: 'Memulai pemeriksaan…',
            foregroundServiceTypes: [AndroidForegroundType.specialUse]),
        iosConfiguration: IosConfiguration(autoStart: false));
    if (await on() && !await FlutterBackgroundService().isRunning()) {
      await FlutterBackgroundService().startService();
    }
  }

  static Future<void> setOn(bool v) async {
    await (await SharedPreferences.getInstance()).setBool('mon_on', v);
    final s = FlutterBackgroundService();
    if (v) {
      if (!await s.isRunning()) await s.startService();
    } else {
      s.invoke('stop');
    }
  }
}

@pragma('vm:entry-point')
Future<void> monitorMain(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  bgStrict = true;
  var stop = false;
  service.on('stop').listen((_) {
    stop = true;
    service.stopSelf();
  });
  try {
    await Settings.load();
  } catch (_) {}
  final last = <String, DateTime>{};
  var targets = <String, List<String>>{};
  DateTime? tAt;
  var lastInfo = 'OK';
  var lastRun = DateTime.now();
  while (!stop) {
    try {
      if (!await Monitor.on()) {
        service.stopSelf();
        return;
      }
      final now = DateTime.now();
      if (tAt == null || now.difference(tAt).inSeconds >= 20) {
        targets = await AutoScan.targetMap();
        tAt = now;
      }
      final gen = await Monitor.interval();
      final per = await Monitor.perKey();
      final due = <String>{
        for (final k in targets.keys)
          if (now.difference(last[k] ?? DateTime.fromMillisecondsSinceEpoch(0)).inSeconds >= (per[k] ?? gen)) k
      };
      if (due.isNotEmpty) {
        for (final k in due) {
          last[k] = now;
        }
        try {
          try {
            await Signals.backgroundCheck(only: due);
          } catch (_) {}
          await Settings.load(); // ikuti perubahan pengaturan (mis. selaras harga broker)
          await AutoScan.run(only: due, via: 'monitor');
          lastInfo = 'OK';
        } catch (_) {
          lastInfo = 'ada kendala data, mencoba lagi';
        }
        lastRun = DateTime.now();
        if (service is AndroidServiceInstance) {
          final hm = '${lastRun.hour.toString().padLeft(2, '0')}:${lastRun.minute.toString().padLeft(2, '0')}:${lastRun.second.toString().padLeft(2, '0')}';
          service.setForegroundNotificationInfo(
              title: 'Pemantau zona aktif',
              content: '${targets.length} instrumen • terakhir $hm • $lastInfo');
        }
      }
    } catch (_) {}
    await Future.delayed(const Duration(seconds: 1));
  }
}
