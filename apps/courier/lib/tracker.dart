import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'store.dart';

enum _Mode { off, idle, nav, trip }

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

  /// Oxirgi joylashuv: navigator va spidometr shundan yangilanadi.
  final position = ValueNotifier<Position?>(null);

  /// Shu safarda bosib o'tilgan iz, faqat xaritada ko'rsatish uchun.
  final trail = <LatLng>[];
  bool _navigating = false;
  bool _online = false;
  Order? _order;

  /// Navigator ochiq turganda joylashuv tez-tez yangilanadi.
  set navigating(bool v) {
    _navigating = v;
    update(online: _online, order: _order);
  }

  DateTime _lastFix = DateTime.now();
  DateTime _lastPing = DateTime(2000);
  Position? _last;
  bool _sending = false;

  void dispose() {
    unawaited(_stop());
    gpsLost.dispose();
    position.dispose();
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
    _online = online;
    _order = order;
    final trip = order != null && (order.status == 'on_way' || order.status == 'arrived');
    final next = trip ? _Mode.trip : _navigating && order != null ? _Mode.nav : online ? _Mode.idle : _Mode.off;
    if (trip && _orderId != order.id) {
      _queue.clear();
      trail.clear();
    }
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
    unawaited(WakelockPlus.toggle(enable: mode == _Mode.trip || mode == _Mode.nav).catchError((_) {}));
    if (mode != _mode || mode == _Mode.off) return;
    final p = await Geolocator.checkPermission();
    if (mode != _mode) return;
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      gpsLost.value = true;
      return;
    }
    _lastFix = DateTime.now();
    _sub = Geolocator.getPositionStream(locationSettings: _settings(mode)).listen(_onPosition, onError: (Object e) => gpsLost.value = true);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
  }

  LocationSettings _settings(_Mode mode) {
    final trip = mode != _Mode.idle;
    final accuracy = trip ? LocationAccuracy.bestForNavigation : LocationAccuracy.high;
    if (kIsWeb) return LocationSettings(accuracy: accuracy);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(accuracy: accuracy, activityType: ActivityType.automotiveNavigation, pauseLocationUpdatesAutomatically: false, showBackgroundLocationIndicator: true, allowBackgroundLocationUpdates: true);
    }
    return AndroidSettings(
      accuracy: accuracy,
      intervalDuration: Duration(seconds: trip ? 1 : 12),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'Baxa Chef Kuryer',
        notificationText: tr(mode == _Mode.trip ? 'service_trip' : 'service_online'),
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
    position.value = p;
    // Serverga ikki soniyada bitta nuqta yetarli, ekran esa har soniyada yangilanadi
    if (_mode == _Mode.trip && (_queue.isEmpty || DateTime.now().difference(_queue.last.at).inMilliseconds >= 1800)) {
      _queue.add((p: p, at: DateTime.now()));
      if (p.accuracy <= 40) trail.add(LatLng(p.latitude, p.longitude));
      if (trail.length > 1500) trail.removeRange(0, 300);
    }
  }

  void _tick() {
    if (DateTime.now().difference(_lastFix).inSeconds > (_mode == _Mode.trip ? 30 : 180)) gpsLost.value = true;
    if (_mode == _Mode.trip) {
      unawaited(flush(strict: false));
    } else if (_last != null && DateTime.now().difference(_lastPing).inSeconds >= (_mode == _Mode.nav ? 6 : 15)) {
      _lastPing = DateTime.now();
      unawaited(api.post('/courier/location', {'lat': _last!.latitude, 'lng': _last!.longitude, 'speed': DateTime.now().difference(_lastFix).inSeconds > 15 ? 0 : _last!.speed}).then((_) {}, onError: (_) {}));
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
          for (final q in batch) {'lat': q.p.latitude, 'lng': q.p.longitude, 'accuracy': q.p.accuracy, 'mocked': q.p.isMocked, 'speed': q.p.speed < 0 ? null : q.p.speed, 'age_ms': now.difference(q.at).inMilliseconds.clamp(0, 6 * 3600000)},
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
