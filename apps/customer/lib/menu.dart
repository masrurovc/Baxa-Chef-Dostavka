import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'cart.dart';
import 'item_sheet.dart';
import 'order.dart';
import 'state.dart';

class MenuPage extends StatefulWidget {
  const MenuPage({super.key});
  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> {
  final _query = TextEditingController();
  int? _category;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          top: false,
          child: Loader<MenuData>(
            load: loadMenu,
            builder: (context, data, reload) {
              final q = _query.text.trim().toLowerCase();
              final categories = data.categories.where((c) => (_category == null || q.isNotEmpty || c.id == _category) && data.items.any((i) => i.categoryId == c.id && i.name.toLowerCase().contains(q))).toList();
              return RefreshIndicator(
                onRefresh: () => Future.wait([reload(), session.refreshConfig()]),
                child: CustomScrollView(slivers: [
                  const SliverToBoxAdapter(child: _Header()),
                  if (session.signedIn) const SliverToBoxAdapter(child: ActiveOrders()),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _Pinned(
                      child: Column(children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                          child: TextField(
                            controller: _query,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: tr('search_menu'),
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: q.isEmpty ? null : IconButton(tooltip: tr('cancel'), icon: const Icon(Icons.close_rounded), onPressed: () => setState(_query.clear)),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 46,
                          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                            for (final (id, name) in [(null, tr('all')), for (final c in data.categories) (c.id, c.name)])
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: ChoiceChip(
                                  label: Text(name),
                                  selected: _category == id,
                                  showCheckmark: false,
                                  labelStyle: TextStyle(fontWeight: FontWeight.w600, color: _category == id ? Colors.white : Brand.ink),
                                  onSelected: (_) => setState(() => _category = id),
                                ),
                              ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                  if (categories.isEmpty) SliverFillRemaining(hasScrollBody: false, child: Empty(icon: Icons.search_off_rounded, title: tr('nothing_found'))),
                  for (final c in categories) ...[
                    SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: SliverToBoxAdapter(child: SectionTitle(c.name))),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverGrid.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, mainAxisExtent: 238, crossAxisSpacing: 12, mainAxisSpacing: 12),
                        itemCount: data.items.where((i) => i.categoryId == c.id && i.name.toLowerCase().contains(q)).length,
                        itemBuilder: (context, n) => _ItemCard(data.items.where((i) => i.categoryId == c.id && i.name.toLowerCase().contains(q)).elementAt(n)),
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ]),
              );
            },
          ),
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: Listenable.merge([cart, menu]),
          builder: (context, _) => cart.count == 0
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: FilledButton(
                    onPressed: () => push(context, const CartPage()),
                    child: Row(children: [
                      Badge(label: Text('${cart.count}'), backgroundColor: Brand.cream, textColor: Brand.maroon, child: const Icon(Icons.shopping_bag_rounded)),
                      const SizedBox(width: 16),
                      Expanded(child: Text(tr('cart'))),
                      Text(sum(cart.total)),
                    ]),
                  ),
                ),
        ),
      );
}

class _Pinned extends SliverPersistentHeaderDelegate {
  _Pinned({required this.child});
  final Widget child;
  @override
  double get minExtent => 114;
  @override
  double get maxExtent => 114;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Material(color: Brand.paper, elevation: overlapsContent ? 2 : 0, child: child);
  @override
  bool shouldRebuild(_Pinned old) => true;
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final c = session.config;
    final open = c?.open ?? true;
    return Container(
      color: Brand.maroon,
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 18, 20, 20),
      child: Row(children: [
        const Logo(size: 84),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Baxa Chef', style: TextStyle(color: Brand.cream, fontSize: 25, fontWeight: FontWeight.w800, height: 1.1)),
            Text('Chayxana · 2011', style: TextStyle(color: Brand.cream.withValues(alpha: .75), fontSize: 14)),
            const SizedBox(height: 8),
            Row(children: [
              Icon(Icons.circle, size: 10, color: open ? const Color(0xFF6FD08C) : Brand.flame),
              const SizedBox(width: 7),
              Expanded(child: Text(open ? tr('open_now') : closedText(c), style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w600, fontSize: 14))),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Yopiq bo'lsa, qachon ochilishini aytadi.
String closedText(RestaurantConfig? c) {
  if (c == null) return tr('closed_now');
  if (c.paused) return tr('paused_now');
  final now = tashkentNow();
  for (var i = 0; i < 7; i++) {
    final h = c.hours[(now.weekday - 1 + i) % 7];
    if (h['closed'] == true) continue;
    final open = h['open'] as String;
    if (i == 0 && '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}'.compareTo(open) >= 0) continue;
    return tr(i == 0 ? 'opens_today' : i == 1 ? 'opens_tomorrow' : 'opens_on', {'time': open, 'day': tr('day_${(now.weekday - 1 + i) % 7}')});
  }
  return tr('closed_now');
}

class _ItemCard extends StatelessWidget {
  const _ItemCard(this.item);
  final MenuItem item;
  @override
  Widget build(BuildContext context) => Panel(
        padding: EdgeInsets.zero,
        onTap: item.available ? () => showItem(context, item) : null,
        child: Opacity(
          opacity: item.available ? 1 : .5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FoodImage(item.image, height: 128, radius: 0),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.25)),
                  const Spacer(),
                  Text(
                    !item.available ? tr('sold_out') : item.variants.length > 1 ? tr('from_price', {'sum': sum(item.minPrice)}) : sum(item.minPrice),
                    style: TextStyle(color: item.available ? Brand.red : Brand.muted, fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      );
}

/// Menyu ustida ko'rinadigan faol buyurtmalar.
class ActiveOrders extends StatelessWidget {
  const ActiveOrders({super.key});
  @override
  Widget build(BuildContext context) => Loader<List<Order>>(
        live: session.live,
        reloadOn: const {'order'},
        load: () async => (await api.get('/orders') as List).cast<Json>().map(Order.new).where((o) => o.active).toList(),
        builder: (context, orders, _) => Column(children: [
          for (final o in orders)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Panel(
                color: const Color(0xFFFBE3DD),
                onTap: () => push(context, OrderPage(id: o.id)),
                child: Row(children: [
                  const Icon(Icons.delivery_dining_rounded, color: Brand.red, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('order_n', {'n': o.number}), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(customerStatus(o), style: const TextStyle(color: Brand.maroon)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Brand.red),
                ]),
              ),
            ),
        ]),
      );
}
