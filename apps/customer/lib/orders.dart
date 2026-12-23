import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'state.dart';

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});

  Future<void> _again(Order o) async {
    final missing = await reorder(o);
    tab.value = 2;
    if (missing > 0) showMessage(tr('reorder_missing', {'n': missing}));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          PageHeader(tr('nav_orders')),
          Expanded(
            child: Loader<List<Order>>(
              live: session.live,
              reloadOn: const {'order'},
              loading: ListView(padding: const EdgeInsets.all(16), children: const [Shimmer(height: 150, radius: 24), SizedBox(height: 12), Shimmer(height: 150, radius: 24)]),
              load: () async => (await api.get('/orders') as List).cast<Json>().map(Order.new).toList(),
              builder: (context, orders, reload) => orders.isEmpty
                  ? Empty(icon: Icons.receipt_long_rounded, title: tr('orders_empty'), text: tr('orders_empty_text'), action: FilledButton(onPressed: () => tab.value = 0, child: Text(tr('to_menu'))))
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), itemCount: orders.length, separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, i) => Appear(index: i, child: _Tile(orders[i], again: _again)),
                      ),
                    ),
            ),
          ),
        ]),
      );
}

class _Tile extends StatelessWidget {
  const _Tile(this.o, {required this.again});
  final Order o;
  final Future<void> Function(Order) again;
  @override
  Widget build(BuildContext context) {
    final items = [for (final l in o.items) (l, menu.value?.item(l.itemId))];
    return Pressable(
      onTap: () => push(context, OrderPage(id: o.id)),
      child: Container(
        padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26), boxShadow: softShadow),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('order_n', {'n': o.number}), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)), Text(dateTimeText(o.createdAt), style: const TextStyle(color: Brand.muted, fontSize: 13))])),
            StatusChip(o.status),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            height: 58,
            child: Row(children: [
              for (final (l, item) in items.take(4)) Padding(padding: const EdgeInsets.only(right: 8), child: FoodImage(item?.image, width: 58, height: 58, radius: 16, seed: l.itemId ?? 0)),
              if (items.length > 4) Text('+${items.length - 4}', style: const TextStyle(fontWeight: FontWeight.w800, color: Brand.muted)),
              const Spacer(),
              Text(sum(o.total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
            ]),
          ),
          const SizedBox(height: 10),
          Text(o.items.map((x) => '${x.qty}× ${x.name}').join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.muted, height: 1.35)),
          const SizedBox(height: 14),
          if (o.active)
            ProgressLine(o)
          else
            Row(children: [
              if (o.review != null) Stars(o.review!['rating'] as int) else if (o.status == 'completed') Text(tr('rate_short'), style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w700)),
              const Spacer(),
              Pressable(
                label: tr('order_again'), onTap: () => guard(() => again(o)),
                child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), decoration: BoxDecoration(color: const Color(0xFFFBE3DD), borderRadius: BorderRadius.circular(16)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.replay_rounded, size: 18, color: Brand.red), const SizedBox(width: 6), Text(tr('order_again'), style: const TextStyle(color: Brand.red, fontWeight: FontWeight.w700))])),
              ),
            ]),
        ]),
      ),
    );
  }
}
