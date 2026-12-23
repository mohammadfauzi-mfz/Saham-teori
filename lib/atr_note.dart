import 'theories.dart' show priceDec;

/// Keterangan ATR(14) (Wilder, sama dengan Indicators.atr) untuk timeframe grafik yang tampil, beserta 0,5×/1×/1,5× sebagai patokan jarak.
/// Murni tampilan: hanya MEMBACA nilai ATR terakhir yang sudah dihitung; tidak mengubah analisis. Satuan = selisih harga (bukan point MT5).
String? atrNoteOf(List<double>? atr, String tf) {
  if (atr == null) return null;
  double? v;
  for (var k = atr.length - 1; k >= 0; k--) {
    if (!atr[k].isNaN) {
      v = atr[k];
      break;
    }
  }
  if (v == null || !(v > 0)) return null;
  String f(double x) => x.toStringAsFixed(priceDec);
  return 'ATR(14) $tf  ${f(v)}   0,5× ${f(v * 0.5)}  |  1× ${f(v)}  |  1,5× ${f(v * 1.5)}';
}
