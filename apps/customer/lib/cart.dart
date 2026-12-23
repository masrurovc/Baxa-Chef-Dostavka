import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'address.dart';
import 'cards.dart';
import 'item_page.dart';
import 'login.dart';
import 'menu.dart';
import 'order.dart';
import 'phone.dart';
import 'state.dart';

/// Savat bo'limi: tarkib, takliflar, manzil, promokod, bonus va yakuniy hisob.
class CartPage extends StatefulWidget {
  const CartPage({super.key});
  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  String _type = 'delivery';
  final _comment = TextEditingController();
  int? _change;
  String _promo = '';
  bool _card = false;
  bool _useBonus = false;
  Json? _quote;
  ApiException? _quoteError;
  Timer? _debounce;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    cart.addListener(_requote);
    address.addListener(_requote);
    session.addListener(_onSession);
    unawaited(Future.microtask(_requote));
  }

  bool _signed = session.signedIn;
  void _onSession() {
    if (_signed == session.signedIn) return;
    _signed = session.signedIn;
    _requote();
  }

  @override
  void dispose() {
    cart.removeListener(_requote);
    address.removeListener(_requote);
    session.removeListener(_onSession);
    _debounce?.cancel();
    _comment.dispose();
    super.dispose();
  }

  List<Json> get _items => cart.lines.map((l) => l.toJson()).toList();

  /// Savat, tur, manzil, promokod yoki bonus o'zgarsa narx serverda qayta hisoblanadi.
  void _requote() {
    _debounce?.cancel();
    if (!mounted) return;
    setState(() => _quoteError = null);
    if (!session.signedIn || cart.lines.isEmpty || (_type == 'delivery' && address.value == null)) {
      _run++;
      if (_quote != null) setState(() => _quote = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final run = ++_run;
      try {
        final q = await api.post('/orders/quote', {'type': _type, 'items': _items, 'lat': address.value?['lat'], 'lng': address.value?['lng'], 'promo_code': _promo, 'use_bonus': _useBonus}) as Json;
        if (!mounted || run != _run) return;
        setState(() {
          _quote = q;
          if (_change != null && _change! < (q['total'] as int)) _change = null;
        });
        if (q['promo_error'] != null) {
          showMessage(ApiException(q['promo_error'] as String).text);
          setState(() => _promo = '');
        }
      } on ApiException catch (e) {
        if (mounted && run == _run) setState(() { _quoteError = e; _quote = null; });
        if (e.code == 'item_unavailable') unawaited(loadMenu().then((_) {}, onError: (_) {}));
      }
    });
  }

  Future<void> _pickAddress() async {
    if (!await requireSignIn(context) || !mounted) return;
    final a = await push<Json>(context, const AddressesPage(pick: true));
    if (a != null) address.value = a;
  }

  Future<void> _enterPromo() async {
    if (!await requireSignIn(context) || !mounted) return;
    final code = await askText(context, tr('promo_code'), hint: 'BAXA10', keyboard: TextInputType.visiblePassword);
    if (code == null) return;
    _promo = code.toUpperCase();
    _requote();
  }

  Future<void> _submit() async {
    if (!await requireSignIn(context) || !mounted) return;
    if (_type == 'delivery' && address.value == null) return _pickAddress();
    if (session.me!['phone_verified'] != true) {
      await push(context, const PhonePage());
      if (!mounted || session.me!['phone_verified'] != true) return;
    }
    final q = _quote;
    if (q == null) return _requote();
    final a = address.value, card = _card && q['card'] == true;
    try {
      final o = Order(await api.post('/orders', {
        'client_key': cart.orderKey, 'type': _type, 'items': _items, 'comment': _comment.text.trim(), 'change_from': _type == 'delivery' && !card ? _change : null, 'payment_method': card ? 'card' : 'cash', 'expected_total': q['total'],
        'expected_items_total': q['items_total'], 'expected_food_total': q['food_total'], 'promo_code': _promo, 'use_bonus': _useBonus,
        if (_type == 'delivery') ...{'address': a!['address'], 'address_details': a['details'], 'lat': a['lat'], 'lng': a['lng']},
      }) as Json);
      if (!mounted) return;
      cart.clear();
      _comment.clear();
      setState(() { _promo = ''; _useBonus = false; _change = null; _quote = null; });
      unawaited(session.refreshMe());
      tab.value = 0;
      // Kartada bayram pul tushgandan keyin, buyurtma sahifasida to'lov ochiladi
      if (o.status != 'awaiting_payment') await showDialog<void>(context: context, barrierColor: Brand.maroon, builder: (_) => const _Placed());
      if (mounted) await push(context, OrderPage(id: o.id, pay: o.status == 'awaiting_payment'));
    } on ApiException catch (e) {
      if (e.code == 'price_changed' || e.code == 'item_unavailable') {
        await loadMenu();
        _requote();
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([cart, menu, session, address]),
          builder: (context, _) {
            if (cart.lines.isEmpty) return const _EmptyCart();
            final q = _quote;
            final open = session.config?.open ?? true;
            final delivery = _type == 'delivery';
            final broken = cart.lines.any((l) => !l.available);
            final itemsTotal = q?['items_total'] as int? ?? cart.total;
            final minOrder = q?['min_order'] as int? ?? session.config?.minOrder ?? 0;
            final left = minOrder - itemsTotal;
            final inCart = cart.lines.map((l) => l.item?.id).toSet();
            final offers = (menu.value?.items ?? const <MenuItem>[]).where((i) => i.available && !inCart.contains(i.id)).toList()..sort((a, b) => (a.simple ? 0 : 1).compareTo(b.simple ? 0 : 1));
            final a = address.value;
            return Column(children: [
              _Top(title: tr('cart'), trailing: TextButton(
                onPressed: () async {
                  if (await confirm(context, tr('cart_clear_q'), yes: tr('delete'), danger: true)) cart.clear();
                },
                child: Text(tr('cart_clear'), style: const TextStyle(color: Brand.cream)),
              )),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 24), children: [
                      _TypeSwitch(_type, onChanged: (t) { _type = t; _requote(); }),
                      const SizedBox(height: 16),
                      for (final l in cart.lines) _LineTile(l, key: ObjectKey(l)),
                      if (left > 0) _MinOrder(done: itemsTotal, need: minOrder),
                      if (offers.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(tr('add_more'), style: display(23)),
                        SizedBox(height: 118, child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(top: 12), itemCount: offers.length.clamp(0, 8), separatorBuilder: (_, _) => const SizedBox(width: 10), itemBuilder: (context, i) => _Offer(offers[i]))),
                      ],
                      const SizedBox(height: 22),
                      if (delivery)
                        _Tile(icon: Icons.location_on_rounded, title: a == null ? tr('choose_address') : a['address'] as String, text: a == null ? null : a['details'] as String, onTap: _pickAddress)
                      else
                        _Tile(icon: Icons.storefront_rounded, title: session.config?.address.isNotEmpty == true ? session.config!.address : session.config?.name ?? '', text: tr('pickup_short'), onTap: () => navigateTo(session.config!.lat, session.config!.lng)),
                      const SizedBox(height: 10),
                      _promo.isEmpty || q == null || q['discount'] == 0
                          ? _Tile(icon: Icons.local_offer_rounded, title: tr('promo_have'), onTap: _enterPromo)
                          : _Tile(icon: Icons.check_circle_rounded, color: Brand.green, title: '$_promo · −${sum(q['discount'] as int)}', text: tr('promo_applied'), trailing: const Icon(Icons.close_rounded), onTap: () { _promo = ''; _requote(); }),
                      if (q != null && (q['bonus_available'] as int) > 0) ...[
                        const SizedBox(height: 10),
                        _BonusSwitch(available: q['bonus_available'] as int, balance: q['bonus_balance'] as int, on: _useBonus, onChanged: (v) { setState(() => _useBonus = v); _requote(); }),
                      ],
                      const SizedBox(height: 10),
                      TextField(controller: _comment, maxLength: 500, minLines: 1, maxLines: 3, decoration: InputDecoration(hintText: tr('order_comment'), prefixIcon: const Icon(Icons.edit_note_rounded, color: Brand.red), counterText: '', border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: Brand.line)))),
                      const SizedBox(height: 18),
                      _PayMethod(card: _card && session.config?.card == true, enabled: session.config?.card ?? false, onChanged: (v) => setState(() => _card = v)),
                      if (delivery && q != null && !(_card && q['card'] == true)) ...[const SizedBox(height: 18), _Change(total: q['total'] as int, value: _change, onChanged: (v) => setState(() => _change = v))],
                      const SizedBox(height: 18),
                      _Receipt(q, itemsTotal: itemsTotal, delivery: delivery),
                      const SizedBox(height: 14),
                      Row(children: [SvgIcon(_card ? 'card' : 'cash', color: Brand.green), const SizedBox(width: 10), Expanded(child: Text(tr(_card ? 'card_note' : delivery ? 'cash_courier' : 'cash_pickup'), style: const TextStyle(color: Brand.green, fontWeight: FontWeight.w600, height: 1.35)))]),
                      if (q?['far'] == true) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(tr('far_note'), icon: Icons.route_rounded)),
                      if (!open) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(closedText(session.config), icon: Icons.schedule_rounded, color: Brand.red)),
                      if (broken) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(tr('remove_unavailable'), color: Brand.red)),
                      if (_quoteError != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_quoteError!.text, color: Brand.red)),
                    ]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 688),
                    child: BusyButton(
                      label: !session.signedIn ? tr('sign_in_and_order') : delivery && a == null ? tr('choose_address') : q == null ? tr('calculating') : '${tr(_card ? 'pay_and_order' : 'place_order')} · ${sum(q['total'] as int)}',
                      onPressed: broken || !open || left > 0 || (session.signedIn && q == null && !(delivery && a == null)) ? null : _submit,
                    ),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}

class _Top extends StatelessWidget {
  const _Top({required this.title, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => SuzaniBackground(
        radius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: Padding(padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 16, 10, 18), child: Row(children: [Expanded(child: Text(title, style: display(28, color: Brand.cream))), ?trailing])),
      );
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();
  @override
  Widget build(BuildContext context) => Column(children: [
        _Top(title: tr('cart')),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(children: [
                const Opacity(opacity: .9, child: PlateArt(seed: 0, width: 190, height: 190, background: false)),
                const SizedBox(height: 22),
                Text(tr('cart_empty'), style: display(26)),
                const SizedBox(height: 8),
                Text(tr('cart_empty_text'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted, fontSize: 15.5, height: 1.4)),
                const SizedBox(height: 24),
                FilledButton(onPressed: () => tab.value = 0, child: Text(tr('to_menu'))),
              ]),
            ),
          ),
        ),
      ]);
}

/// Yetkazish yoki olib ketish: tanlov silliq siljiydi.
class _TypeSwitch extends StatelessWidget {
  const _TypeSwitch(this.type, {required this.onChanged});
  final String type;
  final void Function(String) onChanged;
  @override
  Widget build(BuildContext context) => Container(
        height: 56, padding: const EdgeInsets.all(5), decoration: BoxDecoration(color: const Color(0xFFF0E6D2), borderRadius: BorderRadius.circular(20)),
        child: Stack(children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic, alignment: type == 'delivery' ? Alignment.centerLeft : Alignment.centerRight,
            child: FractionallySizedBox(widthFactor: .5, child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: softShadow))),
          ),
          Row(children: [
            for (final (t, icon) in [('delivery', Icons.delivery_dining_rounded), ('pickup', Icons.storefront_rounded)])
              Expanded(
                child: Pressable(
                  label: tr(t), onTap: () => onChanged(t),
                  child: SizedBox(height: 46, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 20, color: t == type ? Brand.red : Brand.muted), const SizedBox(width: 8), Text(tr(t), style: TextStyle(fontWeight: FontWeight.w700, color: t == type ? Brand.ink : Brand.muted))])),
                ),
              ),
          ]),
        ]),
      );
}

class _LineTile extends StatelessWidget {
  const _LineTile(this.line, {super.key});
  final CartLine line;
  @override
  Widget build(BuildContext context) {
    final item = line.item;
    final sub = [line.variant?.name ?? '', ...line.addons.map((a) => '+ ${a.name}'), if (line.comment.isNotEmpty) '“${line.comment}”'].where((s) => s.isNotEmpty).join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ObjectKey(line), direction: DismissDirection.endToStart, onDismissed: (_) => cart.setQty(line, 0),
        background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 26), decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(24)), child: const Icon(Icons.delete_rounded, color: Colors.white)),
        child: Container(
          padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: softShadow),
          child: Row(children: [
            FoodImage(item?.image, width: 84, height: 84, radius: 18, seed: item?.id ?? 0),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item?.name ?? tr('item_removed'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.2)),
                if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.muted, fontSize: 13, height: 1.3))),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: line.available ? CountUp(line.unitPrice * line.qty, format: sum, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)) : Text(tr('sold_out'), style: const TextStyle(color: Brand.red, fontWeight: FontWeight.w800))),
                  QtyStepper(qty: line.qty, small: true, onChanged: (q) => cart.setQty(line, q)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MinOrder extends StatelessWidget {
  const _MinOrder({required this.done, required this.need});
  final int done;
  final int need;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: const Color(0xFFF6E8C8), borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('min_left', {'sum': sum(need - done)}), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(tween: Tween(end: done / need), duration: const Duration(milliseconds: 400), builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 8, color: Brand.gold, backgroundColor: Colors.white))),
        ]),
      );
}

class _Offer extends StatefulWidget {
  const _Offer(this.item);
  final MenuItem item;
  @override
  State<_Offer> createState() => _OfferState();
}

class _OfferState extends State<_Offer> {
  final _image = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    return Pressable(
      label: i.name, onTap: () => openItem(context, i, 'offer'),
      child: Container(
        width: 232, padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: Brand.line)),
        child: Row(children: [
          Hero(tag: 'offer-${i.id}', child: FoodImage(i.image, key: _image, width: 72, height: 84, radius: 16, seed: i.id)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.2)), const SizedBox(height: 4), Text(sum(i.minPrice), style: const TextStyle(fontWeight: FontWeight.w800, color: Brand.red, fontSize: 13.5))])),
          Pressable(scale: .82, label: '${tr('add')}: ${i.name}', onTap: () => quickAdd(context, _image.currentContext!, i, 'offer'), child: Container(width: 36, height: 36, decoration: const BoxDecoration(color: Color(0xFFFBE3DD), shape: BoxShape.circle), child: const Icon(Icons.add_rounded, color: Brand.red, size: 20))),
        ]),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.onTap, this.text, this.trailing, this.color = Brand.red});
  final IconData icon;
  final String title;
  final String? text;
  final Widget? trailing;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pressable(
        label: title, onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: Brand.line)),
          child: Row(children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: color.withValues(alpha: .1), shape: BoxShape.circle), child: Icon(icon, color: color, size: 21)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.25)), if ((text ?? '').isNotEmpty) Text(text!, style: const TextStyle(color: Brand.muted, fontSize: 13, height: 1.3))])),
            trailing ?? const Icon(Icons.chevron_right_rounded, color: Brand.muted),
          ]),
        ),
      );
}

class _BonusSwitch extends StatelessWidget {
  const _BonusSwitch({required this.available, required this.balance, required this.on, required this.onChanged});
  final int available;
  final int balance;
  final bool on;
  final void Function(bool) onChanged;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 260), padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(gradient: LinearGradient(colors: on ? const [Color(0xFFD9A84E), Color(0xFF9C7026)] : const [Color(0xFFFBF1DA), Color(0xFFF6E8C8)]), borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          Icon(Icons.workspace_premium_rounded, color: on ? Colors.white : Brand.gold, size: 30),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('bonus_use', {'sum': sum(available)}), style: TextStyle(fontWeight: FontWeight.w800, color: on ? Colors.white : Brand.ink)), Text(tr('bonus_n', {'n': digits(balance)}), style: TextStyle(fontSize: 13, color: on ? Colors.white : Brand.muted))])),
          Switch(value: on, activeTrackColor: Brand.maroon, activeThumbColor: Colors.white, onChanged: onChanged),
        ]),
      );
}

class _Change extends StatelessWidget {
  const _Change({required this.total, required this.value, required this.onChanged});
  final int total;
  final int? value;
  final void Function(int?) onChanged;
  @override
  Widget build(BuildContext context) {
    final options = {for (final step in [50000, 100000, 200000]) (total / step).ceil() * step}.where((v) => v > total).toList()..sort();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('change_from'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in <int?>[null, ...options])
          Pressable(
            onTap: () => onChanged(v),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(color: v == value ? Brand.maroon : Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: v == value ? Brand.maroon : Brand.line)),
              child: Text(v == null ? tr('change_none') : sum(v), style: TextStyle(fontWeight: FontWeight.w700, color: v == value ? Brand.cream : Brand.ink)),
            ),
          ),
      ]),
    ]);
  }
}

/// To'lov usuli. Bank hali ulanmagan bo'lsa, karta "tez orada" deb turadi va bosilmaydi.
class _PayMethod extends StatelessWidget {
  const _PayMethod({required this.card, required this.enabled, required this.onChanged});
  final bool card;
  final bool enabled;
  final void Function(bool) onChanged;
  @override
  Widget build(BuildContext context) {
    Widget tile(String icon, String title, String text, bool on, VoidCallback? tap) => Expanded(
          child: Pressable(
            label: title, onTap: tap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220), height: 112, padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: on ? Colors.white : tap == null ? const Color(0xFFF3EBD9) : Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: on ? Brand.red : Brand.line, width: on ? 2 : 1), boxShadow: on ? softShadow : null),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [SvgIcon(icon, size: 28, color: on ? Brand.red : Brand.muted), const Spacer(), if (on) Container(width: 22, height: 22, decoration: const BoxDecoration(color: Brand.red, shape: BoxShape.circle), child: const Center(child: SvgIcon('check', size: 15, color: Colors.white)))]),
                const Spacer(),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: tap == null ? Brand.muted : Brand.ink)),
                Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.muted, fontSize: 12.5)),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('payment_method'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 10),
      Row(children: [
        tile('cash', tr('pay_cash'), tr('pay_cash_text'), !card, () => onChanged(false)),
        const SizedBox(width: 10),
        tile('card', tr('pay_card'), tr(enabled ? 'pay_card_text' : 'soon'), card, enabled ? () => onChanged(true) : null),
      ]),
    ]);
  }
}

/// Yakuniy hisob chek ko'rinishida.
class _Receipt extends StatelessWidget {
  const _Receipt(this.q, {required this.itemsTotal, required this.delivery});
  final Json? q;
  final int itemsTotal;
  final bool delivery;
  @override
  Widget build(BuildContext context) {
    final q = this.q;
    return PhysicalShape(
      clipper: const _Zigzag(), color: Colors.white, elevation: 3, shadowColor: const Color(0x44401A10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240), alignment: Alignment.topCenter,
          child: Column(children: [
            Pair(tr('items_total'), sum(itemsTotal)),
            if (q != null && (q['discount'] as int) > 0) Pair(tr('discount'), '−${sum(q['discount'] as int)}', color: Brand.green),
            if (q != null && (q['bonus_used'] as int) > 0) Pair(tr('bonus'), '−${sum(q['bonus_used'] as int)}', color: Brand.gold),
            if (delivery && q != null) Pair(tr('delivery_estimate', {'km': km(q['est_distance_m'] as int)}), sum(q['customer_fee'] as int)),
            const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: _Dashes()),
            Row(children: [Expanded(child: Text(tr('total'), style: display(24))), CountUp(q?['total'] as int? ?? itemsTotal, format: sum, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: Brand.red))]),
            if (q != null && (q['bonus_earn'] as int) > 0) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [const Icon(Icons.workspace_premium_rounded, color: Brand.gold, size: 18), const SizedBox(width: 6), Expanded(child: Text(tr('bonus_will', {'sum': sum(q['bonus_earn'] as int)}), style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w700, fontSize: 13)))])),
            if (delivery && q != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('fixed_price_note'), style: const TextStyle(color: Brand.muted, fontSize: 12.5, height: 1.4))),
          ]),
        ),
      ),
    );
  }
}

class _Dashes extends StatelessWidget {
  const _Dashes();
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (var i = 0; i < box.maxWidth / 9; i++) Container(width: 4, height: 1.5, color: const Color(0xFFDCCDB2))]));
}

class _Zigzag extends CustomClipper<Path> {
  const _Zigzag();
  @override
  Path getClip(Size s) {
    final p = Path()..addRRect(RRect.fromLTRBAndCorners(0, 0, s.width, s.height - 9, topLeft: const Radius.circular(24), topRight: const Radius.circular(24)));
    final n = (s.width / 14).round(), w = s.width / n;
    final z = Path()..moveTo(0, s.height - 9);
    for (var i = 0; i < n; i++) {
      z..lineTo(w * (i + .5), s.height)..lineTo(w * (i + 1), s.height - 9);
    }
    return Path.combine(PathOperation.union, p, z..close());
  }

  @override
  bool shouldReclip(_Zigzag old) => false;
}

/// Buyurtma ketgandagi qisqa bayram: lagan aylanib ochiladi va belgi chiqadi.
class _Placed extends StatefulWidget {
  const _Placed();
  @override
  State<_Placed> createState() => _PlacedState();
}

class _PlacedState extends State<_Placed> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    await _c.forward();
    await Future<void>.delayed(const Duration(milliseconds: 750));
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final a = Curves.easeOutBack.transform((_c.value / .6).clamp(0, 1));
                final b = Curves.elasticOut.transform(((_c.value - .4) / .6).clamp(0, 1));
                return Stack(alignment: Alignment.center, children: [
                  Transform.rotate(angle: (1 - a) * 2.4, child: Transform.scale(scale: a, child: const PlateArt(seed: 0, width: 210, height: 210, background: false))),
                  Transform.scale(scale: b, child: Container(width: 84, height: 84, decoration: BoxDecoration(color: Brand.green, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 5)), child: const Icon(Icons.check_rounded, color: Colors.white, size: 46))),
                ]);
              },
            ),
            const SizedBox(height: 26),
            Text(tr('order_placed'), textAlign: TextAlign.center, style: display(30, color: Brand.cream)),
            const SizedBox(height: 8),
            Text(tr('cs_new'), textAlign: TextAlign.center, style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontSize: 16)),
          ]),
        ),
      );
}
