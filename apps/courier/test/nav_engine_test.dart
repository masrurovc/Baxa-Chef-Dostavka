import 'package:baxa_core/baxa_core.dart';
import 'package:baxa_courier/nav_engine.dart';
import 'package:flutter_test/flutter_test.dart';

// 1 km shimolga, o'ngga burilib 1 km sharqqa
const k = 1 / 111195, kx = 1 / (111195 * .7513);
LatLng at(double north, double east) => LatLng(41.3 + north * k, 69.24 + east * kx);
RouteData route() => RouteData({
      'approx': false, 'distance_m': 2000, 'duration_s': 300,
      'points': [for (final p in [at(0, 0), at(500, 0), at(1000, 0), at(1000, 1000)]) [p.latitude, p.longitude]],
      'steps': [
        for (final (t, m, p) in [('depart', '', at(0, 0)), ('turn', 'right', at(1000, 0)), ('arrive', '', at(1000, 1000))])
          {'type': t, 'modifier': m, 'name': 'Furqat', 'distance_m': 1000, 'duration_s': 150, 'exit': 0, 'lat': p.latitude, 'lng': p.longitude},
      ],
    });

void main() {
  test('keyingi burilish, qolgan yo\'l va vaqt', () {
    final e = NavEngine(route());
    final n = e.update(at(400, 8));
    expect(n.step!.modifier, 'right');
    expect(n.toStep, closeTo(600, 5));
    expect(n.remaining, closeTo(1600, 8));
    expect(n.eta, closeTo(240, 3));
    expect(n.heading, closeTo(0, 1));
    expect(n.offRoute, isFalse);
    expect(stepText(n.step!), "O'ngga buriling");
  });

  test('burilgandan keyin manzilga yetish keladi', () {
    final e = NavEngine(route())..update(at(600, 0))..update(at(950, 0));
    final n = e.update(at(1003, 300));
    expect(n.step!.type, 'arrive');
    expect(n.toStep, closeTo(700, 8));
    expect(n.heading, closeTo(90, 1));
    expect(n.ahead.length, 2);
  });

  test('yo\'ldan chiqish faqat uch marta takrorlansa tan olinadi', () {
    final e = NavEngine(route())..update(at(300, 0));
    expect(e.update(at(320, 90)).offRoute, isFalse);
    expect(e.update(at(330, 120)).offRoute, isFalse);
    expect(e.update(at(340, 150)).offRoute, isTrue);
    expect(e.update(at(360, 5)).offRoute, isFalse);
  });

  test('masofa matni va ruscha ovoz matni', () {
    expect(nearText(337), '350 m');
    expect(nearText(42), '40 m');
    expect(nearText(1480), '1,5 km');
    expect(stepText(route().steps[1], lang: 'ru'), 'Поверните направо');
  });
}
