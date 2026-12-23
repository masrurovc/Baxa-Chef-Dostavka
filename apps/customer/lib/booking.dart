import 'package:baxa_core/baxa_core.dart';

import 'phone.dart';
import 'state.dart';

class BookingsPage extends StatelessWidget {
  const BookingsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          PageHeader(tr('nav_booking_title')),
          Expanded(child: Loader<List<Booking>>(
          live: session.live,
          reloadOn: const {'booking'},
          load: () async => (await api.get('/bookings') as List).cast<Json>().map(Booking.new).toList(),
          builder: (context, list, reload) {
            final button = FilledButton.icon(
              icon: const Icon(Icons.add_rounded), label: Text(tr('book_table')),
              onPressed: () async {
                if (await push<bool>(context, const BookingFormPage()) == true) await reload();
              },
            );
            if (list.isEmpty) return Empty(icon: Icons.table_restaurant_rounded, title: tr('bookings_empty'), text: tr('bookings_empty_text'), action: button);
            return ListView(padding: const EdgeInsets.all(16), children: [
              button,
              const SizedBox(height: 16),
              for (final b in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(dateTimeText(b.startsAt), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                        StatusChip(b.status, prefix: 'booking'),
                      ]),
                      const SizedBox(height: 6),
                      Text([tr('guests_n', {'n': b.guests}), if (b.tableName != null) b.tableName!].join(' · ')),
                      if (b.comment.isNotEmpty) Text(b.comment, style: const TextStyle(color: Brand.muted)),
                      if (b.status == 'declined' && b.staffNote.isNotEmpty) Text(b.staffNote, style: const TextStyle(color: Brand.red)),
                      if (b.status == 'requested') Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('booking_wait_call'), style: const TextStyle(color: Brand.muted, height: 1.35))),
                      if ((b.status == 'requested' || b.status == 'confirmed') && b.startsAt.isAfter(DateTime.now()))
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () async {
                              if (!await confirm(context, tr('cancel_booking_q'), yes: tr('cancel_booking'), danger: true)) return;
                              await guard(() => api.post('/bookings/${b.id}/cancel'));
                              await reload();
                            },
                            child: Text(tr('cancel_booking')),
                          ),
                        ),
                    ]),
                  ),
                ),
            ]);
          },
        )),
        ]),
      );
}

class BookingFormPage extends StatefulWidget {
  const BookingFormPage({super.key});
  @override
  State<BookingFormPage> createState() => _BookingFormPageState();
}

class _BookingFormPageState extends State<BookingFormPage> {
  late DateTime _day = tashkentNow().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 19, minute: 0);
  int _guests = 4;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (session.me!['phone_verified'] != true) {
      await push(context, const PhonePage());
      if (!mounted || session.me!['phone_verified'] != true) return;
    }
    final at = fromTashkent(_day.year, _day.month, _day.day, _time.hour, _time.minute);
    await api.post('/bookings', {'guests': _guests, 'starts_at': at.toIso8601String(), 'comment': _comment.text.trim()});
    showMessage(tr('booking_sent'));
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('book_table'))),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          DateTimeFields(day: _day, time: _time, onChanged: (d, t) => setState(() { _day = d; _time = t; })),
          const SizedBox(height: 20),
          Text(tr('guests'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Row(children: [
            Expanded(child: Slider(value: _guests.toDouble().clamp(1, 50), min: 1, max: 50, divisions: 49, onChanged: (v) => setState(() => _guests = v.round()))),
            SizedBox(width: 48, child: Text('$_guests', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Brand.red))),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _comment, minLines: 2, maxLines: 4, maxLength: 500, decoration: InputDecoration(labelText: tr('comment'), hintText: tr('booking_comment_hint'), counterText: '')),
          const SizedBox(height: 16),
          Notice(tr('booking_wait_call'), icon: Icons.call_rounded, color: Brand.blue),
          const SizedBox(height: 20),
          BusyButton(label: tr('send_request'), onPressed: _submit),
        ]),
      );
}
