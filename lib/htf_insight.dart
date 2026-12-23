import 'package:flutter/material.dart';
import 'data.dart';
import 'htf_bias.dart';
import 'htf_confluence.dart';
import 'htf_feed.dart';
import 'htf_trend.dart';
import 'smc.dart';
import 'theories.dart' show priceDec;

/// Ringkasan Tahap 4 untuk ditampilkan (bias per TF, tahapan breakout/retest/false break, konfluensi). Murni informasi:
/// tidak masuk skor/rekomendasi/entry/SL/TP.
class HtfInsight {
  final List<TfBias> bias;
  final List<TlEvent> events;
  final Set<String> hidden; // id garis yang punya kejadian tetapi tidak sedang digambar (mis. BROKEN disembunyikan)
  final List<TlConfluence> confluence;
  final List<String> notes;
  const HtfInsight(this.bias, this.events, this.hidden, this.confluence, this.notes);
}

/// [displayed] = garis yang sedang digambar. Analisis tahapan memakai kandidat terbaik per arah per TF (termasuk BROKEN/WEAK) agar breakout tetap terbaca.
HtfInsight buildInsight(HtfFeed feed, List<String> tfs, List<TrendLine> displayed, {Smc? smc, List<double> sr = const [], DateTime? refT}) {
  final bias = <TfBias>[];
  final events = <TlEvent>[];
  final shown = {for (final l in displayed) l.id};
  for (final tf in tfs) {
    final c = feed.candles(tf);
    final sel = selectTrendLines(feed.linesFor([tf]), showDim: true, prefer: feed.preferred);
    final pairs = <({TrendLine line, TlEvent? ev})>[];
    for (final l in sel) {
      final ev = c.isEmpty ? null : analyzeLineEvents(l, c);
      pairs.add((line: l, ev: ev));
      if (ev != null) events.add(ev);
    }
    bias.add(computeTfBias(tf: tf, structure: feed.structure(tf), candleCount: c.length, stale: feed.stale(tf), lines: pairs));
  }
  final conf = (smc == null || refT == null) ? <TlConfluence>[] : computeConfluence(lines: displayed, smc: smc, sr: sr, refT: refT);
  final notes = <String>[];
  if (smc != null) {
    for (final e in events) {
      final n = sweepNote(smc.liqEvents, e, smc.atr * kConfTolAtr);
      if (n != null) notes.add('${tfShort(e.line.tf)}: $n');
    }
  }
  return HtfInsight(bias, events, {for (final e in events) if (!shown.contains(e.line.id)) e.line.id}, conf, notes);
}

/// Panel kecil di bawah toolbar. Teks ringkas; definisi lengkap ada di dialog Info pada toolbar.
class HtfInfoStrip extends StatelessWidget {
  final HtfInsight insight;
  /// Keterangan ATR(14) timeframe grafik yang tampil (hanya tampilan; null = tidak ditampilkan).
  final String? atrNote;
  const HtfInfoStrip({super.key, required this.insight, this.atrNote});

  Color _c(BiasState s) {
    switch (s) {
      case BiasState.bullish:
        return const Color(0xFF1DB9A6);
      case BiasState.bearish:
        return const Color(0xFFFF7F6E);
      case BiasState.held:
        return const Color(0xFFFFB74D);
      default:
        return Colors.white54;
    }
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 10.5, color: Colors.white70, height: 1.25);
    final spans = <InlineSpan>[const TextSpan(text: 'Bias HTF  ', style: TextStyle(color: Colors.white38))];
    for (var i = 0; i < insight.bias.length; i++) {
      final b = insight.bias[i];
      if (i > 0) spans.add(const TextSpan(text: '  |  ', style: TextStyle(color: Colors.white24)));
      spans.add(TextSpan(text: b.text, style: TextStyle(color: _c(b.state), fontWeight: FontWeight.w700)));
    }
    spans.add(const TextSpan(text: '   info visual, bukan sinyal', style: TextStyle(color: Colors.white24, fontSize: 9)));
    final rows = <Widget>[Text.rich(TextSpan(children: spans), key: const ValueKey('htfBias'), style: small)];
    if (atrNote != null) rows.add(Text(atrNote!, key: const ValueKey('htfAtr'), style: small));
    if (insight.events.isNotEmpty) {
      rows.add(Text(
        [for (final e in insight.events) '${e.text}${insight.hidden.contains(e.line.id) ? ' (garis disembunyikan)' : ''}'].join('\n'),
        key: const ValueKey('htfEvents'),
        style: small,
      ));
    }
    if (insight.confluence.isNotEmpty) {
      rows.add(Text('Konfluensi: ${insight.confluence.take(3).map((e) => e.text).join('  ·  ')}${insight.confluence.length > 3 ? '  (+${insight.confluence.length - 3})' : ''}',
          key: const ValueKey('htfConf'), style: small));
    }
    for (final n in insight.notes.take(2)) {
      rows.add(Text(n, style: small));
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.04), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
    );
  }
}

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
