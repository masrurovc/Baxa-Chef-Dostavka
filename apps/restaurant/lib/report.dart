import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  int _days = 1;

  @override
  Widget build(BuildContext context) {
    final now = tashkentNow();
    final from = dayKey(now.subtract(Duration(days: _days - 1)));
    return Scaffold(
      appBar: AppBar(title: Text(tr('report'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [for (final (d, k) in [(1, 'today'), (7, 'days7'), (30, 'days30')]) ButtonSegment(value: d, label: Text(tr('period_$k')))],
            selected: {_days},
            onSelectionChanged: (s) => setState(() => _days = s.first),
          ),
        ),
        Expanded(
          child: Loader<Json>(
            key: ValueKey(_days),
            load: () async => await api.get('/desk/report', {'from': from, 'to': dayKey(now)}) as Json,
            builder: (context, r, reload) {
              final t = r['totals'] as Json;
              final days = (r['days'] as List).cast<Json>();
              final items = (r['items'] as List).cast<Json>();
              final couriers = (r['couriers'] as List).cast<Json>();
              return RefreshIndicator(
                onRefresh: reload,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(color: Brand.maroon, borderRadius: BorderRadius.circular(18)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('revenue'), style: TextStyle(color: Brand.cream.withValues(alpha: .75))),
                          FittedBox(child: Text(sum(t['revenue'] as num), style: const TextStyle(color: Brand.cream, fontSize: 34, fontWeight: FontWeight.w800))),
                          Text(tr('n_orders', {'n': t['completed']}), style: const TextStyle(color: Brand.cream)),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      Panel(
                        child: Column(children: [
                          Pair(tr('average_check'), sum(t['average'] as num)),
                          Pair(tr('pickups'), '${t['pickups']}'),
                          Pair(tr('courier_income'), sum(t['delivery_fees'] as num)),
                          Pair(tr('cancelled_count'), '${t['cancelled']}'),
                          Pair(tr('failed_count'), '${t['failed']}'),
                          Pair(tr('refunds'), sum(t['refunds'] as num), color: (t['refunds'] as num) > 0 ? Brand.red : null),
                        ]),
                      ),
                      if (days.length > 1) ...[SectionTitle(tr('by_day')), Panel(child: _Bars(days))],
                      if (items.isNotEmpty) ...[
                        SectionTitle(tr('top_items')),
                        Panel(child: Column(children: [for (final i in items) Pair('${localized(i['name'])} × ${i['qty']}', sum(i['revenue'] as num))])),
                      ],
                      if (couriers.isNotEmpty) ...[
                        SectionTitle(tr('couriers')),
                        Panel(child: Column(children: [for (final c in couriers) Pair('${c['name']} · ${tr('n_orders', {'n': c['orders']})} · ${c['km'] ?? 0} km', sum(c['fees'] as num? ?? 0))])),
                      ],
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Kunlik tushum: bitta qator, bitta rang, qiymati yonida yozilgan gorizontal ustunlar.
class _Bars extends StatelessWidget {
  const _Bars(this.days);
  final List<Json> days;
  @override
  Widget build(BuildContext context) {
    final top = days.map((d) => (d['revenue'] as num).toDouble()).reduce((a, b) => a > b ? a : b);
    return Column(children: [
      for (final d in days)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 48, child: Text((d['day'] as String).substring(5).split('-').reversed.join('.'), style: const TextStyle(color: Brand.muted, fontSize: 13))),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: top == 0 ? 0.01 : ((d['revenue'] as num) / top).clamp(.01, 1).toDouble(),
                  child: Container(height: 16, decoration: const BoxDecoration(color: Brand.red, borderRadius: BorderRadius.horizontal(right: Radius.circular(4)))),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(width: 104, child: Text(digits(d['revenue'] as num), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]))),
          ]),
        ),
    ]);
  }
}
