import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

class LiveEvent {
  const LiveEvent(this.type, this.data);
  final String type;
  final dynamic data;
}

/// Server bilan doimiy ulanish. Uzilsa o'zi qayta ulanadi va `ready` hodisasi bilan
/// ekranlarga ma'lumotni yangilash kerakligini bildiradi.
class Realtime {
  final _events = StreamController<LiveEvent>.broadcast();
  final connected = ValueNotifier(false);
  WebSocketChannel? _channel;
  Timer? _retry;
  String? _token;
  int _attempt = 0;
  int _generation = 0;

  Stream<LiveEvent> get events => _events.stream;
  void Function()? onSessionEnded;

  void start(String token) {
    if (_token == token) return;
    stop();
    _token = token;
    unawaited(_connect());
  }

  void stop() {
    _token = null;
    _generation++;
    _retry?.cancel();
    unawaited(_channel?.sink.close());
    _channel = null;
    _attempt = 0;
    connected.value = false;
  }

  /// Ilova oldingi planga qaytganda kutib o'tirmasdan darhol ulanadi.
  void nudge() {
    if (_token == null || connected.value) return;
    _retry?.cancel();
    _attempt = 0;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final token = _token;
    if (token == null) return;
    final generation = ++_generation;
    try {
      final channel = WebSocketChannel.connect(Uri.parse('${apiUrl.replaceFirst('http', 'ws')}/ws'));
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 12));
      if (generation != _generation) return unawaited(channel.sink.close());
      channel.sink.add(jsonEncode({'token': token}));
      channel.stream.listen(
        (raw) {
          final m = jsonDecode(raw as String) as Json;
          if (m['type'] == 'ready') {
            _attempt = 0;
            connected.value = true;
          }
          _events.add(LiveEvent(m['type'] as String, m['data']));
        },
        onDone: () => _lost(generation, channel.closeCode),
        onError: (_) {},
        cancelOnError: false,
      );
    } catch (_) {
      _lost(generation, null);
    }
  }

  void _lost(int generation, int? code) {
    if (generation != _generation || _token == null) return;
    connected.value = false;
    if (code == 4001) onSessionEnded?.call();
    if (_token == null) return;
    final seconds = [1, 2, 4, 8, 15][_attempt.clamp(0, 4)];
    _attempt++;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: seconds), () => unawaited(_connect()));
  }
}
