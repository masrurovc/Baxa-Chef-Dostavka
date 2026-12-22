import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/foundation.dart' show setEquals;

final session = Session(packageName: 'uz.baxachef.customer', mePath: '/me');
final cart = Cart();
Api get api => session.api;

class MenuData {
  MenuData(Json j)
      : categories = (j['categories'] as List).cast<Json>().map(Category.new).toList(),
        items = (j['items'] as List).cast<Json>().map(MenuItem.new).toList();
  final List<Category> categories;
  final List<MenuItem> items;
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

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
