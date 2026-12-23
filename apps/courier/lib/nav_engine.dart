import 'dart:math';

import 'package:baxa_core/baxa_core.dart';

const _earth = 111195.0;

double metersBetween(LatLng a, LatLng b) {
  final x = (b.longitude - a.longitude) * _earth * cos((a.latitude + b.latitude) / 2 * pi / 180), y = (b.latitude - a.latitude) * _earth;
  return sqrt(x * x + y * y);
}

double bearing(LatLng a, LatLng b) {
  final x = (b.longitude - a.longitude) * cos((a.latitude + b.latitude) / 2 * pi / 180), y = b.latitude - a.latitude;
  return (atan2(x, y) * 180 / pi + 360) % 360;
}

class NavState {
  const NavState({required this.snapped, required this.heading, required this.remaining, required this.eta, required this.step, required this.toStep, required this.after, required this.ahead, required this.offRoute});
  final LatLng snapped;
  final double heading;
  final double remaining;

  /// Soniyada.
  final int eta;
  final RouteStep? step;
  final double toStep;
  final RouteStep? after;

  /// Hali yurilmagan yo'l chizig'i.
  final List<LatLng> ahead;
  final bool offRoute;
}

/// Navigator hisobi: joylashuvni yo'l chizig'iga tushiradi, keyingi burilish va qolgan yo'lni topadi.
class NavEngine {
  NavEngine(this.route) {
    var total = 0.0;
    _along.add(0);
    for (var i = 1; i < route.points.length; i++) {
      total += metersBetween(route.points[i - 1], route.points[i]);
      _along.add(total);
    }
    // Har bir burilish chiziqning qayerida ekanini ketma-ket topamiz
    var from = 0.0;
    for (final s in route.steps) {
      from = _project(LatLng(s.lat, s.lng), from, double.infinity).along;
      _stepAt.add(from);
    }
  }
  final RouteData route;
  final _along = <double>[];
  final _stepAt = <double>[];
  double _at = 0;
  int _misses = 0;

  static const _offMeters = 45.0;

  ({double along, double off, LatLng point, int segment}) _project(LatLng p, double from, double to) {
    var best = (along: from, off: double.infinity, point: p, segment: 0);
    final k = cos(p.latitude * pi / 180);
    for (var i = 0; i + 1 < route.points.length; i++) {
      if (_along[i + 1] < from || _along[i] > to) continue;
      final a = route.points[i], b = route.points[i + 1];
      final ax = (a.longitude - p.longitude) * _earth * k, ay = (a.latitude - p.latitude) * _earth;
      final bx = (b.longitude - p.longitude) * _earth * k, by = (b.latitude - p.latitude) * _earth;
      final dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy;
      final t = len == 0 ? 0.0 : (-(ax * dx + ay * dy) / len).clamp(0.0, 1.0);
      final off = sqrt(pow(ax + dx * t, 2) + pow(ay + dy * t, 2));
      final along = _along[i] + (_along[i + 1] - _along[i]) * t;
      if (off < best.off - .01 && along >= from) best = (along: along, off: off, point: LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t), segment: i);
    }
    return best;
  }

  NavState update(LatLng p, {double accuracy = 10}) {
    // Avval yaqin oldinda qidiramiz: yo'l o'zini kesib o'tsa ham adashmaydi
    var hit = _project(p, max(0, _at - 40), _at + 400);
    if (hit.off > _offMeters) {
      final wide = _project(p, 0, double.infinity);
      if (wide.off <= _offMeters) hit = wide;
    }
    final off = hit.off > max(_offMeters, accuracy * 1.5);
    _misses = off ? _misses + 1 : 0;
    if (!off) _at = hit.along;
    final total = _along.last;
    final remaining = max(0.0, total - _at);
    var next = _stepAt.indexWhere((s) => s > _at + 6);
    if (next == -1 && route.steps.isNotEmpty) next = route.steps.length - 1;
    final seg = hit.segment;
    return NavState(
      snapped: off ? p : hit.point,
      heading: route.points.length > 1 ? bearing(route.points[seg], route.points[seg + 1]) : 0,
      remaining: remaining,
      eta: total == 0 ? 0 : (route.duration * remaining / total).round(),
      step: next < 0 ? null : route.steps[next],
      toStep: next < 0 ? remaining : max(0, _stepAt[next] - _at),
      after: next >= 0 && next + 1 < route.steps.length ? route.steps[next + 1] : null,
      ahead: [off ? p : hit.point, ...route.points.skip(seg + 1)],
      // Bitta noto'g'ri nuqta sabab yo'l qayta tuzilmaydi
      offRoute: _misses >= 3,
    );
  }
}

/// Burilish matni: ekranda va ovozda bir xil. `lang` ovoz tili ilova tilidan farq qilsa kerak.
String stepText(RouteStep s, {String? lang}) {
  String t(String key, [Map<String, Object?> vars = const {}]) => trIn(lang ?? language.value, key, vars);
  if (s.type == 'arrive') return t('nav_arrive');
  if (s.type.contains('roundabout') || s.type == 'rotary') return s.exit > 0 ? t('nav_roundabout', {'n': s.exit}) : t('nav_roundabout_simple');
  return switch (s.modifier) {
    'left' => t('nav_left'),
    'right' => t('nav_right'),
    'slight left' => t('nav_slight_left'),
    'slight right' => t('nav_slight_right'),
    'sharp left' => t('nav_sharp_left'),
    'sharp right' => t('nav_sharp_right'),
    'uturn' => t('nav_uturn'),
    _ => t('nav_straight'),
  };
}

IconData stepIcon(RouteStep s) {
  if (s.type == 'arrive') return Icons.flag_rounded;
  if (s.type.contains('roundabout') || s.type == 'rotary') return Icons.roundabout_right_rounded;
  return switch (s.modifier) {
    'left' => Icons.turn_left_rounded,
    'right' => Icons.turn_right_rounded,
    'slight left' => Icons.turn_slight_left_rounded,
    'slight right' => Icons.turn_slight_right_rounded,
    'sharp left' => Icons.turn_sharp_left_rounded,
    'sharp right' => Icons.turn_sharp_right_rounded,
    'uturn' => Icons.u_turn_left_rounded,
    _ => Icons.straight_rounded,
  };
}

/// Yaqin masofani o'qishga qulay yaxlitlaydi: 340 m emas, 350 m.
String nearText(double meters, {String? lang}) {
  final l = lang ?? language.value;
  if (meters >= 1000) return trIn(l, 'nav_km', {'n': (meters / 1000).toStringAsFixed(1).replaceAll('.', ',')});
  final r = meters >= 100 ? (meters / 50).round() * 50 : (meters / 10).round() * 10;
  return r >= 1000 ? trIn(l, 'nav_km', {'n': '1'}) : trIn(l, 'nav_m', {'n': max(10, r)});
}
