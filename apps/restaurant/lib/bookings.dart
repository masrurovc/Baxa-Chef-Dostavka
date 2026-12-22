import 'package:baxa_core/baxa_core.dart';

import 'order.dart';
import 'store.dart';

class BookingsPage extends StatefulWidget {
  const BookingsPage({super.key});
  @override
  State<BookingsPage> createState() => _BookingsPageState();
}

class _BookingsPageState extends State<BookingsPage> {
  DateTime _day = tashkentNow();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr('nav_tables')),
          actions: [
            if (isOwner) IconButton(tooltip: tr('tables'), icon: const Icon(Icons.table_bar_rounded), onPressed: () => push(context, const TablesPage())),
          ],
        ),
        body: Loader<List<Booking>>(
          key: ValueKey(dayKey(_day)),
          live: session.live,
          reloadOn: const {'booking'},
          load: () async => (await api.get('/desk/bookings', {'day': dayKey(_day)}) as List).cast<Json>().map(Booking.new).toList(),
          builder: (context, list, reload) {
            final requests = list.where((b) => b.status == 'requested').toList();
            final day = list.where((b) => b.status != 'requested').toList();
            Widget card(Booking b) => Padding(padding: const EdgeInsets.only(bottom: 10), child: _BookingCard(b, reload, key: ValueKey(b.id)));
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  if (requests.isNotEmpty) ...[SectionTitle(tr('booking_requests')), for (final b in requests) card(b)],
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 10),
                    child: Row(children: [
                      IconButton(tooltip: tr('previous'), icon: const Icon(Icons.chevron_left_rounded), onPressed: () => setState(() => _day = _day.subtract(const Duration(days: 1)))),
                      Expanded(child: Text(MaterialLocalizations.of(context).formatMediumDate(DateTime(_day.year, _day.month, _day.day)), textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                      IconButton(tooltip: tr('next'), icon: const Icon(Icons.chevron_right_rounded), onPressed: () => setState(() => _day = _day.add(const Duration(days: 1)))),
                    ]),
                  ),
                  if (day.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tr('no_bookings_day'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted))),
                  for (final b in day) card(b),
                ]),
              ),
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: null, backgroundColor: Brand.red, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: Text(tr('book_table')),
          onPressed: () => push(context, const DeskBookingForm()),
        ),
      );
}

class _BookingCard extends StatelessWidget {
  const _BookingCard(this.b, this.reload, {super.key});
  final Booking b;
  final Future<void> Function() reload;
  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${dateTimeText(b.startsAt)} – ${hhmm(b.endsAt)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            StatusChip(b.status, prefix: 'booking'),
          ]),
          const SizedBox(height: 6),
          Text([b.name, tr('guests_n', {'n': b.guests}), if (b.tableName != null) b.tableName!].join(' · '), style: const TextStyle(fontWeight: FontWeight.w600)),
          if (b.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('“${b.comment}”', style: const TextStyle(color: Brand.muted))),
          if (b.noShowCount > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('no_show_before', {'n': b.noShowCount}), style: const TextStyle(color: Brand.amber, fontWeight: FontWeight.w700))),
          const SizedBox(height: 10),
          if (b.userId != null) CustomerContacts(id: b.userId!, name: b.name, phone: b.phone, username: b.telegram) else OutlinedButton.icon(onPressed: () => callPhone(b.phone), icon: const Icon(Icons.call_rounded, size: 18), label: Text(phoneText(b.phone))),
          if (b.status == 'requested') ...[
            const Divider(height: 26),
            Row(children: [
              Expanded(child: BusyButton(label: tr('reject'), outlined: true, color: Brand.red, onPressed: () => _decline(context))),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: BusyButton(label: tr('confirm_booking'), color: Brand.green, icon: Icons.check_rounded, onPressed: () => _confirm(context))),
            ]),
          ],
          if (b.status == 'confirmed') ...[
            const Divider(height: 26),
            Row(children: [
              Expanded(child: BusyButton(label: tr('did_not_come'), outlined: true, color: Brand.red, onPressed: () => _finish(false))),
              const SizedBox(width: 12),
              Expanded(child: BusyButton(label: tr('came'), color: Brand.green, onPressed: () => _finish(true))),
            ]),
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => guard(() => _confirm(context)), child: Text(tr('change_table')))),
          ],
        ]),
      );

  Future<void> _confirm(BuildContext context) async {
    final table = await pickTable(context, b.guests);
    if (table == null) return;
    await api.post('/desk/bookings/${b.id}/confirm', {'table_id': table['id']});
    await reload();
  }

  Future<void> _decline(BuildContext context) async {
    final reason = await askText(context, tr('reject_why'), options: [tr('booking_full'), tr('reject_no_answer')]);
    if (reason == null) return;
    await api.post('/desk/bookings/${b.id}/decline', {'reason': reason});
    await reload();
  }

  Future<void> _finish(bool came) async {
    await api.post('/desk/bookings/${b.id}/finish', {'came': came});
    await reload();
  }
}

Future<Json?> pickTable(BuildContext context, int guests) => showModalBottomSheet<Json>(
      context: context,
      builder: (_) => Loader<List<Json>>(
        load: () async => (await api.get('/desk/tables') as List).cast<Json>(),
        builder: (context, list, _) => ListView(padding: const EdgeInsets.only(bottom: 20), children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10), child: Text(tr('choose_table'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          if (list.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tr('no_tables'))),
          for (final t in list)
            ListTile(
              leading: const Icon(Icons.table_restaurant_rounded, color: Brand.red),
              title: Text(t['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${tr('guests_n', {'n': t['capacity']})}${(t['capacity'] as int) < guests ? ' · ${tr('too_small')}' : ''}', style: TextStyle(color: (t['capacity'] as int) < guests ? Brand.amber : Brand.muted)),
              onTap: () => Navigator.pop(context, t),
            ),
        ]),
      ),
    );

/// Telefon qilib band qilgan mijoz uchun.
class DeskBookingForm extends StatefulWidget {
  const DeskBookingForm({super.key});
  @override
  State<DeskBookingForm> createState() => _DeskBookingFormState();
}

class _DeskBookingFormState extends State<DeskBookingForm> {
  final _name = TextEditingController();
  final _phone = TextEditingController(text: '+998');
  final _guests = TextEditingController(text: '4');
  final _comment = TextEditingController();
  DateTime _day = tashkentNow();
  TimeOfDay _time = const TimeOfDay(hour: 19, minute: 0);

  @override
  void dispose() {
    for (final c in [_name, _phone, _guests, _comment]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final guests = int.tryParse(_guests.text) ?? 0;
    if (_name.text.trim().isEmpty || _phone.text.trim().length < 7 || guests < 1) return showMessage(tr('fill_all'));
    final table = await pickTable(context, guests);
    if (table == null) return;
    await api.post('/desk/bookings', {
      'name': _name.text.trim(), 'phone': _phone.text.trim(), 'guests': guests, 'comment': _comment.text.trim(), 'table_id': table['id'],
      'starts_at': fromTashkent(_day.year, _day.month, _day.day, _time.hour, _time.minute).toIso8601String(),
    });
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('book_table'))),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr('name'))),
          const SizedBox(height: 12),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('phone'))),
          const SizedBox(height: 12),
          TextField(controller: _guests, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('guests'))),
          const SizedBox(height: 12),
          DateTimeFields(day: _day, time: _time, onChanged: (d, t) => setState(() { _day = d; _time = t; })),
          const SizedBox(height: 12),
          TextField(controller: _comment, maxLength: 500, decoration: InputDecoration(labelText: tr('comment'), counterText: '')),
          const SizedBox(height: 20),
          BusyButton(label: tr('choose_table'), onPressed: _save),
        ]),
      );
}

class TablesPage extends StatelessWidget {
  const TablesPage({super.key});

  Future<void> _edit(BuildContext context, Json? t, Future<void> Function() reload) async {
    final name = TextEditingController(text: t?['name'] as String? ?? '');
    final capacity = TextEditingController(text: '${t?['capacity'] ?? 6}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('table')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: tr('table_name'), hintText: tr('table_name_hint'))),
          const SizedBox(height: 12),
          TextField(controller: capacity, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('capacity'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(90, 44)), onPressed: () => Navigator.pop(context, true), child: Text(tr('save'))),
        ],
      ),
    );
    if (ok != true) return;
    final body = {'name': name.text.trim(), 'capacity': int.tryParse(capacity.text) ?? 0};
    if (body['name'] == '' || body['capacity'] == 0) return showMessage(tr('fill_all'));
    await guard(() => t == null ? api.post('/desk/tables', body) : api.put('/desk/tables/${t['id']}', body));
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
        load: () async => (await api.get('/desk/tables') as List).cast<Json>(),
        builder: (context, list, reload) => Scaffold(
          appBar: AppBar(title: Text(tr('tables'))),
          floatingActionButton: FloatingActionButton(heroTag: null, tooltip: tr('add'), backgroundColor: Brand.red, foregroundColor: Colors.white, onPressed: () => _edit(context, null, reload), child: const Icon(Icons.add_rounded)),
          body: list.isEmpty
              ? Empty(icon: Icons.table_bar_rounded, title: tr('no_tables'))
              : ListView(children: [
                  for (final t in list)
                    ListTile(
                      title: Text(t['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(tr('guests_n', {'n': t['capacity']})),
                      onTap: () => _edit(context, t, reload),
                      trailing: IconButton(
                        tooltip: tr('delete'), icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          if (!await confirm(context, tr('delete_q', {'name': t['name']}), yes: tr('delete'), danger: true)) return;
                          await guard(() => api.delete('/desk/tables/${t['id']}'));
                          await reload();
                        },
                      ),
                    ),
                ]),
        ),
      );
}
