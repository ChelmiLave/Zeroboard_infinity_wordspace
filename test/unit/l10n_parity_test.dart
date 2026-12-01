import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _load(String name) =>
    jsonDecode(File('lib/l10n/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('es and en ARB files define the same keys and placeholders', () {
    final en = _load('app_en.arb');
    final es = _load('app_es.arb');
    Set<String> keys(Map<String, dynamic> m) =>
        m.keys.where((k) => !k.startsWith('@@')).toSet();
    expect(keys(es), keys(en));
    for (final k in en.keys.where((k) => k.startsWith('@') && !k.startsWith('@@'))) {
      final a = (en[k] as Map<String, dynamic>)['placeholders'];
      final b = (es[k] as Map<String, dynamic>)['placeholders'];
      expect((b as Map<String, dynamic>).keys, (a as Map<String, dynamic>).keys);
    }
  });

  test('no empty translations', () {
    for (final f in ['app_en.arb', 'app_es.arb']) {
      _load(f).forEach((k, v) {
        if (!k.startsWith('@')) expect((v as String).trim(), isNotEmpty, reason: '$f:$k');
      });
    }
  });
}
