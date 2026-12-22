import 'dart:io';

import 'package:baxa_core/baxa_core.dart';
import 'package:baxa_core/src/strings.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ilovalarda ishlatilgan har bir kalit uch tilda ham borligini va server xatolari tarjima qilinganini tekshiradi.
void main() {
  final root = Directory.current.path.endsWith('baxa_core') ? '../..' : '.';
  Iterable<String> sources(String dir, String ext) => Directory('$root/$dir').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith(ext) && !f.path.contains('strings.dart') && !f.path.contains('/build/') && !f.path.contains('node_modules')).map((f) => f.readAsStringSync());

  test('har bir matn uch tilda to\'ldirilgan va joy tutgichlari bir xil', () {
    final holes = RegExp(r'\{(\w+)\}');
    for (final e in strings.entries) {
      expect(e.value.length, 3, reason: e.key);
      expect(e.value.every((t) => t.trim().isNotEmpty), isTrue, reason: e.key);
      final sets = e.value.map((t) => holes.allMatches(t).map((m) => m[1]).toSet()).toList();
      expect(sets[1], sets[0], reason: e.key);
      expect(sets[2], sets[0], reason: e.key);
    }
  });

  test('kodda ishlatilgan kalitlar mavjud', () {
    final missing = <String>{};
    for (final dir in ['apps/customer/lib', 'apps/courier/lib', 'apps/restaurant/lib', 'packages/baxa_core/lib']) {
      for (final s in sources(dir, '.dart')) {
        for (final m in RegExp(r"\btr\('([a-z_0-9]+)'").allMatches(s)) {
          if (!strings.containsKey(m[1])) missing.add(m[1]!);
        }
        for (final m in RegExp(r"\btr\([^'()]*\? '([a-z_0-9]+)' : '([a-z_0-9]+)'").allMatches(s)) {
          missing.addAll([m[1]!, m[2]!].where((k) => !strings.containsKey(k)));
        }
      }
    }
    expect(missing, isEmpty);
  });

  test('server qaytaradigan har bir xato kodi tarjima qilingan', () {
    final codes = <String>{};
    for (final s in sources('server/src', '.ts')) {
      codes.addAll(RegExp(r'AppError\("([a-z_]+)"').allMatches(s).map((m) => m[1]!));
      codes.addAll(RegExp(r'\? "([a-z_]+)" : "([a-z_]+)", invalid').allMatches(s).expand((m) => [m[1]!, m[2]!]));
    }
    codes.remove('tile_unavailable');
    expect(codes.length, greaterThan(30));
    expect(codes.where((c) => !strings.containsKey('err_$c')), isEmpty);
  });

  test('til almashsa matn ham almashadi, tarjimasiz taom nomi o\'zbekcha chiqadi', () {
    language.value = 'ru';
    expect(tr('order_n', {'n': 7}), 'Заказ №7');
    expect(localized({'uz': 'Osh', 'ru': 'Плов', 'en': ''}), 'Плов');
    language.value = 'en';
    expect(localized({'uz': 'Osh', 'ru': 'Плов', 'en': ''}), 'Osh');
    language.value = 'uz';
  });

  test('Toshkent vaqti va summa formati', () {
    final t = DateTime.utc(2026, 1, 5, 20, 30);
    expect(dateTimeText(t), '06.01 01:30');
    expect(fromTashkent(2026, 1, 6, 1, 30), t);
    expect(digits(1234567), '1\u00A0234\u00A0567');
    expect(phoneText('+998901234567'), '+998 90 123 45 67');
  });
}
