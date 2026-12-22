import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('nav_earnings'))),
        body: Loader<Json>(
          live: session.live,
          reloadOn: const {'order'},
          load: () async => await api.get('/courier/history') as Json,
          builder: (context, data, reload) {
            final s = data['sums'] as Json;
            final orders = (data['orders'] as List).cast<Json>().map(Order.new).toList();
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [
                  for (final p in ['today', 'week', 'month'])
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: p == 'month' ? 0 : 10),
                        child: Panel(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr('period_$p'), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                            const SizedBox(height: 4),
                            FittedBox(child: Text(digits(s[p] as int), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Brand.green))),
                            Text(tr('n_orders', {'n': s['${p}_count']}), style: const TextStyle(fontSize: 12, color: Brand.muted)),
                          ]),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 16),
                if (orders.isEmpty) Padding(padding: const EdgeInsets.only(top: 40), child: Empty(icon: Icons.receipt_long_rounded, title: tr('history_empty'))),
                for (final o in orders)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(
                      child: Column(children: [
                        Row(children: [
                          Expanded(child: Text(tr('order_n', {'n': o.number}), style: const TextStyle(fontWeight: FontWeight.w800))),
                          StatusChip(o.status),
                        ]),
                        Pair(dateTimeText(o.finishedAt ?? o.createdAt), o.meter == null ? '' : '${km(o.meter!.distanceM)} km'),
                        Pair(tr('delivery_fee_sum'), sum(o.fee), bold: true),
                        if (o.dispute != null)
                          Notice(
                            o.dispute!['status'] == 'open' ? tr('dispute_waiting') : '${tr('decision_${o.dispute!['decision']}')} · ${sum(o.dispute!['refund_amount'] as int)}${(o.dispute!['owner_note'] as String).isEmpty ? '' : '\n${o.dispute!['owner_note']}'}',
                            color: o.dispute!['status'] == 'open' ? Brand.amber : Brand.blue,
                          ),
                      ]),
                    ),
                  ),
              ]),
            );
          },
        ),
      );
}
