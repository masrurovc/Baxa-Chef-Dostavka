import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

/// Egasi uchun hisobot: davrni tanlang, hammasi oldingi xuddi shunday davr bilan solishtiriladi.
class ReportPage extends StatefulWidget {
  const ReportPage({super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  String _period = 'today';
  late DateTimeRange _range = _of('today');
  bool _table = false;

  static DateTimeRange _of(String p) {
    final n = tashkentNow(), today = DateTime(n.year, n.month, n.day);
    return switch (p) {
      'yesterday' => DateTimeRange(start: today.subtract(const Duration(days: 1)), end: today.subtract(const Duration(days: 1))),
      'days7' => DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today),
      'days30' => DateTimeRange(start: today.subtract(const Duration(days: 29)), end: today),
      'month' => DateTimeRange(start: DateTime(n.year, n.month), end: today),
      _ => DateTimeRange(start: today, end: today),
    };
  }

  Future<void> _custom() async {
    final n = tashkentNow();
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime(n.year, n.month, n.day), initialDateRange: _range);
    if (r != null) setState(() { _period = 'custom'; _range = r; });
  }

  String _short(String day) => day.substring(5).split('-').reversed.join('.');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr('report')),
          actions: [IconButton(tooltip: tr(_table ? 'show_charts' : 'show_table'), onPressed: () => setState(() => _table = !_table), icon: Icon(_table ? Icons.bar_chart_rounded : Icons.table_rows_rounded))],
        ),
        body: Column(children: [
          SizedBox(
            height: 60,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), children: [
              for (final p in ['today', 'yesterday', 'days7', 'days30', 'month', 'custom'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Pressable(
                    onTap: p == 'custom' ? _custom : () => setState(() { _period = p; _range = _of(p); }),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200), alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(color: p == _period ? Brand.maroon : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: p == _period ? Brand.maroon : Brand.line)),
                      child: Text(p == 'custom' && _period == 'custom' ? '${_short(dayKey(_range.start))} – ${_short(dayKey(_range.end))}' : tr('period_$p'), style: TextStyle(fontWeight: FontWeight.w700, color: p == _period ? Brand.cream : Brand.ink)),
                    ),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: Loader<Json>(
              key: ValueKey('${dayKey(_range.start)}${dayKey(_range.end)}'),
              live: session.live, reloadOn: const {'order'},
              loading: ListView(padding: const EdgeInsets.all(16), children: const [Shimmer(height: 170, radius: 28), SizedBox(height: 14), Shimmer(height: 260, radius: 24)]),
              load: () async => await api.get('/desk/report', {'from': dayKey(_range.start), 'to': dayKey(_range.end)}) as Json,
              builder: (context, r, reload) => RefreshIndicator(onRefresh: reload, child: _body(r)),
            ),
          ),
        ]),
      );

  Widget _body(Json r) {
    final t = r['totals'] as Json, b = r['previous'] as Json;
    List<Json> list(String k) => (r[k] as List).cast<Json>();
    final days = list('days'), items = list('items'), couriers = list('couriers'), hours = list('hours'), promos = list('promos'), categories = list('categories'), statuses = list('statuses');
    num n(String k) => t[k] as num? ?? 0;
    num p(String k) => b[k] as num? ?? 0;
    String min(String k) => t[k] == null ? '–' : tr('min_n', {'n': '${t[k]}'.replaceAll('.', ',')});
    final firstHour = hours.indexWhere((h) => (h['orders'] as int) > 0), lastHour = hours.lastIndexWhere((h) => (h['orders'] as int) > 0);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final revenue = _Section(
      title: tr('by_day'),
      child: _table
          ? _Table(head: [tr('day'), tr('orders_short'), tr('delivery'), tr('pickup'), tr('total')], rows: [for (final d in days.reversed) [_short(d['day'] as String), '${d['orders']}', digits(d['delivery'] as num), digits(d['pickup'] as num), digits(d['revenue'] as num)]])
          : ColumnChart(height: 220, format: sum, series: [tr('delivery'), tr('pickup')], data: [for (final d in days) ColumnDatum(_short(d['day'] as String), [d['delivery'] as num, d['pickup'] as num])]),
    );
    final byHour = _Section(
      title: tr('by_hour'),
      child: firstHour < 0
          ? Text(tr('chart_empty'), style: const TextStyle(color: Brand.muted))
          : _table
              ? _Table(head: [tr('hour'), tr('orders_short'), tr('total')], rows: [for (final h in hours.where((h) => (h['orders'] as int) > 0)) ['${pad2(h['hour'] as int)}:00', '${h['orders']}', digits(h['revenue'] as num)]])
              : ColumnChart(height: 200, format: (v) => tr('n_orders', {'n': digits(v)}), data: [for (final h in hours.sublist(firstHour, lastHour + 1)) ColumnDatum('${h['hour']}', [h['orders'] as num], title: '${pad2(h['hour'] as int)}:00 – ${pad2((h['hour'] as int) + 1)}:00')]),
    );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 30), children: [
      SuzaniBackground(
        radius: BorderRadius.circular(30),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('revenue_net'), style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            FittedBox(child: CountUp(n('revenue'), format: sum, duration: const Duration(milliseconds: 900), style: display(44, color: Brand.cream))),
            const SizedBox(height: 8),
            Row(children: [
              DeltaText(now: n('revenue'), before: p('revenue'), light: true),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('vs_before', {'sum': sum(p('revenue'))}), style: TextStyle(color: Brand.cream.withValues(alpha: .75), fontSize: 13))),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, box) => GridView.count(
          crossAxisCount: wide ? 5 : 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: wide ? 1.55 : 1.62, padding: EdgeInsets.zero,
          children: [
            StatTile(icon: Icons.receipt_long_rounded, label: tr('completed_orders'), value: digits(n('completed')), now: n('completed'), before: p('completed')),
            StatTile(icon: Icons.shopping_basket_rounded, label: tr('average_check'), value: sum(n('average')), now: n('average'), before: p('average')),
            StatTile(icon: Icons.people_alt_rounded, label: tr('customers'), value: '${n('customers')}', now: n('customers'), before: p('customers')),
            StatTile(icon: Icons.person_add_alt_rounded, label: tr('new_customers'), value: '${n('new_customers')}', now: n('new_customers'), before: p('new_customers')),
            StatTile(icon: Icons.star_rounded, label: tr('avg_rating', {'n': n('reviews')}), value: t['rating'] == null ? '–' : '${t['rating']}'.replaceAll('.', ',')),
            StatTile(icon: Icons.notifications_active_rounded, label: tr('accept_time'), value: min('accept_min'), now: n('accept_min'), before: p('accept_min'), upIsGood: false),
            StatTile(icon: Icons.soup_kitchen_rounded, label: tr('cook_time'), value: min('cook_min'), now: n('cook_min'), before: p('cook_min'), upIsGood: false),
            StatTile(icon: Icons.delivery_dining_rounded, label: tr('delivery_time'), value: min('delivery_min'), now: n('delivery_min'), before: p('delivery_min'), upIsGood: false),
            StatTile(icon: Icons.cancel_rounded, label: tr('cancelled_count'), value: '${n('cancelled')}', now: n('cancelled'), before: p('cancelled'), upIsGood: false),
            StatTile(icon: Icons.report_rounded, label: tr('failed_count'), value: '${n('failed')}', now: n('failed'), before: p('failed'), upIsGood: false),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (wide && days.length > 1) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: revenue), const SizedBox(width: 14), Expanded(child: byHour)]) else ...[if (days.length > 1) ...[revenue, const SizedBox(height: 14)], byHour],
      const SizedBox(height: 14),
      if (days.length > 6) ...[_Section(title: tr('busy_hours'), child: HeatGrid(cells: {for (final w in list('weekdays')) (w['weekday'] as int, w['hour'] as int): w['orders'] as int})), const SizedBox(height: 14)],
      _Section(
        title: tr('money_flow'),
        child: Column(children: [
          Pair(tr('gross'), sum(n('gross'))),
          if (n('discounts') > 0) Pair(tr('discount'), '−${sum(n('discounts'))}'),
          if (n('bonus_used') > 0) Pair(tr('bonus_spent_total'), '−${sum(n('bonus_used'))}'),
          const Divider(height: 18),
          Pair(tr('revenue_net'), sum(n('revenue')), bold: true),
          const SizedBox(height: 8),
          Pair(tr('bonus_given_total'), sum(n('bonus_earned'))),
          const Divider(height: 18),
          Pair(tr('customers_paid_delivery'), sum(n('customer_fees'))),
          Pair(tr('couriers_earned'), sum(n('delivery_fees'))),
          Pair(tr('delivery_income'), '+${sum(n('delivery_income'))}', color: Brand.green),
          Pair(tr('subsidy'), '−${sum(n('subsidy'))}', color: n('subsidy') > 0 ? Brand.red : null),
          if (n('card_orders') > 0) Pair(tr('card_orders_n', {'n': n('card_orders')}), sum(n('card_sum'))),
          Pair(tr('refunds'), sum(n('refunds')), color: n('refunds') > 0 ? Brand.red : null),
        ]),
      ),
      if (items.isNotEmpty) ...[
        const SizedBox(height: 14),
        _Section(
          title: tr('top_items'),
          child: _table
              ? _Table(head: [tr('dish'), tr('qty'), tr('rating'), tr('total')], rows: [for (final i in items) [localized(i['name']), '${i['qty']}', '${i['rating'] ?? '–'}', digits(i['revenue'] as num)]])
              : RankBars(format: sum, rows: [for (final i in items.take(8)) (name: localized(i['name']), note: '${i['qty']}×', value: i['revenue'] as num)]),
        ),
      ],
      if (categories.length > 1) ...[const SizedBox(height: 14), _Section(title: tr('by_category'), child: RankBars(format: sum, color: chartColors[2], rows: [for (final c in categories) (name: localized(c['name']), note: '${c['qty']}×', value: c['revenue'] as num)]))],
      if (couriers.isNotEmpty) ...[
        const SizedBox(height: 14),
        _Section(
          title: tr('couriers'),
          child: Column(children: [
            RankBars(format: (v) => tr('n_orders', {'n': digits(v)}), color: chartColors[1], rows: [for (final c in couriers) (name: c['name'] as String, note: sum(c['fees'] as num), value: c['orders'] as num)]),
            const SizedBox(height: 10),
            _Table(head: [tr('courier'), 'km', tr('avg_trip'), tr('rating'), tr('max_speed')], rows: [for (final c in couriers) [c['name'] as String, '${c['km']}', '${c['trip_min'] ?? '–'}', '${c['rating'] ?? '–'}', (c['overspeed_trips'] as int) > 0 ? Row(mainAxisAlignment: MainAxisAlignment.end, children: [const SvgIcon('warning', size: 15, color: Brand.red), Text(' ${c['max_speed']}', style: const TextStyle(color: Brand.red, fontWeight: FontWeight.w700))]) : '${c['max_speed']}']]),
          ]),
        ),
      ],
      if (promos.isNotEmpty) ...[const SizedBox(height: 14), _Section(title: tr('promos'), child: _Table(head: [tr('promo_code'), tr('orders_short'), tr('discount')], rows: [for (final x in promos) [x['code'] as String, '${x['orders']}', digits(x['discount'] as num)]]))],
      if (statuses.isNotEmpty) ...[
        const SizedBox(height: 14),
        _Section(title: tr('all_orders'), child: Wrap(spacing: 10, runSpacing: 10, children: [for (final s in statuses) Row(mainAxisSize: MainAxisSize.min, children: [StatusChip(s['status'] as String), const SizedBox(width: 6), Text('${s['orders']}', style: const TextStyle(fontWeight: FontWeight.w800))])])),
      ],
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity, padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26), boxShadow: softShadow),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)), const SizedBox(height: 14), child]),
      );
}

class _Table extends StatelessWidget {
  const _Table({required this.head, required this.rows});
  final List<String> head;

  /// Katak: matn yoki tayyor vidjet.
  final List<List<Object>> rows;
  @override
  Widget build(BuildContext context) => Table(
        columnWidths: const {0: FlexColumnWidth(1.7)}, defaultVerticalAlignment: TableCellVerticalAlignment.middle, border: const TableBorder(horizontalInside: BorderSide(color: Brand.line)),
        children: [
          for (final (i, r) in [head, ...rows].indexed)
            TableRow(children: [
              for (final (k, c) in r.indexed)
                Padding(padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3), child: c is Widget ? c : Text('$c', textAlign: k == 0 ? TextAlign.start : TextAlign.end, style: TextStyle(fontSize: i == 0 ? 12 : 14, color: i == 0 ? Brand.muted : Brand.ink, fontWeight: i == 0 || k > 0 ? FontWeight.w600 : FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]))),
            ]),
        ],
      );
}
