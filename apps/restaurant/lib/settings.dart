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
  static const _delivery = ['d_base_fare', 'd_base_km', 'd_per_km', 'd_round_to'];
  static const _rules = ['zone_km', 'min_order', 'big_order_sum', 'accept_timeout_min', 'courier_alert_min', 'booking_hours', 'speed_limit'];
  static const _loyalty = ['bonus_percent', 'bonus_max_percent'];
  static const _decimals = {'base_km', 'd_base_km', 'zone_km'};
  late final List<Json> _bonuses = [for (final b in (widget.s['tariff'] as Json)['bonuses'] as List? ?? const []) {...b as Json}];
  late final _t = {for (final k in ['name', 'phone', 'address']) k: TextEditingController(text: widget.s[k] as String)};
  late final _n = {
    for (final k in _delivery) k: TextEditingController(text: '${(widget.s['delivery_tariff'] as Json)[k.substring(2)]}'),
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
      for (final k in [..._rules, ..._loyalty]) k: _value(k), 'tariff': {for (final k in _tariff) k: _value(k), 'bonuses': _bonuses},
      'delivery_tariff': {for (final k in _delivery) k.substring(2): _value(k)},
    });
    await session.refreshConfig();
    showMessage(tr('saved'));
  }

  Widget _number(String k) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(controller: _n[k], keyboardType: TextInputType.numberWithOptions(decimal: _decimals.contains(k)), onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('set_${k.startsWith('d_') ? k.substring(2) : k}'), helperText: hasText('set_${k}_help') ? tr('set_${k}_help') : null, helperMaxLines: 3)),
      );

  /// Tarifni saqlashdan oldin misolda ko'rsatadi. Hisob server formulasi bilan bir xil.
  num _fare(String prefix, num kmValue) {
    num v(String k) => _value('$prefix$k') ?? 0;
    final step = v('round_to') < 1 ? 1 : v('round_to');
    return ((v('base_fare') + (kmValue > v('base_km') ? kmValue - v('base_km') : 0) * v('per_km')) / step).round() * step;
  }

  Widget _examples() => Panel(
        child: Table(columnWidths: const {0: FlexColumnWidth(.6)}, defaultVerticalAlignment: TableCellVerticalAlignment.middle, children: [
          TableRow(children: [for (final h in ['km', tr('customer'), tr('courier'), tr('restaurant')]) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(h, textAlign: h == 'km' ? TextAlign.start : TextAlign.end, style: const TextStyle(color: Brand.muted, fontSize: 12.5, fontWeight: FontWeight.w600)))]),
          for (final k in [2, 4, 6, 10])
            TableRow(children: [
              Text('$k', style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final (v, color) in [(digits(_fare('d_', k)), Brand.ink), (digits(_fare('', k)), Brand.ink), (signed(_fare('d_', k) - _fare('', k)).replaceAll(RegExp(r'[^\d+−\s\u00A0]'), '').trim(), _fare('d_', k) == _fare('', k) ? Brand.muted : _fare('d_', k) < _fare('', k) ? Brand.red : Brand.green)])
                Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Text(v, textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w700, color: color, fontFeatures: const [FontFeature.tabularFigures()]))),
            ]),
        ]),
      );

  Future<void> _editBonus(int? index) async {
    final r = await showDialog<Json>(context: context, builder: (_) => _BonusDialog(index == null ? null : _bonuses[index]));
    if (r == null) return;
    setState(() {
      if (r.isEmpty) {
        _bonuses.removeAt(index!);
      } else if (index == null) {
        _bonuses.add(r);
      } else {
        _bonuses[index] = r;
      }
    });
  }

  String _bonusText(Json b) {
    final days = (b['days'] as List).cast<int>();
    return [days.length == 7 ? tr('every_day') : days.map((d) => tr('wd_$d')).join(', '), b['from'] == b['to'] ? tr('all_day') : '${b['from']}–${b['to']}'].join(' · ');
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
              SectionTitle(tr('customer_tariff')),
              Text(tr('customer_tariff_text'), style: const TextStyle(color: Brand.muted, height: 1.4)),
              const SizedBox(height: 12),
              for (final k in _delivery) _number(k),
              SectionTitle(tr('courier_tariff')),
              Text(tr('courier_tariff_text'), style: const TextStyle(color: Brand.muted, height: 1.4)),
              const SizedBox(height: 12),
              for (final k in _tariff) _number(k),
              SectionTitle(tr('tariff_compare')),
              _examples(),
              SectionTitle(tr('courier_bonuses')),
              Text(tr('courier_bonuses_text'), style: const TextStyle(color: Brand.muted, height: 1.4)),
              const SizedBox(height: 10),
              for (final (i, b) in _bonuses.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(onTap: () => _editBonus(i), child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(b['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800)), Text(_bonusText(b), style: const TextStyle(color: Brand.muted, fontSize: 13))])),
                    Text(b['active'] == true ? '+${sum(b['amount'] as int)}' : tr('hidden'), style: TextStyle(fontWeight: FontWeight.w800, color: b['active'] == true ? Brand.green : Brand.muted)),
                  ])),
                ),
              OutlinedButton.icon(onPressed: () => _editBonus(null), icon: const Icon(Icons.add_rounded), label: Text(tr('add_courier_bonus'))),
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

/// Kuryer bonusi: kunlar, soatlar va summa.
class _BonusDialog extends StatefulWidget {
  const _BonusDialog(this.b);
  final Json? b;
  @override
  State<_BonusDialog> createState() => _BonusDialogState();
}

class _BonusDialogState extends State<_BonusDialog> {
  late final _name = TextEditingController(text: widget.b?['name'] as String? ?? '');
  late final _amount = TextEditingController(text: widget.b == null ? '' : '${widget.b!['amount']}');
  late final _days = {...(widget.b?['days'] as List? ?? const [0, 1, 2, 3, 4, 5, 6]).cast<int>()};
  late String _from = widget.b?['from'] as String? ?? '22:00', _to = widget.b?['to'] as String? ?? '02:00';
  late bool _active = widget.b?['active'] as bool? ?? true;
  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Widget _time(String label, String value, void Function(String) set) => Expanded(
        child: OutlinedButton(
          onPressed: () async {
            final v = value.split(':').map(int.parse).toList();
            final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: v[0], minute: v[1]), builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
            if (t != null) setState(() => set('${pad2(t.hour)}:${pad2(t.minute)}'));
          },
          child: Text('$label $value'),
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('courier_bonus')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _name, maxLength: 60, decoration: InputDecoration(labelText: tr('name'), hintText: tr('courier_bonus_hint'), counterText: '')),
            const SizedBox(height: 10),
            TextField(controller: _amount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('amount_sum'))),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [for (var d = 0; d < 7; d++) FilterChip(label: Text(tr('wd_$d')), showCheckmark: false, selected: _days.contains(d), labelStyle: TextStyle(fontWeight: FontWeight.w600, color: _days.contains(d) ? Colors.white : Brand.ink), onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)))]),
            const SizedBox(height: 12),
            Row(children: [_time(tr('from_time'), _from, (v) => _from = v), const SizedBox(width: 8), _time(tr('to_time'), _to, (v) => _to = v)]),
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('same_time_all_day'), style: const TextStyle(color: Brand.muted, fontSize: 12.5))),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('promo_active')), value: _active, onChanged: (v) => setState(() => _active = v)),
          ]),
        ),
        actions: [
          if (widget.b != null) TextButton(onPressed: () => Navigator.pop(context, <String, dynamic>{}), child: Text(tr('delete'), style: const TextStyle(color: Brand.red))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () {
              final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
              if (_name.text.trim().isEmpty || amount < 1 || _days.isEmpty) return showMessage(tr('fill_all'));
              Navigator.pop(context, <String, dynamic>{'name': _name.text.trim(), 'amount': amount, 'days': _days.toList()..sort(), 'from': _from, 'to': _to, 'active': _active});
            },
            child: Text(tr('confirm')),
          ),
        ],
      );
}
