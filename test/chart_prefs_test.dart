// Pilihan indikator grafik diingat antar sesi + default LIVE (Auto-refresh ON, 5 detik).
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/chart_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const keys = ['oMA', 'oBB', 'pRSI', 'hmtfOn', 'mobOn', 'oAmd'];
  final page = File('lib/analysis_page.dart').readAsStringSync();

  test('encode/decode roundtrip', () {
    final m = {'oMA': true, 'oBB': false, 'pRSI': true, 'hmtfOn': false};
    expect(ChartPrefs.decode(ChartPrefs.encode(m), keys), m);
  });
  test('decode menolak kunci asing, nilai rusak, dan teks kosong', () {
    expect(ChartPrefs.decode('oMA=1,zzz=1,oBB=2,pRSI,hmtfOn=0=1,=,mobOn=0', keys), {'oMA': true, 'mobOn': false});
    expect(ChartPrefs.decode(null, keys), isEmpty);
    expect(ChartPrefs.decode('', keys), isEmpty);
  });
  test('save lalu load (SharedPreferences) mengembalikan pilihan terakhir', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await ChartPrefs.load(keys), isEmpty, reason: 'pertama kali: pakai default aplikasi');
    await ChartPrefs.save({'oMA': false, 'pRSI': true, 'oAmd': true});
    expect(await ChartPrefs.load(keys), {'oMA': false, 'pRSI': true, 'oAmd': true});
    await ChartPrefs.save({'oMA': true});
    expect(await ChartPrefs.load(keys), {'oMA': true}, reason: 'versi terbaru menimpa');
  });
  test('pin sumber: default LIVE ON 5 dtk; setiap chip menyimpan; dimuat saat initState; semua toggle tercakup', () {
    expect(page.contains('bool autoOn = true, refreshing = false;'), isTrue);
    expect(page.contains('int autoSec = 5;'), isTrue);
    expect(page.contains('onSelected: (x) => setState(() => f(x)));'), isTrue, reason: 'chip tidak diubah');
    expect(RegExp(r'void setState\(VoidCallback fn\) \{\s*super\.setState\(fn\);\s*_saveChartToggles\(\);').hasMatch(page), isTrue);
    expect(page.contains('if (!_chartPrefsReady) return;'), isTrue, reason: 'default tidak boleh menimpa pilihan tersimpan sebelum dibaca');
    expect(page.contains("'oAmd': oAmd"), isFalse, reason: 'AMD tetap default OFF tiap sesi (kontrak AMD, pin amd_view_test)');    expect(page.contains('    _loadChartToggles();\n    HmtfPrefs.load()'), isTrue);
    for (final k in ['oMA', 'oBB', 'oSR', 'oSMC', 'oFib', 'oMoon', 'pVol', 'pRSI', 'pMACD', 'pStoch', 'pADX', 'pAO', 'klasik', 'oConf', 'mobOn', 'hmtfOn', 'navFree', 'crossSnap']) {
      expect(page.contains("'$k': $k"), isTrue, reason: k);
      expect(page.contains("$k = m['$k'] ?? $k;"), isTrue, reason: k);
    }
  });
  test('isolasi: hanya preferensi tampilan; tidak menyentuh mesin analisis/sinyal', () {
    final src = File('lib/chart_prefs.dart').readAsStringSync();
    for (final w in ['smc', 'signal', 'autoscan', 'notifier', 'observer', 'amd/', 'decision']) {
      expect(src.contains(w), isFalse, reason: w);
    }
  });
}
