import 'dart:async';
import 'dart:ui';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'autoscan.dart';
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
  var stop = false;
  service.on('stop').listen((_) {
    stop = true;
    service.stopSelf();
  });
  try {
    await Settings.load();
  } catch (_) {}
  while (!stop) {
    final t0 = DateTime.now();
    String info;
    try {
      if (!await Monitor.on()) {
        service.stopSelf();
        return;
      }
      try {
        await Signals.backgroundCheck();
      } catch (_) {}
      await Settings.load(); // ikuti perubahan pengaturan (mis. selaras harga broker)
      await AutoScan.run();
      info = 'OK';
    } catch (_) {
      info = 'ada kendala data, mencoba lagi';
    }
    final iv = await Monitor.interval();
    if (service is AndroidServiceInstance) {
      final t = DateTime.now();
      final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      service.setForegroundNotificationInfo(
          title: 'Pemantau zona aktif',
          content: 'Cek tiap ${iv >= 60 ? '${iv ~/ 60} mnt' : '$iv dtk'} • terakhir $hm • $info');
    }
    final wait = iv - DateTime.now().difference(t0).inSeconds;
    for (var i = 0; i < (wait > 1 ? wait : 1) && !stop; i++) {
      await Future.delayed(const Duration(seconds: 1));
    }
  }
}
