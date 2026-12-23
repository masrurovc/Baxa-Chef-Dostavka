import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'store.dart';

/// Navigator ovozi: telefonning o'z ovoz xizmati. O'zbekcha ovoz bo'lmasa, ruscha gapiradi.
class Voice {
  final _tts = FlutterTts();
  final on = ValueNotifier(session.prefs.getBool('voice') ?? true);
  String _lang = 'uz';
  bool _ready = false;

  Future<void> init() async {
    try {
      final wanted = switch (language.value) { 'ru' => ['ru'], 'en' => ['en', 'ru'], _ => ['uz', 'ru'] };
      for (final l in wanted) {
        final code = {'uz': 'uz-UZ', 'ru': 'ru-RU', 'en': 'en-US'}[l]!;
        if (await _tts.isLanguageAvailable(code) == true) {
          await _tts.setLanguage(code);
          _lang = l;
          _ready = true;
          break;
        }
      }
      await _tts.setSpeechRate(.5);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [IosTextToSpeechAudioCategoryOptions.duckOthers]);
    } catch (e) {
      debugPrint('Ovoz ishlamadi: $e');
    }
  }

  /// Matn ovoz tilida tuziladi, ilova tili boshqa bo'lsa ham.
  void say(String Function(String lang) build) {
    if (!_ready || !on.value) return;
    unawaited(_tts.stop().then((_) => _tts.speak(build(_lang))).then((_) {}, onError: (_) {}));
  }

  void toggle() {
    on.value = !on.value;
    unawaited(session.prefs.setBool('voice', on.value));
    if (!on.value) unawaited(_tts.stop().then((_) {}, onError: (_) {}));
  }

  void dispose() {
    unawaited(_tts.stop().then((_) {}, onError: (_) {}));
  }
}
