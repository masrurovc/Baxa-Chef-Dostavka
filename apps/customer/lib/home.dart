import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'booking.dart';
import 'chat.dart';
import 'login.dart';
import 'menu.dart';
import 'order.dart';
import 'orders.dart';
import 'profile.dart';
import 'state.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  int _unread = 0;
  late final StreamSubscription<Json> _taps;
  late final StreamSubscription<LiveEvent> _live;

  @override
  void initState() {
    super.initState();
    _taps = Notifications.taps.listen((data) {
      if (!mounted) return;
      if (data['type'] == 'order' && data['order_id'] != null) unawaited(push(context, OrderPage(id: data['order_id'] as String)));
      if (data['type'] == 'message') _open(3);
      if (data['type'] == 'booking') _open(2);
    });
    _live = session.live.events.listen((e) {
      if (e.type == 'message' && (e.data as Json)['from_staff'] == true && _tab != 3) setState(() => _unread++);
    });
  }

  @override
  void dispose() {
    unawaited(_taps.cancel());
    unawaited(_live.cancel());
    super.dispose();
  }

  void _open(int i) => setState(() {
        _tab = i;
        if (i == 3) _unread = 0;
      });

  @override
  Widget build(BuildContext context) {
    Widget gated(Widget page, IconData icon, String key) => session.signedIn ? page : SignInPrompt(icon: icon, title: tr('nav_$key'), text: tr('guest_$key'));
    return Scaffold(
      body: Column(children: [
        Expanded(
          child: switch (_tab) {
            1 => gated(const OrdersPage(), Icons.receipt_long_rounded, 'orders'),
            2 => gated(const BookingsPage(), Icons.table_restaurant_rounded, 'booking'),
            3 => gated(const ChatPage(), Icons.chat_rounded, 'chat'),
            4 => const ProfilePage(),
            _ => const MenuPage(),
          },
        ),
        ConnectionBar(session),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _open,
        destinations: [
          NavigationDestination(icon: const Icon(Icons.restaurant_menu_rounded), label: tr('nav_menu')),
          NavigationDestination(icon: const Icon(Icons.receipt_long_rounded), label: tr('nav_orders')),
          NavigationDestination(icon: const Icon(Icons.table_restaurant_rounded), label: tr('nav_booking')),
          NavigationDestination(icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.chat_rounded)), label: tr('nav_chat')),
          NavigationDestination(icon: const Icon(Icons.person_rounded), label: tr('nav_profile')),
        ],
      ),
    );
  }
}
