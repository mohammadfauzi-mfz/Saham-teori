import 'position.dart';

/// Nilai 1 lot per 1.00 perubahan harga, dalam USD. null = tidak bisa dihitung tanpa kurs lain (pasangan silang).
double? usdPerUnit(String code, double price) {
  final c = code.toUpperCase();
  if (c.startsWith('XAU')) return 100; // 1 lot = 100 oz
  if (c.startsWith('XAG')) return 5000; // 1 lot = 5000 oz
  if (c == 'BTCUSD') return 1; // 1 lot = 1 BTC (cek ukuran kontrak di broker)
  if (c.length != 6) return null;
  final base = c.substring(0, 3), quote = c.substring(3);
  if (quote == 'USD') return 100000;
  if (base == 'USD' && price > 0) return 100000 / price;
  return null;
}

/// Lot yang sesuai risiko [riskUsd] untuk jarak SL [dist]; dibulatkan ke bawah 0.01. null bila tidak bisa dihitung.
double? lotFor(String code, double price, double dist, double riskUsd) {
  final v = usdPerUnit(code, price);
  if (v == null || dist <= 0 || riskUsd <= 0) return null;
  final lot = riskUsd / (dist * v);
  return (lot * 100).floorToDouble() / 100;
}

/// Arah paparan USD: +1 = long USD, -1 = short USD, 0 = tidak berkaitan langsung.
int usdSide(String code, bool buy) {
  final c = code.toUpperCase();
  if (c.startsWith('XAU') || c.startsWith('XAG')) return buy ? -1 : 1;
  if (c.length != 6) return 0;
  final base = c.substring(0, 3), quote = c.substring(3);
  if (quote == 'USD') return buy ? -1 : 1;
  if (base == 'USD') return buy ? 1 : -1;
  return 0;
}

/// Posisi/rencana terkunci lain yang searah paparan USD dengan setup ini (risiko menumpuk).
List<LockedPos> correlatedPos(String code, bool buy, List<LockedPos> others) {
  final s = usdSide(code, buy);
  if (s == 0) return const [];
  return others.where((p) => p.active && !p.auto && p.code != code && usdSide(p.code, p.buy) == s).toList();
}
