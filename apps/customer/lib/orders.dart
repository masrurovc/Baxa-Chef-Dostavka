import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'state.dart';

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('nav_orders'))),
        body: Loader<List<Order>>(
          live: session.live,
          reloadOn: const {'order'},
          load: () async => (await api.get('/orders') as List).cast<Json>().map(Order.new).toList(),
          builder: (context, orders, reload) => orders.isEmpty
              ? Empty(icon: Icons.receipt_long_rounded, title: tr('orders_empty'), text: tr('orders_empty_text'))
              : RefreshIndicator(
                  onRefresh: reload,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: orders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final o = orders[i];
                      return Panel(
                        onTap: () => push(context, OrderPage(id: o.id)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text(tr('order_n', {'n': o.number}), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                            StatusChip(o.status),
                          ]),
                          const SizedBox(height: 6),
                          Text(o.items.map((x) => '${x.qty}× ${x.name}').join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.muted, height: 1.35)),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(child: Text(dateTimeText(o.createdAt), style: const TextStyle(color: Brand.muted))),
                            Text(sum(o.total), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ]),
                        ]),
                      );
                    },
                  ),
                ),
        ),
      );
}
