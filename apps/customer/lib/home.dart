import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'booking.dart';
import 'cart.dart';
import 'chat.dart';
import 'fly.dart';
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
  late final StreamSubscription<Json> _taps;
  late final StreamSubscription<LiveEvent> _live;
  // Til almashganda sahifa qayta quriladi: ochiq turgan bo'lim ham darhol chizilishi kerak
  final _opened = <int>{0, tab.value};
  bool _wasSignedIn = false;

  @override
  void initState() {
    super.initState();
    _taps = Notifications.taps.listen((data) {
      if (!mounted) return;
      if (data['type'] == 'order' && data['order_id'] != null) unawaited(push(context, OrderPage(id: data['order_id'] as String)));
      if (data['type'] == 'message') unawaited(push(context, const ChatPage()));
      if (data['type'] == 'booking') tab.value = 3;
    });
    _live = session.live.events.listen((e) {
      if (e.type == 'message' && (e.data as Json)['from_staff'] == true && !ChatPage.open) unread.value++;
    });
    tab.addListener(_onTab);
    session.addListener(_onSession);
    _onSession();
  }

  @override
  void dispose() {
    unawaited(_taps.cancel());
    unawaited(_live.cancel());
    tab.removeListener(_onTab);
    session.removeListener(_onSession);
    super.dispose();
  }

  void _onTab() => setState(() => _opened.add(tab.value));

  void _onSession() {
    if (session.signedIn == _wasSignedIn) return;
    _wasSignedIn = session.signedIn;
    address.value = null;
    unawaited(loadAddress());
    unawaited(loadFavorites());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    Widget gated(Widget page, IconData icon, String key) => session.signedIn ? page : SignInPrompt(icon: icon, title: tr('nav_$key'), text: tr('guest_$key'));
    final pages = [
      const MenuPage(),
      gated(const OrdersPage(), Icons.receipt_long_rounded, 'orders'),
      const CartPage(),
      gated(const BookingsPage(), Icons.table_restaurant_rounded, 'booking'),
      const ProfilePage(),
    ];
    return PopScope(
      canPop: tab.value == 0,
      onPopInvokedWithResult: (done, _) => done ? null : tab.value = 0,
      child: Scaffold(
        body: Column(children: [
          // Bo'limlar yopilmaydi: savatdagi tanlovlar va menyudagi joy saqlanib qoladi
          Expanded(child: IndexedStack(index: tab.value, children: [for (final (i, p) in pages.indexed) _opened.contains(i) ? p : const SizedBox.shrink()])),
          ConnectionBar(session),
        ]),
        bottomNavigationBar: ValueListenableBuilder(valueListenable: tab, builder: (_, index, _) => _Bar(key: const ValueKey('bar'), index: index)),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.index});
  final int index;
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26)), boxShadow: [BoxShadow(color: Color(0x1F401A10), blurRadius: 26, offset: Offset(0, -6))]),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Row(children: [
              _Tab(0, index == 0, Icons.restaurant_menu_rounded, 'nav_menu'),
              _Tab(1, index == 1, Icons.receipt_long_rounded, 'nav_orders'),
              const Expanded(child: _CartButton()),
              _Tab(3, index == 3, Icons.table_restaurant_rounded, 'nav_booking'),
              _Tab(4, index == 4, Icons.person_rounded, 'nav_profile'),
            ]),
          ),
        ),
      );
}

class _Tab extends StatelessWidget {
  const _Tab(this.index, this.on, this.icon, this.label);
  final int index;
  final bool on;
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) {
    final color = on ? Brand.red : Brand.muted;
    return Expanded(
      child: Pressable(
        scale: .9, onTap: () => tab.value = index,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic, padding: EdgeInsets.symmetric(horizontal: on ? 16 : 6, vertical: 4),
            decoration: BoxDecoration(color: on ? const Color(0xFFFBE3DD) : Colors.transparent, borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 3),
          Text(tr(label), maxLines: 1, style: TextStyle(fontSize: 11, color: color, fontWeight: on ? FontWeight.w800 : FontWeight.w500)),
        ]),
      ),
    );
  }
}

/// O'rtadagi katta savat tugmasi: taom shu yerga uchib tushadi va u sakraydi.
class _CartButton extends StatefulWidget {
  const _CartButton();
  @override
  State<_CartButton> createState() => _CartButtonState();
}

class _CartButtonState extends State<_CartButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.24).chain(CurveTween(curve: Curves.easeOut)), weight: 28),
    TweenSequenceItem(tween: Tween(begin: 1.24, end: .92).chain(CurveTween(curve: Curves.easeInOut)), weight: 32),
    TweenSequenceItem(tween: Tween(begin: .92, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 40),
  ]).animate(_c);

  @override
  void initState() {
    super.initState();
    cartBump.addListener(_bump);
  }

  void _bump() => unawaited(_c.forward(from: 0));

  @override
  void dispose() {
    cartBump.removeListener(_bump);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: cart,
        builder: (context, _) => Pressable(
          scale: .92, label: tr('cart'), onTap: () => tab.value = 2,
          child: OverflowBox(
            maxHeight: 96,
            child: Transform.translate(
              offset: const Offset(0, -12),
              child: ScaleTransition(
                scale: _scale,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  Container(
                    key: cartTarget, width: 62, height: 62,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4),
                      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFC1121F), Color(0xFF6B0410)]),
                      boxShadow: const [BoxShadow(color: Color(0x55990611), blurRadius: 16, offset: Offset(0, 6))],
                    ),
                    child: const Icon(Icons.shopping_bag_rounded, color: Colors.white, size: 27),
                  ),
                  if (cart.count > 0)
                    Positioned(
                      right: -4, top: -2,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 24), height: 24, padding: const EdgeInsets.symmetric(horizontal: 6), alignment: Alignment.center,
                        decoration: BoxDecoration(color: Brand.gold, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white, width: 2)),
                        child: Text('${cart.count}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, height: 1)),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      );
}
