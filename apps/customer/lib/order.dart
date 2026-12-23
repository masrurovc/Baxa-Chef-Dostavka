import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'chat.dart';
import 'login.dart';
import 'state.dart';

/// Mijozga tushunarli holat: ovqat va kuryer bosqichlari birgalikda.
String customerStatus(Order o) => switch (o.status) {
      'preparing' when !o.isPickup => tr(o.courierState == 'searching' ? 'cs_preparing_searching' : 'cs_preparing_courier'),
      'ready' when !o.isPickup => tr(o.courierState == 'searching' ? 'cs_ready_searching' : 'cs_ready_courier'),
      'ready' => tr('cs_ready_pickup'),
      _ => tr('cs_${o.status}'),
    };

IconData orderIcon(Order o) => switch (o.status) {
      'new' || 'awaiting_payment' => Icons.hourglass_top_rounded,
      'preparing' => Icons.soup_kitchen_rounded,
      'ready' => Icons.room_service_rounded,
      'on_way' => Icons.delivery_dining_rounded,
      'arrived' => Icons.home_rounded,
      'completed' => Icons.check_circle_rounded,
      _ => Icons.info_rounded,
    };

List<(String, IconData)> _steps(Order o) => o.isPickup
    ? [('step_accepted', Icons.check_rounded), ('step_cooking', Icons.soup_kitchen_rounded), ('step_pickup', Icons.storefront_rounded)]
    : [('step_accepted', Icons.check_rounded), ('step_cooking', Icons.soup_kitchen_rounded), ('step_on_way', Icons.delivery_dining_rounded), ('step_here', Icons.home_rounded)];
int _stepNow(Order o) => switch (o.status) { 'new' || 'awaiting_payment' => 0, 'preparing' => 1, 'ready' => o.isPickup ? 2 : 1, 'on_way' => 2, 'arrived' => 3, _ => _steps(o).length };

/// Bosqichlar chizig'i: hozirgi bo'lak ichida yorug'lik yugurib turadi.
class ProgressLine extends StatelessWidget {
  const ProgressLine(this.o, {super.key, this.labels = false});
  final Order o;
  final bool labels;
  @override
  Widget build(BuildContext context) {
    final steps = _steps(o), now = _stepNow(o);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (i, s) in steps.indexed)
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i == steps.length - 1 ? 0 : 6),
            child: Column(children: [
              i == now ? const _Running() : Container(height: 6, decoration: BoxDecoration(color: i < now ? Brand.red : const Color(0xFFEADFC9), borderRadius: BorderRadius.circular(3))),
              if (labels) ...[
                const SizedBox(height: 10),
                Icon(s.$2, size: 21, color: i <= now ? Brand.red : const Color(0xFFBFAF96)),
                const SizedBox(height: 4),
                Text(tr(s.$1), maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: i == now ? FontWeight.w800 : FontWeight.w500, color: i <= now ? Brand.ink : Brand.muted)),
              ],
            ]),
          ),
        ),
    ]);
  }
}

class _Running extends StatefulWidget {
  const _Running();
  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Container(
          height: 6,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), gradient: LinearGradient(begin: Alignment(-3 + 5 * _c.value, 0), end: Alignment(-1 + 5 * _c.value, 0), colors: const [Color(0xFFF1C9BE), Brand.red, Color(0xFFF1C9BE)])),
        ),
      );
}

class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.id, this.pay = false});
  final String id;

  /// Savatdan karta bilan kelgan bo'lsa, bank sahifasi darhol ochiladi.
  final bool pay;
  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> with WidgetsBindingObserver {
  Order? _order;
  RouteData? _route;
  String _routeFor = '';
  ApiException? _error;
  final _map = MapController();
  late final StreamSubscription<LiveEvent> _sub;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _sub = session.live.events.listen((e) {
      if (e.type == 'ready') unawaited(_load());
      if (e.type == 'order' && (e.data as Json)['id'] == widget.id) _set(Order(e.data as Json));
      if (e.type == 'meter' && (e.data as Json)['order_id'] == widget.id && _order != null) {
        setState(() => _order = _order!.withMeter(e.data as Json));
        _keepCourierVisible();
      }
    });
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_order?.status == 'arrived' || _order?.status == 'on_way') setState(() {});
      if (_order?.status == 'awaiting_payment' && _paying) unawaited(_checkPayment());
    });
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load().then((_) { if (widget.pay) return _pay(); }));
  }

  /// Kuryer varaq ortiga yoki xarita chetiga chiqib ketsa, ko'rinish qayta moslanadi.
  void _keepCourierVisible() {
    final o = _order!, m = o.meter;
    if (m?.lat == null || o.lat == null || o.status != 'on_way') return;
    final car = LatLng(m!.lat!, m.lng!), size = MediaQuery.sizeOf(context), top = MediaQuery.paddingOf(context).top;
    try {
      final p = _map.camera.latLngToScreenOffset(car);
      if (Rect.fromLTRB(28, top + 60, size.width - 28, size.height * .5 - 34).contains(p)) return;
      _map.fitCamera(CameraFit.coordinates(coordinates: [LatLng(o.lat!, o.lng!), car], padding: EdgeInsets.fromLTRB(56, top + 84, 56, 96), maxZoom: 16.5));
    } catch (_) {
      // Xarita hali ochilmagan
    }
  }

  bool _paying = false;

  /// Bank ilovasidan qaytganda holat darhol so'raladi.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _order?.status == 'awaiting_payment') unawaited(_checkPayment());
  }

  Future<void> _checkPayment() async {
    try {
      final o = Order(await api.post('/orders/${widget.id}/pay', {'open': false}) as Json);
      if (o.payment?['status'] == 'failed' && _paying) {
        _paying = false;
        showMessage(tr('payment_failed'));
      }
      _set(o);
    } on ApiException catch (_) {}
  }

  Future<void> _pay() async {
    if (_order?.status != 'awaiting_payment') return;
    final o = Order(await api.post('/orders/${widget.id}/pay') as Json);
    _set(o);
    if (o.status != 'awaiting_payment') return;
    if (o.payUrl == null) return showMessage(tr('err_payment_unavailable'));
    _paying = true;
    await openWeb(o.payUrl!);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sub.cancel());
    _tick.cancel();
    _map.dispose();
    super.dispose();
  }

  void _set(Order o) {
    if (!mounted) return;
    final before = _order?.status;
    setState(() => _order = o);
    unawaited(_loadRoute(o));
    if (before == 'awaiting_payment' && o.status == 'new') {
      _paying = false;
      showMessage(tr('payment_ok'));
    }
    if (before != null && before != 'completed' && o.status == 'completed') {
      unawaited(session.refreshMe());
      Timer(const Duration(milliseconds: 900), () {
        if (mounted && _order?.review == null) unawaited(_rate());
      });
    }
  }

  Future<void> _load() async {
    try {
      _set(Order(await api.get('/orders/${widget.id}') as Json));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Yo'l chizig'i har bosqichda bir marta olinadi.
  Future<void> _loadRoute(Order o) async {
    if (o.isPickup || !activeStatuses.contains(o.status) || _routeFor == o.status) return;
    _routeFor = o.status;
    try {
      final r = RouteData(await api.get('/orders/${o.id}/route') as Json);
      if (mounted) setState(() => _route = r);
    } on ApiException catch (_) {}
  }

  Future<void> _cancel() async {
    if (!await confirm(context, tr('cancel_order_q'), yes: tr('cancel_order'), danger: true)) return;
    _set(Order(await api.post('/orders/${widget.id}/cancel') as Json));
    unawaited(session.refreshMe());
  }

  Future<void> _rate() async {
    final r = await showModalBottomSheet<Json>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => ReviewSheet(_order!));
    if (r != null && mounted) _set(Order(r));
  }

  Future<void> _again() async {
    final missing = await reorder(_order!);
    if (!mounted) return;
    Navigator.popUntil(context, (r) => r.isFirst);
    tab.value = 2;
    if (missing > 0) showMessage(tr('reorder_missing', {'n': missing}));
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    if (o == null) return Scaffold(appBar: AppBar(), body: _error == null ? const Center(child: CircularProgressIndicator()) : Empty(icon: Icons.cloud_off_rounded, title: _error!.text));
    final live = !o.isPickup && activeStatuses.contains(o.status) && o.lat != null;
    if (!live) {
      return Scaffold(
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: EdgeInsets.zero, children: [
            SuzaniBackground(
              radius: const BorderRadius.vertical(bottom: Radius.circular(30)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(10, MediaQuery.paddingOf(context).top + 8, 20, 26),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const BackButton(color: Brand.cream), Text(tr('order_n', {'n': o.number}), style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontWeight: FontWeight.w600)), const Spacer(), Text(dateTimeText(o.createdAt), style: TextStyle(color: Brand.cream.withValues(alpha: .7), fontSize: 13))]),
                  Padding(padding: const EdgeInsets.fromLTRB(10, 14, 0, 0), child: Text(customerStatus(o), style: display(29, color: Brand.cream))),
                ]),
              ),
            ),
            Padding(padding: const EdgeInsets.all(16), child: _details(o)),
          ]),
        ),
      );
    }
    final c = session.config!;
    final home = LatLng(o.lat!, o.lng!), shop = LatLng(c.lat, c.lng);
    final car = o.meter?.lat == null ? null : LatLng(o.meter!.lat!, o.meter!.lng!);
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      body: Stack(children: [
        Positioned(
          top: 0, left: 0, right: 0, height: height * .56,
          child: BaxaMap(
            key: ValueKey('${o.status}${_route != null}'), controller: _map, center: car ?? home, fit: [home, car ?? shop], fitPadding: EdgeInsets.fromLTRB(56, MediaQuery.paddingOf(context).top + 84, 56, 96), route: _route?.points ?? const [], car: car,
            markers: [pin(shop, Icons.storefront_rounded, Brand.maroon), pin(home, Icons.home_rounded, Brand.green)],
          ),
        ),
        Positioned(top: MediaQuery.paddingOf(context).top + 10, left: 16, child: Pressable(label: MaterialLocalizations.of(context).backButtonTooltip, onTap: () => Navigator.pop(context), child: Container(width: 46, height: 46, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: softShadow), child: const Icon(Icons.arrow_back_rounded)))),
        if (car != null)
          Positioned(top: height * .56 - 96, right: 16, child: Pressable(label: tr('courier'), onTap: () => _map.move(car, 16), child: Container(width: 46, height: 46, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: softShadow), child: const Icon(Icons.my_location_rounded, color: Brand.red)))),
        DraggableScrollableSheet(
          initialChildSize: .5, minChildSize: .32, maxChildSize: .93,
          builder: (context, scroll) => Container(
            decoration: const BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.vertical(top: Radius.circular(32)), boxShadow: [BoxShadow(color: Color(0x33401A10), blurRadius: 30, offset: Offset(0, -8))]),
            child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 10, 16, 28), children: [
              Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0xFFDCCDB2), borderRadius: BorderRadius.circular(3)))),
              const SizedBox(height: 16),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(customerStatus(o), style: display(25, height: 1.15)),
                    const SizedBox(height: 5),
                    Text([tr('order_n', {'n': o.number}), if (o.status == 'preparing' && o.prepMinutes != null) tr('ready_by', {'time': hhmm(o.acceptedAt!.add(Duration(minutes: o.prepMinutes!)))})].join(' · '), style: const TextStyle(color: Brand.muted)),
                  ]),
                ),
                if (o.status == 'on_way' && o.meter?.etaS != null) _Eta(o.meter!),
              ]),
              const SizedBox(height: 20),
              ProgressLine(o, labels: true),
              const SizedBox(height: 18),
              _details(o),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _details(Order o) {
    final meter = o.meter;
    final courier = o.courier;
    final failed = {'rejected', 'cancelled', 'failed', 'no_show', 'expired'}.contains(o.status);
    final phone = session.config?.phone ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (failed && o.cancelReason != null) ...[Notice(hasText('reason_${o.cancelReason}') ? tr('reason_${o.cancelReason}') : o.cancelReason!, color: Brand.red), const SizedBox(height: 12)],
      if (o.status == 'awaiting_payment') ...[_PayCard(o, onPay: _pay), const SizedBox(height: 12)],
      if (o.refunded + o.refunding > 0) ...[Notice(tr(o.refunding > 0 ? 'refund_going' : 'refund_sent', {'sum': sum(o.refunded + o.refunding)}), icon: Icons.replay_rounded, color: Brand.blue), const SizedBox(height: 12)],
      if (o.isPickup && o.active && o.status != 'awaiting_payment') ...[_Card(child: ProgressLine(o, labels: true)), const SizedBox(height: 12)],
      if (courier != null) ...[_Courier(o, courier), const SizedBox(height: 12)],
      if (o.status == 'on_way' || o.status == 'arrived') ...[_LiveMeter(o, meter!), const SizedBox(height: 12)],
      if (o.status == 'completed' && o.review == null) ...[
        Pressable(
          onTap: _rate,
          child: Container(
            padding: const EdgeInsets.all(18), decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFBF1DA), Color(0xFFF1DDB0)]), borderRadius: BorderRadius.circular(24)),
            child: Column(children: [Text(tr('rate_title'), textAlign: TextAlign.center, style: display(22)), const SizedBox(height: 8), const IgnorePointer(child: Stars(0, size: 38))]),
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (o.review != null) ...[
        _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(tr('your_review'), style: const TextStyle(fontWeight: FontWeight.w800))), Stars(o.review!['rating'] as int)]),
          if (o.review!['comment'] != '') Padding(padding: const EdgeInsets.only(top: 6), child: Text(o.review!['comment'] as String, style: const TextStyle(height: 1.4))),
          if (o.review!['reply'] != '') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Baxa Chef: ${o.review!['reply']}', style: const TextStyle(color: Brand.red, height: 1.4, fontWeight: FontWeight.w600))),
        ])),
        const SizedBox(height: 12),
      ],
      _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OrderLines(o.items),
          const Divider(height: 26),
          Pair(tr('items_total'), sum(o.itemsTotal)),
          if (o.discount > 0) Pair('${tr('discount')} ${o.promoCode ?? ''}', '−${sum(o.discount)}', color: Brand.green),
          if (o.bonusUsed > 0) Pair(tr('bonus'), '−${sum(o.bonusUsed)}', color: Brand.gold),
          if (!o.isPickup) Pair(tr('delivery_estimate', {'km': km(o.estDistanceM)}), sum(o.customerFee)),
          const Divider(height: 26),
          Pair(tr(o.status == 'completed' || o.payment?['status'] == 'paid' ? 'paid_total' : o.byCard ? 'to_pay_card' : o.isPickup ? 'pay_there' : 'to_pay_cash'), sum(o.total), bold: true, color: Brand.red),
          if (o.bonusEarned > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [const Icon(Icons.workspace_premium_rounded, color: Brand.gold, size: 18), const SizedBox(width: 6), Text(tr('bonus_got', {'sum': sum(o.bonusEarned)}), style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w700))])),
        ]),
      ),
      if (!o.isPickup && o.address.isNotEmpty) ...[
        const SizedBox(height: 12),
        _Card(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.location_on_rounded, color: Brand.red), const SizedBox(width: 12), Expanded(child: Text([o.address, o.details].where((s) => s.isNotEmpty).join('\n'), style: const TextStyle(height: 1.4)))])),
      ],
      const SizedBox(height: 18),
      if (!o.active) BusyButton(label: tr('order_again'), icon: Icons.replay_rounded, onPressed: _again),
      if (o.status == 'new' || o.status == 'awaiting_payment') BusyButton(label: tr('cancel_order'), outlined: true, color: Brand.red, onPressed: _cancel),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: () async { if (await requireSignIn(context) && mounted) await push(context, const ChatPage()); }, icon: const Icon(Icons.chat_bubble_rounded, size: 18), label: Text(tr('nav_chat')))),
        if (phone.isNotEmpty) ...[const SizedBox(width: 10), Expanded(child: OutlinedButton.icon(onPressed: () => callPhone(phone), icon: const Icon(Icons.call_rounded, size: 18), label: Text(tr('restaurant'))))],
      ]),
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: softShadow), child: child);
}

class _Eta extends StatelessWidget {
  const _Eta(this.m);
  final Meter m;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9), decoration: BoxDecoration(color: Brand.maroon, borderRadius: BorderRadius.circular(20)),
        child: Column(children: [
          CountUp((m.etaS! / 60).ceil().clamp(1, 999), style: const TextStyle(color: Brand.cream, fontSize: 28, height: 1.05, fontWeight: FontWeight.w800)),
          Text(tr('minutes'), style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontSize: 12)),
        ]),
      );
}

class _Courier extends StatelessWidget {
  const _Courier(this.o, this.courier);
  final Order o;
  final Json courier;
  @override
  Widget build(BuildContext context) => _Card(
        child: Row(children: [
          Container(width: 52, height: 52, alignment: Alignment.center, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFFC1121F), Color(0xFF6B0410)])), child: Text((courier['name'] as String).characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(courier['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
              Text([courier['transport'], courier['plate']].where((s) => s != '').join(' · '), style: const TextStyle(color: Brand.muted)),
            ]),
          ),
          if ((courier['phone'] as String).isNotEmpty) Pressable(label: tr('call'), onTap: () => callPhone(courier['phone'] as String), child: Container(width: 50, height: 50, decoration: const BoxDecoration(color: Brand.green, shape: BoxShape.circle), child: const Icon(Icons.call_rounded, color: Colors.white))),
        ]),
      );
}

/// Karta to'lovi kutilayotgan buyurtma: restoran uni to'lovdan keyin ko'radi.
class _PayCard extends StatelessWidget {
  const _PayCard(this.o, {required this.onPay});
  final Order o;
  final Future<void> Function() onPay;
  @override
  Widget build(BuildContext context) => SuzaniBackground(
        radius: BorderRadius.circular(26),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const SvgIcon('card', color: Brand.cream, size: 28), const SizedBox(width: 12), Expanded(child: Text(tr('pay_card'), style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w700))), Text(sum(o.total), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))]),
            const SizedBox(height: 12),
            Text(tr('pay_card_wait'), style: TextStyle(color: Brand.cream.withValues(alpha: .8), height: 1.4)),
            if (session.config?.cardTest == true) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('pay_test'), style: const TextStyle(color: Color(0xFFFFC470), fontWeight: FontWeight.w700))),
            const SizedBox(height: 16),
            BusyButton(label: tr('pay_now_card'), color: Brand.green, onPressed: onPay),
          ]),
        ),
      );
}

/// Kuryer harakati jonli: masofa, tezlik, qolgan yo'l. Narx qat'iy, shuning uchun u o'zgarmaydi.
class _LiveMeter extends StatelessWidget {
  const _LiveMeter(this.o, this.m);
  final Order o;
  final Meter m;
  @override
  Widget build(BuildContext context) {
    Widget cell(String value, String label) => Expanded(child: Column(children: [Text(value, style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w800, fontSize: 17, fontFeatures: [FontFeature.tabularFigures()])), const SizedBox(height: 2), Text(label, textAlign: TextAlign.center, style: TextStyle(color: Brand.cream.withValues(alpha: .65), fontSize: 11.5))]));
    final arrived = o.status == 'arrived';
    return SuzaniBackground(
      radius: BorderRadius.circular(26),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(children: [
          Row(children: [
            const Icon(Icons.speed_rounded, color: Brand.cream, size: 18), const SizedBox(width: 8),
            Expanded(child: Text(tr(arrived ? 'courier_waits' : 'delivery_fee_short'), style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w700))),
            Text(sum(o.customerFee), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 12),
          ClipRRect(borderRadius: BorderRadius.circular(5), child: TweenAnimationBuilder<double>(tween: Tween(end: arrived ? 1.0 : (m.distanceM / (m.distanceM + (m.remainingM ?? o.estDistanceM) + 1)).clamp(0.0, 1.0)), duration: const Duration(milliseconds: 900), builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 7, color: const Color(0xFFF3C35B), backgroundColor: Colors.white.withValues(alpha: .16)))),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerRight, child: Text(tr('fixed_price_short'), style: TextStyle(color: Brand.cream.withValues(alpha: .75), fontSize: 12))),
          const SizedBox(height: 12),
          Row(children: [
            cell('${km(m.distanceM)} km', tr('driven')),
            if (arrived) cell(m.waitStartedAt == null ? '00:00' : mmss(DateTime.now().difference(m.waitStartedAt!)), tr('waiting')) else ...[cell('${m.speed} km/h', tr('speed')), cell(m.remainingM == null ? '–' : '${km(m.remainingM!)} km', tr('remaining'))],
          ]),
        ]),
      ),
    );
  }
}

/// Baholash: umumiy, har bir taom va kuryer alohida.
class ReviewSheet extends StatefulWidget {
  const ReviewSheet(this.order, {super.key});
  final Order order;
  @override
  State<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<ReviewSheet> {
  int _rating = 0;
  int _courier = 0;
  final _items = <int, int>{};
  final _comment = TextEditingController();
  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final r = await api.post('/orders/${widget.order.id}/review', {
      'rating': _rating, 'courier_rating': _courier == 0 ? null : _courier, 'comment': _comment.text.trim(),
      'items': [for (final e in _items.entries) {'item_id': e.key, 'rating': e.value}],
    });
    showMessage(tr('review_thanks'));
    if (mounted) Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final lines = {for (final l in o.items) if (l.itemId != null) l.itemId!: l};
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(children: [
        Text(tr('rate_title'), textAlign: TextAlign.center, style: display(27)),
        const SizedBox(height: 14),
        Stars(_rating, size: 46, onChanged: (v) => setState(() { _rating = v; for (final id in lines.keys) { _items[id] = v; } })),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          child: _rating == 0
              ? const SizedBox(width: double.infinity)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 16),
                  for (final e in lines.entries)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Expanded(child: Text(e.value.name, style: const TextStyle(fontWeight: FontWeight.w600))), Stars(_items[e.key] ?? 0, size: 25, onChanged: (v) => setState(() => _items[e.key] = v))])),
                  if (o.courier != null) ...[const Divider(height: 24), Row(children: [Expanded(child: Text('${tr('courier')}: ${o.courier!['name']}', style: const TextStyle(fontWeight: FontWeight.w600))), Stars(_courier, size: 25, onChanged: (v) => setState(() => _courier = v))])],
                  const SizedBox(height: 16),
                  TextField(controller: _comment, minLines: 2, maxLines: 5, maxLength: 1000, decoration: InputDecoration(hintText: tr('review_hint'), counterText: '')),
                  const SizedBox(height: 16),
                  BusyButton(label: tr('send'), onPressed: _send),
                ]),
        ),
      ]),
    );
  }
}
