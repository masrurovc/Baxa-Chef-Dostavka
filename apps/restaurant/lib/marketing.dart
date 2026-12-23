import 'package:baxa_core/baxa_core.dart';
import 'package:image_picker/image_picker.dart';

import 'menu_admin.dart';
import 'store.dart';

/// Aksiyalar: promokodlar va bosh sahifa bannerlari.
class MarketingPage extends StatelessWidget {
  const MarketingPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('marketing')), bottom: TabBar(labelColor: Brand.cream, unselectedLabelColor: Brand.cream.withValues(alpha: .6), indicatorColor: Brand.cream, tabs: [Tab(text: tr('promos')), Tab(text: tr('banners'))])),
          body: const TabBarView(children: [_Promos(), _Banners()]),
        ),
      );
}

class _Promos extends StatelessWidget {
  const _Promos();
  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
        load: () async => (await api.get('/desk/promos') as List).cast<Json>(),
        builder: (context, list, reload) => Scaffold(
          floatingActionButton: FloatingActionButton.extended(heroTag: null, backgroundColor: Brand.red, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: Text(tr('new_promo')), onPressed: () async { await push(context, const PromoEditor(null)); await reload(); }),
          body: list.isEmpty
              ? Empty(icon: Icons.local_offer_rounded, title: tr('promos_empty'), text: tr('promos_empty_text'))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
                  for (final p in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Opacity(
                        opacity: p['active'] == true ? 1 : .55,
                        child: Panel(
                          onTap: () async { await push(context, PromoEditor(p)); await reload(); },
                          child: Row(children: [
                            Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), decoration: BoxDecoration(color: Brand.maroon, borderRadius: BorderRadius.circular(14)), child: Text(p['kind'] == 'percent' ? '−${p['value']}%' : '−${digits(p['value'] as int)}', style: const TextStyle(color: Brand.cream, fontWeight: FontWeight.w800, fontSize: 17))),
                            const SizedBox(width: 14),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(p['code'] as String, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1, fontSize: 16)),
                              Text(tr('promo_stats', {'n': '${p['used']}${p['usage_limit'] == null ? '' : ' / ${p['usage_limit']}'}', 'sum': sum(p['given'] as int)}), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                              if (p['ends_at'] != null) Text(tr('until', {'d': dateTimeText(DateTime.parse(p['ends_at'] as String))}), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                            ])),
                            const Icon(Icons.chevron_right_rounded, color: Brand.muted),
                          ]),
                        ),
                      ),
                    ),
                ]),
        ),
      );
}

class PromoEditor extends StatefulWidget {
  const PromoEditor(this.p, {super.key});
  final Json? p;
  @override
  State<PromoEditor> createState() => _PromoEditorState();
}

class _PromoEditorState extends State<PromoEditor> {
  late final _f = {for (final k in ['code', 'value', 'max_discount', 'min_order', 'usage_limit', 'per_user_limit']) k: TextEditingController(text: '${widget.p?[k] ?? (k == 'per_user_limit' ? 1 : '')}')};
  late String _kind = widget.p?['kind'] as String? ?? 'percent';
  late bool _first = widget.p?['first_order'] as bool? ?? false;
  late bool _active = widget.p?['active'] as bool? ?? true;
  late DateTime? _ends = widget.p?['ends_at'] == null ? null : tashkent(DateTime.parse(widget.p!['ends_at'] as String));
  @override
  void dispose() {
    for (final c in _f.values) { c.dispose(); }
    super.dispose();
  }

  int? _n(String k) => int.tryParse(_f[k]!.text.replaceAll(RegExp(r'\D'), ''));

  Future<void> _save() async {
    if (!RegExp(r'^[A-Za-z0-9_-]{3,30}$').hasMatch(_f['code']!.text.trim())) return showMessage(tr('promo_code_rules'));
    final value = _n('value') ?? 0;
    if (value < 1 || _kind == 'percent' && value > 100) return showMessage(tr('fill_all'));
    final body = {
      'code': _f['code']!.text.trim(), 'kind': _kind, 'value': value, 'max_discount': _kind == 'percent' ? _n('max_discount') : null, 'min_order': _n('min_order') ?? 0, 'usage_limit': _n('usage_limit'), 'per_user_limit': _n('per_user_limit') ?? 1,
      'first_order': _first, 'active': _active, 'ends_at': _ends == null ? null : fromTashkent(_ends!.year, _ends!.month, _ends!.day, 23, 59).toIso8601String(),
    };
    widget.p == null ? await api.post('/desk/promos', body) : await api.put('/desk/promos/${widget.p!['id']}', body);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget field(String k, String label, {String? help, bool text = false}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: _f[k], keyboardType: text ? null : TextInputType.number, textCapitalization: text ? TextCapitalization.characters : TextCapitalization.none, decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2)));
    return Scaffold(
      appBar: AppBar(title: Text(tr(widget.p == null ? 'new_promo' : 'edit'))),
      bottomNavigationBar: SaveBar(onSave: _save),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            field('code', tr('promo_code'), text: true),
            SegmentedButton<String>(showSelectedIcon: false, segments: [ButtonSegment(value: 'percent', label: Text(tr('percent'))), ButtonSegment(value: 'fixed', label: Text(tr('fixed_sum')))], selected: {_kind}, onSelectionChanged: (s) => setState(() => _kind = s.first)),
            const SizedBox(height: 14),
            field('value', tr(_kind == 'percent' ? 'discount_percent' : 'discount_sum')),
            if (_kind == 'percent') field('max_discount', tr('max_discount'), help: tr('empty_no_limit')),
            field('min_order', tr('set_min_order')),
            field('usage_limit', tr('usage_limit'), help: tr('empty_no_limit')),
            field('per_user_limit', tr('per_user_limit')),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded), label: Text(_ends == null ? tr('no_end_date') : tr('until', {'d': '${pad2(_ends!.day)}.${pad2(_ends!.month)}.${_ends!.year}'})),
              onPressed: () async {
                final now = tashkentNow(), today = DateTime(now.year, now.month, now.day);
                final d = await showDatePicker(context: context, initialDate: today.add(const Duration(days: 7)), firstDate: today, lastDate: today.add(const Duration(days: 730)));
                setState(() => _ends = d);
              },
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('first_order_only')), value: _first, onChanged: (v) => setState(() => _first = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('promo_active')), value: _active, onChanged: (v) => setState(() => _active = v)),
          ]),
        ),
      ),
    );
  }
}

class _Banners extends StatelessWidget {
  const _Banners();
  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
        load: () async => ((await api.get('/desk/menu') as Json)['banners'] as List).cast<Json>(),
        builder: (context, list, reload) => Scaffold(
          floatingActionButton: FloatingActionButton.extended(heroTag: null, backgroundColor: Brand.red, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: Text(tr('new_banner')), onPressed: () async { await push(context, BannerEditor(null, list.length)); await reload(); }),
          body: list.isEmpty
              ? Empty(icon: Icons.view_carousel_rounded, title: tr('banners_empty'), text: tr('banners_empty_text'))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
                  for (final b in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        padding: const EdgeInsets.all(10), onTap: () async { await push(context, BannerEditor(b, 0)); await reload(); },
                        child: Row(children: [
                          FoodImage(b['image'] as String?, width: 96, height: 64, seed: b['id'] as int), const SizedBox(width: 14),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(localized(b['title']), style: const TextStyle(fontWeight: FontWeight.w700)), Text([if (b['promo_code'] != null) b['promo_code'], tr(b['active'] == true ? 'visible' : 'hidden')].join(' · '), style: const TextStyle(color: Brand.muted, fontSize: 13))])),
                          const Icon(Icons.chevron_right_rounded, color: Brand.muted),
                        ]),
                      ),
                    ),
                ]),
        ),
      );
}

class BannerEditor extends StatefulWidget {
  const BannerEditor(this.b, this.nextSort, {super.key});
  final Json? b;
  final int nextSort;
  @override
  State<BannerEditor> createState() => _BannerEditorState();
}

class _BannerEditorState extends State<BannerEditor> {
  late final _title = NamesField.make(widget.b?['title']);
  late final _text = NamesField.make(widget.b?['text']);
  late final _code = TextEditingController(text: widget.b?['promo_code'] as String? ?? '');
  late String? _image = widget.b?['image'] as String?;
  late bool _active = widget.b?['active'] as bool? ?? true;
  @override
  void dispose() {
    for (final c in [..._title.values, ..._text.values, _code]) { c.dispose(); }
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 88);
    if (file == null) return;
    final path = await api.uploadImage(await file.readAsBytes());
    if (mounted) setState(() => _image = path);
  }

  Future<void> _save() async {
    if (_title['uz']!.text.trim().isEmpty) return showMessage(tr('fill_uz'));
    final body = {'title': NamesField.read(_title), 'text': NamesField.read(_text), 'image': _image, 'promo_code': _code.text.trim().isEmpty ? null : _code.text.trim(), 'item_id': widget.b?['item_id'], 'active': _active, 'sort': widget.b?['sort'] ?? widget.nextSort};
    widget.b == null ? await api.post('/desk/banners', body) : await api.put('/desk/banners/${widget.b!['id']}', body);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(widget.b == null ? 'new_banner' : 'edit')), actions: [
          if (widget.b != null)
            IconButton(tooltip: tr('delete'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () async {
              if (!await confirm(context, tr('delete_q', {'name': localized(widget.b!['title'])}), yes: tr('delete'), danger: true)) return;
              if (await guard(() => api.delete('/desk/banners/${widget.b!['id']}')) && context.mounted) Navigator.pop(context);
            }),
        ]),
        bottomNavigationBar: SaveBar(onSave: _save),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              FoodImage(_image, width: double.infinity, height: 170, radius: 24, seed: 0),
              const SizedBox(height: 10),
              BusyButton(label: tr(_image == null ? 'add_photo' : 'change_photo'), icon: Icons.photo_camera_rounded, outlined: true, onPressed: _pick),
              const SizedBox(height: 16),
              NamesField(tr('banner_title'), _title), NamesField(tr('banner_text'), _text, lines: 2),
              TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr('promo_code'), helperText: tr('banner_code_help'))),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('visible')), value: _active, onChanged: (v) => setState(() => _active = v)),
            ]),
          ),
        ),
      );
}

class ReviewsPage extends StatelessWidget {
  const ReviewsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('reviews'))),
        body: Loader<List<Json>>(
          live: session.live, reloadOn: const {'review'},
          load: () async => (await api.get('/desk/reviews') as List).cast<Json>(),
          builder: (context, list, reload) {
            if (list.isEmpty) return Empty(icon: Icons.star_outline_rounded, title: tr('reviews_empty'));
            final avg = list.fold<int>(0, (s, r) => s + (r['rating'] as int)) / list.length;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Panel(
                    child: Row(children: [
                      Column(children: [Text(avg.toStringAsFixed(1).replaceAll('.', ','), style: display(44, color: Brand.red)), Stars(avg), Text(tr('reviews_n', {'n': list.length}), style: const TextStyle(color: Brand.muted, fontSize: 13))]),
                      const SizedBox(width: 22),
                      Expanded(child: Column(children: [
                        for (var s = 5; s >= 1; s--)
                          Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
                            SizedBox(width: 16, child: Text('$s', style: const TextStyle(fontWeight: FontWeight.w700))),
                            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: list.where((r) => r['rating'] == s).length / list.length, minHeight: 8, color: Brand.gold, backgroundColor: Brand.paper))),
                            SizedBox(width: 34, child: Text('${list.where((r) => r['rating'] == s).length}', textAlign: TextAlign.end, style: const TextStyle(color: Brand.muted))),
                          ])),
                      ])),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  for (final r in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [Expanded(child: Text('${r['customer']} · №${r['number']}', style: const TextStyle(fontWeight: FontWeight.w800))), Stars(r['rating'] as int)]),
                          Text([dateTimeText(DateTime.parse(r['created_at'] as String)), if (r['courier'] != null) '${tr('courier')}: ${r['courier']}${r['courier_rating'] == null ? '' : ', ${r['courier_rating']}/5'}'].join(' · '), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                          if ((r['items'] as List).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 12, runSpacing: 4, children: [for (final i in (r['items'] as List).cast<Json>()) Row(mainAxisSize: MainAxisSize.min, children: [Text(localized(i['name'])), const SizedBox(width: 5), const SvgIcon('star', size: 14, color: Brand.gold), Text(' ${i['rating']}', style: const TextStyle(fontWeight: FontWeight.w700))])])),
                          if (r['comment'] != '') Padding(padding: const EdgeInsets.only(top: 8), child: Text('“${r['comment']}”', style: const TextStyle(fontSize: 15.5, height: 1.4))),
                          if (r['reply'] != '') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Baxa Chef: ${r['reply']}', style: const TextStyle(color: Brand.red, fontWeight: FontWeight.w600))),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () async {
                                final text = await askText(context, tr('reply'), initial: r['reply'] as String);
                                if (text == null) return;
                                await guard(() => api.post('/desk/reviews/${r['order_id']}/reply', {'reply': text}));
                                await reload();
                              },
                              child: Text(tr('reply')),
                            ),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ),
            );
          },
        ),
      );
}
