import 'package:flutter/foundation.dart';

import 'strings.dart';

const languages = {'uz': "O'zbekcha", 'ru': 'Русский', 'en': 'English'};
final language = ValueNotifier('uz');

bool hasText(String key) => strings.containsKey(key);

/// Tarjima. {nom} ko'rinishidagi joylar `vars` bilan to'ldiriladi.
String tr(String key, [Map<String, Object?> vars = const {}]) => trIn(language.value, key, vars);

/// Aniq tilda: navigator ovozi ilova tilidan farq qilishi mumkin.
String trIn(String lang, String key, [Map<String, Object?> vars = const {}]) {
  final row = strings[key];
  assert(row != null, "Tarjima yo'q: $key");
  if (row == null) return key;
  var text = row[switch (lang) { 'ru' => 1, 'en' => 2, _ => 0 }];
  for (final e in vars.entries) {
    text = text.replaceAll('{${e.key}}', '${e.value}');
  }
  return text;
}

/// Bazadan kelgan uch tilli nom. Tarjima kiritilmagan bo'lsa, o'zbekchasi ko'rsatiladi.
String localized(dynamic names) {
  if (names is! Map) return '';
  final own = names[language.value] as String? ?? '';
  return own.isNotEmpty ? own : (names['uz'] as String? ?? '');
}
