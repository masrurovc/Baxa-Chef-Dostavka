import 'package:baxa_core/baxa_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tariff = Tariff({'base_fare': 10000, 'base_km': 2, 'per_km': 2500, 'cap_percent': 20, 'wait_free_min': 5, 'wait_per_min': 500, 'wait_max_min': 30});
  Meter meter(Duration waited) => Meter({
        'distance_m': 6000, 'distance_fare': 20000, 'waiting_min': 0, 'waiting_fare': 0, 'fee': 20000, 'max_fee': 24000, 'capped': false, 'estimated': false,
        'wait_started_at': DateTime.now().subtract(waited).toUtc().toIso8601String(), 'lat': null, 'lng': null,
      });

  test('ilovadagi kutish hisobi server formulasi bilan bir xil', () {
    expect(meter(const Duration(minutes: 4)).ticking(tariff).fee, 20000);
    expect(meter(const Duration(minutes: 8, seconds: 5)).ticking(tariff).fee, 21500);
    expect(meter(const Duration(hours: 5)).ticking(tariff).fee, 35000);
  });

  test('jonli taksometr xabari jami summani yangilaydi', () {
    final o = Order({'id': 'a', 'items_total': 82000, 'fee': 10000, 'total': 92000, 'status': 'on_way'});
    final next = o.withMeter({'fee': 16500, 'total': 98500});
    expect([next.fee, next.total, next.itemsTotal, next.active], [16500, 98500, 82000, true]);
  });

  test('naqd va karta: kuryer kimga qancha beradi va oladi', () {
    Order order(String method) => Order({'items_total': 82000, 'food_total': 80000, 'customer_fee': 12000, 'fee': 21000, 'total': 92000, 'payment_method': method});
    expect([order('cash').payRestaurant, order('cash').collect], [80000, 92000]);
    expect([order('card').payRestaurant, order('card').collect], [0, 0]);
  });

  test('taksometr bonusi kutish hisobida yo\'qolmaydi', () {
    final m = Meter({...meter(const Duration(minutes: 8, seconds: 5)) as Map<String, dynamic>, 'bonus': 4000});
    expect(m.ticking(tariff).fee, 25500);
  });
}
