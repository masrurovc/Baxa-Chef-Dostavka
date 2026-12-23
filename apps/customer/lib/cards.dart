import 'package:baxa_core/baxa_core.dart';

import 'fly.dart';
import 'item_page.dart';
import 'login.dart';
import 'state.dart';

String priceText(MenuItem i) => i.variants.length > 1 ? tr('from_price', {'sum': sum(i.minPrice)}) : sum(i.minPrice);

/// Oddiy taom darhol savatga uchadi, porsiyasi yoki qo'shimchasi bori uchun sahifasi ochiladi.
void quickAdd(BuildContext context, BuildContext image, MenuItem item, String hero) {
  if (!item.simple) {
    openItem(context, item, hero);
    return;
  }
  cart.add(CartLine(item.variants.first.id, const [], 1, ''));
  flyToCart(image, item);
}

class HeartButton extends StatelessWidget {
  const HeartButton(this.item, {super.key, this.size = 36});
  final MenuItem item;
  final double size;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: favorites,
        builder: (context, set, _) {
          final on = set.contains(item.id);
          return Pressable(
            scale: .8, label: tr('favorites'),
            onTap: () async {
              if (await requireSignIn(context)) await toggleFavorite(item.id);
            },
            child: Container(
              width: size, height: size, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .92), shape: BoxShape.circle),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260), transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: c),
                child: Icon(on ? Icons.favorite_rounded : Icons.favorite_border_rounded, key: ValueKey(on), size: size * .55, color: on ? Brand.flame : Brand.ink),
              ),
            ),
          );
        },
      );
}

class TagBadge extends StatelessWidget {
  const TagBadge(this.tag, {super.key});
  final String tag;
  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (tag) {
      'new' => (Brand.green, Icons.auto_awesome_rounded),
      'hit' => (Brand.red, Icons.local_fire_department_rounded),
      'spicy' => (const Color(0xFFB4441A), Icons.whatshot_rounded),
      _ => (Brand.gold, Icons.restaurant_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 12, color: Colors.white), const SizedBox(width: 4), Text(tr('tag_$tag'), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, height: 1.1))]),
    );
  }
}

class RatingText extends StatelessWidget {
  const RatingText(this.item, {super.key, this.size = 13});
  final MenuItem item;
  final double size;
  @override
  Widget build(BuildContext context) => item.rating == null
      ? const SizedBox.shrink()
      : Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.star_rounded, size: size + 3, color: Brand.gold), const SizedBox(width: 2), Text('${item.rating}', style: TextStyle(fontSize: size, fontWeight: FontWeight.w700)), Text(' (${item.ratingCount})', style: TextStyle(fontSize: size, color: Brand.muted))]);
}

/// «+» tugmasi. Savatda bo'lsa soniga aylanadi va kamaytirish tugmasi chiqadi.
class AddButton extends StatelessWidget {
  const AddButton(this.item, {super.key, required this.imageKey, required this.hero});
  final MenuItem item;
  final GlobalKey imageKey;
  final String hero;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: cart,
        builder: (context, _) {
          final n = cart.countOf(item);
          final line = item.simple && n > 0 ? cart.lines.where((l) => l.variantId == item.variants.first.id).firstOrNull : null;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic, height: 40, width: line != null ? 104 : 40,
            decoration: BoxDecoration(color: n > 0 ? Brand.red : Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: softShadow),
            child: line != null
                ? OverflowBox(
                    maxWidth: 104,
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      _tap(Icons.remove_rounded, tr('less'), () => cart.setQty(line, line.qty - 1), Colors.white),
                      Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      _tap(Icons.add_rounded, tr('more'), () => quickAdd(context, imageKey.currentContext ?? context, item, hero), Colors.white),
                    ]),
                  )
                : Pressable(
                    scale: .82, label: '${tr('add')}: ${item.name}', onTap: item.available ? () => quickAdd(context, imageKey.currentContext ?? context, item, hero) : null,
                    child: Center(child: n > 0 ? Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)) : Icon(Icons.add_rounded, color: item.available ? Brand.red : Brand.muted)),
                  ),
          );
        },
      );

  Widget _tap(IconData icon, String label, VoidCallback onTap, Color color) => Pressable(scale: .8, label: label, onTap: onTap, child: SizedBox(width: 36, height: 40, child: Icon(icon, size: 20, color: color)));
}

class ItemCard extends StatefulWidget {
  const ItemCard(this.item, {super.key, required this.hero});
  final MenuItem item;
  final String hero;
  @override
  State<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<ItemCard> {
  final _image = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Pressable(
      label: item.name, onTap: () => openItem(context, item, widget.hero),
      child: Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: softShadow),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 148,
            child: Stack(fit: StackFit.expand, children: [
              Padding(padding: const EdgeInsets.all(6), child: Hero(tag: '${widget.hero}-${item.id}', child: Opacity(opacity: item.available ? 1 : .45, child: FoodImage(item.image, key: _image, radius: 20, seed: item.id)))),
              if (item.tags.isNotEmpty) Positioned(left: 14, top: 14, child: TagBadge(item.tags.first)),
              Positioned(right: 12, top: 12, child: HeartButton(item, size: 34)),
              if (item.available) Positioned(right: 12, bottom: 0, child: AddButton(item, imageKey: _image, hero: widget.hero)),
              if (!item.available) Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: Brand.ink.withValues(alpha: .8), borderRadius: BorderRadius.circular(12)), child: Text(tr('sold_out'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.2)),
                const SizedBox(height: 3),
                if (item.rating != null) RatingText(item, size: 12.5) else Text(item.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.muted, fontSize: 12.5)),
                const Spacer(),
                FittedBox(fit: BoxFit.scaleDown, child: Text(priceText(item), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5))),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Mashhur taomlar kartochkasi: rasm lagandek kartadan tepaga chiqib turadi.
class PlateCard extends StatefulWidget {
  const PlateCard(this.item, {super.key, required this.hero});
  final MenuItem item;
  final String hero;
  @override
  State<PlateCard> createState() => _PlateCardState();
}

class _PlateCardState extends State<PlateCard> {
  final _image = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Pressable(
      label: item.name, onTap: () => openItem(context, item, widget.hero),
      child: SizedBox(
        width: 172,
        child: Stack(children: [
          Positioned.fill(top: 52, child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(28), boxShadow: softShadow))),
          Positioned(
            top: 0, left: 22, right: 22, height: 128,
            child: Hero(
              tag: '${widget.hero}-${item.id}',
              child: Container(
                key: _image, decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33401A10), blurRadius: 18, offset: Offset(0, 9))]),
                child: ClipOval(child: item.image == null ? ColoredBox(color: Brand.paper, child: PlateArt(seed: item.id, background: false)) : FoodImage(item.image, radius: 0, seed: item.id)),
              ),
            ),
          ),
          Positioned(
            left: 16, right: 12, top: 138, bottom: 12,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.18)),
              const Spacer(),
              Row(children: [
                Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(priceText(item), style: const TextStyle(fontWeight: FontWeight.w800, color: Brand.red, fontSize: 14.5)))),
                const SizedBox(width: 6),
                AddButton(item, imageKey: _image, hero: widget.hero),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Ro'yxat ko'rinishi: qidiruv va savatdagi takliflar.
class ItemRow extends StatefulWidget {
  const ItemRow(this.item, {super.key, required this.hero});
  final MenuItem item;
  final String hero;
  @override
  State<ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<ItemRow> {
  final _image = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Pressable(
      label: item.name, onTap: () => openItem(context, item, widget.hero),
      child: Container(
        padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: softShadow),
        child: Row(children: [
          Hero(tag: '${widget.hero}-${item.id}', child: FoodImage(item.image, key: _image, width: 92, height: 92, radius: 18, seed: item.id)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              if (item.description.isNotEmpty) Text(item.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.muted, fontSize: 13)),
              RatingText(item),
              const SizedBox(height: 6),
              Text(item.available ? priceText(item) : tr('sold_out'), style: TextStyle(fontWeight: FontWeight.w800, color: item.available ? Brand.red : Brand.muted)),
            ]),
          ),
          if (item.available) AddButton(item, imageKey: _image, hero: widget.hero),
        ]),
      ),
    );
  }
}
