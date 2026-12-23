import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'chats.dart';
import 'finance.dart';
import 'store.dart';

/// Buyurtma tafsiloti va shu bosqichdagi amallar.
class OrderPage extends StatefulWidget {
  const OrderPage(this.store, {super.key, required this.id});
  final DeskStore? store;
  final String id;
  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> {
  Order? _order;
  List<Json> _events = [];
  Json? _flags;
  ApiException? _error;
  late final StreamSubscription<LiveEvent> _sub;

  @override
  void initState() {
    super.initState();
    _order = widget.store?.find(widget.id);
    _sub = session.live.events.listen((e) {
      if (e.type == 'ready' || (e.type == 'order' && (e.data as Json)['id'] == widget.id)) unawaited(_load());
      if (e.type == 'meter' && (e.data as Json)['order_id'] == widget.id && _order != null) setState(() => _order = _order!.withMeter(e.data as Json));
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await api.get('/desk/orders/${widget.id}') as Json;
      if (!mounted) return;
      setState(() {
        _order = Order(j);
        _events = (j['events'] as List).cast<Json>();
        _flags = j['trip_flags'] as Json?;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _act(String action, [Json body = const {}]) async {
    final path = '/desk/orders/${widget.id}/$action';
    final o = widget.store != null ? await widget.store!.act(widget.id, action, body) : Order(await api.post(path, body) as Json);
    if (mounted) setState(() => _order = o);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    if (o == null) return Scaffold(appBar: AppBar(), body: _error == null ? const Center(child: CircularProgressIndicator()) : Empty(icon: Icons.cloud_off_rounded, title: _error!.text));
    final actions = _actions(o);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('order_n', {'n': o.number})),
        actions: [
          if (isOwner && o.byCard && {'completed', 'failed', 'no_show'}.contains(o.status) && o.total > o.refunded + o.refunding) TextButton(onPressed: () => _refund(o), child: Text(tr('refund_card'), style: const TextStyle(color: Brand.cream))),
          if ({'preparing', 'ready'}.contains(o.status) && o.courierState != 'paid')
            PopupMenuButton<String>(
              onSelected: (v) => v == 'cancel' ? _cancel() : _assign(o),
              itemBuilder: (_) => [
                if (!o.isPickup) PopupMenuItem(value: 'assign', child: Text(tr(o.courier == null ? 'assign_courier' : 'change_courier'))),
                PopupMenuItem(value: 'cancel', child: Text(tr('cancel_order'))),
              ],
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.all(16), children: _content(o)),
            ),
          ),
        ),
        if (actions.isNotEmpty)
          SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: Column(mainAxisSize: MainAxisSize.min, spacing: 10, children: actions)),
              ),
            ),
          ),
      ]),
    );
  }

  List<Widget> _content(Order o) {
    final c = o.customer!;
    final courier = o.courier;
    final dispute = o.dispute;
    final phone = c['phone'] as String? ?? '';
    final config = session.config;
    return [
      Row(children: [StatusChip(o.status), const SizedBox(width: 10), Expanded(child: Text(o.isPickup ? tr('pickup') : tr('delivery'), style: const TextStyle(fontWeight: FontWeight.w700))), Text(dateTimeText(o.createdAt), style: const TextStyle(color: Brand.muted))]),
      if (o.callHints.isNotEmpty) ...[
        const SizedBox(height: 14),
        Notice('${tr(o.isPickup ? 'call_must' : 'call_advised')}\n${o.callHints.map((h) => '– ${tr('hint_$h')}').join('\n')}', icon: Icons.call_rounded),
      ],
      if (o.review != null) ...[const SizedBox(height: 14), Panel(child: Row(children: [Expanded(child: Text((o.review!['comment'] as String).isEmpty ? tr('reviews') : '“${o.review!['comment']}”')), Stars(o.review!['rating'] as int)]))],
      if (dispute != null) ...[const SizedBox(height: 14), _Dispute(dispute)],
      const SizedBox(height: 14),
      Panel(
        child: Column(children: [
          OrderLines(o.items),
          if (o.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Notice(o.comment, icon: Icons.chat_bubble_outline_rounded)),
          const Divider(height: 24),
          if (o.discount > 0) Pair('${tr('discount')} ${o.promoCode ?? ''}', '−${sum(o.discount)}', color: Brand.green),
          if (o.bonusUsed > 0) Pair(tr('bonus'), '−${sum(o.bonusUsed)}', color: Brand.gold),
          if (!o.isPickup) Pair(tr('customer_pays_delivery'), sum(o.customerFee)),
          if (o.byCard)
            Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [const SvgIcon('card', color: Brand.blue), const SizedBox(width: 8), Expanded(child: Text(tr('paid_by_card'), style: const TextStyle(color: Brand.blue, fontWeight: FontWeight.w800))), Text(sum(o.total), style: const TextStyle(color: Brand.blue, fontSize: 17, fontWeight: FontWeight.w800))]))
          else
            Pair(tr(o.isPickup ? 'take_from_customer' : 'take_from_courier'), sum(o.foodTotal), bold: true, color: Brand.red),
          if (o.refunded + o.refunding > 0) Pair(tr(o.refunding > 0 ? 'refund_pending_short' : 'refunded_short'), '−${sum(o.refunded + o.refunding)}', color: Brand.amber),
          if (o.changeFrom != null && !o.byCard) Pair(tr('change_from_short'), sum(o.changeFrom!)),
        ]),
      ),
      const SizedBox(height: 14),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c['name'] as String, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text(tr('customer_stats', {'ok': c['completed_count'], 'refused': c['refused_count'], 'noshow': c['no_show_count']}), style: const TextStyle(color: Brand.muted)),
          if ((c['staff_note'] as String).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(c['staff_note'] as String, style: const TextStyle(color: Brand.amber, fontWeight: FontWeight.w600))),
          const SizedBox(height: 12),
          CustomerContacts(id: c['id'] as String, name: c['name'] as String, phone: phone, username: c['telegram_username'] as String?),
        ]),
      ),
      if (!o.isPickup) ...[
        const SizedBox(height: 14),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.location_on_rounded, color: Brand.red),
              const SizedBox(width: 10),
              Expanded(child: Text([o.address, o.details, '${km(o.estDistanceM)} km'].where((s) => s.isNotEmpty).join('\n'), style: const TextStyle(height: 1.4))),
            ]),
            if (o.lat != null && config != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 240,
                  child: BaxaMap(
                    car: o.active && o.meter?.lat != null ? LatLng(o.meter!.lat!, o.meter!.lng!) : null, center: LatLng(o.lat!, o.lng!), fit: [LatLng(config.lat, config.lng), LatLng(o.lat!, o.lng!)],
                    markers: [
                      pin(LatLng(config.lat, config.lng), Icons.storefront_rounded, Brand.maroon),
                      pin(LatLng(o.lat!, o.lng!), Icons.home_rounded, Brand.green),
                    ],
                  ),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        Panel(
          child: Row(children: [
            const Icon(Icons.delivery_dining_rounded, color: Brand.maroon, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: courier == null
                  ? Text(o.courierState == 'searching' ? tr('ct_searching') : tr('no_courier_yet'))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(courier['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text([courier['transport'], courier['plate']].where((s) => s != '').join(' · '), style: const TextStyle(color: Brand.muted)),
                    ]),
            ),
            if (courier != null && courier['phone'] != '') IconButton.filled(tooltip: tr('call'), onPressed: () => callPhone(courier['phone'] as String), icon: const Icon(Icons.call_rounded)),
          ]),
        ),
        if (o.meter != null) ...[
          const SizedBox(height: 14),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(tr('taximeter'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                TextButton.icon(onPressed: () => push(context, TaximeterLogPage(o)), icon: const SvgIcon('log', size: 18, color: Brand.red), label: Text(tr('taximeter_log'))),
              ]),
              const SizedBox(height: 6),
              Pair(tr('meter_distance', {'km': km(o.meter!.distanceM)}), sum(o.meter!.distanceFare)),
              if (o.meter!.waitingFare > 0) Pair(tr('meter_waiting', {'n': o.meter!.waitingMin}), sum(o.meter!.waitingFare)),
              for (final b in o.courierBonuses) Pair('${tr('bonus')}: ${b['name']}', sum(b['amount'] as int)),
              Pair(tr('courier_fee'), sum(o.fee), bold: true),
              Pair(tr(o.customerFee < o.fee ? 'restaurant_adds' : 'restaurant_keeps'), signed(o.customerFee - o.fee), color: o.customerFee < o.fee ? Brand.red : Brand.green),
              const Divider(height: 18),
              Pair(tr('meter_estimated'), '${km(o.estDistanceM)} km · ${sum(o.estFee)}'),
              Pair(tr('speed'), '${o.meter!.speed} km/h'),
              Pair(tr('max_speed'), '${o.meter!.maxSpeed} km/h', color: o.meter!.overspeed > 0 ? Brand.red : null),
              if (o.meter!.capped) Text(tr('flag_capped'), style: const TextStyle(color: Brand.amber, fontWeight: FontWeight.w600)),
              if (o.meter!.estimated) Text(tr('flag_estimated'), style: const TextStyle(color: Brand.amber, fontWeight: FontWeight.w600)),
              if (_flags != null && (_flags!['mocked'] as int) > 0) Text(tr('flag_mocked', {'n': _flags!['mocked']}), style: const TextStyle(color: Brand.red, fontWeight: FontWeight.w700)),
              if (_flags?['arrived_far'] == true) Text(tr('flag_far'), style: const TextStyle(color: Brand.amber, fontWeight: FontWeight.w600)),
            ]),
          ),
        ],
      ],
      if (_events.isNotEmpty) ...[
        SectionTitle(tr('history')),
        for (final e in _events)
          Pair('${hhmm(DateTime.parse(e['created_at'] as String))}  ${tr('ev_${e['event']}')}', [(e['actor'] as String).split(':').last, if (e['note'] != '') e['note']].join(' · ')),
      ],
    ];
  }

  List<Widget> _actions(Order o) => switch (o.status) {
        'new' => [
            Row(children: [
              Expanded(child: BusyButton(key: const ValueKey('reject'), label: tr('reject'), outlined: true, color: Brand.red, onPressed: _reject)),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: BusyButton(key: const ValueKey('accept'), label: tr('accept'), icon: Icons.check_rounded, color: Brand.green, onPressed: () => _accept(o))),
            ]),
          ],
        'preparing' => [BusyButton(key: const ValueKey('ready'), label: tr('mark_ready'), icon: Icons.room_service_rounded, onPressed: () => _act('ready'))],
        'ready' when o.isPickup => [
            Row(children: [
              Expanded(child: BusyButton(key: const ValueKey('noshow'), label: tr('did_not_come'), outlined: true, color: Brand.red, onPressed: () async {
                if (await confirm(context, tr('did_not_come_q'), danger: true)) await _act('pickup', {'came': false});
              })),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: BusyButton(key: const ValueKey('came'), label: tr(o.byCard ? 'given' : 'paid_and_given'), icon: o.byCard ? Icons.check_circle_rounded : Icons.payments_rounded, color: Brand.green, onPressed: () => _act('pickup', {'came': true}))),
            ]),
          ],
        'ready' when o.courierState == 'at_restaurant' => [
            BusyButton(key: const ValueKey('handover'), label: o.byCard ? tr('handover_card') : tr('handover', {'sum': sum(o.foodTotal)}), icon: o.byCard ? Icons.shopping_bag_rounded : Icons.payments_rounded, color: Brand.green, onPressed: () async {
              if (await confirm(context, o.byCard ? tr('handover_card_q', {'name': o.courier?['name']}) : tr('handover_q', {'sum': sum(o.foodTotal), 'name': o.courier?['name']}), yes: tr(o.byCard ? 'confirm' : 'handover_yes'))) await _act('handover');
            }),
          ],
        'ready' when o.courierState == 'searching' => [BusyButton(key: const ValueKey('assign'), label: tr('assign_courier'), icon: Icons.person_add_alt_rounded, outlined: true, onPressed: () => _assign(o))],
        'disputed' when isOwner => [BusyButton(key: const ValueKey('resolve'), label: tr('resolve_dispute'), icon: Icons.gavel_rounded, onPressed: () => _resolve(o))],
        'disputed' => [Notice(tr('owner_resolves'))],
        _ => const [],
      };

  /// Kartaga qaytarish. Kalit oyna ochilganda yaratiladi: takror yuborilsa ham pul bir marta qaytadi.
  Future<void> _refund(Order o) async {
    final key = newUuid(), left = o.total - o.refunded - o.refunding;
    final text = await askText(context, tr('refund_card_q', {'sum': sum(left)}), initial: digits(left), keyboard: TextInputType.number);
    final amount = int.tryParse((text ?? '').replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (amount > 0) await guard(() => _act('refund', {'amount': amount, 'client_key': key}));
  }

  Future<void> _accept(Order o) async {
    final r = await showDialog<(int, bool)>(context: context, builder: (_) => _AcceptDialog(o));
    if (r != null) await _act('accept', {'prep_minutes': r.$1, 'called': r.$2});
  }

  Future<void> _reject() async {
    final reason = await askText(context, tr('reject_why'), options: [tr('reject_sold_out'), tr('reject_busy'), tr('reject_far'), tr('reject_no_answer')]);
    if (reason != null) await _act('reject', {'reason': reason});
  }

  Future<void> _cancel() async {
    final reason = await askText(context, tr('cancel_why'), options: [tr('reject_sold_out'), tr('cancel_customer_asked'), tr('cancel_no_courier')]);
    if (reason != null) await guard(() => _act('cancel', {'reason': reason}));
  }

  Future<void> _assign(Order o) async {
    final picked = await showModalBottomSheet<String>(context: context, builder: (_) => _CourierSheet(o));
    if (picked != null) await guard(() => _act('assign', {'courier_id': picked == 'search' ? null : picked}));
  }

  Future<void> _resolve(Order o) async {
    final r = await showDialog<Json>(context: context, builder: (_) => _ResolveDialog(o));
    if (r != null) await _act('resolve', r);
  }
}

/// Telefon, Telegram profili va ichki yozishma: bitta qatorda.
class CustomerContacts extends StatelessWidget {
  const CustomerContacts({super.key, required this.id, required this.name, required this.phone, required this.username});
  final String id;
  final String name;
  final String phone;
  final String? username;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        if (phone.isNotEmpty) FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size(0, 44)), onPressed: () => callPhone(phone), icon: const Icon(Icons.call_rounded, size: 18), label: Text(phoneText(phone))),
        if (username != null || phone.isNotEmpty) OutlinedButton.icon(onPressed: () => openTelegramProfile(username: username, phone: phone), icon: const Icon(Icons.send_rounded, size: 18), label: Text(username == null ? 'Telegram' : '@$username')),
        OutlinedButton.icon(onPressed: () => push(context, ChatPage(userId: id, name: name)), icon: const Icon(Icons.chat_rounded, size: 18), label: Text(tr('write'))),
      ]);
}

class _Dispute extends StatelessWidget {
  const _Dispute(this.d);
  final Json d;
  @override
  Widget build(BuildContext context) {
    final open = d['status'] == 'open';
    return Notice(
      [
        '${tr('dispute')}: ${tr('reason_${d['reason']}')}',
        if (d['note'] != '') '“${d['note']}”',
        if (!open) '${tr('decision_${d['decision']}')}${d['decision'] == 'refund' ? ': ${sum(d['refund_amount'] as int)}' : ''}',
        if (d['owner_note'] != '') d['owner_note'],
      ].join('\n'),
      icon: Icons.gavel_rounded, color: open ? Brand.red : Brand.blue,
    );
  }
}

class _AcceptDialog extends StatefulWidget {
  const _AcceptDialog(this.o);
  final Order o;
  @override
  State<_AcceptDialog> createState() => _AcceptDialogState();
}

class _AcceptDialogState extends State<_AcceptDialog> {
  int _minutes = 30;
  bool _called = false;
  @override
  Widget build(BuildContext context) {
    final must = widget.o.isPickup;
    return AlertDialog(
      title: Text(tr('accept_title')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('prep_time'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final m in [10, 15, 20, 30, 45, 60, 90])
            ChoiceChip(label: Text('$m'), showCheckmark: false, labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _minutes == m ? Colors.white : Brand.ink), selected: _minutes == m, onSelected: (_) => setState(() => _minutes = m)),
        ]),
        const SizedBox(height: 10),
        CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _called, onChanged: (v) => setState(() => _called = v!), title: Text(tr('called_customer')), subtitle: must ? Text(tr('called_required')) : null),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(90, 44), backgroundColor: Brand.green), onPressed: must && !_called ? null : () => Navigator.pop(context, (_minutes, _called)), child: Text(tr('accept'))),
      ],
    );
  }
}

class _CourierSheet extends StatelessWidget {
  const _CourierSheet(this.o);
  final Order o;
  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
        load: () async => (await api.get('/desk/couriers') as List).cast<Json>(),
        builder: (context, list, _) => ListView(padding: const EdgeInsets.only(bottom: 20), children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10), child: Text(tr('assign_courier'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          if (o.courier != null) ListTile(leading: const Icon(Icons.search_rounded, color: Brand.red), title: Text(tr('search_again')), onTap: () => Navigator.pop(context, 'search')),
          if (list.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tr('no_couriers'))),
          for (final c in list)
            ListTile(
              enabled: c['busy_number'] == null && c['id'] != o.courier?['id'],
              leading: Icon(Icons.circle, size: 14, color: c['online'] == true ? Brand.green : Brand.muted),
              title: Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(c['busy_number'] != null ? tr('busy_with', {'n': c['busy_number']}) : tr(c['online'] == true ? 'online' : 'offline')),
              onTap: () => Navigator.pop(context, c['id'] as String),
            ),
        ]),
      );
}

class _ResolveDialog extends StatefulWidget {
  const _ResolveDialog(this.o);
  final Order o;
  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  String _decision = 'refund';
  late final _amount = TextEditingController(text: '${widget.o.payRestaurant + widget.o.fee}');
  final _back = TextEditingController(text: '0');
  final _note = TextEditingController();
  @override
  void dispose() {
    _amount.dispose();
    _back.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('resolve_dispute')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pair(tr('courier_paid'), sum(widget.o.payRestaurant)),
            Pair(tr('courier_fee'), sum(widget.o.fee)),
            if (widget.o.byCard) Pair(tr('paid_by_card'), sum(widget.o.total)),
            RadioGroup<String>(
              groupValue: _decision,
              onChanged: (v) => setState(() => _decision = v!),
              child: Column(children: [for (final d in ['refund', 'no_refund', 'delivered']) RadioListTile(value: d, contentPadding: EdgeInsets.zero, title: Text(tr('decision_$d')), subtitle: Text(tr('decision_${d}_text')))]),
            ),
            if (_decision == 'refund') TextField(controller: _amount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('refund_amount'))),
            if (_decision != 'delivered' && widget.o.byCard) Padding(padding: const EdgeInsets.only(top: 10), child: TextField(controller: _back, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('refund_customer')))),
            const SizedBox(height: 10),
            TextField(controller: _note, maxLength: 500, decoration: InputDecoration(labelText: tr('note_for_courier'), counterText: '')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () => Navigator.pop(context, <String, dynamic>{'decision': _decision, 'refund_amount': int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0, 'customer_refund': widget.o.byCard && _decision != 'delivered' ? int.tryParse(_back.text.replaceAll(RegExp(r'\D'), '')) ?? 0 : 0, 'note': _note.text.trim()}),
            child: Text(tr('confirm')),
          ),
        ],
      );
}
