import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Loader<Json>(
          live: session.live,
          reloadOn: const {'order', 'balance'},
          load: () async => await api.get('/courier/history') as Json,
          builder: (context, data, reload) {
            final balance = data['balance'] as int? ?? 0, ledger = (data['ledger'] as List? ?? const []).cast<Json>();
            final s = data['sums'] as Json, all = data['all'] as Json;
            final days = (data['days'] as List).cast<Json>();
            final orders = (data['orders'] as List).cast<Json>().map(Order.new).toList();
            final week = days.skip(7).fold<num>(0, (a, d) => a + (d['fees'] as num)), before = days.take(7).fold<num>(0, (a, d) => a + (d['fees'] as num));
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: EdgeInsets.zero, children: [
                SuzaniBackground(
                  radius: const BorderRadius.vertical(bottom: Radius.circular(32)),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 22, 20, 24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('earned_today'), style: TextStyle(color: Brand.cream.withValues(alpha: .75))),
                      const SizedBox(height: 4),
                      FittedBox(child: CountUp(s['today'] as int, format: sum, duration: const Duration(milliseconds: 900), style: display(42, color: Brand.cream))),
                      Text(tr('n_orders', {'n': s['today_count']}), style: const TextStyle(color: Brand.cream)),
                      const SizedBox(height: 18),
                      Row(children: [
                        for (final p in ['week', 'month'])
                          Expanded(
                            child: Container(
                              margin: EdgeInsets.only(right: p == 'week' ? 10 : 0), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(18)),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('period_$p'), style: TextStyle(color: Brand.cream.withValues(alpha: .7), fontSize: 12.5)), FittedBox(child: Text(digits(s[p] as int), style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800))), Text(tr('n_orders', {'n': s['${p}_count']}), style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontSize: 12.5))]),
                            ),
                          ),
                      ]),
                    ]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Panel(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _LedgerPage(balance, ledger))),
                      child: Row(children: [
                        Container(width: 48, height: 48, decoration: BoxDecoration(color: (balance < 0 ? Brand.red : Brand.green).withValues(alpha: .12), borderRadius: BorderRadius.circular(16)), child: Center(child: SvgIcon('wallet', color: balance < 0 ? Brand.red : Brand.green, size: 26))),
                        const SizedBox(width: 14),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr(balance == 0 ? 'settled' : balance > 0 ? 'restaurant_owes_you' : 'you_owe_restaurant'), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                          Text(sum(balance.abs()), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: balance == 0 ? Brand.ink : balance > 0 ? Brand.green : Brand.red)),
                        ])),
                        const Icon(Icons.chevron_right_rounded, color: Brand.muted),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Panel(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [Expanded(child: Text(tr('last_14_days'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5))), DeltaText(now: week, before: before)]),
                        const SizedBox(height: 12),
                        ColumnChart(format: sum, height: 190, data: [for (final d in days) ColumnDatum((d['day'] as String).substring(8), [d['fees'] as num], title: '${(d['day'] as String).substring(5).split('-').reversed.join('.')} · ${tr('n_orders', {'n': d['orders']})} · ${d['km']} km')]),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 1.02, padding: EdgeInsets.zero,
                      children: [
                        StatTile(icon: Icons.star_rounded, label: tr('my_rating'), value: all['rating'] == null ? '–' : '${all['rating']}'),
                        StatTile(icon: Icons.check_circle_rounded, label: tr('delivered_total'), value: '${all['orders']}'),
                        StatTile(icon: Icons.route_rounded, label: tr('driven'), value: '${all['km']} km'),
                        StatTile(icon: Icons.timer_rounded, label: tr('avg_trip'), value: all['trip_min'] == null ? '–' : tr('min_n', {'n': all['trip_min']})),
                        StatTile(icon: Icons.speed_rounded, label: tr('max_speed'), value: '${all['max_speed']} km/h'),
                        StatTile(icon: Icons.payments_rounded, label: tr('per_order'), value: (all['orders'] as int) == 0 ? '–' : digits((all['fees'] as num) / (all['orders'] as int))),
                      ],
                    ),
                    SectionTitle(tr('order_history')),
                    if (orders.isEmpty) Padding(padding: const EdgeInsets.only(top: 20), child: Empty(icon: Icons.receipt_long_rounded, title: tr('history_empty'))),
                    for (final o in orders)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Panel(
                          child: Column(children: [
                            Row(children: [
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('order_n', {'n': o.number}), style: const TextStyle(fontWeight: FontWeight.w800)), Text([dateTimeText(o.finishedAt ?? o.createdAt), if (o.meter != null) '${km(o.meter!.distanceM)} km'].join(' · '), style: const TextStyle(color: Brand.muted, fontSize: 13))])),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('+${sum(o.fee)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Brand.green)), StatusChip(o.status)]),
                            ]),
                            if (o.dispute != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Notice(
                                  o.dispute!['status'] == 'open' ? tr('dispute_waiting') : '${tr('decision_${o.dispute!['decision']}')} · ${sum(o.dispute!['refund_amount'] as int)}${(o.dispute!['owner_note'] as String).isEmpty ? '' : '\n${o.dispute!['owner_note']}'}',
                                  color: o.dispute!['status'] == 'open' ? Brand.amber : Brand.blue,
                                ),
                              ),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ]),
            );
          },
        ),
      );
}

/// Kuryerning hisob daftari: har bir so'm qayerdan kelgani ko'rinadi.
class _LedgerPage extends StatelessWidget {
  const _LedgerPage(this.balance, this.list);
  final int balance;
  final List<Json> list;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('ledger'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Notice(tr('balance_how'), icon: Icons.info_outline_rounded, color: Brand.blue),
          const SizedBox(height: 14),
          if (list.isEmpty) Empty(icon: Icons.receipt_long_rounded, title: tr('ledger_empty')) else Panel(child: Column(children: [for (final (i, l) in list.indexed) ...[if (i > 0) const Divider(height: 20), LedgerRow(l)]])),
        ]),
      );
}
