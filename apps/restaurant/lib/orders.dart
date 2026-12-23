import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'store.dart';

class OrdersPage extends StatelessWidget {
  const OrdersPage(this.store, {super.key});
  final DeskStore store;

  @override
  Widget build(BuildContext context) {
    final columns = [
      ('col_new', {'new'}, Brand.flame),
      ('col_cooking', {'preparing'}, Brand.amber),
      ('col_ready', {'ready'}, Brand.green),
      ('col_way', {'on_way', 'arrived'}, Brand.blue),
      ('col_dispute', {'disputed'}, Brand.red),
    ].where((c) => c.$1 != 'col_dispute' || store.byStatus(c.$2).isNotEmpty).toList();
    final paused = session.config?.paused ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('nav_orders')),
        actions: [
          Text(tr(paused ? 'paused' : 'accepting'), style: TextStyle(color: paused ? const Color(0xFFFFC470) : Brand.cream, fontWeight: FontWeight.w600)),
          Switch(
            value: !paused,
            activeTrackColor: Brand.green, activeThumbColor: Colors.white,
            onChanged: (v) async {
              if (!v && !await confirm(context, tr('pause_q'), text: tr('pause_text'), yes: tr('pause'))) return;
              await guard(() => api.put('/desk/paused', {'paused': !v}));
              await session.refreshConfig();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          if (!store.loaded) return store.error == null ? const Center(child: CircularProgressIndicator()) : Empty(icon: Icons.cloud_off_rounded, title: store.error!.text, action: OutlinedButton(onPressed: store.reload, child: Text(tr('retry'))));
          if (MediaQuery.sizeOf(context).width >= 1000) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final c in columns)
                Expanded(
                  child: ListView(padding: const EdgeInsets.all(10), children: [
                    _ColumnTitle(tr(c.$1), store.byStatus(c.$2).length, c.$3),
                    for (final o in store.byStatus(c.$2)) Padding(padding: const EdgeInsets.only(bottom: 10), child: OrderCard(store, o)),
                  ]),
                ),
            ]);
          }
          final filled = columns.where((c) => store.byStatus(c.$2).isNotEmpty);
          return RefreshIndicator(
            onRefresh: store.reload,
            child: filled.isEmpty
                ? ListView(children: [Padding(padding: const EdgeInsets.only(top: 120), child: Empty(icon: Icons.receipt_long_rounded, title: tr('no_orders'), text: tr('no_orders_text')))])
                : ListView(padding: const EdgeInsets.all(14), children: [
                    for (final c in filled) ...[
                      _ColumnTitle(tr(c.$1), store.byStatus(c.$2).length, c.$3),
                      for (final o in store.byStatus(c.$2)) Padding(padding: const EdgeInsets.only(bottom: 10), child: OrderCard(store, o)),
                    ],
                  ]),
          );
        },
      ),
    );
  }
}

class _ColumnTitle extends StatelessWidget {
  const _ColumnTitle(this.text, this.count, this.color);
  final String text;
  final int count;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
        child: Row(children: [
          Icon(Icons.circle, size: 11, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          Text('$count', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
      );
}

/// Kuryer tomoni qisqa matnda: "qidirilmoqda", "yo'lda", "pul to'ladi".
String courierText(Order o) {
  if (o.isPickup) return tr('pickup');
  final name = o.courier?['name'] as String? ?? '';
  return switch (o.courierState) {
    'searching' => tr('ct_searching'),
    'assigned' => tr('ct_assigned', {'name': name}),
    'at_restaurant' => tr('ct_here', {'name': name}),
    'paid' when o.status == 'ready' => tr('ct_paid', {'name': name}),
    _ => name.isEmpty ? tr('delivery') : name,
  };
}

class OrderCard extends StatelessWidget {
  const OrderCard(this.store, this.o, {super.key});
  final DeskStore store;
  final Order o;
  @override
  Widget build(BuildContext context) {
    final here = o.courierState == 'at_restaurant';
    return Panel(
      onTap: () => push(context, OrderPage(store, id: o.id)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('№${o.number}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          Text(hhmm(o.createdAt), style: const TextStyle(color: Brand.muted, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 4),
        Text(o.items.map((i) => '${i.qty}× ${i.name}').join(', '), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.35)),
        const SizedBox(height: 8),
        Row(children: [
          Text(sum(o.foodTotal), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(width: 8),
          Expanded(child: Align(alignment: Alignment.centerLeft, child: SvgIcon(o.byCard ? 'card' : 'cash', size: 19, color: o.byCard ? Brand.blue : Brand.muted))),
          if (o.status == 'on_way' && o.meter?.etaS != null) Text(etaText(o.meter!.etaS!), style: const TextStyle(color: Brand.blue, fontWeight: FontWeight.w800)),
          if (o.status == 'preparing' && o.prepMinutes != null) Text(hhmm(o.acceptedAt!.add(Duration(minutes: o.prepMinutes!))), style: const TextStyle(color: Brand.amber, fontWeight: FontWeight.w800)),
        ]),
        if (o.status == 'on_way' && o.meter != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${km(o.meter!.distanceM)} km · ${o.meter!.speed} km/h · ${sum(o.meter!.fee)}', style: const TextStyle(color: Brand.muted, fontSize: 13))),
        const SizedBox(height: 4),
        Row(children: [
          Icon(o.isPickup ? Icons.storefront_rounded : Icons.delivery_dining_rounded, size: 18, color: here ? Brand.green : Brand.muted),
          const SizedBox(width: 6),
          Expanded(child: Text(courierText(o), style: TextStyle(color: here ? Brand.green : Brand.muted, fontWeight: here ? FontWeight.w800 : FontWeight.w500))),
        ]),
        if (o.callHints.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final h in o.callHints)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Brand.amber.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
                  child: Text(tr('hint_$h'), style: const TextStyle(color: Brand.amber, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
            ]),
          ),
      ]),
    );
  }
}
