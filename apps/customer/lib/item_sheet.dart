import 'package:baxa_core/baxa_core.dart';

import 'state.dart';

Future<void> showItem(BuildContext context, MenuItem item) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _ItemSheet(item),
    );

class _ItemSheet extends StatefulWidget {
  const _ItemSheet(this.item);
  final MenuItem item;
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late int _variant = widget.item.variants.first.id;
  final _addons = <int>{};
  final _comment = TextEditingController();
  int _qty = 1;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final unit = item.variants.firstWhere((v) => v.id == _variant).price + item.addons.where((a) => _addons.contains(a.id)).fold<int>(0, (s, a) => s + a.price);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (item.image != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: FoodImage(item.image, width: double.infinity, height: 230, radius: 16)),
              Text(item.name, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, height: 1.2)),
              if (item.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(item.description, style: const TextStyle(color: Brand.muted, fontSize: 15, height: 1.4))),
              if (item.variants.length > 1) ...[
                SectionTitle(tr('choose_size')),
                RadioGroup<int>(
                  groupValue: _variant,
                  onChanged: (v) => setState(() => _variant = v!),
                  child: Column(children: [
                    for (final v in item.variants)
                      RadioListTile(value: v.id, contentPadding: EdgeInsets.zero, title: Text(v.name, style: const TextStyle(fontWeight: FontWeight.w600)), secondary: Text(sum(v.price), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                  ]),
                ),
              ],
              if (item.addons.isNotEmpty) ...[
                SectionTitle(tr('addons')),
                for (final a in item.addons)
                  CheckboxListTile(
                    value: _addons.contains(a.id), contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
                    title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)), secondary: Text('+${sum(a.price)}'),
                    onChanged: (v) => setState(() => v! ? _addons.add(a.id) : _addons.remove(a.id)),
                  ),
              ],
              const SizedBox(height: 14),
              TextField(controller: _comment, maxLength: 200, decoration: InputDecoration(hintText: tr('item_comment'), counterText: '')),
            ]),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Row(children: [
              QtyStepper(qty: _qty, min: 1, onChanged: (q) => setState(() => _qty = q)),
              const SizedBox(width: 14),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    cart.add(CartLine(_variant, _addons.toList(), _qty, _comment.text.trim()));
                    Navigator.pop(context);
                  },
                  child: Text('${tr('add')} · ${sum(unit * _qty)}', textAlign: TextAlign.center),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.qty, required this.onChanged, this.min = 0});
  final int qty;
  final int min;
  final void Function(int) onChanged;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE8DECB))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: tr('less'), onPressed: qty > min ? () => onChanged(qty - 1) : null, icon: Icon(qty == 1 && min == 0 ? Icons.delete_outline_rounded : Icons.remove_rounded)),
          SizedBox(width: 26, child: Text('$qty', textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          IconButton(tooltip: tr('more'), onPressed: qty < 50 ? () => onChanged(qty + 1) : null, icon: const Icon(Icons.add_rounded)),
        ]),
      );
}
