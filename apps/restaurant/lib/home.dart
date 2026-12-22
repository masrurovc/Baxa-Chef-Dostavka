import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'bookings.dart';
import 'chats.dart';
import 'kitchen.dart';
import 'menu_admin.dart';
import 'more.dart';
import 'order.dart';
import 'orders.dart';
import 'store.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final store = DeskStore();
  late final StreamSubscription<Json> _taps;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(WakelockPlus.enable().catchError((_) {}));
    _taps = Notifications.taps.listen((d) {
      if (!mounted || isCook) return;
      if (d['order_id'] != null) unawaited(push(context, OrderPage(store, id: d['order_id'] as String)));
      if (d['type'] == 'booking') setState(() => _tab = 1);
      if (d['type'] == 'message') setState(() => _tab = 2);
    });
  }

  @override
  void dispose() {
    unawaited(_taps.cancel());
    unawaited(WakelockPlus.disable().catchError((_) {}));
    store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final tabs = isCook
              ? [(Icons.soup_kitchen_rounded, 'nav_kitchen', store.byStatus({'preparing'}).length, () => KitchenPage(store)), (Icons.restaurant_menu_rounded, 'nav_menu', 0, () => const MenuAdminPage()), (Icons.more_horiz_rounded, 'nav_more', 0, () => const MorePage())]
              : [
                  (Icons.receipt_long_rounded, 'nav_orders', store.byStatus({'new', if (isOwner) 'disputed'}).length, () => OrdersPage(store)),
                  (Icons.table_restaurant_rounded, 'nav_tables', store.bookingRequests, () => const BookingsPage()),
                  (Icons.chat_rounded, 'nav_chat', store.unread, () => ChatsPage(onOpen: store.markChatsRead)),
                  (Icons.restaurant_menu_rounded, 'nav_menu', 0, () => const MenuAdminPage()),
                  (Icons.more_horiz_rounded, 'nav_more', 0, () => const MorePage()),
                ];
          Widget icon(IconData i, int n) => Badge(isLabelVisible: n > 0, label: Text('$n'), child: Icon(i));
          final page = Column(children: [
            if (store.alarm.ringing.value) _AlarmBar(store),
            Expanded(child: KeyedSubtree(key: ValueKey(_tab), child: tabs[_tab].$4())),
            ConnectionBar(session),
          ]);
          if (MediaQuery.sizeOf(context).width >= 840) {
            return Scaffold(
              body: Row(children: [
                NavigationRail(
                  selectedIndex: _tab,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  labelType: NavigationRailLabelType.all,
                  backgroundColor: Brand.maroon,
                  indicatorColor: Brand.red,
                  selectedIconTheme: const IconThemeData(color: Colors.white),
                  unselectedIconTheme: IconThemeData(color: Brand.cream.withValues(alpha: .75)),
                  selectedLabelTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                  unselectedLabelTextStyle: TextStyle(color: Brand.cream.withValues(alpha: .75), fontSize: 12),
                  leading: const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Logo(size: 60)),
                  destinations: [for (final t in tabs) NavigationRailDestination(icon: icon(t.$1, t.$3), label: Text(tr(t.$2)))],
                ),
                Expanded(child: page),
              ]),
            );
          }
          return Scaffold(
            body: page,
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: [for (final t in tabs) NavigationDestination(icon: icon(t.$1, t.$3), label: tr(t.$2))],
            ),
          );
        },
      );
}

class _AlarmBar extends StatelessWidget {
  const _AlarmBar(this.store);
  final DeskStore store;
  @override
  Widget build(BuildContext context) => Material(
        color: Brand.flame,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              const Icon(Icons.notifications_active_rounded, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('new_orders_n', {'n': store.byStatus({'new'}).length}), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))),
              TextButton(onPressed: store.mute, child: Text(tr('mute'), style: const TextStyle(color: Colors.white))),
            ]),
          ),
        ),
      );
}
