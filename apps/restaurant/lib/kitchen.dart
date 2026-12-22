import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

/// Oshpaz ekrani: katta yozuv, narx va mijoz ma'lumotlarisiz.
class KitchenPage extends StatefulWidget {
  const KitchenPage(this.store, {super.key});
  final DeskStore store;
  @override
  State<KitchenPage> createState() => _KitchenPageState();
}

class _KitchenPageState extends State<KitchenPage> {
  late final Timer _tick;
  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cooking = store.byStatus({'preparing'})..sort((a, b) => _due(a).compareTo(_due(b)));
    final ready = store.byStatus({'ready'});
    return Scaffold(
      appBar: AppBar(title: Text(tr('nav_kitchen'))),
      body: !store.loaded
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: store.reload,
              child: cooking.isEmpty && ready.isEmpty
                  ? ListView(children: [Padding(padding: const EdgeInsets.only(top: 120), child: Empty(icon: Icons.soup_kitchen_rounded, title: tr('kitchen_empty')))])
                  : SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(14),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final n = (box.maxWidth / 380).floor().clamp(1, 4);
                          return Wrap(spacing: 14, runSpacing: 14, children: [
                            for (final o in [...cooking, ...ready]) SizedBox(width: (box.maxWidth - 14 * (n - 1)) / n, child: _Ticket(store, o)),
                          ]);
                        },
                      ),
                    ),
            ),
    );
  }
}

DateTime _due(Order o) => (o.acceptedAt ?? o.createdAt).add(Duration(minutes: o.prepMinutes ?? 30));

class _Ticket extends StatelessWidget {
  const _Ticket(this.store, this.o);
  final DeskStore store;
  final Order o;
  @override
  Widget build(BuildContext context) {
    final left = _due(o).difference(DateTime.now()).inMinutes;
    final ready = o.status == 'ready';
    final color = ready ? Brand.green : left < 0 ? Brand.flame : left < 7 ? Brand.amber : Brand.maroon;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: color,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(child: Text('№${o.number}', style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800))),
            Icon(o.isPickup ? Icons.storefront_rounded : Icons.delivery_dining_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Text(ready ? tr('status_ready') : left < 0 ? tr('late_min', {'n': -left}) : tr('left_min', {'n': left}), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OrderLines(o.items, prices: false, large: true),
            if (o.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Notice(o.comment, icon: Icons.chat_bubble_outline_rounded)),
            if (!ready) Padding(padding: const EdgeInsets.only(top: 14), child: BusyButton(label: tr('mark_ready'), icon: Icons.check_rounded, color: Brand.green, onPressed: () => store.act(o.id, 'ready'))),
          ]),
        ),
      ]),
    );
  }
}
