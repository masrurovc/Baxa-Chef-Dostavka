import 'package:baxa_core/baxa_core.dart';
import 'package:image_picker/image_picker.dart';

import 'store.dart';

/// Menyu: hamma "tugadi" belgisini qo'ya oladi, tahrirni faqat egasi qiladi.
class MenuAdminPage extends StatelessWidget {
  const MenuAdminPage({super.key});

  Future<void> _category(BuildContext context, Json? c, int nextSort, Future<void> Function() reload) async {
    final r = await showDialog<Json>(context: context, builder: (_) => _CategoryDialog(c, nextSort));
    if (r == null) return;
    await guard(() => c == null ? api.post('/desk/categories', r) : api.put('/desk/categories/${c['id']}', r));
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loader<Json>(
        load: () async => await api.get('/desk/menu') as Json,
        builder: (context, data, reload) {
          final categories = (data['categories'] as List).cast<Json>();
          final items = (data['items'] as List).cast<Json>().map(MenuItem.new).toList();
          return Scaffold(
            appBar: AppBar(
              title: Text(tr('nav_menu')),
              actions: [if (isOwner) IconButton(tooltip: tr('new_category'), icon: const Icon(Icons.create_new_folder_rounded), onPressed: () => _category(context, null, categories.length, reload))],
            ),
            floatingActionButton: !isOwner || categories.isEmpty
                ? null
                : FloatingActionButton.extended(
                    heroTag: null, backgroundColor: Brand.red, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: Text(tr('new_item')),
                    onPressed: () async {
                      await push(context, ItemEditor(null, categories, categories.first['id'] as int, items.length));
                      await reload();
                    },
                  ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 90), children: [
                  for (final c in categories) ...[
                    SectionTitle(
                      '${localized(c['name'])}${c['active'] == true ? '' : ' (${tr('hidden')})'}',
                      trailing: isOwner ? IconButton(tooltip: tr('edit'), icon: const Icon(Icons.edit_rounded, size: 20), onPressed: () => _category(context, c, 0, reload)) : null,
                    ),
                    for (final i in items.where((i) => i.categoryId == c['id']))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Panel(
                          padding: const EdgeInsets.all(10),
                          onTap: !isOwner
                              ? null
                              : () async {
                                  await push(context, ItemEditor(i, categories, i.categoryId, 0));
                                  await reload();
                                },
                          child: Row(children: [
                            FoodImage(i.image, width: 56, height: 56, seed: i.id),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(i.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(i.variants.map((v) => [if (v.name.isNotEmpty) v.name, digits(v.price)].join(' ')).join(' · '), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                              ]),
                            ),
                            Column(children: [
                              Switch(
                                value: i.available,
                                onChanged: (v) async {
                                  await guard(() => api.put('/desk/items/${i.id}/available', {'available': v}));
                                  await reload();
                                },
                              ),
                              Text(tr(i.available ? 'on_sale' : 'sold_out'), style: TextStyle(fontSize: 11, color: i.available ? Brand.green : Brand.red, fontWeight: FontWeight.w700)),
                            ]),
                          ]),
                        ),
                      ),
                  ],
                ]),
              ),
            ),
          );
        },
      );
}

/// Uch tildagi matn maydonlari. O'zbekchasi majburiy.
class NamesField extends StatelessWidget {
  const NamesField(this.label, this.controllers, {super.key, this.lines = 1});
  final String label;
  final Map<String, TextEditingController> controllers;
  final int lines;

  static Map<String, TextEditingController> make([dynamic value]) => {for (final l in languages.keys) l: TextEditingController(text: (value as Map?)?[l] as String? ?? '')};
  static Json read(Map<String, TextEditingController> c) => {for (final e in c.entries) e.key: e.value.text.trim()};

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final e in controllers.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(controller: e.value, minLines: 1, maxLines: lines, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: '$label · ${languages[e.key]}${e.key == 'uz' && lines == 1 ? ' *' : ''}', isDense: true)),
          ),
      ]);
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog(this.c, this.nextSort);
  final Json? c;
  final int nextSort;
  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _names = NamesField.make(widget.c?['name']);
  late final _sort = TextEditingController(text: '${widget.c?['sort'] ?? widget.nextSort}');
  late bool _active = widget.c?['active'] as bool? ?? true;
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr(widget.c == null ? 'new_category' : 'category')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            NamesField(tr('table_name'), _names),
            TextField(controller: _sort, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('sort'), isDense: true)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('visible')), value: _active, onChanged: (v) => setState(() => _active = v)),
          ]),
        ),
        actions: [
          if (widget.c != null)
            TextButton(
              onPressed: () async {
                if (await guard(() => api.delete('/desk/categories/${widget.c!['id']}')) && context.mounted) Navigator.pop(context, {'name': widget.c!['name'], 'sort': 0, 'active': false, 'deleted': true});
              },
              child: Text(tr('delete'), style: const TextStyle(color: Brand.red)),
            ),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () => _names['uz']!.text.trim().isEmpty ? showMessage(tr('fill_uz')) : Navigator.pop(context, {'name': NamesField.read(_names), 'sort': int.tryParse(_sort.text) ?? 0, 'active': _active}),
            child: Text(tr('save')),
          ),
        ],
      );
}

class _PriceRow {
  _PriceRow([Json? j]) : id = j?['id'] as int?, names = NamesField.make(j?['name']), price = TextEditingController(text: j == null ? '' : '${j['price']}');
  final int? id;
  final Map<String, TextEditingController> names;
  final TextEditingController price;
  int? get value => int.tryParse(price.text.replaceAll(RegExp(r'\D'), ''));
  Json toJson() => {'id': ?id, 'name': NamesField.read(names), 'price': value};
}

class ItemEditor extends StatefulWidget {
  const ItemEditor(this.item, this.categories, this.categoryId, this.nextSort, {super.key});
  final MenuItem? item;
  final List<Json> categories;
  final int categoryId;
  final int nextSort;
  @override
  State<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<ItemEditor> {
  late final _names = NamesField.make(widget.item?.j['name']);
  late final _about = NamesField.make(widget.item?.j['description']);
  late final _sort = TextEditingController(text: '${widget.item?.j['sort'] ?? widget.nextSort}');
  late int _category = widget.categoryId;
  late String? _image = widget.item?.image;
  late final _tags = {...?widget.item?.tags};
  late final List<_PriceRow> _variants = widget.item == null ? [_PriceRow()] : [for (final v in widget.item!.j['variants'] as List) _PriceRow(v as Json)];
  late final List<_PriceRow> _addons = [for (final v in (widget.item?.j['addons'] as List? ?? const [])) _PriceRow(v as Json)];

  Future<void> _pick() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 88);
    if (file == null) return;
    final path = await api.uploadImage(await file.readAsBytes());
    if (mounted) setState(() => _image = path);
  }

  Future<void> _save() async {
    if (_names['uz']!.text.trim().isEmpty) return showMessage(tr('fill_uz'));
    if (_variants.any((v) => v.value == null) || _addons.any((v) => v.value == null || v.names['uz']!.text.trim().isEmpty)) return showMessage(tr('fill_prices'));
    if (_variants.length > 1 && _variants.any((v) => v.names['uz']!.text.trim().isEmpty)) return showMessage(tr('fill_variant_names'));
    final body = {
      'category_id': _category, 'name': NamesField.read(_names), 'description': NamesField.read(_about), 'image': _image, 'available': widget.item?.available ?? true, 'sort': int.tryParse(_sort.text) ?? 0, 'tags': _tags.toList(),
      'variants': [for (final v in _variants) v.toJson()], 'addons': [for (final v in _addons) v.toJson()],
    };
    widget.item == null ? await api.post('/desk/items', body) : await api.put('/desk/items/${widget.item!.id}', body);
    if (mounted) Navigator.pop(context);
  }

  Widget _rows(List<_PriceRow> rows, String label, {required int min}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, r) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              child: Column(children: [
                Row(children: [
                  Expanded(child: TextField(controller: r.price, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('price_sum'), isDense: true))),
                  if (rows.length > min) IconButton(tooltip: tr('delete'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => setState(() => rows.removeAt(i))),
                ]),
                if (rows.length > 1 || min == 0 || r.names['uz']!.text.isNotEmpty) ...[const SizedBox(height: 10), NamesField(label, r.names)],
              ]),
            ),
          ),
        TextButton.icon(onPressed: () => setState(() => rows.add(_PriceRow())), icon: const Icon(Icons.add_rounded), label: Text(tr('add'))),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr(widget.item == null ? 'new_item' : 'edit')),
          actions: [
            if (widget.item != null)
              IconButton(
                tooltip: tr('delete'), icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  if (!await confirm(context, tr('delete_q', {'name': widget.item!.name}), yes: tr('delete'), danger: true)) return;
                  if (await guard(() => api.delete('/desk/items/${widget.item!.id}')) && context.mounted) Navigator.pop(context);
                },
              ),
          ],
        ),
        bottomNavigationBar: SaveBar(onSave: _save),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              FoodImage(_image, width: double.infinity, height: 200, radius: 24, seed: widget.item?.id ?? 0),
              const SizedBox(height: 10),
              BusyButton(label: tr(_image == null ? 'add_photo' : 'change_photo'), icon: Icons.photo_camera_rounded, outlined: true, onPressed: _pick),
              const SizedBox(height: 18),
              DropdownButtonFormField<int>(
                initialValue: _category, decoration: InputDecoration(labelText: tr('category')),
                items: [for (final c in widget.categories) DropdownMenuItem(value: c['id'] as int, child: Text(localized(c['name'])))],
                onChanged: (v) => _category = v!,
              ),
              const SizedBox(height: 14),
              NamesField(tr('table_name'), _names),
              NamesField(tr('description'), _about, lines: 3),
              TextField(controller: _sort, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('sort'), isDense: true)),
              const SizedBox(height: 14),
              Wrap(spacing: 8, children: [for (final t in ['hit', 'new', 'spicy', 'chef']) FilterChip(label: Text(tr('tag_$t')), selected: _tags.contains(t), checkmarkColor: Colors.white, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: _tags.contains(t) ? Colors.white : Brand.ink), onSelected: (v) => setState(() => v ? _tags.add(t) : _tags.remove(t)))]),
              SectionTitle(tr('variants')),
              Text(tr('variants_help'), style: const TextStyle(color: Brand.muted, height: 1.35)),
              const SizedBox(height: 10),
              _rows(_variants, tr('variant_name'), min: 1),
              SectionTitle(tr('addons')),
              _rows(_addons, tr('table_name'), min: 0),
            ]),
          ),
        ),
      );
}
