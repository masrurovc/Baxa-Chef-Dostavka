import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'store.dart';

/// Moliya: yetkazishdan daromad, subsidiya, kuryerlar balansi, karta to'lovlari.
class FinancePage extends StatefulWidget {
  const FinancePage({super.key});
  @override
  State<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends State<FinancePage> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final n = tashkentNow(), today = DateTime(n.year, n.month, n.day);
    return Scaffold(
      appBar: AppBar(title: Text(tr('finance'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(children: [
                for (final d in [1, 7, 30, 90])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Pressable(
                        onTap: () => setState(() => _days = d),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200), height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: d == _days ? Brand.maroon : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: d == _days ? Brand.maroon : Brand.line)),
                          child: Text(d == 1 ? tr('period_today') : tr('days_n', {'n': d}), style: TextStyle(fontWeight: FontWeight.w700, color: d == _days ? Brand.cream : Brand.ink)),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: Loader<Json>(
                key: ValueKey(_days), live: session.live, reloadOn: const {'order', 'payment_problem'},
                load: () async => await api.get('/desk/finance', {'from': dayKey(today.subtract(Duration(days: _days - 1))), 'to': dayKey(today)}) as Json,
                builder: (context, f, reload) => RefreshIndicator(onRefresh: reload, child: _body(f, reload)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _body(Json f, Future<void> Function() reload) {
    final t = f['totals'] as Json, p = f['payments'] as Json;
    final days = (f['days'] as List).cast<Json>(), couriers = (f['couriers'] as List).cast<Json>(), attention = (f['attention'] as List).cast<Json>();
    num n(String k) => t[k] as num;
    final net = n('net');
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 30), children: [
      for (final a in attention) Padding(padding: const EdgeInsets.only(bottom: 12), child: _Attention(a, reload)),
      SuzaniBackground(
        radius: BorderRadius.circular(30),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('delivery_result'), style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            FittedBox(child: Text('${net < 0 ? '−' : ''}${sum(net.abs())}', style: display(40, color: Brand.cream))),
            const SizedBox(height: 4),
            Text(tr(net < 0 ? 'delivery_loss_text' : 'delivery_gain_text'), style: TextStyle(color: Brand.cream.withValues(alpha: .75), fontSize: 13)),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      Panel(
        child: Column(children: [
          Pair(tr('customers_paid_delivery'), sum(n('customer_fees'))),
          Pair(tr('couriers_earned'), sum(n('courier_fees'))),
          if (n('bonuses') > 0) Pair(tr('of_that_bonuses'), sum(n('bonuses'))),
          const Divider(height: 20),
          Pair(tr('delivery_income'), '+${sum(n('income'))}', color: Brand.green),
          Pair(tr('subsidy'), '−${sum(n('subsidy'))}', color: Brand.red),
        ]),
      ),
      if (days.length > 1) ...[
        const SizedBox(height: 14),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('subsidy_income_days'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
            const SizedBox(height: 12),
            ColumnChart(format: sum, height: 200, series: [tr('subsidy'), tr('delivery_income')], data: [for (final d in days) ColumnDatum((d['day'] as String).substring(5).split('-').reversed.join('.'), [d['subsidy'] as num, d['income'] as num])]),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('payments'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
          const SizedBox(height: 8),
          Pair(tr('cash_food'), sum(p['cash_in'] as num)),
          Pair(tr('card_in'), sum(p['card_in'] as num)),
          if ((p['card_refunded'] as num) > 0) Pair(tr('card_refunded'), '−${sum(p['card_refunded'] as num)}'),
        ]),
      ),
      SectionTitle(tr('courier_balances')),
      Row(children: [
        Expanded(child: _Debt(tr('owed_to_couriers'), n('owed_to_couriers'), Brand.red)),
        const SizedBox(width: 10),
        Expanded(child: _Debt(tr('owed_by_couriers'), n('owed_by_couriers'), Brand.green)),
      ]),
      const SizedBox(height: 10),
      for (final c in couriers)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            onTap: () async { await push(context, LedgerPage(id: c['id'] as String, name: c['name'] as String)); await reload(); },
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text(tr('courier_money_line', {'earned': digits(c['earned'] as num), 'cash': digits(c['cash_kept'] as num)}), style: const TextStyle(color: Brand.muted, fontSize: 13)),
              ])),
              Balance(c['balance'] as int),
              const Icon(Icons.chevron_right_rounded, color: Brand.muted),
            ]),
          ),
        ),
    ]);
  }
}

class _Debt extends StatelessWidget {
  const _Debt(this.label, this.value, this.color);
  final String label;
  final num value;
  final Color color;
  @override
  Widget build(BuildContext context) => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Brand.muted, fontSize: 13)), const SizedBox(height: 4), FittedBox(child: Text(sum(value), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: value == 0 ? Brand.ink : color)))]));
}

/// Restoran nuqtai nazaridan qoldiq: kim kimga qarz ekanini so'z bilan aytadi.
class Balance extends StatelessWidget {
  const Balance(this.value, {super.key});
  final int value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(sum(value.abs()), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: value == 0 ? Brand.muted : value > 0 ? Brand.red : Brand.green)),
        Text(tr(value == 0 ? 'settled' : value > 0 ? 'you_owe' : 'courier_owes'), style: const TextStyle(color: Brand.muted, fontSize: 12)),
      ]);
}

class _Attention extends StatelessWidget {
  const _Attention(this.a, this.reload);
  final Json a;
  final Future<void> Function() reload;
  @override
  Widget build(BuildContext context) {
    final refund = a['kind'] == 'refund';
    return Container(
      padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: const Color(0xFFFCE9E3), borderRadius: BorderRadius.circular(22), border: Border.all(color: Brand.red.withValues(alpha: .4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SvgIcon('warning', color: Brand.red), const SizedBox(width: 10),
          Expanded(child: Text(tr(refund ? 'refund_stuck' : 'payment_mismatch', {'n': a['order_number'], 'sum': sum(a['amount'] as int)}), style: const TextStyle(fontWeight: FontWeight.w700, height: 1.35))),
        ]),
        if ((a['error'] as String).isNotEmpty) Padding(padding: const EdgeInsets.only(left: 32, top: 4), child: Text(a['error'] as String, style: const TextStyle(color: Brand.muted, fontSize: 13))),
        Align(
          alignment: Alignment.centerRight,
          child: Wrap(children: [
            TextButton(onPressed: () => push(context, OrderPage(null, id: a['order_id'] as String)), child: Text(tr('order_n', {'n': a['order_number']}))),
            if (refund && (a['error'] as String).isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (!await confirm(context, tr('refund_done_q', {'sum': sum(a['amount'] as int)}), text: tr('refund_done_text'))) return;
                  await guard(() => api.post('/desk/refunds/${a['id']}/done'));
                  await reload();
                },
                child: Text(tr('refund_done')),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Bitta kuryerning hisob daftari. Yozuv o'chirilmaydi, xato teskari yozuv bilan tuzatiladi.
class LedgerPage extends StatelessWidget {
  const LedgerPage({super.key, required this.id, required this.name});
  final String id;
  final String name;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: Loader<List<Json>>(
          live: session.live, reloadOn: const {'order'},
          load: () async => (await api.get('/desk/couriers/$id/ledger') as List).cast<Json>(),
          builder: (context, list, reload) {
            final balance = list.isEmpty ? 0 : list.first['balance'] as int;
            Future<void> act(String kind, int suggested) async {
              if (await showDialog<bool>(context: context, builder: (_) => _EntryDialog(id: id, kind: kind, suggested: suggested)) == true) await reload();
            }

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  SuzaniBackground(
                    radius: BorderRadius.circular(28),
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr(balance == 0 ? 'settled' : balance > 0 ? 'you_owe' : 'courier_owes'), style: TextStyle(color: Brand.cream.withValues(alpha: .8))),
                        FittedBox(child: Text(sum(balance.abs()), style: display(38, color: Brand.cream))),
                        const SizedBox(height: 16),
                        if (balance != 0) FilledButton(style: FilledButton.styleFrom(backgroundColor: Brand.cream, foregroundColor: Brand.maroon), onPressed: () => act(balance > 0 ? 'payout' : 'deposit', balance.abs()), child: Text(tr(balance > 0 ? 'pay_courier' : 'take_from_courier_cash'))),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(onPressed: () => act('bonus', 0), icon: const Icon(Icons.add_rounded), label: Text(tr('give_bonus')))),
                    const SizedBox(width: 10),
                    Expanded(child: OutlinedButton.icon(onPressed: () => act('fine', 0), icon: const Icon(Icons.remove_rounded), label: Text(tr('take_fine')))),
                  ]),
                  SectionTitle(tr('ledger')),
                  if (list.isEmpty) Empty(icon: Icons.receipt_long_rounded, title: tr('ledger_empty')),
                  if (list.isNotEmpty) Panel(child: Column(children: [for (final (i, l) in list.indexed) ...[if (i > 0) const Divider(height: 20), LedgerRow(l, onOrder: l['order_id'] == null ? null : () => push(context, OrderPage(null, id: l['order_id'] as String)))]])),
                ]),
              ),
            );
          },
        ),
      );
}

class _EntryDialog extends StatefulWidget {
  const _EntryDialog({required this.id, required this.kind, required this.suggested});
  final String id;
  final String kind;
  final int suggested;
  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late final _amount = TextEditingController(text: widget.suggested == 0 ? '' : digits(widget.suggested));
  final _note = TextEditingController();

  /// Oyna ochilganda bitta kalit yaratiladi: aloqa uzilib qayta yuborilsa ham pul bir marta yoziladi.
  final _key = newUuid();
  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (amount < 1) return showMessage(tr('fill_all'));
    await api.post('/desk/couriers/${widget.id}/ledger', {'kind': widget.kind, 'amount': amount, 'note': _note.text.trim(), 'client_key': _key});
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('entry_${widget.kind}')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('entry_${widget.kind}_text'), style: const TextStyle(color: Brand.muted, height: 1.4)),
          const SizedBox(height: 14),
          TextField(controller: _amount, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('amount_sum'))),
          const SizedBox(height: 10),
          TextField(controller: _note, maxLength: 300, decoration: InputDecoration(labelText: tr('note'), counterText: '')),
          const SizedBox(height: 18),
          BusyButton(label: tr('confirm'), onPressed: _save),
        ]),
      );
}

/// Taksometr jurnali: yurilgan iz xaritada va har bir nuqta jadvalda.
class TaximeterLogPage extends StatelessWidget {
  const TaximeterLogPage(this.o, {super.key});
  final Order o;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${tr('taximeter_log')} · №${o.number}')),
        body: Loader<Json>(
          live: session.live, reloadOn: const {'meter'},
          load: () async => await api.get('/desk/orders/${o.id}/taximeter') as Json,
          builder: (context, l, reload) {
            final points = (l['points'] as List).cast<Json>(), m = Meter(l['meter'] as Json), t = Tariff(l['tariff'] as Json);
            final ok = points.where((p) => p['verdict'] == 'ok').toList(), bad = points.length - ok.length;
            LatLng at(Json p) => LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble());
            final c = session.config!, shop = LatLng(c.lat, c.lng), part = l['restaurant_part'] as int, bonuses = (l['bonuses'] as List).cast<Json>();
            final home = o.lat == null ? null : LatLng(o.lat!, o.lng!);
            final map = BaxaMap(
              key: ValueKey(ok.isEmpty), center: shop, fit: [shop, ?home, for (final p in ok) at(p)], trail: ok.map(at).toList(), car: ok.isEmpty || !o.active ? null : at(ok.last),
              markers: [
                pin(shop, Icons.storefront_rounded, Brand.maroon), if (home != null) pin(home, Icons.home_rounded, Brand.green),
                for (final p in points.where((p) => p['verdict'] == 'jump' || p['verdict'] == 'mocked').take(60)) Marker(point: at(p), width: 14, height: 14, child: Container(decoration: BoxDecoration(color: Brand.flame, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)))),
              ],
            );
            final speeds = ok.where((p) => p['speed_kmh'] != null).toList();
            final step = (speeds.length / 40).ceil().clamp(1, 1000);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: CustomScrollView(slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(16),
                    sliver: SliverList.list(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(26), child: SizedBox(height: 280, child: map)),
                      const SizedBox(height: 14),
                      Panel(
                        child: Column(children: [
                          Pair(tr('tariff_base', {'km': t.baseKm}), sum(t.baseFare)),
                          Pair(tr('beyond_km', {'km': km(((m.distanceM - t.baseKm * 1000).clamp(0, 1e9)).round()), 'sum': digits(t.perKm)}), sum((m.distanceFare - t.baseFare).clamp(0, 1 << 31))),
                          if (m.waitingFare > 0) Pair(tr('meter_waiting', {'n': m.waitingMin}), sum(m.waitingFare)),
                          for (final b in bonuses) Pair('${tr('bonus')}: ${b['name']}', sum(b['amount'] as int)),
                          const Divider(height: 20),
                          Pair(tr('courier_fee'), sum(l['courier_fee'] as int), bold: true),
                          Pair(tr('customer_pays_delivery'), sum(l['customer_fee'] as int)),
                          Pair(tr(part < 0 ? 'restaurant_adds' : 'restaurant_keeps'), '${part < 0 ? '−' : '+'}${sum(part.abs())}', color: part < 0 ? Brand.red : Brand.green),
                          if (m.capped) Padding(padding: const EdgeInsets.only(top: 8), child: Notice(tr('flag_capped'))),
                        ]),
                      ),
                      const SizedBox(height: 14),
                      GridView.count(
                        crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: MediaQuery.sizeOf(context).width > 700 ? 2.3 : 1.1, padding: EdgeInsets.zero,
                        children: [
                          StatTile(icon: Icons.route_rounded, label: tr('driven'), value: '${km(m.distanceM)} km'),
                          StatTile(icon: Icons.map_rounded, label: tr('planned'), value: '${km(o.estDistanceM)} km'),
                          StatTile(icon: Icons.speed_rounded, label: tr('max_speed'), value: '${m.maxSpeed} km/h'),
                        ],
                      ),
                      if (speeds.length > 3) ...[
                        const SizedBox(height: 14),
                        Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('speed_chart'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)), const SizedBox(height: 10),
                          ColumnChart(format: (v) => '${v.round()} km/h', height: 170, data: [for (var i = 0; i < speeds.length; i += step) ColumnDatum(hhmm(DateTime.parse(speeds[i]['at'] as String)), [speeds[i]['speed_kmh'] as num])]),
                        ])),
                      ],
                      SectionTitle(tr('points_n', {'n': points.length, 'bad': bad})),
                    ]),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                    sliver: SliverList.builder(
                      itemCount: points.length,
                      itemBuilder: (context, i) {
                        final p = points[points.length - 1 - i], good = p['verdict'] == 'ok', time = tashkent(DateTime.parse(p['at'] as String));
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12), decoration: BoxDecoration(color: good ? Colors.white : const Color(0xFFFCE9E3), border: const Border(bottom: BorderSide(color: Brand.line))),
                          child: Row(children: [
                            SizedBox(width: 74, child: Text('${pad2(time.hour)}:${pad2(time.minute)}:${pad2(time.second)}', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontWeight: FontWeight.w600))),
                            Expanded(child: Text(good ? '${km((p['distance_m'] as num? ?? 0).round())} km · ${(p['speed_kmh'] as num? ?? 0).round()} km/h' : tr('verdict_${p['verdict']}'), style: TextStyle(color: good ? Brand.ink : Brand.red))),
                            if (p['fee'] != null) Text(digits(p['fee'] as num), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                          ]),
                        );
                      },
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      );
}
