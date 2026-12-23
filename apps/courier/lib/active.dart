import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'navigator.dart';
import 'store.dart';

/// Faol buyurtma: har bosqichda bitta asosiy tugma, navigator bir bosishda.
class ActiveOrderPage extends StatelessWidget {
  const ActiveOrderPage(this.store, {super.key});
  final CourierStore store;

  @override
  Widget build(BuildContext context) {
    final o = store.active!;
    final trip = o.status == 'on_way' || o.status == 'arrived';
    final beforePay = !trip && o.courierState != 'paid';
    final config = session.config!;
    final shop = LatLng(config.lat, config.lng), home = LatLng(o.lat!, o.lng!);
    final phone = o.customer!['phone'] as String? ?? '';
    final telegram = o.customer!['telegram_username'] as String?;
    final needsRoute = o.courierState == 'assigned' || o.courierState == 'paid' && o.status != 'arrived';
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
            if (trip) Taximeter(store, o) else _Guide(o),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: SizedBox(
                height: 230,
                child: Stack(children: [
                  ValueListenableBuilder(
                    valueListenable: store.tracker.position,
                    builder: (context, p, _) => BaxaMap(
                      key: ValueKey(o.status), center: trip || o.courierState == 'paid' ? home : shop, fit: [shop, home], trail: trip ? store.tracker.trail.toList() : const [], car: p == null ? null : LatLng(p.latitude, p.longitude),
                      markers: [pin(shop, Icons.storefront_rounded, Brand.maroon), pin(home, Icons.home_rounded, Brand.green)],
                    ),
                  ),
                ]),
              ),
            ),
            if (needsRoute) ...[
              const SizedBox(height: 12),
              Pressable(
                label: tr('open_navigator'), onTap: () => _navigate(context),
                child: Container(
                  height: 58, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF2F6FB0), Color(0xFF174B80)]), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x441F5F9E), blurRadius: 16, offset: Offset(0, 6))]),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.navigation_rounded, color: Colors.white), const SizedBox(width: 10), Text(tr('open_navigator'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16.5))]),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(o.customer!['name'] as String, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                  if (telegram != null) IconButton(tooltip: 'Telegram', onPressed: () => openTelegramProfile(username: telegram), icon: const Icon(Icons.send_rounded, color: Color(0xFF229ED9))),
                  if (phone.isNotEmpty) IconButton.filled(tooltip: tr('call'), style: IconButton.styleFrom(backgroundColor: Brand.green), onPressed: () => callPhone(phone), icon: const Icon(Icons.call_rounded)),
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
                if (o.discount + o.bonusUsed > 0) Pair(tr('discount'), '−${sum(o.discount + o.bonusUsed)}', color: Brand.green),
                if (o.byCard) Row(children: [const SvgIcon('card', color: Brand.blue), const SizedBox(width: 8), Expanded(child: Text(tr('card_no_cash'), style: const TextStyle(color: Brand.blue, fontWeight: FontWeight.w700, height: 1.3)))]) else ...[
                  Pair(tr('pay_restaurant_cash'), sum(o.payRestaurant), bold: beforePay),
                  Pair(tr('collect_from_customer'), sum(o.collect)),
                ],
                for (final b in o.courierBonuses) Pair('${tr('bonus')}: ${b['name']}', '+${sum(b['amount'] as int)}', color: Brand.gold),
                if (!trip) Pair(tr('you_earn'), '≈ ${sum(o.estFee)}'),
                if (o.changeFrom != null) Pair(tr('change_from_short'), sum(o.changeFrom!)),
              ]),
            ),
          ]),
        ),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: StageButton(store, o, onStarted: () => _navigate(context)))),
      ]),
    );
  }

  Future<void> _navigate(BuildContext context) async {
    if (!await store.tracker.ensurePermission() || !context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NavigatorPage(store)));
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

/// Shu bosqichdagi asosiy amal. Buyurtma sahifasida ham, navigatorda ham bir xil.
class StageButton extends StatelessWidget {
  const StageButton(this.store, this.o, {super.key, this.onStarted});
  final CourierStore store;
  final Order o;

  /// Yo'lga chiqqach navigator o'zi ochiladi.
  final VoidCallback? onStarted;

  @override
  Widget build(BuildContext context) => switch ((o.status, o.courierState)) {
        (_, 'assigned') => BusyButton(key: const ValueKey('at'), label: tr('at_restaurant'), icon: Icons.storefront_rounded, onPressed: () => store.step('at-restaurant')),
        (_, 'at_restaurant') => SizedBox(width: double.infinity, child: FilledButton(onPressed: null, child: Text(tr(o.status == 'ready' ? 'wait_handover' : 'wait_ready')))),
        ('ready', 'paid') => BusyButton(key: const ValueKey('start'), label: tr('start_trip'), icon: Icons.play_arrow_rounded, color: Brand.green, onPressed: () async {
            if (!await store.tracker.ensurePermission()) return;
            await store.step('start');
            onStarted?.call();
          }),
        ('on_way', _) => BusyButton(key: const ValueKey('arrive'), label: tr('i_arrived'), icon: Icons.flag_rounded, onPressed: () async {
            if (await confirm(context, tr('i_arrived_q'), text: tr('i_arrived_text'), yes: tr('i_arrived'))) await store.step('arrive');
          }),
        ('arrived', _) => BusyButton(key: const ValueKey('done'), label: tr(o.byCard ? 'handed_over' : 'money_received'), icon: o.byCard ? Icons.check_circle_rounded : Icons.payments_rounded, color: Brand.green, onPressed: () => _complete(context, o)),
        _ => const SizedBox.shrink(),
      };

  Future<void> _complete(BuildContext context, Order o) async {
    if (!await confirm(context, o.byCard ? tr('handed_over_q') : tr('money_received_q', {'sum': sum(o.collect)}), yes: tr(o.byCard ? 'handed_over' : 'money_received'))) return;
    await store.step('complete');
    showMessage(tr('delivered_msg'));
  }
}

class _Guide extends StatelessWidget {
  const _Guide(this.o);
  final Order o;
  @override
  Widget build(BuildContext context) {
    final (icon, title, text) = switch (o.courierState) {
      'assigned' => (Icons.storefront_rounded, tr('go_restaurant'), session.config?.address ?? ''),
      'at_restaurant' when o.byCard => (o.status == 'ready' ? Icons.shopping_bag_rounded : Icons.soup_kitchen_rounded, tr(o.status == 'ready' ? 'take_order' : 'food_cooking'), tr('card_no_cash')),
      'at_restaurant' when o.status == 'ready' => (Icons.payments_rounded, tr('pay_now', {'sum': sum(o.payRestaurant)}), tr('pay_now_text')),
      'at_restaurant' => (Icons.soup_kitchen_rounded, tr('food_cooking'), tr('prepare_cash', {'sum': sum(o.payRestaurant)})),
      _ => (Icons.check_circle_rounded, tr('paid_ok'), tr('paid_ok_text')),
    };
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A0711), Brand.maroon]), borderRadius: BorderRadius.circular(26)),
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

/// Taksometr. Barcha summalar serverdan keladi, kuryer hech birini o'zgartira olmaydi.
class Taximeter extends StatefulWidget {
  const Taximeter(this.store, this.order, {super.key});
  final CourierStore store;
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
    final limit = session.config?.speedLimit ?? 70;
    const digit = TextStyle(fontFeatures: [FontFeature.tabularFigures()], color: Brand.cream, fontWeight: FontWeight.w800);
    final faint = Brand.cream.withValues(alpha: .62);
    Widget cell(IconData icon, String label, String value) => Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3), padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(16)),
            child: Column(children: [Icon(icon, size: 17, color: faint), const SizedBox(height: 5), FittedBox(child: Text(value, style: digit.copyWith(fontSize: 18))), const SizedBox(height: 1), Text(label, maxLines: 1, style: TextStyle(color: faint, fontSize: 11))]),
          ),
        );
    return SuzaniBackground(
      color: const Color(0xFF1B0000), radius: BorderRadius.circular(30),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
        child: Column(children: [
          Row(children: [
            const SizedBox(width: 4),
            Icon(Icons.circle, size: 10, color: arrived ? const Color(0xFFFFC470) : const Color(0xFF6FD08C)),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(arrived ? 'meter_waiting_now' : 'meter_running'), style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w700))),
            if (m.startedAt != null) Text(mmss(DateTime.now().difference(m.startedAt!)), style: digit.copyWith(fontSize: 15, color: faint)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            ValueListenableBuilder(
              valueListenable: widget.store.tracker.position,
              builder: (context, p, _) => Speedometer(speed: p == null || arrived || DateTime.now().difference(p.timestamp).inSeconds > 15 ? 0 : (p.speed * 3.6).round().clamp(0, 200), limit: limit, size: 126),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(tr('your_fee_sum'), style: TextStyle(color: faint, fontSize: 13)),
                FittedBox(child: CountUp(m.fee, duration: const Duration(milliseconds: 900), style: digit.copyWith(fontSize: 50, height: 1.1, color: Colors.white))),
                const SizedBox(height: 8),
                ClipRRect(borderRadius: BorderRadius.circular(5), child: TweenAnimationBuilder<double>(tween: Tween(end: (m.distanceFare / (m.maxFee == 0 ? 1 : m.maxFee)).clamp(0, 1)), duration: const Duration(milliseconds: 900), builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 8, color: const Color(0xFFF3C35B), backgroundColor: Colors.white.withValues(alpha: .14)))),
                const SizedBox(height: 5),
                Text('${tr('meter_max')}: ${digits(m.maxFee)}', style: TextStyle(color: faint, fontSize: 12)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            cell(Icons.route_rounded, tr('driven'), '${km(m.distanceM)} km'),
            cell(Icons.flag_rounded, tr('remaining'), m.remainingM == null ? '–' : '${km(m.remainingM!)} km'),
            cell(Icons.hourglass_bottom_rounded, tr('waiting'), m.waitStartedAt == null ? '00:00' : mmss(DateTime.now().difference(m.waitStartedAt!))),
            cell(Icons.speed_rounded, tr('max_short'), '${m.maxSpeed}'),
          ]),
          if (m.overspeed > 0) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('overspeed_note', {'n': limit}), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF9C8F), fontSize: 13, fontWeight: FontWeight.w600))),
          if (m.capped) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('meter_capped_courier'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFC470), fontSize: 13))),
          if (arrived && m.waitStartedAt == null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('wait_not_started'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFC470), fontSize: 13))),
          Container(
            margin: const EdgeInsets.only(top: 16), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Brand.cream, borderRadius: BorderRadius.circular(18)),
            child: Column(children: [
              if (o.byCard)
                Row(children: [const SvgIcon('card', color: Brand.maroon), const SizedBox(width: 10), Expanded(child: Text(tr('card_no_cash'), style: const TextStyle(color: Brand.maroon, fontWeight: FontWeight.w700, height: 1.3)))])
              else
                Row(children: [Expanded(child: Text(tr('collect_from_customer'), style: const TextStyle(color: Brand.maroon, fontWeight: FontWeight.w600))), Text(sum(o.collect), style: const TextStyle(color: Brand.maroon, fontSize: 22, fontWeight: FontWeight.w800))]),
              const SizedBox(height: 6),
              Row(children: [Expanded(child: Text(tr('to_balance'), style: TextStyle(color: Brand.maroon.withValues(alpha: .75)))), Text(signed(m.fee - (o.byCard ? 0 : o.customerFee)), style: const TextStyle(color: Brand.maroon, fontWeight: FontWeight.w800, fontSize: 15.5))]),
              if (o.changeFrom != null && !o.byCard) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: Text(tr('change_give', {'sum': digits(o.changeFrom!)}), style: const TextStyle(color: Brand.maroon))), Text(sum((o.changeFrom! - o.collect).clamp(0, 1 << 31)), style: const TextStyle(color: Brand.maroon, fontWeight: FontWeight.w800, fontSize: 16))])),
            ]),
          ),
        ]),
      ),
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
