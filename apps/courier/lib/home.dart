import 'package:baxa_core/baxa_core.dart';

import 'active.dart';
import 'history.dart';
import 'store.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final store = CourierStore();
  int _tab = 0;

  @override
  void dispose() {
    store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          Expanded(
            child: _tab == 1
                ? const HistoryPage()
                : _tab == 2
                    ? _Profile(store)
                    : ListenableBuilder(
                        listenable: store,
                        builder: (context, _) => !store.loaded
                            ? Scaffold(appBar: AppBar(title: Text(tr('app_courier'))), body: store.error == null ? const Center(child: CircularProgressIndicator()) : Empty(icon: Icons.cloud_off_rounded, title: store.error!.text, action: OutlinedButton(onPressed: store.reload, child: Text(tr('retry')))))
                            : store.active != null
                                ? ActiveOrderPage(store)
                                : _Offers(store),
                      ),
          ),
          ConnectionBar(session),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(icon: const Icon(Icons.delivery_dining_rounded), label: tr('nav_orders')),
            NavigationDestination(icon: const Icon(Icons.payments_rounded), label: tr('nav_earnings')),
            NavigationDestination(icon: const Icon(Icons.person_rounded), label: tr('nav_profile')),
          ],
        ),
      );
}

class _Offers extends StatelessWidget {
  const _Offers(this.store);
  final CourierStore store;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('app_courier')), actions: const [Padding(padding: EdgeInsets.only(right: 12), child: Logo())]),
        body: RefreshIndicator(
          onRefresh: store.reload,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            _OnlineSwitch(store),
            const SizedBox(height: 18),
            if (!store.online)
              Padding(padding: const EdgeInsets.only(top: 40), child: Empty(icon: Icons.power_settings_new_rounded, title: tr('you_offline'), text: tr('you_offline_text')))
            else if (store.offers.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 40), child: Empty(icon: Icons.hourglass_top_rounded, title: tr('no_offers'), text: tr('no_offers_text')))
            else
              for (final o in store.offers) Padding(padding: const EdgeInsets.only(bottom: 14), child: _OfferCard(store, o, key: ValueKey(o.id))),
          ]),
        ),
      );
}

class _OnlineSwitch extends StatefulWidget {
  const _OnlineSwitch(this.store);
  final CourierStore store;
  @override
  State<_OnlineSwitch> createState() => _OnlineSwitchState();
}

class _OnlineSwitchState extends State<_OnlineSwitch> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.store.online;
    return Panel(
      color: on ? Brand.green : Colors.white,
      child: Row(children: [
        Icon(on ? Icons.wifi_tethering_rounded : Icons.wifi_tethering_off_rounded, color: on ? Colors.white : Brand.muted, size: 30),
        const SizedBox(width: 14),
        Expanded(child: Text(tr(on ? 'online' : 'offline'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: on ? Colors.white : Brand.ink))),
        Switch(
          value: on,
          activeTrackColor: Colors.white, activeThumbColor: Brand.green,
          onChanged: _busy
              ? null
              : (v) async {
                  setState(() => _busy = true);
                  await guard(() => widget.store.setOnline(v));
                  if (mounted) setState(() => _busy = false);
                },
        ),
      ]),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard(this.store, this.o, {super.key});
  final CourierStore store;
  final Offer o;
  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr('order_n', {'n': o.number}), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            StatusChip(o.ready ? 'ready' : 'preparing'),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _Big(tr('you_earn'), '≈ ${sum(o.estFee)}', Brand.green)),
            Expanded(child: _Big(tr('distance'), '${km(o.estDistanceM)} km', Brand.ink)),
          ]),
          const Divider(height: 26),
          for (final b in o.courierBonuses) Pair('${tr('bonus')}: ${b['name']}', '+${sum(b['amount'] as int)}', color: Brand.gold),
          if (o.byCard)
            Row(children: [const SvgIcon('card', color: Brand.blue), const SizedBox(width: 8), Expanded(child: Text(tr('card_no_cash'), style: const TextStyle(color: Brand.blue, fontWeight: FontWeight.w700, height: 1.3)))])
          else ...[
            Pair(tr('pay_restaurant_cash'), sum(o.payRestaurant), bold: true),
            Pair(tr('collect_from_customer'), sum(o.collect)),
          ],
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.location_on_rounded, color: Brand.red, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(o.address, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35))),
          ]),
          if (o.far) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(tr('far_offer'), icon: Icons.route_rounded)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(flex: 2, child: BusyButton(label: tr('decline'), outlined: true, onPressed: () => store.decline(o))),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: BusyButton(label: tr('take'), color: Brand.green, icon: Icons.check_rounded, onPressed: () => store.take(o))),
          ]),
        ]),
      );
}

class _Big extends StatelessWidget {
  const _Big(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Brand.muted, fontSize: 13)),
        const SizedBox(height: 2),
        FittedBox(child: Text(value, style: TextStyle(color: color, fontSize: 21, fontWeight: FontWeight.w800))),
      ]);
}

class _Profile extends StatelessWidget {
  const _Profile(this.store);
  final CourierStore store;
  @override
  Widget build(BuildContext context) {
    final me = session.me ?? const {};
    final t = store.tariff;
    return Scaffold(
      appBar: AppBar(title: Text(tr('nav_profile'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Panel(
          child: Column(children: [
            Pair(tr('name'), '${me['name']}', bold: true),
            Pair(tr('login'), '${me['login']}'),
            if (me['phone'] != '') Pair(tr('phone'), phoneText(me['phone'] as String?)),
            if (me['transport'] != '') Pair(tr('transport'), [me['transport'], me['plate']].where((x) => x != '').join(' · ')),
          ]),
        ),
        SectionTitle(tr('meter_rules')),
        if (t != null)
          Panel(
            child: Column(children: [
              Pair(tr('tariff_base', {'km': t.baseKm}), sum(t.baseFare)),
              Pair(tr('tariff_km'), sum(t.perKm)),
              Pair(tr('tariff_wait', {'n': t.waitFreeMin}), sum(t.waitPerMin)),
              Pair(tr('tariff_cap'), '+${t.capPercent}%'),
              for (final b in t.bonuses.where((b) => b['active'] == true)) Pair('${b['name']} · ${b['from'] == b['to'] ? tr('all_day') : '${b['from']}–${b['to']}'}', '+${sum(b['amount'] as int)}', color: Brand.gold),
              const SizedBox(height: 8),
              Text(tr('meter_rules_text'), style: const TextStyle(color: Brand.muted, fontSize: 13, height: 1.4)),
            ]),
          ),
        SectionTitle(tr('language')),
        Align(alignment: Alignment.centerLeft, child: LanguagePicker(session)),
        const SizedBox(height: 28),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout_rounded), label: Text(tr('sign_out')),
          onPressed: () async {
            if (store.active != null) return showMessage(tr('err_has_active_order'));
            if (await confirm(context, tr('sign_out_q'), yes: tr('sign_out'))) await session.signOut();
          },
        ),
      ]),
    );
  }
}
