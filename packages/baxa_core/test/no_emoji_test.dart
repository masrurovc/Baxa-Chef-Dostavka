import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Egasining talabi: dizaynda emoji bo'lmaydi, faqat ikonlar.
void main() {
  test("ilovalar, server matnlari va saytda emoji yo'q", () {
    final emoji = RegExp(r'[\u{1F000}-\u{1FFFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{23E9}-\u{23FF}\u{FE0F}]', unicode: true);
    final found = <String>[];
    for (final root in ['../../apps/customer/lib', '../../apps/courier/lib', '../../apps/restaurant/lib', 'lib', '../../server/src', '../../deploy/site']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>().where((f) => RegExp(r'\.(dart|ts|html|css|js)$').hasMatch(f.path))) {
        for (final (i, line) in f.readAsLinesSync().indexed) {
          if (emoji.hasMatch(line)) found.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(found, isEmpty);
  });
}
