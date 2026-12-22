import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'store.dart';

enum _Mode { off, idle, trip }

/// GPS: bo'sh paytda sekin (operator xaritasi uchun), safarda tez (taksometr uchun).
/// Android'da doimiy bildirishnoma bilan ishlaydi, shuning uchun ekran o'chiq bo'lsa ham to'xtamaydi.
/// Narxni bu yerda hisoblamaydi: nuqtalarni yuboradi, hisobni server qiladi.
class Tracker {
  _Mode _mode = _Mode.off;
  String? _orderId;
  StreamSubscription<Position>? _sub;
  Timer? _timer;
  final _queue = <({Position p, DateTime at})>[];
  final gpsLost = ValueNotifier(false);
  DateTime _lastFix = DateTime.now();
  DateTime _lastPing = DateTime(2000);
  Position? _last;
  bool _sending = false;

  void dispose() {
    unawaited(_stop());
    gpsLost.dispose();
  }

  Future<bool> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      showMessage(tr('location_off'));
      if (!kIsWeb) unawaited(Geolocator.openLocationSettings());
      return false;
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.deniedForever) unawaited(Geolocator.openAppSettings());
    if (p == LocationPermission.always || p == LocationPermission.whileInUse) return true;
    showMessage(tr('location_denied_courier'));
    return false;
  }

  void update({required bool online, required Order? order}) {
    final trip = order != null && (order.status == 'on_way' || order.status == 'arrived');
    final next = trip ? _Mode.trip : online ? _Mode.idle : _Mode.off;
    if (trip && _orderId != order.id) _queue.clear();
    _orderId = trip ? order.id : null;
    if (next == _mode) return;
    _mode = next;
    unawaited(_restart());
  }

  Future<void> _stop() async {
    _timer?.cancel();
    await _sub?.cancel();
    _sub = null;
  }

  Future<void> _restart() async {
    final mode = _mode;
    await _stop();
    unawaited(WakelockPlus.toggle(enable: mode == _Mode.trip).catchError((_) {}));
    if (mode != _mode || mode == _Mode.off) return;
    final p = await Geolocator.checkPermission();
    if (mode != _mode) return;
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      gpsLost.value = true;
      return;
    }
    _lastFix = DateTime.now();
    _sub = Geolocator.getPositionStream(locationSettings: _settings(mode)).listen(_onPosition, onError: (Object e) => gpsLost.value = true);
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  LocationSettings _settings(_Mode mode) {
    final trip = mode == _Mode.trip;
    final accuracy = trip ? LocationAccuracy.bestForNavigation : LocationAccuracy.high;
    if (kIsWeb) return LocationSettings(accuracy: accuracy);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(accuracy: accuracy, activityType: ActivityType.automotiveNavigation, pauseLocationUpdatesAutomatically: false, showBackgroundLocationIndicator: true, allowBackgroundLocationUpdates: true);
    }
    return AndroidSettings(
      accuracy: accuracy,
      intervalDuration: Duration(seconds: trip ? 3 : 20),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'Baxa Chef Kuryer',
        notificationText: tr(trip ? 'service_trip' : 'service_online'),
        notificationChannelName: 'Kuryer liniyada',
        notificationIcon: const AndroidResource(name: 'ic_notification', defType: 'drawable'),
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
  }

  void _onPosition(Position p) {
    _last = p;
    _lastFix = DateTime.now();
    if (p.accuracy <= 60) gpsLost.value = false;
    if (_mode == _Mode.trip) _queue.add((p: p, at: DateTime.now()));
  }

  void _tick() {
    if (DateTime.now().difference(_lastFix).inSeconds > (_mode == _Mode.trip ? 30 : 180)) gpsLost.value = true;
    if (_mode == _Mode.trip) {
      unawaited(flush(strict: false));
    } else if (_last != null && DateTime.now().difference(_lastPing).inSeconds >= 30) {
      _lastPing = DateTime.now();
      unawaited(api.post('/courier/location', {'lat': _last!.latitude, 'lng': _last!.longitude}).then((_) {}, onError: (_) {}));
    }
  }

  /// Internet yo'q bo'lsa nuqtalar navbatda kutadi va keyin yoshi bilan birga yuboriladi.
  Future<void> flush({required bool strict}) async {
    while (_sending && strict) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final id = _orderId;
    if (id == null || _sending || _queue.isEmpty) return;
    _sending = true;
    final batch = _queue.take(1000).toList();
    final now = DateTime.now();
    try {
      await api.post('/courier/orders/$id/track', {
        'points': [
          for (final q in batch) {'lat': q.p.latitude, 'lng': q.p.longitude, 'accuracy': q.p.accuracy, 'mocked': q.p.isMocked, 'age_ms': now.difference(q.at).inMilliseconds.clamp(0, 6 * 3600000)},
        ],
      });
      _queue.removeRange(0, batch.length.clamp(0, _queue.length));
    } on ApiException catch (e) {
      if (e.code == 'bad_state' || e.code == 'invalid') _queue.clear();
      if (strict && e.code == 'network') rethrow;
    } finally {
      _sending = false;
    }
  }
}
