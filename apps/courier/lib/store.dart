import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'tracker.dart';

final session = Session(packageName: 'uz.baxachef.courier', mePath: '/staff/me');
Api get api => session.api;

/// Kuryerning joriy holati: faol buyurtma va takliflar. Server yagona haqiqat manbai.
class CourierStore extends ChangeNotifier {
  CourierStore() {
    _sub = session.live.events.listen(_onEvent);
    unawaited(reload());
  }
  late final StreamSubscription<LiveEvent> _sub;
  final alarm = Alarm();
  final tracker = Tracker();
  Order? active;
  Tariff? tariff;
  List<Offer> offers = [];
  bool loaded = false;
  ApiException? error;

  bool get online => session.me?['online'] == true;

  @override
  void dispose() {
    unawaited(_sub.cancel());
    alarm.dispose();
    tracker.dispose();
    super.dispose();
  }

  Future<void> reload() async {
    try {
      final s = await api.get('/courier/state') as Json;
      active = s['active'] == null ? null : Order(s['active'] as Json);
      offers = (s['offers'] as List).cast<Json>().map(Offer.new).toList();
      tariff = s['tariff'] == null ? null : Tariff(s['tariff'] as Json);
      loaded = true;
      error = null;
      await session.updateMe(s['me'] as Json);
    } on ApiException catch (e) {
      error = e;
    }
    _sync();
  }

  void _onEvent(LiveEvent e) {
    switch (e.type) {
      case 'ready':
        unawaited(reload());
      case 'offer':
        final o = Offer(e.data as Json);
        final known = offers.any((x) => x.id == o.id);
        offers = [...offers.where((x) => x.id != o.id), o];
        if (online && active == null) {
          if (!known) unawaited(Notifications.show(o.number, tr('new_offer', {'n': o.number}), '${km(o.estDistanceM)} km · ≈ ${sum(o.estFee)}', urgent: true));
          unawaited(alarm.start());
        }
      case 'offer_gone':
        offers = offers.where((x) => x.id != (e.data as Json)['id']).toList();
      case 'order':
        setOrder(Order(e.data as Json));
        return;
      case 'order_removed':
        if (active?.id == (e.data as Json)['id']) {
          active = null;
          showMessage(tr('order_taken_away'));
          unawaited(reload());
        }
      case 'meter':
        final m = e.data as Json;
        if (active?.id == m['order_id']) active = active!.withMeter(m);
      case 'courier_online':
        unawaited(session.refreshMe().then((_) => _sync()));
    }
    _sync();
  }

  /// Serverdan kelgan yangi holat. Tugagan buyurtma asosiy ekrandan olinadi.
  void setOrder(Order o) {
    if (activeStatuses.contains(o.status)) {
      active = o;
      offers = [];
    } else if (active?.id == o.id) {
      active = null;
      if (o.status == 'cancelled') showMessage(tr('order_cancelled_msg', {'n': o.number}));
      unawaited(reload());
    }
    _sync();
  }

  void _sync() {
    if (offers.isEmpty || active != null || !online) alarm.stop();
    tracker.update(online: online || active != null, order: active);
    notifyListeners();
  }

  Future<void> setOnline(bool value) async {
    if (value && !await tracker.ensurePermission()) return;
    await session.updateMe(await api.put('/courier/online', {'online': value}) as Json);
    await reload();
  }

  Future<void> take(Offer o) async {
    alarm.stop();
    try {
      setOrder(Order(await api.post('/courier/offers/${o.id}/take') as Json));
    } on ApiException catch (_) {
      unawaited(reload());
      rethrow;
    }
  }

  Future<void> decline(Offer o) async {
    alarm.stop();
    await api.post('/courier/offers/${o.id}/decline');
    offers = offers.where((x) => x.id != o.id).toList();
    _sync();
  }

  /// Bosqich tugmalari. Yetib kelishdan oldin yig'ilgan GPS nuqtalari to'liq yuboriladi.
  Future<void> step(String action) async {
    final id = active!.id;
    if (action == 'arrive') await tracker.flush(strict: true);
    try {
      setOrder(Order(await api.post('/courier/orders/$id/$action') as Json));
    } on ApiException catch (e) {
      if (e.code == 'bad_state') unawaited(reload());
      rethrow;
    }
  }

  Future<void> release(String reason) async {
    await api.post('/courier/orders/${active!.id}/release', {'reason': reason});
    active = null;
    await reload();
  }

  Future<void> dispute(String reason, String note) async {
    await tracker.flush(strict: false);
    setOrder(Order(await api.post('/courier/orders/${active!.id}/dispute', {'reason': reason, 'note': note}) as Json));
  }
}
