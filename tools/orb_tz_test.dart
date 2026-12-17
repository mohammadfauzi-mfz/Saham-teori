// ORB 4b: uji DST/IANA memakai paket `timezone` (keputusan D1). Tanpa perhitungan DST sendiri.
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

int utcOf(String zone, int y, int m, int d, int hh, int mm) => tz.TZDateTime(tz.getLocation(zone), y, m, d, hh, mm).toUtc().millisecondsSinceEpoch ~/ 1000;
String hm(int e) {
  final d = DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

void main() {
  tzdata.initializeTimeZones();
  const ldn = 'Europe/London', ny = 'America/New_York';
  final cases = <List<Object>>[
    // [zona, y, m, d, jam, menit, harapan UTC]
    [ldn, 2026, 1, 14, 8, 0, '08:00'], // GMT
    [ldn, 2026, 3, 9, 8, 0, '08:00'], // AS sudah DST (8 Mar) tetapi UK belum (29 Mar)
    [ldn, 2026, 3, 30, 8, 0, '07:00'], // BST
    [ldn, 2026, 7, 15, 8, 0, '07:00'],
    [ldn, 2026, 10, 23, 8, 0, '07:00'], // masih BST
    [ldn, 2026, 10, 26, 8, 0, '08:00'], // UK kembali GMT (25 Okt)
    [ny, 2026, 1, 14, 9, 30, '14:30'], // EST
    [ny, 2026, 3, 6, 9, 30, '14:30'], // sebelum DST AS
    [ny, 2026, 3, 9, 9, 30, '13:30'], // EDT
    [ny, 2026, 7, 15, 9, 30, '13:30'],
    [ny, 2026, 10, 30, 9, 30, '13:30'], // masih EDT
    [ny, 2026, 11, 2, 9, 30, '14:30'], // EST (1 Nov)
    [ny, 2026, 12, 17, 9, 30, '14:30'],
  ];
  for (final c in cases) {
    test('${c[0]} ${c[1]}-${c[2]}-${c[3]} ${c[4]}:${c[5]}', () {
      expect(hm(utcOf(c[0] as String, c[1] as int, c[2] as int, c[3] as int, c[4] as int, c[5] as int)), c[6]);
    });
  }
  test('selisih London–NY pada minggu transisi', () {
    final l = utcOf(ldn, 2026, 3, 9, 8, 0), n = utcOf(ny, 2026, 3, 9, 8, 0);
    expect((n - l) ~/ 3600, 4); // 08:00 NY (EDT=UTC-4) = 12:00Z ; 08:00 London = 08:00Z
  });
}
