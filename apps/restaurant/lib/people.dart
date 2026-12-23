import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'store.dart';

/// Kuryerlar: kim liniyada, qayerda va qaysi buyurtma bilan band.
class CouriersPage extends StatelessWidget {
  const CouriersPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('couriers'))),
        body: Loader<List<Json>>(
          live: session.live,
          reloadOn: const {'courier_online', 'courier_location', 'order'},
          load: () async => (await api.get('/desk/couriers') as List).cast<Json>(),
          builder: (context, list, reload) {
            final c = session.config;
            final onMap = list.where((x) => x['online'] == true && x['last_lat'] != null).toList();
            LatLng at(Json x) => LatLng((x['last_lat'] as num).toDouble(), (x['last_lng'] as num).toDouble());
            return Column(children: [
              if (c != null)
                Expanded(
                  child: BaxaMap(
                    center: LatLng(c.lat, c.lng), zoom: 13,
                    markers: [
                      pin(LatLng(c.lat, c.lng), Icons.storefront_rounded, Brand.maroon),
                      for (final x in onMap) pin(at(x), Icons.delivery_dining_rounded, x['busy_number'] == null ? Brand.green : Brand.amber),
                    ],
                  ),
                ),
              Expanded(
                child: list.isEmpty
                    ? Empty(icon: Icons.delivery_dining_rounded, title: tr('no_couriers'), text: isOwner ? tr('no_couriers_text') : null)
                    : RefreshIndicator(
                        onRefresh: reload,
                        child: ListView(children: [
                          for (final x in list)
                            ListTile(
                              leading: Icon(Icons.circle, size: 14, color: x['online'] != true ? Brand.muted : x['busy_number'] == null ? Brand.green : Brand.amber),
                              title: Text(x['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text([x['busy_number'] != null ? tr('busy_with', {'n': x['busy_number']}) : tr(x['online'] == true ? 'online' : 'offline'), if (x['transport'] != '') x['transport'], if (x['plate'] != '') x['plate']].join(' · ')),
                              trailing: x['phone'] == '' ? null : IconButton(tooltip: tr('call'), icon: const Icon(Icons.call_rounded, color: Brand.red), onPressed: () => callPhone(x['phone'] as String)),
                            ),
                        ]),
                      ),
              ),
            ]);
          },
        ),
      );
}

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String _q = '';
  Timer? _debounce;
  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('customers'))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              decoration: InputDecoration(hintText: tr('search_customer'), prefixIcon: const Icon(Icons.search_rounded), isDense: true),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _q = v.trim()));
              },
            ),
          ),
          Expanded(
            child: Loader<List<Json>>(
              key: ValueKey(_q),
              load: () async => (await api.get('/desk/customers', {'q': _q}) as List).cast<Json>(),
              builder: (context, list, reload) => list.isEmpty
                  ? Empty(icon: Icons.person_search_rounded, title: tr('nothing_found'))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final c = list[i];
                        return ListTile(
                          leading: Icon(c['blocked'] == true ? Icons.block_rounded : Icons.person_rounded, color: c['blocked'] == true ? Brand.red : Brand.muted),
                          title: Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([phoneText(c['phone'] as String?), tr('n_orders', {'n': c['completed_count']}), sum(num.parse(c['spent'] as String))].where((s) => s.isNotEmpty).join(' · ')),
                          onTap: () async {
                            await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _CustomerSheet(c));
                            await reload();
                          },
                        );
                      },
                    ),
            ),
          ),
        ]),
      );
}

class _CustomerSheet extends StatefulWidget {
  const _CustomerSheet(this.c);
  final Json c;
  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  late bool _blocked = widget.c['blocked'] as bool;
  late final _note = TextEditingController(text: widget.c['staff_note'] as String);
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c['name'] as String, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(tr('customer_stats', {'ok': c['completed_count'], 'refused': c['refused_count'], 'noshow': c['no_show_count']}), style: const TextStyle(color: Brand.muted)),
        Text('${tr('bonus')}: ${sum(c['bonus_balance'] as int? ?? 0)}', style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        CustomerContacts(id: c['id'] as String, name: c['name'] as String, phone: c['phone'] as String? ?? '', username: c['telegram_username'] as String?),
        const SizedBox(height: 14),
        TextField(controller: _note, maxLength: 500, decoration: InputDecoration(labelText: tr('staff_note'), counterText: '')),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('blocked')), subtitle: Text(tr('blocked_text')), value: _blocked, activeTrackColor: Brand.red, onChanged: (v) => setState(() => _blocked = v)),
        BusyButton(label: tr('save'), onPressed: () async {
          await api.put('/desk/customers/${c['id']}', {'blocked': _blocked, 'staff_note': _note.text.trim()});
          if (context.mounted) Navigator.pop(context);
        }),
      ]),
    );
  }
}

class StaffPage extends StatelessWidget {
  const StaffPage({super.key});
  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
        load: () async => (await api.get('/desk/staff') as List).cast<Json>(),
        builder: (context, list, reload) => Scaffold(
          appBar: AppBar(title: Text(tr('staff'))),
          floatingActionButton: FloatingActionButton.extended(heroTag: null, backgroundColor: Brand.red, foregroundColor: Colors.white, icon: const Icon(Icons.person_add_alt_rounded), label: Text(tr('new_staff')), onPressed: () async {
            await push(context, const StaffEditor(null));
            await reload();
          }),
          body: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
            for (final r in ['owner', 'operator', 'cook', 'courier'])
              if (list.any((s) => s['role'] == r)) ...[
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionTitle(tr('role_$r'))),
                for (final s in list.where((s) => s['role'] == r))
                  ListTile(
                    enabled: s['active'] == true,
                    leading: Icon(s['active'] == true ? Icons.person_rounded : Icons.person_off_rounded),
                    title: Text(s['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([s['login'], if (s['phone'] != '') phoneText(s['phone'] as String), if (s['active'] != true) tr('disabled')].join(' · ')),
                    trailing: IconButton(tooltip: tr('edit'), icon: const Icon(Icons.edit_rounded), onPressed: () async {
                      await push(context, StaffEditor(s));
                      await reload();
                    }),
                  ),
              ],
          ]),
        ),
      );
}

class StaffEditor extends StatefulWidget {
  const StaffEditor(this.s, {super.key});
  final Json? s;
  @override
  State<StaffEditor> createState() => _StaffEditorState();
}

class _StaffEditorState extends State<StaffEditor> {
  late String _role = widget.s?['role'] as String? ?? 'courier';
  late bool _active = widget.s?['active'] as bool? ?? true;
  late final _f = {for (final k in ['name', 'login', 'phone', 'transport', 'plate']) k: TextEditingController(text: widget.s?[k] as String? ?? (k == 'phone' ? '+998' : ''))};
  final _password = TextEditingController();
  @override
  void dispose() {
    for (final c in [..._f.values, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_f['name']!.text.trim().isEmpty) return showMessage(tr('fill_all'));
    if (!RegExp(r'^[a-zA-Z0-9._-]{3,30}$').hasMatch(_f['login']!.text.trim())) return showMessage(tr('login_rules'));
    if ((widget.s == null || _password.text.isNotEmpty) && _password.text.length < 8) return showMessage(tr('password_rules'));
    final body = <String, dynamic>{'role': _role, for (final e in _f.entries) e.key: e.key == 'phone' && e.value.text.trim() == '+998' ? '' : e.value.text.trim(), if (_password.text.isNotEmpty) 'password': _password.text};
    widget.s == null ? await api.post('/desk/staff', body) : await api.put('/desk/staff/${widget.s!['id']}', {...body, 'active': _active});
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(widget.s == null ? 'new_staff' : 'edit'))),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.all(20), children: [
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final r in ['courier', 'operator', 'cook', 'owner']) ChoiceChip(label: Text(tr('role_$r')), showCheckmark: false, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: _role == r ? Colors.white : Brand.ink), selected: _role == r, onSelected: (_) => setState(() => _role = r)),
              ]),
              const SizedBox(height: 8),
              Text(tr('role_${_role}_text'), style: const TextStyle(color: Brand.muted, height: 1.4)),
              const SizedBox(height: 16),
              for (final k in ['name', 'phone', if (_role == 'courier') ...['transport', 'plate'], 'login'])
                Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: _f[k], autocorrect: false, keyboardType: k == 'phone' ? TextInputType.phone : null, decoration: InputDecoration(labelText: tr(k)))),
              TextField(controller: _password, autocorrect: false, decoration: InputDecoration(labelText: tr(widget.s == null ? 'password' : 'new_password'), helperText: tr('password_rules'))),
              if (widget.s != null) SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('staff_active')), subtitle: Text(tr('staff_active_text')), value: _active, onChanged: (v) => setState(() => _active = v)),
              const SizedBox(height: 20),
              BusyButton(label: tr('save'), onPressed: _save),
            ]),
          ),
        ),
      );
}

class OrderHistoryPage extends StatefulWidget {
  const OrderHistoryPage({super.key});
  @override
  State<OrderHistoryPage> createState() => _OrderHistoryPageState();
}

class _OrderHistoryPageState extends State<OrderHistoryPage> {
  DateTime _day = tashkentNow();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('order_history')), actions: [
          TextButton.icon(
            icon: const Icon(Icons.calendar_month_rounded, color: Brand.cream), label: Text(dayKey(_day).split('-').reversed.join('.'), style: const TextStyle(color: Brand.cream)),
            onPressed: () async {
              final now = tashkentNow();
              final d = await showDatePicker(context: context, initialDate: DateTime(_day.year, _day.month, _day.day), firstDate: DateTime(2024), lastDate: DateTime(now.year, now.month, now.day));
              if (d != null) setState(() => _day = d);
            },
          ),
        ]),
        body: Loader<List<Order>>(
          key: ValueKey(dayKey(_day)),
          load: () async => (await api.get('/desk/history', {'day': dayKey(_day)}) as List).cast<Json>().map(Order.new).toList(),
          builder: (context, list, _) => list.isEmpty
              ? Empty(icon: Icons.history_rounded, title: tr('no_orders'))
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, i) {
                    final o = list[i];
                    return ListTile(
                      title: Row(children: [Text('№${o.number}', style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(width: 10), StatusChip(o.status)]),
                      subtitle: Text('${hhmm(o.createdAt)} · ${o.customer!['name']} · ${sum(o.itemsTotal)}'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => push(context, OrderPage(null, id: o.id)),
                    );
                  },
                ),
        ),
      );
}
