import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'address.dart';
import 'item_sheet.dart';
import 'login.dart';
import 'menu.dart';
import 'order.dart';
import 'phone.dart';
import 'state.dart';

class CartPage extends StatefulWidget {
  const CartPage({super.key});
  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  String _type = 'delivery';
  Json? _address;
  final _comment = TextEditingController();
  final _change = TextEditingController();
  Json? _quote;
  ApiException? _quoteError;
  Timer? _debounce;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    cart.addListener(_requote);
    unawaited(_loadAddress());
  }

  @override
  void dispose() {
    cart.removeListener(_requote);
    _debounce?.cancel();
    _comment.dispose();
    _change.dispose();
    super.dispose();
  }

  Future<void> _loadAddress() async {
    if (session.signedIn) {
      try {
        final list = (await api.get('/addresses') as List).cast<Json>();
        if (list.isNotEmpty && mounted && _address == null) setState(() => _address = list.first);
      } on ApiException catch (_) {}
    }
    _requote();
  }

  /// Savat, tur yoki manzil o'zgarsa narx serverda qayta hisoblanadi.
  void _requote() {
    _debounce?.cancel();
    if (!mounted) return;
    setState(() {
      _quote = null;
      _quoteError = null;
    });
    if (!session.signedIn || cart.lines.isEmpty || (_type == 'delivery' && _address == null)) return;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final run = ++_run;
      try {
        final q = await api.post('/orders/quote', {'type': _type, 'items': _items, 'lat': _address?['lat'], 'lng': _address?['lng']}) as Json;
        if (mounted && run == _run) setState(() => _quote = q);
      } on ApiException catch (e) {
        if (mounted && run == _run) setState(() => _quoteError = e);
        if (e.code == 'item_unavailable') unawaited(loadMenu().then((_) {}, onError: (_) {}));
      }
    });
  }

  List<Json> get _items => cart.lines.map((l) => l.toJson()).toList();

  Future<void> _pickAddress() async {
    if (!await requireSignIn(context) || !mounted) return;
    final a = await push<Json>(context, const AddressesPage(pick: true));
    if (a != null && mounted) {
      _address = a;
      _requote();
    }
  }

  Future<void> _submit() async {
    if (!await requireSignIn(context) || !mounted) return;
    if (_type == 'delivery' && _address == null) return _pickAddress();
    if (session.me!['phone_verified'] != true) {
      await push(context, const PhonePage());
      if (!mounted || session.me!['phone_verified'] != true) return;
    }
    final q = _quote;
    if (q == null) {
      _requote();
      return;
    }
    final change = int.tryParse(_change.text.replaceAll(RegExp(r'\D'), ''));
    if (change != null && change < (q['total'] as int)) return showMessage(tr('change_too_small'));
    try {
      final o = Order(await api.post('/orders', {
        'client_key': cart.orderKey, 'type': _type, 'items': _items, 'comment': _comment.text.trim(), 'change_from': change, 'expected_items_total': q['items_total'],
        if (_type == 'delivery') ...{'address': _address!['address'], 'address_details': _address!['details'], 'lat': _address!['lat'], 'lng': _address!['lng']},
      }) as Json);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      cart.clear();
      unawaited(navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => OrderPage(id: o.id))));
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
        appBar: AppBar(title: Text(tr('cart'))),
        body: ListenableBuilder(
          listenable: Listenable.merge([cart, menu, session]),
          builder: (context, _) {
            if (cart.lines.isEmpty) return Empty(icon: Icons.shopping_bag_outlined, title: tr('cart_empty'), text: tr('cart_empty_text'));
            final q = _quote;
            final open = session.config?.open ?? true;
            final delivery = _type == 'delivery';
            final broken = cart.lines.any((l) => !l.available);
            final belowMin = q != null && (q['items_total'] as int) < (q['min_order'] as int);
            return Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  for (final l in cart.lines) _LineTile(l),
                  SectionTitle(tr('how_receive')),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 'delivery', icon: const Icon(Icons.delivery_dining_rounded), label: Text(tr('delivery'))),
                      ButtonSegment(value: 'pickup', icon: const Icon(Icons.storefront_rounded), label: Text(tr('pickup'))),
                    ],
                    selected: {_type},
                    onSelectionChanged: (s) {
                      _type = s.first;
                      _requote();
                    },
                  ),
                  const SizedBox(height: 12),
                  if (delivery)
                    Panel(
                      onTap: _pickAddress,
                      child: Row(children: [
                        const Icon(Icons.location_on_rounded, color: Brand.red),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _address == null
                              ? Text(tr('choose_address'), style: const TextStyle(fontWeight: FontWeight.w700))
                              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(_address!['address'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  if ((_address!['details'] as String).isNotEmpty) Text(_address!['details'] as String, style: const TextStyle(color: Brand.muted)),
                                ]),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ]),
                    )
                  else
                    Notice(tr('pickup_note', {'address': session.config?.address ?? ''}), icon: Icons.storefront_rounded, color: Brand.blue),
                  const SizedBox(height: 12),
                  TextField(controller: _comment, maxLength: 500, minLines: 1, maxLines: 3, decoration: InputDecoration(labelText: tr('order_comment'), counterText: '')),
                  if (delivery) ...[
                    const SizedBox(height: 12),
                    TextField(controller: _change, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('change_from'), hintText: '200 000', helperText: tr('change_help'))),
                  ],
                  const SizedBox(height: 16),
                  Panel(
                    child: Column(children: [
                      Pair(tr('items_total'), sum(q?['items_total'] as int? ?? cart.total)),
                      if (delivery && q != null) ...[
                        Pair(tr('delivery_estimate', {'km': km(q['est_distance_m'] as int)}), '≈ ${sum(q['est_fee'] as int)}'),
                        const Divider(height: 20),
                        Pair(tr('total'), '≈ ${sum(q['total'] as int)}', bold: true),
                        const SizedBox(height: 8),
                        Text(tr('meter_explain', {'max': sum(q['max_fee'] as int), 'free': Tariff(q['tariff'] as Json).waitFreeMin}), style: const TextStyle(color: Brand.muted, fontSize: 13, height: 1.4)),
                      ],
                      if (!delivery) Pair(tr('total'), sum(q?['total'] as int? ?? cart.total), bold: true),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Notice(tr('cash_only'), icon: Icons.payments_rounded, color: Brand.green),
                  if (q?['far'] == true) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(tr('far_note'), icon: Icons.route_rounded)),
                  if (!open) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(closedText(session.config), icon: Icons.schedule_rounded, color: Brand.red)),
                  if (broken) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(tr('remove_unavailable'), color: Brand.red)),
                  if (belowMin) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(tr('err_min_order', {'sum': digits(q['min_order'] as int)}), color: Brand.red)),
                  if (_quoteError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(_quoteError!.text, color: Brand.red)),
                ]),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: BusyButton(
                    label: !session.signedIn ? tr('sign_in_and_order') : delivery && _address == null ? tr('choose_address') : tr('place_order'),
                    onPressed: broken || !open || belowMin ? null : _submit,
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}

class _LineTile extends StatelessWidget {
  const _LineTile(this.line);
  final CartLine line;
  @override
  Widget build(BuildContext context) {
    final item = line.item;
    final sub = [line.variant?.name ?? '', ...line.addons.map((a) => '+ ${a.name}'), if (line.comment.isNotEmpty) '“${line.comment}”'].where((s) => s.isNotEmpty).join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FoodImage(item?.image, width: 64, height: 64),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item?.name ?? tr('item_removed'), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Brand.muted, fontSize: 13, height: 1.35)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Text(line.available ? sum(line.unitPrice * line.qty) : tr('sold_out'), style: TextStyle(fontWeight: FontWeight.w800, color: line.available ? Brand.ink : Brand.red))),
                QtyStepper(qty: line.qty, onChanged: (q) => cart.setQty(line, q)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
