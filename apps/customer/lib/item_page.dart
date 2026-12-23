import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'cards.dart';
import 'fly.dart';
import 'state.dart';

Future<void> openItem(BuildContext context, MenuItem item, String hero) => push(context, ItemPage(item, hero: hero));

class ItemPage extends StatefulWidget {
  const ItemPage(this.item, {super.key, required this.hero});
  final MenuItem item;
  final String hero;
  @override
  State<ItemPage> createState() => _ItemPageState();
}

class _ItemPageState extends State<ItemPage> {
  late int _variant = widget.item.variants.first.id;
  final _addons = <int>{};
  final _comment = TextEditingController();
  final _image = GlobalKey();
  int _qty = 1;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _add() {
    cart.add(CartLine(_variant, _addons.toList(), _qty, _comment.text.trim()));
    flyToCart(_image.currentContext!, widget.item);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final unit = item.variants.firstWhere((v) => v.id == _variant).price + item.addons.where((a) => _addons.contains(a.id)).fold<int>(0, (s, a) => s + a.price);
    final others = (menu.value?.items ?? const <MenuItem>[]).where((i) => i.available && i.id != item.id && i.categoryId != item.categoryId).take(8).toList();
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          expandedHeight: 330, pinned: true, stretch: true, backgroundColor: Brand.maroon, automaticallyImplyLeading: false,
          leading: Padding(padding: const EdgeInsets.all(8), child: _Glass(icon: Icons.arrow_back_rounded, label: MaterialLocalizations.of(context).backButtonTooltip, onTap: () => Navigator.pop(context))),
          actions: [Padding(padding: const EdgeInsets.only(right: 14), child: HeartButton(item, size: 42))],
          flexibleSpace: FlexibleSpaceBar(
            stretchModes: const [StretchMode.zoomBackground],
            background: Hero(tag: '${widget.hero}-${item.id}', child: FoodImage(item.image, key: _image, radius: 0, seed: item.id)),
          ),
          bottom: PreferredSize(preferredSize: const Size.fromHeight(26), child: Container(height: 27, decoration: const BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.vertical(top: Radius.circular(30))))),
        ),
        SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (item.tags.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Wrap(spacing: 6, children: [for (final t in item.tags) TagBadge(t)])),
                  Text(item.name, style: display(32)),
                  if (item.rating != null) Padding(padding: const EdgeInsets.only(top: 8), child: RatingText(item, size: 15)),
                  if (item.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(item.description, style: const TextStyle(color: Brand.muted, fontSize: 16, height: 1.45))),
                  if (item.variants.length > 1) ...[
                    const SizedBox(height: 26),
                    Text(tr('choose_size'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final v in item.variants)
                        Pressable(
                          label: v.name, onTap: () => setState(() => _variant = v.id),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, constraints: const BoxConstraints(minWidth: 128), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                            decoration: BoxDecoration(color: v.id == _variant ? Brand.maroon : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: v.id == _variant ? Brand.maroon : Brand.line, width: 1.5)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(v.name, style: TextStyle(fontWeight: FontWeight.w700, color: v.id == _variant ? Brand.cream : Brand.ink)),
                              const SizedBox(height: 3),
                              Text(sum(v.price), style: TextStyle(fontWeight: FontWeight.w800, color: v.id == _variant ? Colors.white : Brand.red)),
                            ]),
                          ),
                        ),
                    ]),
                  ],
                  if (item.addons.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    Text(tr('addons'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    for (final a in item.addons) _Addon(a, on: _addons.contains(a.id), onTap: () => setState(() => _addons.contains(a.id) ? _addons.remove(a.id) : _addons.add(a.id))),
                  ],
                  const SizedBox(height: 20),
                  TextField(controller: _comment, maxLength: 200, decoration: InputDecoration(hintText: tr('item_comment'), prefixIcon: const Icon(Icons.edit_note_rounded), counterText: '')),
                  if (item.ratingCount > 0) _Reviews(item.id),
                ]),
              ),
            ),
          ),
        ),
        if (others.isNotEmpty)
          SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(20, 30, 20, 0), child: Text(tr('goes_well'), style: display(24))),
              SizedBox(height: 252, child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 14, 20, 6), itemCount: others.length, separatorBuilder: (_, _) => const SizedBox(width: 14), itemBuilder: (context, i) => PlateCard(others[i], hero: 'with-${item.id}'))),
            ]),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26)), boxShadow: [BoxShadow(color: Color(0x1F401A10), blurRadius: 26, offset: Offset(0, -6))]),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            child: Row(children: [
              QtyStepper(qty: _qty, min: 1, onChanged: (q) => setState(() => _qty = q)),
              const SizedBox(width: 14),
              Expanded(
                child: Pressable(
                  label: tr('add'), onTap: item.available ? _add : null,
                  child: Container(
                    height: 58, padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(gradient: LinearGradient(colors: item.available ? const [Color(0xFFC1121F), Color(0xFF7D0610)] : const [Brand.muted, Brand.muted]), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(tr(item.available ? 'add' : 'sold_out'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                      if (item.available) CountUp(unit * _qty, format: sum, duration: const Duration(milliseconds: 280), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.icon, required this.onTap, required this.label});
  final IconData icon;
  final VoidCallback onTap;
  final String label;
  @override
  Widget build(BuildContext context) => Pressable(label: label, onTap: onTap, child: Container(decoration: BoxDecoration(color: Colors.white.withValues(alpha: .92), shape: BoxShape.circle), child: Icon(icon, color: Brand.ink)));
}

class _Addon extends StatelessWidget {
  const _Addon(this.a, {required this.on, required this.onTap});
  final Choice a;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Pressable(
          label: a.name, onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(color: on ? const Color(0xFFFBE9E3) : Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? Brand.red : Brand.line, width: 1.5)),
            child: Row(children: [
              AnimatedContainer(duration: const Duration(milliseconds: 200), width: 26, height: 26, decoration: BoxDecoration(color: on ? Brand.red : Colors.white, borderRadius: BorderRadius.circular(9), border: Border.all(color: on ? Brand.red : const Color(0xFFCDBFB0), width: 1.5)), child: on ? const Icon(Icons.check_rounded, size: 18, color: Colors.white) : null),
              const SizedBox(width: 14),
              Expanded(child: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5))),
              Text('+${sum(a.price)}', style: const TextStyle(fontWeight: FontWeight.w700, color: Brand.muted)),
            ]),
          ),
        ),
      );
}

class _Reviews extends StatelessWidget {
  const _Reviews(this.id);
  final int id;
  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
        loading: const Padding(padding: EdgeInsets.only(top: 26), child: Shimmer(height: 96)),
        load: () async => (await api.get('/items/$id/reviews') as List).cast<Json>().where((r) => r['comment'] != '').take(6).toList(),
        builder: (context, list, _) => list.isEmpty
            ? const SizedBox.shrink()
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 26),
                Text(tr('reviews'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                for (final r in list)
                  Container(
                    width: double.infinity, margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Expanded(child: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700))), Stars(r['rating'] as int, size: 16)]),
                      const SizedBox(height: 6),
                      Text(r['comment'] as String, style: const TextStyle(height: 1.4)),
                      if (r['reply'] != '') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Baxa Chef: ${r['reply']}', style: const TextStyle(color: Brand.red, height: 1.4, fontWeight: FontWeight.w500))),
                    ]),
                  ),
              ]),
      );
}

class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.qty, required this.onChanged, this.min = 0, this.small = false});
  final int qty;
  final int min;
  final bool small;
  final void Function(int) onChanged;
  @override
  Widget build(BuildContext context) {
    final h = small ? 38.0 : 58.0;
    Widget b(IconData icon, String label, VoidCallback? onTap) => Pressable(scale: .8, label: label, onTap: onTap, child: SizedBox(width: small ? 36 : 44, height: h, child: Icon(icon, size: small ? 19 : 22, color: onTap == null ? const Color(0xFFCDBFB0) : Brand.ink)));
    return Container(
      height: h, decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(small ? 14 : 20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        b(qty == 1 && min == 0 ? Icons.delete_outline_rounded : Icons.remove_rounded, tr('less'), qty > min ? () => onChanged(qty - 1) : null),
        SizedBox(
          width: 26,
          child: AnimatedSwitcher(duration: const Duration(milliseconds: 180), transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c), child: Text('$qty', key: ValueKey(qty), textAlign: TextAlign.center, style: TextStyle(fontSize: small ? 15 : 18, fontWeight: FontWeight.w800))),
        ),
        b(Icons.add_rounded, tr('more'), qty < 50 ? () => onChanged(qty + 1) : null),
      ]),
    );
  }
}
