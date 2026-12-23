import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'address.dart';
import 'cards.dart';
import 'chat.dart';
import 'item_page.dart';
import 'login.dart';
import 'order.dart';
import 'profile.dart';
import 'state.dart';

class MenuPage extends StatefulWidget {
  const MenuPage({super.key});
  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> {
  final _scroll = ScrollController();
  final _tabs = ScrollController();
  final _sections = <int, GlobalKey>{};
  final _chips = <int, GlobalKey>{};
  int? _active;
  bool _jumping = false;
  static const _pinned = 62.0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_spy);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _tabs.dispose();
    super.dispose();
  }

  double? _offsetOf(int id) {
    final r = _sections[id]?.currentContext?.findRenderObject();
    return r is RenderSliver && r.geometry != null ? r.constraints.precedingScrollExtent - _pinned : null;
  }

  /// Ro'yxat surilganda tepadagi bo'lim nomi o'zi almashadi.
  void _spy() {
    if (_jumping) return;
    int? now;
    for (final id in _sections.keys) {
      final at = _offsetOf(id);
      if (at != null && at <= _scroll.offset + 24) now = id;
    }
    if (now != _active) _setActive(now);
  }

  void _setActive(int? id) {
    setState(() => _active = id);
    final chip = _chips[id]?.currentContext;
    if (chip != null) unawaited(Scrollable.ensureVisible(chip, alignment: .5, duration: const Duration(milliseconds: 260), curve: Curves.easeOut));
  }

  Future<void> _jump(int id) async {
    final to = _offsetOf(id);
    if (to == null) return;
    _jumping = true;
    _setActive(id);
    await _scroll.animateTo(to.clamp(0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 480), curve: Curves.easeInOutCubic);
    _jumping = false;
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Container(color: const Color(0xFF63040C), height: MediaQuery.paddingOf(context).top),
        Expanded(
          child: Loader<MenuData>(
            load: loadMenu,
            live: session.live,
            loading: const _Skeleton(),
            builder: (context, data, reload) {
              final categories = data.categories.where((c) => data.items.any((i) => i.categoryId == c.id)).toList();
              for (final c in categories) {
                _sections.putIfAbsent(c.id, GlobalKey.new);
                _chips.putIfAbsent(c.id, GlobalKey.new);
              }
              final width = MediaQuery.sizeOf(context).width;
              final columns = (width / 230).floor().clamp(2, 5);
              return RefreshIndicator(
                onRefresh: () => Future.wait([reload(), session.refreshConfig(), loadFavorites()]),
                child: CustomScrollView(controller: _scroll, slivers: [
                  const SliverToBoxAdapter(child: _Header()),
                  const SliverToBoxAdapter(child: UpdateBanner()),
                  if (session.signedIn) const SliverToBoxAdapter(child: ActiveOrders()),
                  SliverToBoxAdapter(child: _Banners(data)),
                  SliverToBoxAdapter(child: _Shelf(title: tr(data.hasSales ? 'popular' : 'recommended'), items: data.popular)),
                  ValueListenableBuilder(
                    valueListenable: favorites,
                    builder: (context, set, _) {
                      final items = data.items.where((i) => set.contains(i.id)).toList();
                      return SliverToBoxAdapter(child: items.isEmpty ? null : _Shelf(title: tr('favorites'), items: items));
                    },
                  ),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _Pinned(
                      height: _pinned,
                      child: ListView(controller: _tabs, scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), children: [
                        for (final c in categories) _Chip(key: _chips[c.id], label: c.name, on: (_active ?? categories.first.id) == c.id, onTap: () => _jump(c.id)),
                      ]),
                    ),
                  ),
                  for (final c in categories) ...[
                    SliverToBoxAdapter(key: _sections[c.id], child: Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 14), child: Text(c.name, style: display(25)))),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: 262, crossAxisSpacing: 12, mainAxisSpacing: 14),
                        itemCount: data.items.where((i) => i.categoryId == c.id).length,
                        itemBuilder: (context, n) => Appear(index: n % 4, child: ItemCard(data.items.where((i) => i.categoryId == c.id).elementAt(n), hero: 'menu')),
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 36)),
                ]),
              );
            },
          ),
        ),
      ]);
}

class _Pinned extends SliverPersistentHeaderDelegate {
  _Pinned({required this.child, required this.height});
  final Widget child;
  final double height;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(color: Brand.paper, boxShadow: overlapsContent ? const [BoxShadow(color: Color(0x1A401A10), blurRadius: 14, offset: Offset(0, 5))] : const []),
        child: child,
      );
  @override
  bool shouldRebuild(_Pinned old) => true;
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 18), alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? Brand.maroon : Colors.white, borderRadius: BorderRadius.circular(21), border: Border.all(color: on ? Brand.maroon : Brand.line)),
            child: Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: on ? Brand.cream : Brand.ink)),
          ),
        ),
      );
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session, address, unread]),
        builder: (context, _) {
          final c = session.config;
          final open = c?.open ?? true;
          final name = (session.me?['name'] as String? ?? '').split(' ').first;
          return Stack(children: [
            SuzaniBackground(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 76),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Logo(size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Pressable(
                        onTap: () async {
                          if (!await requireSignIn(context) || !context.mounted) return;
                          final a = await push<Json>(context, const AddressesPage(pick: true));
                          if (a != null) address.value = a;
                        },
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('deliver_to'), style: TextStyle(color: Brand.cream.withValues(alpha: .7), fontSize: 12.5)),
                          Row(children: [
                            Flexible(child: Text(address.value?['address'] as String? ?? tr('choose_address'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15.5))),
                            const Icon(Icons.keyboard_arrow_down_rounded, color: Brand.cream),
                          ]),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _Round(icon: Icons.chat_bubble_rounded, badge: unread.value, label: tr('nav_chat'), onTap: () async {
                      if (await requireSignIn(context) && context.mounted) await push(context, const ChatPage());
                    }),
                  ]),
                  const SizedBox(height: 24),
                  Text(name.isEmpty ? tr('hero_guest') : tr('hero_name', {'name': name}), style: display(31, color: Brand.cream, height: 1.12)),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _Pill(icon: Icons.circle, iconSize: 9, iconColor: open ? const Color(0xFF7BE09B) : const Color(0xFFFF8A80), text: open ? tr('open_now') : closedText(c)),
                    if (c?.rating != null) _Pill(icon: Icons.star_rounded, iconColor: const Color(0xFFF3C35B), text: '${c!.rating} (${c.ratingCount})'),
                    if (session.signedIn && (c?.bonusPercent ?? 0) > 0)
                      Pressable(onTap: () => push(context, const BonusPage()), child: _Pill(icon: Icons.workspace_premium_rounded, iconColor: const Color(0xFFF3C35B), text: tr('bonus_n', {'n': digits(session.me?['bonus'] as int? ?? 0)}))),
                  ]),
                ]),
              ),
            ),
            Positioned(left: 0, right: 0, bottom: -1, child: Container(height: 30, decoration: const BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.vertical(top: Radius.circular(30))))),
            Positioned(
              left: 20, right: 20, bottom: 0,
              child: Pressable(
                label: tr('search_menu'), onTap: () => push(context, const SearchPage()),
                child: Container(
                  height: 54, padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: softShadow),
                  child: Row(children: [const Icon(Icons.search_rounded, color: Brand.red), const SizedBox(width: 12), Text(tr('search_menu'), style: const TextStyle(color: Brand.muted, fontSize: 16))]),
                ),
              ),
            ),
          ]);
        },
      );
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.onTap, required this.label, this.badge = 0});
  final IconData icon;
  final VoidCallback onTap;
  final String label;
  final int badge;
  @override
  Widget build(BuildContext context) => Pressable(
        label: label, onTap: onTap,
        child: Badge(
          isLabelVisible: badge > 0, label: Text('$badge'), backgroundColor: Brand.gold,
          child: Container(width: 46, height: 46, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .13), shape: BoxShape.circle), child: Icon(icon, color: Brand.cream, size: 21)),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text, required this.iconColor, this.iconSize = 16});
  final IconData icon;
  final String text;
  final Color iconColor;
  final double iconSize;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(16)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: iconSize, color: iconColor), const SizedBox(width: 7), Flexible(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)))]),
      );
}

/// Aksiyalar: egasi yaratganlari va doimiy ikkita (bonus, stol band qilish).
class _Banners extends StatefulWidget {
  const _Banners(this.data);
  final MenuData data;
  @override
  State<_Banners> createState() => _BannersState();
}

class _BannersState extends State<_Banners> {
  late final _pages = PageController(viewportFraction: .9);
  Timer? _timer;
  int _page = 0;

  List<_BannerCard> get _cards => [
        for (final b in widget.data.banners)
          _BannerCard(
            title: localized(b['title']), text: localized(b['text']), image: b['image'] as String?, code: b['promo_code'] as String?, seed: b['id'] as int,
            onTap: () {
              final item = widget.data.item(b['item_id'] as int?);
              if (item != null) return unawaited(openItem(context, item, 'banner'));
              if (b['promo_code'] != null) {
                unawaited(Clipboard.setData(ClipboardData(text: b['promo_code'] as String)));
                showMessage(tr('promo_copied', {'code': b['promo_code']}));
              }
            },
          ),
        if ((session.config?.bonusPercent ?? 0) > 0)
          _BannerCard(title: tr('banner_bonus', {'n': session.config!.bonusPercent}), text: tr('banner_bonus_text'), seed: 3, color: const Color(0xFF6A4A12), onTap: () async {
            if (await requireSignIn(context) && mounted) await push(context, const BonusPage());
          }),
        _BannerCard(title: tr('banner_table'), text: tr('banner_table_text'), seed: 7, color: const Color(0xFF123A40), onTap: () => tab.value = 3),
      ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_pages.hasClients || tab.value != 0 || MediaQuery.disableAnimationsOf(context) || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      final count = _cards.length;
      if (count > 1) unawaited(_pages.animateToPage((_page + 1) % count, duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(children: [
        SizedBox(height: 150, child: PageView(controller: _pages, padEnds: cards.length < 2, onPageChanged: (i) => setState(() => _page = i), children: [for (final c in cards) Padding(padding: const EdgeInsets.only(left: 16), child: c)])),
        if (cards.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < cards.length; i++) AnimatedContainer(duration: const Duration(milliseconds: 260), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _page ? 22 : 7, height: 7, decoration: BoxDecoration(color: i == _page ? Brand.red : const Color(0xFFDCCDB2), borderRadius: BorderRadius.circular(4))),
            ]),
          ),
      ]),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.title, required this.text, required this.seed, required this.onTap, this.image, this.code, this.color = const Color(0xFF7A0711)});
  final String title;
  final String text;
  final String? image;
  final String? code;
  final int seed;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(fit: StackFit.expand, children: [
            if (image != null) FoodImage(image, radius: 0) else DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Colors.white, .12)!, color]))),
            if (image != null) const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xD9200000), Color(0x33200000)]))),
            if (image == null) Positioned(right: -34, top: -8, bottom: -26, width: 190, child: PlateArt(seed: seed, background: false)),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 16, image == null ? 150 : 40, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: display(21, color: Colors.white, height: 1.12)),
                if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 13, height: 1.25))),
                if (code != null)
                  Container(
                    margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: Brand.cream, borderRadius: BorderRadius.circular(9)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [Text(code!, style: const TextStyle(color: Brand.maroon, fontWeight: FontWeight.w800, letterSpacing: 1)), const SizedBox(width: 6), const Icon(Icons.copy_rounded, size: 14, color: Brand.maroon)]),
                  ),
              ]),
            ),
          ]),
        ),
      );
}

/// Gorizontal javon: mashhur va sevimli taomlar.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.title, required this.items});
  final String title;
  final List<MenuItem> items;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 26),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(title, style: display(25))),
          SizedBox(
            height: 254,
            child: ListView.separated(
              scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 14, 20, 6), itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => Appear(index: i, child: PlateCard(items[i], hero: title)),
            ),
          ),
        ]),
      );
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) => ListView(physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero, children: [
        const _Header(),
        const Padding(padding: EdgeInsets.fromLTRB(20, 22, 20, 22), child: Shimmer(height: 150, radius: 26)),
        for (var r = 0; r < 2; r++)
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 14), child: Row(children: [Expanded(child: Shimmer(height: 240, radius: 22)), SizedBox(width: 12), Expanded(child: Shimmer(height: 240, radius: 22))])),
      ]);
}

/// Yangi APK chiqqan bo'lsa ko'rinadi.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) => !newerVersion(session.config?.version)
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Panel(
                  color: const Color(0xFFF6E8C8), onTap: () => openWeb('https://baxachef.uz'),
                  child: Row(children: [const Icon(Icons.system_update_rounded, color: Brand.gold), const SizedBox(width: 12), Expanded(child: Text(tr('update_available'), style: const TextStyle(fontWeight: FontWeight.w700))), const Icon(Icons.chevron_right_rounded)]),
                ),
              ),
      );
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
    if (i == 0 && '${pad2(now.hour)}:${pad2(now.minute)}'.compareTo(open) >= 0) continue;
    return tr(i == 0 ? 'opens_today' : i == 1 ? 'opens_tomorrow' : 'opens_on', {'time': open, 'day': tr('day_${(now.weekday - 1 + i) % 7}')});
  }
  return tr('closed_now');
}

/// Bosh sahifadagi faol buyurtmalar: bosqichi va qolgan vaqti jonli ko'rinadi.
class ActiveOrders extends StatelessWidget {
  const ActiveOrders({super.key});
  @override
  Widget build(BuildContext context) => Loader<List<Order>>(
        live: session.live,
        reloadOn: const {'order'},
        loading: const SizedBox.shrink(),
        load: () async => (await api.get('/orders') as List).cast<Json>().map(Order.new).where((o) => o.active).toList(),
        builder: (context, orders, _) => Column(children: [
          for (final o in orders)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: Pressable(
                onTap: () => push(context, OrderPage(id: o.id)),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: softShadow),
                  child: Column(children: [
                    Row(children: [
                      Container(width: 46, height: 46, decoration: const BoxDecoration(color: Color(0xFFFBE3DD), shape: BoxShape.circle), child: Icon(orderIcon(o), color: Brand.red)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(customerStatus(o), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, height: 1.2)),
                          const SizedBox(height: 2),
                          Text([tr('order_n', {'n': o.number}), if (o.status == 'on_way' && o.meter?.etaS != null) etaText(o.meter!.etaS!)].join(' · '), style: const TextStyle(color: Brand.muted, fontSize: 13)),
                        ]),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Brand.muted),
                    ]),
                    const SizedBox(height: 14),
                    ProgressLine(o),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _q = TextEditingController();
  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Uch tilda qidiradi, o'zbekcha tutuq belgisi farqini hisobga olmaydi.
  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp("['’ʻʼ`‘]"), '');

  @override
  Widget build(BuildContext context) {
    final data = menu.value;
    final q = _norm(_q.text.trim());
    final all = data?.items ?? const <MenuItem>[];
    final found = q.isEmpty ? (data?.popular ?? const <MenuItem>[]) : all.where((i) => [...(i.j['name'] as Json).values, ...(i.j['description'] as Json).values].any((v) => _norm('$v').contains(q))).toList();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 20, 8),
            child: Row(children: [
              const BackButton(),
              Expanded(child: TextField(controller: _q, autofocus: true, onChanged: (_) => setState(() {}), textInputAction: TextInputAction.search, decoration: InputDecoration(hintText: tr('search_menu'), prefixIcon: const Icon(Icons.search_rounded, color: Brand.red), suffixIcon: _q.text.isEmpty ? null : IconButton(tooltip: tr('cancel'), icon: const Icon(Icons.close_rounded), onPressed: () => setState(_q.clear))))),
            ]),
          ),
          Expanded(
            child: found.isEmpty
                ? Empty(icon: Icons.search_off_rounded, title: tr('nothing_found'), text: tr('search_other'))
                : ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 24), children: [
                    if (q.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 14), child: Text(tr('recommended'), style: display(23))),
                    for (final (i, item) in found.indexed) Padding(padding: const EdgeInsets.only(bottom: 12), child: Appear(index: i, child: ItemRow(item, hero: 'search'))),
                  ]),
          ),
        ]),
      ),
    );
  }
}
