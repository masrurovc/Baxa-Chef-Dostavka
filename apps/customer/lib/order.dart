import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'state.dart';

/// Mijozga tushunarli holat: ovqat va kuryer bosqichlari birgalikda.
String customerStatus(Order o) => switch (o.status) {
      'preparing' when !o.isPickup => tr(o.courierState == 'searching' ? 'cs_preparing_searching' : 'cs_preparing_courier'),
      'ready' when !o.isPickup => tr(o.courierState == 'searching' ? 'cs_ready_searching' : 'cs_ready_courier'),
      'ready' => tr('cs_ready_pickup'),
      _ => tr('cs_${o.status}'),
    };

class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.id});
  final String id;
  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> {
  Order? _order;
  ApiException? _error;
  late final StreamSubscription<LiveEvent> _sub;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _sub = session.live.events.listen((e) {
      if (e.type == 'ready') unawaited(_load());
      if (e.type == 'order' && (e.data as Json)['id'] == widget.id) setState(() => _order = Order(e.data as Json));
      if (e.type == 'meter' && (e.data as Json)['order_id'] == widget.id && _order != null) setState(() => _order = _order!.withMeter(e.data as Json));
    });
    // Kutish haqi jonli ko'rinishi uchun
    _tick = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_order?.status == 'arrived') setState(() {});
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    _tick.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = Order(await api.get('/orders/${widget.id}') as Json);
      if (mounted) setState(() => _order = o);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _cancel() async {
    if (!await confirm(context, tr('cancel_order_q'), yes: tr('cancel_order'), danger: true)) return;
    final o = Order(await api.post('/orders/${widget.id}/cancel') as Json);
    if (mounted) setState(() => _order = o);
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return Scaffold(
      appBar: AppBar(title: Text(o == null ? '' : tr('order_n', {'n': o.number}))),
      body: o == null
          ? (_error == null ? const Center(child: CircularProgressIndicator()) : Empty(icon: Icons.cloud_off_rounded, title: _error!.text))
          : RefreshIndicator(onRefresh: _load, child: _body(o)),
    );
  }

  Widget _body(Order o) {
    final meter = o.active && o.tariff != null ? o.meter?.ticking(o.tariff!) : o.meter;
    final courier = o.courier;
    final onMap = o.status == 'on_way' || o.status == 'arrived';
    final failed = {'rejected', 'cancelled', 'failed', 'no_show'}.contains(o.status);
    final config = session.config;
    final home = o.lat == null ? null : LatLng(o.lat!, o.lng!);
    final car = meter?.lat == null ? null : LatLng(meter!.lat!, meter.lng!);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(customerStatus(o), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.2)),
      if (o.status == 'preparing' && o.prepMinutes != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('ready_by', {'time': hhmm(o.acceptedAt!.add(Duration(minutes: o.prepMinutes!)))}), style: const TextStyle(color: Brand.muted, fontSize: 15))),
      if (failed && o.cancelReason != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(hasText('reason_${o.cancelReason}') ? tr('reason_${o.cancelReason}') : o.cancelReason!, style: const TextStyle(color: Brand.muted, fontSize: 15))),
      const SizedBox(height: 16),
      if (!failed && o.status != 'disputed') _Steps(o),
      if (onMap && home != null) ...[
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 260,
            child: BaxaMap(
              key: ValueKey(car == null),
              center: car ?? home, zoom: 14, fit: [home, ?car, if (car == null && config != null) LatLng(config.lat, config.lng)],
              markers: [
                if (config != null) pin(LatLng(config.lat, config.lng), Icons.storefront_rounded, Brand.maroon),
                pin(home, Icons.home_rounded, Brand.green),
                if (car != null) pin(car, Icons.delivery_dining_rounded, Brand.red),
              ],
            ),
          ),
        ),
      ],
      if (courier != null) ...[
        const SizedBox(height: 14),
        Panel(
          child: Row(children: [
            const CircleAvatar(backgroundColor: Brand.sand, foregroundColor: Brand.maroon, child: Icon(Icons.person_rounded)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(courier['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text([courier['transport'], courier['plate']].where((s) => s != '').join(' · ').ifEmpty(tr('courier')), style: const TextStyle(color: Brand.muted)),
              ]),
            ),
            if ((courier['phone'] as String).isNotEmpty) IconButton.filled(tooltip: tr('call'), onPressed: () => callPhone(courier['phone'] as String), icon: const Icon(Icons.call_rounded)),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OrderLines(o.items),
          const Divider(height: 24),
          Pair(tr('items_total'), sum(o.itemsTotal)),
          if (!o.isPickup && meter == null) Pair(tr('delivery_estimate', {'km': km(o.estDistanceM)}), '≈ ${sum(o.estFee)}'),
          if (!o.isPickup && meter != null) ...[
            Pair(tr('meter_distance', {'km': km(meter.distanceM)}), sum(meter.distanceFare)),
            if (meter.waitingFare > 0) Pair(tr('meter_waiting', {'n': meter.waitingMin}), sum(meter.waitingFare)),
            if (meter.capped) Text(tr('meter_capped'), style: const TextStyle(color: Brand.green, fontSize: 13, fontWeight: FontWeight.w600)),
          ],
          const Divider(height: 24),
          Pair(
            tr(o.status == 'completed' ? 'paid_total' : 'to_pay_cash'),
            '${meter == null && !o.isPickup ? '≈ ' : ''}${sum(o.itemsTotal + (o.isPickup ? 0 : o.deliveryFee ?? meter?.fee ?? o.estFee))}',
            bold: true, color: Brand.red,
          ),
          if (o.status == 'on_way' && meter != null) Text(tr('meter_live', {'max': sum(o.maxFee)}), style: const TextStyle(color: Brand.muted, fontSize: 13, height: 1.4)),
        ]),
      ),
      if (!o.isPickup) ...[
        const SizedBox(height: 14),
        Panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.location_on_rounded, color: Brand.red),
            const SizedBox(width: 12),
            Expanded(child: Text([o.address, o.details].where((s) => s.isNotEmpty).join('\n'), style: const TextStyle(height: 1.4))),
          ]),
        ),
      ],
      const SizedBox(height: 20),
      if (o.status == 'new') BusyButton(label: tr('cancel_order'), outlined: true, color: Brand.red, onPressed: _cancel),
      if (activeStatuses.contains(o.status) && (config?.phone ?? '').isNotEmpty) BusyButton(label: tr('call_restaurant'), icon: Icons.call_rounded, outlined: true, onPressed: () => callPhone(config!.phone)),
      const SizedBox(height: 16),
    ]);
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _Steps extends StatelessWidget {
  const _Steps(this.o);
  final Order o;
  @override
  Widget build(BuildContext context) {
    final steps = o.isPickup
        ? [('step_accepted', Icons.check_rounded), ('step_cooking', Icons.soup_kitchen_rounded), ('step_pickup', Icons.storefront_rounded)]
        : [('step_accepted', Icons.check_rounded), ('step_cooking', Icons.soup_kitchen_rounded), ('step_on_way', Icons.delivery_dining_rounded), ('step_here', Icons.home_rounded)];
    final now = switch (o.status) { 'new' => 0, 'preparing' => 1, 'ready' => o.isPickup ? 2 : 1, 'on_way' => 2, 'arrived' => 3, _ => steps.length };
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (i, s) in steps.indexed)
        Expanded(
          child: Column(children: [
            Row(children: [
              Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : i <= now ? Brand.red : Brand.sand)),
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(color: i < now ? Brand.red : i == now ? Brand.cream : Brand.sand, shape: BoxShape.circle, border: i == now ? Border.all(color: Brand.red, width: 3) : null),
                child: Icon(s.$2, size: 20, color: i < now ? Colors.white : i == now ? Brand.red : Brand.muted),
              ),
              Expanded(child: Container(height: 3, color: i == steps.length - 1 ? Colors.transparent : i < now ? Brand.red : Brand.sand)),
            ]),
            const SizedBox(height: 6),
            Text(tr(s.$1), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, height: 1.2, fontWeight: i == now ? FontWeight.w800 : FontWeight.w500, color: i <= now ? Brand.ink : Brand.muted)),
          ]),
        ),
    ]);
  }
}
