import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Loader<Json>(load: () async => await api.get('/desk/settings') as Json, builder: (context, s, _) => _Form(s));
}

class _Form extends StatefulWidget {
  const _Form(this.s);
  final Json s;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  static const _tariff = ['base_fare', 'base_km', 'per_km', 'cap_percent', 'wait_free_min', 'wait_per_min', 'wait_max_min', 'round_to'];
  static const _rules = ['zone_km', 'min_order', 'big_order_sum', 'accept_timeout_min', 'courier_alert_min', 'booking_hours', 'speed_limit'];
  static const _loyalty = ['bonus_percent', 'bonus_max_percent'];
  static const _decimals = {'base_km', 'zone_km'};
  late final _t = {for (final k in ['name', 'phone', 'address']) k: TextEditingController(text: widget.s[k] as String)};
  late final _n = {
    for (final k in _tariff) k: TextEditingController(text: '${(widget.s['tariff'] as Json)[k]}'),
    for (final k in [..._rules, ..._loyalty]) k: TextEditingController(text: '${widget.s[k]}'),
  };
  late final List<Json> _hours = [for (final h in widget.s['hours'] as List) {...h as Json}];
  late LatLng _at = LatLng((widget.s['lat'] as num).toDouble(), (widget.s['lng'] as num).toDouble());

  @override
  void dispose() {
    for (final c in [..._t.values, ..._n.values]) {
      c.dispose();
    }
    super.dispose();
  }

  num? _value(String k) {
    final text = _n[k]!.text.replaceAll(' ', '').replaceAll(',', '.');
    return _decimals.contains(k) ? num.tryParse(text) : int.tryParse(text);
  }

  Future<void> _save() async {
    if (_n.keys.any((k) => _value(k) == null) || _t['name']!.text.trim().isEmpty) return showMessage(tr('fill_all'));
    await api.put('/desk/settings', {
      ...widget.s, for (final e in _t.entries) e.key: e.value.text.trim(), 'lat': _at.latitude, 'lng': _at.longitude, 'hours': _hours,
      // Pauza alohida tugma bilan boshqariladi, eski qiymat uni bekor qilmasin
      'paused': session.config?.paused ?? widget.s['paused'],
      for (final k in [..._rules, ..._loyalty]) k: _value(k), 'tariff': {for (final k in _tariff) k: _value(k)},
    });
    await session.refreshConfig();
    showMessage(tr('saved'));
  }

  Widget _number(String k) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(controller: _n[k], keyboardType: TextInputType.numberWithOptions(decimal: _decimals.contains(k)), onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('set_$k'), helperText: hasText('set_${k}_help') ? tr('set_${k}_help') : null, helperMaxLines: 3)),
      );

  /// Tarifni saqlashdan oldin misolda ko'rsatadi. Hisob server formulasi bilan bir xil.
  String _example(num kmValue) {
    num v(String k) => _value(k) ?? 0;
    final step = v('round_to') < 1 ? 1 : v('round_to');
    final fare = ((v('base_fare') + (kmValue > v('base_km') ? kmValue - v('base_km') : 0) * v('per_km')) / step).round() * step;
    final cap = (fare * (100 + v('cap_percent')) / 100 / step).ceil() * step;
    return tr('tariff_example', {'km': kmValue, 'sum': digits(fare), 'max': digits(cap)});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('settings'))),
        bottomNavigationBar: SaveBar(onSave: _save),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              SectionTitle(tr('restaurant')),
              for (final k in _t.keys) Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: _t[k], keyboardType: k == 'phone' ? TextInputType.phone : null, decoration: InputDecoration(labelText: tr(k)))),
              Text(tr('restaurant_place'), style: const TextStyle(color: Brand.muted, height: 1.4)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 280,
                  child: Stack(children: [
                    BaxaMap(center: _at, zoom: 15, onMove: (c, byUser) { if (byUser) _at = c; }),
                    const IgnorePointer(child: Center(child: Padding(padding: EdgeInsets.only(bottom: 40), child: Icon(Icons.location_on_rounded, size: 48, color: Brand.red)))),
                  ]),
                ),
              ),
              SectionTitle(tr('working_hours')),
              for (final (i, h) in _hours.indexed)
                Row(children: [
                  SizedBox(width: 112, child: Text(tr('day_$i'), style: const TextStyle(fontWeight: FontWeight.w600))),
                  Switch(value: h['closed'] != true, onChanged: (v) => setState(() => h['closed'] = !v)),
                  const SizedBox(width: 6),
                  if (h['closed'] == true) Text(tr('day_off'), style: const TextStyle(color: Brand.muted)) else ...[_time(h, 'open'), const Text('–'), _time(h, 'close')],
                ]),
              SectionTitle(tr('taximeter')),
              for (final k in _tariff) _number(k),
              Notice([3, 5, 10].map(_example).join('\n'), icon: Icons.calculate_rounded, color: Brand.blue),
              SectionTitle(tr('bonus')),
              for (final k in _loyalty) _number(k),
              SectionTitle(tr('rules')),
              for (final k in _rules) _number(k),
            ]),
          ),
        ),
      );

  Widget _time(Json h, String k) => TextButton(
        onPressed: () async {
          final v = (h[k] as String).split(':').map(int.parse).toList();
          final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: v[0], minute: v[1]), builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
          if (t != null) setState(() => h[k] = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
        },
        child: Text(h[k] as String),
      );
}
