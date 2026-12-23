import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'store.dart';

/// Jonli xarita: barcha kuryerlar, tezligi, yo'ldagi buyurtma puli va qolgan vaqti.
class LivePage extends StatefulWidget {
  const LivePage({super.key});
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  final _map = MapController();
  final _couriers = <String, Json>{};
  final _orders = <String, Order>{};
  final _routes = <String, RouteData>{};
  String? _selected;
  bool _loaded = false;
  late final StreamSubscription<LiveEvent> _sub;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _sub = session.live.events.listen(_onEvent);
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    _tick.cancel();
    _map.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await guard(() async {
      final couriers = (await api.get('/desk/couriers') as List).cast<Json>();
      final orders = (await api.get('/desk/orders') as List).cast<Json>().map(Order.new);
      if (!mounted) return;
      setState(() {
        _couriers..clear()..addEntries(couriers.map((c) => MapEntry(c['id'] as String, c)));
        _orders..clear()..addEntries(orders.where((o) => activeStatuses.contains(o.status) && !o.isPickup).map((o) => MapEntry(o.id, o)));
        _loaded = true;
      });
    });
  }

  void _onEvent(LiveEvent e) {
    switch (e.type) {
      case 'ready' || 'courier_online':
        unawaited(_load());
      case 'courier_location':
        final d = e.data as Json, c = _couriers[d['id']];
        if (c != null) setState(() => _couriers[c['id'] as String] = {...c, 'last_lat': d['lat'], 'last_lng': d['lng'], 'last_speed_kmh': (d['speed'] as num? ?? 0) * 3.6, 'last_seen_at': DateTime.now().toUtc().toIso8601String()});
      case 'meter':
        final m = e.data as Json, o = _orders[m['order_id']];
        if (o == null) return;
        setState(() {
          _orders[o.id] = o.withMeter(m);
          final c = _couriers[o.courier?['id']];
          if (c != null && m['lat'] != null) _couriers[c['id'] as String] = {...c, 'last_lat': m['lat'], 'last_lng': m['lng'], 'last_speed_kmh': m['speed_kmh'], 'last_seen_at': DateTime.now().toUtc().toIso8601String()};
        });
      case 'order':
        final o = Order(e.data as Json);
        setState(() => activeStatuses.contains(o.status) && !o.isPickup ? _orders[o.id] = o : _orders.remove(o.id));
    }
  }

  Order? _orderOf(String courier) => _orders.values.where((o) => o.courier?['id'] == courier).firstOrNull;

  Future<void> _select(Json c) async {
    final id = c['id'] as String;
    setState(() => _selected = _selected == id ? null : id);
    if (_selected == null) return;
    if (c['last_lat'] != null) _map.move(LatLng((c['last_lat'] as num).toDouble(), (c['last_lng'] as num).toDouble()), 15);
    final o = _orderOf(id);
    if (o == null || o.status != 'on_way') return;
    await guard(() async {
      final r = RouteData(await api.get('/desk/orders/${o.id}/route') as Json);
      if (mounted) setState(() => _routes[id] = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = session.config!;
    final online = _couriers.values.where((x) => x['online'] == true).toList()..sort((a, b) => (_orderOf(b['id'] as String) == null ? 0 : 1).compareTo(_orderOf(a['id'] as String) == null ? 0 : 1));
    final limit = c.speedLimit;
    final map = BaxaMap(
      controller: _map, center: LatLng(c.lat, c.lng), zoom: 13, route: _routes[_selected]?.points ?? const [],
      markers: [
        pin(LatLng(c.lat, c.lng), Icons.storefront_rounded, Brand.maroon),
        for (final o in _orders.values) if (o.lat != null) pin(LatLng(o.lat!, o.lng!), Icons.home_rounded, o.id == _orderOf(_selected ?? '')?.id ? Brand.green : Brand.muted),
      ],
      cars: [
        for (final x in online)
          if (x['last_lat'] != null)
            LiveCar(key: ValueKey(x['id']), at: LatLng((x['last_lat'] as num).toDouble(), (x['last_lng'] as num).toDouble()), color: _orderOf(x['id'] as String) == null ? Brand.green : Brand.red, label: '${(x['name'] as String).split(' ').first} · ${(x['last_speed_kmh'] as num? ?? 0).round()}'),
      ],
    );
    final list = online.isEmpty
        ? Empty(icon: Icons.delivery_dining_rounded, title: tr('nobody_online'))
        : ListView.separated(
            padding: const EdgeInsets.all(14), itemCount: online.length, separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) => _CourierTile(online[i], _orderOf(online[i]['id'] as String), limit: limit, selected: _selected == online[i]['id'], onTap: () => _select(online[i])),
          );
    return Scaffold(
      appBar: AppBar(title: Text(tr('live_map'))),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : MediaQuery.sizeOf(context).width >= 840
              ? Row(children: [SizedBox(width: 360, child: list), Expanded(child: map)])
              : Column(children: [Expanded(flex: 5, child: map), Expanded(flex: 4, child: list)]),
    );
  }
}

class _CourierTile extends StatelessWidget {
  const _CourierTile(this.c, this.o, {required this.limit, required this.selected, required this.onTap});
  final Json c;
  final Order? o;
  final int limit;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final o = this.o, m = o?.meter;
    final speed = (c['last_speed_kmh'] as num? ?? 0).round();
    final seen = c['last_seen_at'] == null ? null : DateTime.now().difference(DateTime.parse(c['last_seen_at'] as String));
    final stale = seen == null || seen.inSeconds > 60;
    Widget cell(String v, String l, {Color? color}) => Expanded(child: Column(children: [FittedBox(child: Text(v, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color))), Text(l, style: const TextStyle(color: Brand.muted, fontSize: 11))]));
    return Pressable(
      label: c['name'] as String, onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200), padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: selected ? Brand.red : Colors.transparent, width: 2), boxShadow: softShadow),
        child: Column(children: [
          Row(children: [
            Container(width: 42, height: 42, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: o == null ? Brand.green : Brand.red), child: Text((c['name'] as String).characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(o == null ? tr('free_now') : '№${o.number} · ${tr('status_${o.status}')}', style: const TextStyle(color: Brand.muted, fontSize: 13)),
                if (stale) Text(tr('signal_old', {'n': seen == null ? '–' : seen.inMinutes}), style: const TextStyle(color: Brand.amber, fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
            if (o != null) IconButton(tooltip: tr('order_n', {'n': o.number}), onPressed: () => push(context, OrderPage(null, id: o.id)), icon: const Icon(Icons.open_in_new_rounded, size: 20)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            cell('${stale ? 0 : speed} km/h', tr('speed'), color: !stale && speed > limit ? Brand.red : null),
            if (m != null) ...[
              CountCell(m.fee, tr('taximeter')),
              cell('${km(m.distanceM)} km', tr('driven')),
              if (m.etaS != null && o!.status == 'on_way') cell('${(m.etaS! / 60).ceil()}', tr('minutes')),
            ],
          ]),
          if (m != null && m.overspeed > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('overspeed_seen', {'n': m.maxSpeed}), style: const TextStyle(color: Brand.red, fontSize: 12.5, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}

class CountCell extends StatelessWidget {
  const CountCell(this.value, this.label, {super.key});
  final int value;
  final String label;
  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [FittedBox(child: CountUp(value, duration: const Duration(milliseconds: 900), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Brand.ink))), Text(label, style: const TextStyle(color: Brand.muted, fontSize: 11))]));
}
