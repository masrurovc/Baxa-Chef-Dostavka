import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Yangi buyurtma signali: o'chirilguncha takrorlanadi.
class Alarm {
  final _player = AudioPlayer()..audioCache = AudioCache(prefix: 'packages/baxa_core/assets/');
  final ringing = ValueNotifier(false);

  Future<void> start() async {
    if (ringing.value) return;
    ringing.value = true;
    try {
      if (!kIsWeb) {
        await _player.setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(usageType: AndroidUsageType.alarm, contentType: AndroidContentType.sonification, audioFocus: AndroidAudioFocus.gainTransient),
          ),
        );
      }
      await _player.setReleaseMode(ReleaseMode.loop);
      if (ringing.value) await _player.play(AssetSource('alarm.wav'));
    } catch (e) {
      debugPrint('Signal ishlamadi: $e');
    }
  }

  void stop() {
    if (!ringing.value) return;
    ringing.value = false;
    unawaited(_player.stop().catchError((_) {}));
  }

  void dispose() {
    stop();
    unawaited(_player.dispose());
  }
}
