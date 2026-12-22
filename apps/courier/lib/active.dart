import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

/// Faol buyurtma: har bosqichda bitta asosiy tugma.
class ActiveOrderPage extends StatelessWidget {
  const ActiveOrderPage(this.store, {super.key});
  final CourierStore store;

  @override
  Widget build(BuildContext context) {
    final o = store.active!;
    final trip = o.status == 'on_way' || o.status == 'arrived';
    final beforePay = !trip && o.courierState != 'paid';
    final config = session.config!;
    final shop = LatLng(config.lat, config.lng);
    final home = LatLng(o.lat!, o.lng!);
    final target = trip || o.courierState == 'paid' ? home : shop;
    final phone = o.customer!['phone'] as String? ?? '';
    final telegram = o.customer!['telegram_username'] as String?;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('order_n', {'n': o.number})),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => v == 'release' ? _release(context) : _dispute(context),
            itemBuilder: (_) => [
              if (beforePay) PopupMenuItem(value: 'release', child: Text(tr('release_order'))),
              if (trip) PopupMenuItem(value: 'dispute', child: Text(tr('customer_refused'))),
              if (!beforePay && !trip) PopupMenuItem(enabled: false, child: Text(tr('call_restaurant_for_help'))),
            ],
          ),
        ],
      ),
      body: Column(children: [
        ValueListenableBuilder(
          valueListenable: store.tracker.gpsLost,
          builder: (context, lost, _) => lost ? Container(width: double.infinity, color: Brand.flame, padding: const EdgeInsets.all(8), child: Text(tr('gps_lost'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))) : const SizedBox.shrink(),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (trip) ...[Taximeter(o), const SizedBox(height: 14)] else ...[_Guide(o), const SizedBox(height: 14)],
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 210,
                child: BaxaMap(
                  key: ValueKey(o.status), center: target, fit: [shop, home],
                  markers: [
                    pin(shop, Icons.storefront_rounded, Brand.maroon),
                    pin(home, Icons.home_rounded, Brand.green),
                    if (o.meter?.lat != null) pin(LatLng(o.meter!.lat!, o.meter!.lng!), Icons.delivery_dining_rounded, Brand.red),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(icon: const Icon(Icons.navigation_rounded), label: Text(tr(target == home ? 'navigate_customer' : 'navigate_restaurant')), onPressed: () => navigateTo(target.latitude, target.longitude)),
            const SizedBox(height: 14),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(o.customer!['name'] as String, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                  if (telegram != null) IconButton(tooltip: 'Telegram', onPressed: () => openTelegramProfile(username: telegram), icon: const Icon(Icons.send_rounded, color: Color(0xFF229ED9))),
                  if (phone.isNotEmpty) IconButton.filled(tooltip: tr('call'), onPressed: () => callPhone(phone), icon: const Icon(Icons.call_rounded)),
                ]),
                const SizedBox(height: 6),
                Text([o.address, o.details].where((s) => s.isNotEmpty).join('\n'), style: const TextStyle(height: 1.4)),
                if (o.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Notice(o.comment, icon: Icons.chat_bubble_outline_rounded)),
              ]),
            ),
            const SizedBox(height: 14),
            Panel(
              child: Column(children: [
                OrderLines(o.items),
                const Divider(height: 24),
                Pair(tr('pay_restaurant_cash'), sum(o.itemsTotal), bold: beforePay),
                if (!trip) Pair(tr('you_earn'), '≈ ${sum(o.estFee)}'),
                if (o.changeFrom != null) Pair(tr('change_from_short'), sum(o.changeFrom!)),
              ]),
            ),
          ]),
        ),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: _action(context, o))),
      ]),
    );
  }

  Widget _action(BuildContext context, Order o) => switch ((o.status, o.courierState)) {
        (_, 'assigned') => BusyButton(key: const ValueKey('at'), label: tr('at_restaurant'), icon: Icons.storefront_rounded, onPressed: () => store.step('at-restaurant')),
        (_, 'at_restaurant') => SizedBox(width: double.infinity, child: FilledButton(onPressed: null, child: Text(tr(o.status == 'ready' ? 'wait_handover' : 'wait_ready')))),
        ('ready', 'paid') => BusyButton(key: const ValueKey('start'), label: tr('start_trip'), icon: Icons.play_arrow_rounded, color: Brand.green, onPressed: () async {
            if (await store.tracker.ensurePermission()) await store.step('start');
          }),
        ('on_way', _) => BusyButton(key: const ValueKey('arrive'), label: tr('i_arrived'), icon: Icons.flag_rounded, onPressed: () async {
            if (await confirm(context, tr('i_arrived_q'), text: tr('i_arrived_text'), yes: tr('i_arrived'))) await store.step('arrive');
          }),
        ('arrived', _) => BusyButton(key: const ValueKey('done'), label: tr('money_received'), icon: Icons.payments_rounded, color: Brand.green, onPressed: () => _complete(context, o)),
        _ => const SizedBox.shrink(),
      };

  Future<void> _complete(BuildContext context, Order o) async {
    final total = o.itemsTotal + (o.meter?.ticking(o.tariff!).fee ?? o.estFee);
    if (!await confirm(context, tr('money_received_q', {'sum': sum(total)}), yes: tr('money_received'))) return;
    await store.step('complete');
    showMessage(tr('delivered_msg'));
  }

  Future<void> _release(BuildContext context) async {
    final reason = await askText(context, tr('release_why'), options: [tr('release_breakdown'), tr('release_no_money'), tr('release_far')]);
    if (reason != null) await guard(() => store.release(reason));
  }

  Future<void> _dispute(BuildContext context) async {
    final result = await showModalBottomSheet<(String, String)>(context: context, isScrollControlled: true, builder: (_) => const _DisputeSheet());
    if (result != null) await guard(() => store.dispute(result.$1, result.$2));
  }
}

class _Guide extends StatelessWidget {
  const _Guide(this.o);
  final Order o;
  @override
  Widget build(BuildContext context) {
    final (icon, title, text) = switch (o.courierState) {
      'assigned' => (Icons.storefront_rounded, tr('go_restaurant'), session.config?.address ?? ''),
      'at_restaurant' when o.status == 'ready' => (Icons.payments_rounded, tr('pay_now', {'sum': sum(o.itemsTotal)}), tr('pay_now_text')),
      'at_restaurant' => (Icons.soup_kitchen_rounded, tr('food_cooking'), tr('prepare_cash', {'sum': sum(o.itemsTotal)})),
      _ => (Icons.check_circle_rounded, tr('paid_ok'), tr('paid_ok_text')),
    };
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Brand.maroon, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Icon(icon, color: Brand.cream, size: 36),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Brand.cream, fontSize: 20, fontWeight: FontWeight.w800, height: 1.2)),
            if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: TextStyle(color: Brand.cream.withValues(alpha: .8), height: 1.35))),
            if (o.status == 'preparing' && o.prepMinutes != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('ready_by', {'time': hhmm(o.acceptedAt!.add(Duration(minutes: o.prepMinutes!)))}), style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w700))),
          ]),
        ),
      ]),
    );
  }
}

/// Taksometr ekrani. Barcha raqamlar serverdan keladi, kuryer hech birini o'zgartira olmaydi.
class Taximeter extends StatefulWidget {
  const Taximeter(this.order, {super.key});
  final Order order;
  @override
  State<Taximeter> createState() => _TaximeterState();
}

class _TaximeterState extends State<Taximeter> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final m = o.meter!.ticking(o.tariff!);
    final arrived = o.status == 'arrived';
    const digit = TextStyle(fontFeatures: [FontFeature.tabularFigures()], color: Brand.cream, fontWeight: FontWeight.w800);
    Widget cell(String label, String value) => Expanded(
          child: Column(children: [
            Text(label, textAlign: TextAlign.center, style: TextStyle(color: Brand.cream.withValues(alpha: .65), fontSize: 12)),
            const SizedBox(height: 3),
            FittedBox(child: Text(value, style: digit.copyWith(fontSize: 21))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(color: const Color(0xFF1B0000), borderRadius: BorderRadius.circular(20), border: Border.all(color: Brand.red, width: 2)),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.circle, size: 10, color: arrived ? Brand.amber : const Color(0xFF6FD08C)),
          const SizedBox(width: 8),
          Text(tr(arrived ? 'meter_waiting_now' : 'meter_running'), style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w700, letterSpacing: .3)),
        ]),
        const SizedBox(height: 8),
        FittedBox(child: Text(digits(m.fee), style: digit.copyWith(fontSize: 58, height: 1.05))),
        Text(tr('delivery_fee_sum'), style: TextStyle(color: Brand.cream.withValues(alpha: .65))),
        const SizedBox(height: 14),
        Row(children: [
          cell(tr('distance'), '${km(m.distanceM)} km'),
          cell(tr('waiting'), m.waitStartedAt == null ? '00:00' : mmss(DateTime.now().difference(m.waitStartedAt!))),
          cell(tr('meter_max'), digits(m.maxFee)),
        ]),
        if (m.capped) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('meter_capped_courier'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFC470), fontSize: 13))),
        if (arrived && m.waitStartedAt == null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('wait_not_started'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFC470), fontSize: 13))),
        Divider(height: 28, color: Brand.cream.withValues(alpha: .2)),
        Row(children: [
          Expanded(child: Text(tr('collect_from_customer'), style: const TextStyle(color: Brand.cream, fontSize: 15))),
          Text(sum(o.itemsTotal + m.fee), style: digit.copyWith(fontSize: 22)),
        ]),
        if (o.changeFrom != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: Text(tr('change_give', {'sum': digits(o.changeFrom!)}), style: TextStyle(color: Brand.cream.withValues(alpha: .75)))),
              Text(sum((o.changeFrom! - o.itemsTotal - m.fee).clamp(0, 1 << 31)), style: digit.copyWith(fontSize: 16)),
            ]),
          ),
      ]),
    );
  }
}

class _DisputeSheet extends StatefulWidget {
  const _DisputeSheet();
  @override
  State<_DisputeSheet> createState() => _DisputeSheetState();
}

class _DisputeSheetState extends State<_DisputeSheet> {
  String? _reason;
  final _note = TextEditingController();
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('dispute_title'), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(tr('dispute_text'), style: const TextStyle(color: Brand.muted, height: 1.4)),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v),
            child: Column(children: [for (final r in ['refused', 'no_answer', 'wrong_address', 'other']) RadioListTile(value: r, contentPadding: EdgeInsets.zero, title: Text(tr('reason_$r')))]),
          ),
          TextField(controller: _note, minLines: 1, maxLines: 3, maxLength: 500, decoration: InputDecoration(hintText: tr('comment'), counterText: '')),
          const SizedBox(height: 16),
          FilledButton(onPressed: _reason == null ? null : () => Navigator.pop(context, (_reason!, _note.text.trim())), child: Text(tr('dispute_open'))),
        ]),
      );
}
