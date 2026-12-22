import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

final session = Session(packageName: 'uz.baxachef.restaurant', mePath: '/staff/me');
Api get api => session.api;
String get role => session.me?['role'] as String? ?? '';
bool get isOwner => role == 'owner';
bool get isCook => role == 'cook';

const _open = {'new', 'preparing', 'ready', 'on_way', 'arrived', 'disputed'};

/// Faol buyurtmalar taxtasi. Jonli hodisalar bilan yangilanadi, yangi buyurtma kelsa signal chalinadi.
class DeskStore extends ChangeNotifier {
  DeskStore() {
    _sub = session.live.events.listen(_onEvent);
    unawaited(reload());
  }
  late final StreamSubscription<LiveEvent> _sub;
  final alarm = Alarm();
  final _orders = <String, Order>{};
  final _muted = <String>{};
  bool loaded = false;
  ApiException? error;
  int unread = 0;
  int bookingRequests = 0;

  @override
  void dispose() {
    unawaited(_sub.cancel());
    alarm.dispose();
    super.dispose();
  }

  List<Order> byStatus(Set<String> statuses) => _orders.values.where((o) => statuses.contains(o.status)).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  Order? find(String id) => _orders[id];

  Future<void> reload() async {
    try {
      final list = (await api.get('/desk/orders') as List).cast<Json>().map(Order.new);
      _orders
        ..clear()
        ..addEntries(list.map((o) => MapEntry(o.id, o)));
      loaded = true;
      error = null;
      if (!isCook) {
        final chats = (await api.get('/desk/chats') as List).cast<Json>();
        unread = chats.fold(0, (s, c) => s + (c['unread'] as int));
        await refreshBookings();
      }
    } on ApiException catch (e) {
      error = e;
    }
    _sync();
  }

  Future<void> refreshBookings() async {
    final list = (await api.get('/desk/bookings', {'day': dayKey(tashkentNow())}) as List).cast<Json>().map(Booking.new);
    bookingRequests = list.where((b) => b.status == 'requested').length;
    _sync();
  }

  void _onEvent(LiveEvent e) {
    switch (e.type) {
      case 'ready':
        unawaited(reload());
      case 'order':
        put(Order(e.data as Json));
      case 'meter':
        final m = e.data as Json;
        final o = _orders[m['order_id']];
        if (o != null) _orders[o.id] = o.withMeter(m);
        _sync();
      case 'message':
        if ((e.data as Json)['from_staff'] == false) {
          unread++;
          _sync();
        }
      case 'booking':
        unawaited(refreshBookings().then((_) {}, onError: (_) {}));
      case 'new_booking':
        showMessage(tr('new_booking_msg'));
      case 'no_courier':
        showMessage(tr('no_courier_msg', {'n': (e.data as Json)['number']}));
    }
  }

  void put(Order o) {
    final shown = isCook ? const {'preparing', 'ready'} : _open;
    if (shown.contains(o.status)) {
      _orders[o.id] = o;
    } else {
      _orders.remove(o.id);
    }
    _sync();
  }

  void _sync() {
    final waiting = isCook ? <Order>[] : byStatus({'new'});
    if (waiting.any((o) => !_muted.contains(o.id))) {
      unawaited(alarm.start());
    } else {
      alarm.stop();
    }
    notifyListeners();
  }

  /// Signalni faqat hozir turgan buyurtmalar uchun o'chiradi, keyingisida yana chalinadi.
  void mute() {
    _muted.addAll(byStatus({'new'}).map((o) => o.id));
    alarm.stop();
    notifyListeners();
  }

  void markChatsRead() {
    unread = 0;
    notifyListeners();
  }

  Future<Order> act(String id, String action, [Json body = const {}]) async {
    try {
      final o = Order(await api.post('/desk/orders/$id/$action', body) as Json);
      put(o);
      return o;
    } on ApiException catch (e) {
      if (e.code == 'bad_state') unawaited(reload());
      rethrow;
    }
  }
}

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
