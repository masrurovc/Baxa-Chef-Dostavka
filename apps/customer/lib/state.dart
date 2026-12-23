import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/foundation.dart' show mapEquals, setEquals;

final session = Session(packageName: 'uz.baxachef.customer', mePath: '/me');
final cart = Cart();
Api get api => session.api;

class MenuData {
  MenuData(Json j)
      : categories = (j['categories'] as List).cast<Json>().map(Category.new).toList(),
        items = (j['items'] as List).cast<Json>().map(MenuItem.new).toList(),
        banners = (j['banners'] as List? ?? const []).cast<Json>();
  final List<Category> categories;
  final List<MenuItem> items;
  final List<Json> banners;

  MenuItem? item(int? id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// Ko'p sotilganlar. Hali sotuv bo'lmasa, «xit» belgisi borlari, u ham bo'lmasa har bo'limdan bittasi.
  List<MenuItem> get popular {
    final sold = items.where((i) => i.available && (i.sold > 0 || i.tags.contains('hit'))).toList()..sort((a, b) => b.sold.compareTo(a.sold));
    if (sold.length >= 3) return sold.take(8).toList();
    return [for (final c in categories) ...items.where((i) => i.available && i.categoryId == c.id).take(2)].take(6).toList();
  }

  bool get hasSales => items.where((i) => i.sold > 0).length >= 3;
}

/// Pastki paneldagi bo'lim. Boshqa sahifalar ham shu orqali savatga o'ta oladi.
final tab = ValueNotifier(0);
final unread = ValueNotifier(0);

/// Yetkazish manzili: bosh sahifa va savat uchun umumiy.
final address = ValueNotifier<Json?>(null);

Future<void> loadAddress() async {
  if (!session.signedIn) return address.value = null;
  try {
    final list = (await api.get('/addresses') as List).cast<Json>();
    address.value ??= list.firstOrNull;
  } on ApiException catch (_) {}
}

final favorites = ValueNotifier<Set<int>>({});

Future<void> loadFavorites() async {
  if (!session.signedIn) {
    favorites.value = {};
    return;
  }
  try {
    favorites.value = (await api.get('/favorites') as List).cast<int>().toSet();
  } on ApiException catch (_) {}
}

/// Yurakcha darhol o'zgaradi, server rad etsa ortga qaytadi.
Future<void> toggleFavorite(int id) async {
  final before = favorites.value;
  final on = !before.contains(id);
  favorites.value = on ? {...before, id} : ({...before}..remove(id));
  if (!await guard(() => api.put('/favorites/$id', {'on': on}))) favorites.value = before;
}

/// Eski buyurtmani savatga qaytaradi. Topilmagan yoki tugagan taomlar sonini beradi.
Future<int> reorder(Order o) async {
  final data = menu.value ?? await loadMenu();
  var missing = 0;
  for (final l in o.items) {
    final item = data.item(l.itemId);
    final variant = item?.variants.where((v) => v.id == l.variantId).firstOrNull ?? item?.variants.where((v) => mapEquals(v.j['name'] as Json, l.variantNames)).firstOrNull;
    if (item == null || !item.available || variant == null) {
      missing++;
      continue;
    }
    cart.add(CartLine(variant.id, l.addonIds.where((id) => item.addons.any((a) => a.id == id)).toList(), l.qty, l.comment));
  }
  return missing;
}

/// Oxirgi yuklangan menyu: savat narx va nomlarni shundan oladi.
final menu = ValueNotifier<MenuData?>(null);

Future<MenuData> loadMenu() async {
  final j = await api.get('/menu') as Json;
  final data = MenuData(j);
  menu.value = data;
  await session.prefs.setString('menu', jsonEncode(j));
  return data;
}

class CartLine {
  CartLine(this.variantId, this.addonIds, this.qty, this.comment);
  CartLine.fromJson(Json j) : this(j['variant_id'] as int, (j['addon_ids'] as List).cast<int>(), j['qty'] as int, j['comment'] as String);
  final int variantId;
  final List<int> addonIds;
  int qty;
  final String comment;
  Json toJson() => {'variant_id': variantId, 'addon_ids': addonIds, 'qty': qty, 'comment': comment};

  MenuItem? get item {
    for (final i in menu.value?.items ?? const <MenuItem>[]) {
      if (i.variants.any((v) => v.id == variantId)) return i;
    }
    return null;
  }

  Choice? get variant => item?.variants.firstWhere((v) => v.id == variantId);
  List<Choice> get addons => item?.addons.where((a) => addonIds.contains(a.id)).toList() ?? const [];
  bool get available => item?.available ?? false;
  int get unitPrice => (variant?.price ?? 0) + addons.fold(0, (s, a) => s + a.price);
}

/// Savat telefonda saqlanadi, ilova yopilsa ham yo'qolmaydi.
class Cart extends ChangeNotifier {
  final List<CartLine> lines = [];
  String? _key;

  void restore() {
    final cachedMenu = session.prefs.getString('menu');
    if (menu.value == null && cachedMenu != null) menu.value = MenuData(jsonDecode(cachedMenu) as Json);
    final saved = session.prefs.getString('cart');
    if (saved == null) return;
    lines.addAll((jsonDecode(saved) as List).cast<Json>().map(CartLine.fromJson));
    notifyListeners();
  }

  void add(CartLine line) {
    for (final l in lines) {
      if (l.variantId == line.variantId && l.comment == line.comment && setEquals(l.addonIds.toSet(), line.addonIds.toSet())) {
        l.qty = min(50, l.qty + line.qty);
        return _changed();
      }
    }
    lines.add(line);
    _changed();
  }

  void setQty(CartLine line, int qty) {
    if (qty <= 0) {
      lines.remove(line);
    } else {
      line.qty = min(50, qty);
    }
    _changed();
  }

  void clear() {
    lines.clear();
    _changed();
  }

  int countOf(MenuItem item) => lines.where((l) => item.variants.any((v) => v.id == l.variantId)).fold(0, (s, l) => s + l.qty);

  int get count => lines.fold(0, (s, l) => s + l.qty);
  int get total => lines.fold(0, (s, l) => s + l.unitPrice * l.qty);

  /// Bitta savat uchun bitta kalit: internet uzilib qayta yuborilsa ham ikkinchi buyurtma ochilmaydi.
  String get orderKey => _key ??= _uuid();

  void _changed() {
    _key = null;
    unawaited(session.prefs.setString('cart', jsonEncode(lines.map((l) => l.toJson()).toList())));
    notifyListeners();
  }
}

String _uuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(opacity: c, child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(c), child: child));
      },
    ));

/// Asosiy bo'limlar uchun bir xil naqshli sarlavha.
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => SuzaniBackground(
        radius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: Padding(padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 18, 20, 20), child: Row(children: [Expanded(child: Text(title, style: display(28, color: Brand.cream))), const Logo(size: 42)])),
      );
}
