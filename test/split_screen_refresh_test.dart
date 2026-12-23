// Auto-update tetap berjalan saat aplikasi tampil tanpa fokus (split layar); berhenti hanya saat benar-benar background.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = File('lib/analysis_page.dart').readAsStringSync();
  test('_resumed: resumed dan inactive dianggap tampil; paused/hidden tidak', () {
    final i = page.indexOf('bool get _resumed');
    final body = page.substring(i, page.indexOf('}', i));
    expect(body, contains('AppLifecycleState.resumed'));
    expect(body, contains('AppLifecycleState.inactive'));
    expect(body, isNot(contains('AppLifecycleState.paused')));
    expect(body, isNot(contains('AppLifecycleState.hidden')));
  });
  test('peringatan data tertinggal hanya tampilan (batas max(30, 3*interval+10) dtk)', () {
    final i = page.indexOf('String _staleNote()');
    final body = page.substring(i, page.indexOf('\n  }\n', i));
    expect(body, contains('3 * autoSec + 10'));
    expect(body, contains('data tertinggal'));
    expect(body, isNot(contains('setState')));
  });
}
