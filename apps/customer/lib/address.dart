import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:geolocator/geolocator.dart';

import 'state.dart';

class AddressesPage extends StatelessWidget {
  const AddressesPage({super.key, this.pick = false});
  final bool pick;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('my_addresses'))),
        body: Loader<List<Json>>(
          load: () async => (await api.get('/addresses') as List).cast<Json>(),
          builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            for (final a in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Panel(
                  padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                  onTap: pick ? () => Navigator.pop(context, a) : null,
                  child: Row(children: [
                    const Icon(Icons.location_on_rounded, color: Brand.red),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a['address'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                        if ((a['details'] as String).isNotEmpty) Text(a['details'] as String, style: const TextStyle(color: Brand.muted)),
                      ]),
                    ),
                    IconButton(
                      tooltip: tr('delete'),
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => guard(() async {
                        await api.delete('/addresses/${a['id']}');
                        if (address.value?['id'] == a['id']) address.value = null;
                        await reload();
                      }),
                    ),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_location_alt_rounded),
              label: Text(tr('new_address')),
              onPressed: () async {
                final a = await push<Json>(context, const AddressMapPage());
                if (a != null) address.value = a;
                if (a == null) return;
                if (pick && context.mounted) return Navigator.pop(context, a);
                await reload();
              },
            ),
          ]),
        ),
      );
}

/// Xaritani surib, markazdagi belgini uyga to'g'rilaydi. Manzil matnini qo'lda tuzatish mumkin.
class AddressMapPage extends StatefulWidget {
  const AddressMapPage({super.key});
  @override
  State<AddressMapPage> createState() => _AddressMapPageState();
}

class _AddressMapPageState extends State<AddressMapPage> {
  final _map = MapController();
  final _address = TextEditingController();
  final _details = TextEditingController();
  late LatLng _center = LatLng(session.config?.lat ?? 41.311081, session.config?.lng ?? 69.240562);
  Timer? _debounce;
  bool _typed = false;
  bool _moved = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_locate(ask: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _map.dispose();
    _address.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _locate({bool ask = false}) async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        if (!ask) showMessage(tr('location_denied'));
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) return showMessage(tr('location_off'));
      final at = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
      if (!mounted || (ask && _moved)) return;
      _go(LatLng(at.latitude, at.longitude));
    } catch (_) {
      if (!ask) showMessage(tr('location_failed'));
    }
  }

  void _go(LatLng to) {
    _typed = false;
    _map.move(to, 17);
    _onMove(to, true);
  }

  void _onMove(LatLng center, bool byUser) {
    _center = center;
    if (byUser) _moved = true;
    _debounce?.cancel();
    if (_typed || !_moved) return;
    _debounce = Timer(const Duration(milliseconds: 700), () async {
      final run = ++_run;
      try {
        final r = await api.get('/geo/reverse', {'lat': '${center.latitude}', 'lng': '${center.longitude}', 'lang': language.value}) as Json;
        if (mounted && run == _run && !_typed) setState(() => _address.text = r['address'] as String);
      } on ApiException catch (_) {}
    });
  }

  Future<void> _search() async {
    final r = await showSearch<Json?>(context: context, delegate: _AddressSearch());
    if (r != null) _go(LatLng((r['lat'] as num).toDouble(), (r['lng'] as num).toDouble()));
  }

  Future<void> _save() async {
    if (!_moved) return showMessage(tr('move_map'));
    if (_address.text.trim().isEmpty) return showMessage(tr('err_address_required'));
    final a = await api.post('/addresses', {'address': _address.text.trim(), 'details': _details.text.trim(), 'lat': _center.latitude, 'lng': _center.longitude}) as Json;
    if (mounted) Navigator.pop(context, a);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('new_address')), actions: [IconButton(tooltip: tr('search_address'), onPressed: _search, icon: const Icon(Icons.search_rounded))]),
        body: Column(children: [
          Expanded(
            child: Stack(children: [
              BaxaMap(center: _center, zoom: 15, controller: _map, onMove: _onMove),
              const IgnorePointer(
                child: Center(child: Padding(padding: EdgeInsets.only(bottom: 44), child: Icon(Icons.location_on_rounded, size: 52, color: Brand.red, shadows: [Shadow(color: Colors.white, blurRadius: 8)]))),
              ),
              Positioned(right: 14, bottom: 24, child: FloatingActionButton.small(heroTag: null, tooltip: tr('my_location'), backgroundColor: Colors.white, foregroundColor: Brand.red, onPressed: _locate, child: const Icon(Icons.my_location_rounded))),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                TextField(controller: _address, maxLength: 300, onChanged: (_) => _typed = true, decoration: InputDecoration(labelText: tr('address'), counterText: '')),
                const SizedBox(height: 10),
                TextField(controller: _details, maxLength: 300, decoration: InputDecoration(labelText: tr('address_details'), hintText: tr('address_details_hint'), counterText: '')),
                const SizedBox(height: 14),
                BusyButton(label: tr('save'), onPressed: _save),
              ]),
            ),
          ),
        ]),
      );
}

class _AddressSearch extends SearchDelegate<Json?> {
  _AddressSearch() : super(searchFieldLabel: tr('search_address'));
  @override
  ThemeData appBarTheme(BuildContext context) => Theme.of(context).copyWith(
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: Brand.ink),
        inputDecorationTheme: const InputDecorationTheme(border: InputBorder.none),
      );
  @override
  List<Widget> buildActions(BuildContext context) => [IconButton(tooltip: tr('cancel'), icon: const Icon(Icons.close_rounded), onPressed: () => query = '')];
  @override
  Widget buildLeading(BuildContext context) => BackButton(onPressed: () => close(context, null));
  @override
  Widget buildSuggestions(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('search_hint'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted))));
  @override
  Widget buildResults(BuildContext context) => query.trim().length < 3
      ? buildSuggestions(context)
      : Loader<List<Json>>(
          key: ValueKey(query),
          load: () async => (await api.get('/geo/search', {'q': query.trim(), 'lang': language.value}) as List).cast<Json>(),
          builder: (context, list, _) => list.isEmpty
              ? Empty(icon: Icons.search_off_rounded, title: tr('nothing_found'), text: tr('search_use_map'))
              : ListView(children: [for (final r in list) ListTile(leading: const Icon(Icons.place_outlined), title: Text(r['address'] as String), onTap: () => close(context, r))]),
        );
}
