import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/services.dart';

import 'active.dart';
import 'nav_engine.dart';
import 'store.dart';
import 'voice.dart';

/// Ilova ichidagi navigator: xarita harakat yo'nalishiga buriladi, burilishlar strelka va ovoz bilan aytiladi.
class NavigatorPage extends StatefulWidget {
  const NavigatorPage(this.store, {super.key});
  final CourierStore store;
  @override
  State<NavigatorPage> createState() => _NavigatorPageState();
}

class _NavigatorPageState extends State<NavigatorPage> with TickerProviderStateMixin {
  final _map = MapController();
  final _voice = Voice();
  late final _camera = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  NavEngine? _engine;
  NavState? _nav;
  ApiException? _error;
  bool _loading = false;
  bool _follow = true;
  bool _ready = false;
  String _stage = '';
  DateTime _routedAt = DateTime(2000);
  DateTime _warnedAt = DateTime(2000);
  final _said = <String>{};
  ({LatLng at, double zoom, double turn}) _from = (at: const LatLng(0, 0), zoom: 17, turn: 0);
  ({LatLng at, double zoom, double turn}) _to = (at: const LatLng(0, 0), zoom: 17, turn: 0);

  CourierStore get store => widget.store;
  bool get _toCustomer => store.active?.courierState == 'paid';

  @override
  void initState() {
    super.initState();
    store.tracker.navigating = true;
    store.tracker.position.addListener(_onPosition);
    store.addListener(_onStore);
    _camera.addListener(_onCamera);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    unawaited(_voice.init().then((_) => _reroute(first: true)));
  }

  @override
  void dispose() {
    store.tracker.navigating = false;
    store.tracker.position.removeListener(_onPosition);
    store.removeListener(_onStore);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _voice.dispose();
    _camera.dispose();
    _map.dispose();
    super.dispose();
  }

  /// Buyurtma tugasa yoki manzil almashsa (restoran → mijoz) navigator moslashadi.
  void _onStore() {
    final o = store.active;
    if (!mounted) return;
    if (o == null) return Navigator.of(context).popUntil((r) => r.isFirst);
    if (_stage != '' && _stage != _key(o)) unawaited(_reroute(first: true));
    setState(() {});
  }

  String _key(Order o) => '${o.id}$_toCustomer';

  Future<void> _reroute({bool first = false}) async {
    final p = store.tracker.position.value, o = store.active;
    if (o == null || _loading) return;
    if (p == null) return setState(() {});
    _loading = true;
    _routedAt = DateTime.now();
    try {
      final r = RouteData(await api.get('/courier/orders/${o.id}/route', {'lat': '${p.latitude}', 'lng': '${p.longitude}'}) as Json);
      if (!mounted) return;
      _engine = NavEngine(r);
      _said.clear();
      _error = null;
      _stage = _key(o);
      _voice.say((l) => first ? trIn(l, 'nav_start', {'d': nearText(r.distance.toDouble(), lang: l)}) : trIn(l, 'nav_rerouted'));
    } on ApiException catch (e) {
      _error = e;
    } finally {
      _loading = false;
    }
    if (mounted) _onPosition();
  }

  void _onPosition() {
    final p = store.tracker.position.value;
    if (p == null || !mounted) return;
    final engine = _engine;
    if (engine == null) {
      if (DateTime.now().difference(_routedAt).inSeconds > 5) unawaited(_reroute(first: true));
      return setState(() {});
    }
    final at = LatLng(p.latitude, p.longitude);
    final nav = engine.update(at, accuracy: p.accuracy);
    setState(() => _nav = nav);
    if (nav.offRoute && !engine.route.approx && DateTime.now().difference(_routedAt).inSeconds > 9) unawaited(_reroute());
    _announce(nav);
    final kmh = p.speed * 3.6, limit = session.config?.speedLimit ?? 70;
    if (kmh > limit && DateTime.now().difference(_warnedAt).inSeconds > 25) {
      _warnedAt = DateTime.now();
      unawaited(HapticFeedback.heavyImpact());
      _voice.say((l) => trIn(l, 'nav_slow_down', {'n': limit}));
    }
    if (_follow) {
      // Tez yurganda uzoqroq, burilish yaqinida yaqinroq ko'rinadi
      final zoom = nav.toStep < 120 ? 17.8 : kmh > 50 ? 16.2 : 17.0;
      _go(nav.snapped, zoom, kmh > 4 && p.heading > 0 && nav.offRoute ? p.heading : nav.heading);
    }
  }

  /// Har burilish uch marta aytiladi: uzoqdan, yaqinda va burilish ustida.
  void _announce(NavState n) {
    final s = n.step;
    if (s == null || s.type == 'depart') return;
    final id = '${s.lat}${s.lng}';
    for (final (at, key) in [(35.0, 'now'), (150.0, 'near'), (500.0, 'far')]) {
      if (n.toStep > at) continue;
      if (_said.add('$id$key')) {
        _said.addAll(['${id}near', '${id}far'].skip(key == 'far' ? 1 : 0).take(key == 'now' ? 2 : 1));
        _voice.say((l) => key == 'now' ? stepText(s, lang: l) : trIn(l, 'nav_in', {'d': nearText(n.toStep, lang: l), 'what': stepText(s, lang: l)}));
      }
      return;
    }
  }

  void _go(LatLng at, double zoom, double heading) {
    if (!_ready) return;
    final c = _map.camera;
    _from = (at: c.center, zoom: c.zoom, turn: c.rotation);
    var turn = -heading;
    while (turn - _from.turn > 180) { turn -= 360; }
    while (turn - _from.turn < -180) { turn += 360; }
    _to = (at: at, zoom: zoom, turn: turn);
    unawaited(_camera.forward(from: 0));
  }

  void _onCamera() {
    final t = Curves.easeOut.transform(_camera.value);
    double mix(double a, double b) => a + (b - a) * t;
    _map.moveAndRotate(LatLng(mix(_from.at.latitude, _to.at.latitude), mix(_from.at.longitude, _to.at.longitude)), mix(_from.zoom, _to.zoom), mix(_from.turn, _to.turn));
  }

  @override
  Widget build(BuildContext context) {
    final o = store.active;
    if (o == null) return const Scaffold();
    final p = store.tracker.position.value;
    final config = session.config!;
    final goal = _toCustomer ? LatLng(o.lat!, o.lng!) : LatLng(config.lat, config.lng);
    final nav = _nav;
    final speed = ((p?.speed ?? 0) * 3.6).round().clamp(0, 200);
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: const Color(0xFFE9E1CF),
      body: Stack(children: [
        // Xarita ekranning pastki qismida markazlashadi: oldindagi yo'l ko'proq ko'rinadi
        Positioned(
          left: 0, right: 0, top: 0, bottom: 0,
          child: Listener(
            onPointerMove: (e) {
              if (_follow && e.delta.distance > 2) setState(() => _follow = false);
            },
            child: NavMap(
              controller: _map, center: p == null ? goal : LatLng(p.latitude, p.longitude), route: nav?.ahead ?? _engine?.route.points ?? const [], goal: goal, toCustomer: _toCustomer, me: nav?.snapped ?? (p == null ? null : LatLng(p.latitude, p.longitude)), heading: nav?.heading ?? p?.heading ?? 0,
              onReady: () { _ready = true; _onPosition(); },
            ),
          ),
        ),
        Positioned(
          top: top + 10, left: 12, right: 12,
          child: Column(children: [
            _Instruction(nav, route: _engine?.route, error: _error, waiting: p == null),
            if (nav?.after != null && nav!.toStep < 300) Align(alignment: Alignment.centerLeft, child: _After(nav.after!)),
          ]),
        ),
        Positioned(
          right: 14, bottom: 262,
          child: Column(spacing: 10, children: [
            ValueListenableBuilder(valueListenable: _voice.on, builder: (_, on, _) => _MapButton(on ? Icons.volume_up_rounded : Icons.volume_off_rounded, tr('nav_voice'), () => setState(_voice.toggle))),
            _MapButton(Icons.open_in_new_rounded, 'Yandex', () => navigateTo(goal.latitude, goal.longitude)),
            if (!_follow) _MapButton(Icons.navigation_rounded, tr('my_location'), () { setState(() => _follow = true); _onPosition(); }, filled: true),
          ]),
        ),
        Positioned(left: 12, bottom: 250, child: Container(padding: const EdgeInsets.all(6), decoration: const BoxDecoration(color: Color(0xF21B0000), shape: BoxShape.circle, boxShadow: softShadow), child: Speedometer(speed: speed, limit: config.speedLimit, size: 94))),
        Positioned(left: 0, right: 0, bottom: 0, child: _Bottom(store, o, nav)),
      ]),
    );
  }
}

class NavMap extends StatelessWidget {
  const NavMap({super.key, required this.controller, required this.center, required this.route, required this.goal, required this.toCustomer, required this.me, required this.heading, required this.onReady});
  final MapController controller;
  final LatLng center;
  final List<LatLng> route;
  final LatLng goal;
  final bool toCustomer;
  final LatLng? me;
  final double heading;
  final VoidCallback onReady;
  @override
  Widget build(BuildContext context) => BaxaMap(
        controller: controller, center: center, zoom: 16, route: route, rotate: true, onReady: onReady,
        markers: [
          pin(goal, toCustomer ? Icons.home_rounded : Icons.storefront_rounded, toCustomer ? Brand.green : Brand.maroon),
          if (me != null) Marker(point: me!, width: 58, height: 58, rotate: false, child: Transform.rotate(angle: heading * 3.14159 / 180, child: const _Arrow())),
        ],
      );
}

class _Arrow extends StatelessWidget {
  const _Arrow();
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: Brand.red, width: 3), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 12, offset: Offset(0, 4))]),
        child: const Icon(Icons.navigation_rounded, color: Brand.red, size: 32),
      );
}

class _MapButton extends StatelessWidget {
  const _MapButton(this.icon, this.label, this.onTap, {this.filled = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;
  @override
  Widget build(BuildContext context) => Pressable(label: label, onTap: onTap, child: Container(width: 52, height: 52, decoration: BoxDecoration(color: filled ? Brand.red : Colors.white, shape: BoxShape.circle, boxShadow: softShadow), child: Icon(icon, color: filled ? Colors.white : Brand.ink)));
}

class _Instruction extends StatelessWidget {
  const _Instruction(this.nav, {required this.route, required this.error, required this.waiting});
  final NavState? nav;
  final RouteData? route;
  final ApiException? error;
  final bool waiting;
  @override
  Widget build(BuildContext context) {
    final n = nav, s = n?.step;
    final (icon, title, text) = waiting
        ? (Icons.gps_not_fixed_rounded, tr('nav_gps'), '')
        : n == null
            ? (Icons.route_rounded, error?.text ?? tr('nav_building'), '')
            : n.offRoute && !(route?.approx ?? true)
                ? (Icons.sync_rounded, tr('nav_rerouting'), '')
                : s == null
                    ? (Icons.near_me_rounded, nearText(n.remaining), tr('nav_no_map'))
                    : (stepIcon(s), nearText(n.toStep), [stepText(s), if (s.name.isNotEmpty && s.type != 'arrive') s.name].join(' · '));
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Brand.maroon, borderRadius: BorderRadius.circular(26), boxShadow: const [BoxShadow(color: Color(0x55200000), blurRadius: 24, offset: Offset(0, 8))]),
      child: Row(children: [
        Container(width: 68, height: 68, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .13), borderRadius: BorderRadius.circular(20)), child: Icon(icon, color: Colors.white, size: 48)),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 28, height: 1.1, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
            if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.cream, fontSize: 16.5, height: 1.25, fontWeight: FontWeight.w600))),
          ]),
        ),
        IconButton(tooltip: tr('cancel'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Brand.cream)),
      ]),
    );
  }
}

class _After extends StatelessWidget {
  const _After(this.s);
  final RouteStep s;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 6, left: 8), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: const Color(0xF2632020), borderRadius: BorderRadius.circular(16)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Text(tr('nav_then'), style: const TextStyle(color: Brand.cream)), const SizedBox(width: 8), Icon(stepIcon(s), color: Colors.white, size: 24)]),
      );
}

class _Bottom extends StatelessWidget {
  const _Bottom(this.store, this.o, this.nav);
  final CourierStore store;
  final Order o;
  final NavState? nav;
  @override
  Widget build(BuildContext context) {
    final n = nav;
    final m = o.tariff == null ? o.meter : o.meter?.ticking(o.tariff!);
    Widget cell(String value, String label) => Expanded(child: Column(children: [FittedBox(child: Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]))), Text(label, style: const TextStyle(color: Brand.muted, fontSize: 12.5))]));
    return Container(
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(30)), boxShadow: [BoxShadow(color: Color(0x33401A10), blurRadius: 28, offset: Offset(0, -8))]),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              cell(n == null ? '–' : hhmm(DateTime.now().add(Duration(seconds: n.eta))), tr('nav_arrival')),
              cell(n == null ? '–' : '${(n.eta / 60).ceil()}', tr('minutes')),
              cell(n == null ? '–' : km(n.remaining), 'km'),
              if (m != null && (o.status == 'on_way' || o.status == 'arrived'))
                Expanded(flex: 2, child: Container(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10), decoration: BoxDecoration(color: const Color(0xFF1B0000), borderRadius: BorderRadius.circular(16)), child: Column(children: [FittedBox(child: CountUp(m.fee, format: sum, style: const TextStyle(color: Brand.cream, fontSize: 19, fontWeight: FontWeight.w800))), Text(tr('taximeter'), style: TextStyle(color: Brand.cream.withValues(alpha: .65), fontSize: 11.5))]))),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              if ((o.customer?['phone'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(right: 10), child: IconButton.filled(tooltip: tr('call'), style: IconButton.styleFrom(backgroundColor: Brand.green, fixedSize: const Size(54, 54)), onPressed: () => callPhone(o.customer!['phone'] as String), icon: const Icon(Icons.call_rounded))),
              Expanded(child: StageButton(store, o)),
            ]),
          ]),
        ),
      ),
    );
  }
}
