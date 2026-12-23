import 'package:baxa_core/baxa_core.dart';

import 'address.dart';
import 'cards.dart';
import 'chat.dart';
import 'login.dart';
import 'menu.dart';
import 'phone.dart';
import 'state.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Future<void> _rename(BuildContext context) async {
    final name = await askText(context, tr('your_name'), initial: session.me!['name'] as String, keyboard: TextInputType.name);
    if (name != null) await guard(() async => session.updateMe(await api.put('/me', {'name': name}) as Json));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([session, unread, favorites]),
          builder: (context, _) {
            final me = session.me;
            final c = session.config;
            return ListView(padding: EdgeInsets.zero, children: [
              SuzaniBackground(
                radius: const BorderRadius.vertical(bottom: Radius.circular(32)),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 22, 20, 26),
                  child: me == null
                      ? Column(children: [
                          const Logo(size: 96),
                          const SizedBox(height: 14),
                          Text(tr('guest_profile'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.cream, height: 1.45, fontSize: 15)),
                          const SizedBox(height: 18),
                          FilledButton(style: FilledButton.styleFrom(backgroundColor: Brand.cream, foregroundColor: Brand.maroon), onPressed: () => requireSignIn(context), child: Text(tr('sign_in'))),
                        ])
                      : Column(children: [
                          Row(children: [
                            Container(width: 66, height: 66, alignment: Alignment.center, decoration: const BoxDecoration(color: Brand.cream, shape: BoxShape.circle), child: Text((me['name'] as String).characters.first.toUpperCase(), style: display(32, color: Brand.red))),
                            const SizedBox(width: 16),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(me['name'] as String, style: display(23, color: Colors.white)), const SizedBox(height: 3), Text(me['phone_verified'] == true ? phoneText(me['phone'] as String?) : '@${me['telegram_username'] ?? 'telegram'}', style: TextStyle(color: Brand.cream.withValues(alpha: .8)))])),
                            IconButton(tooltip: tr('edit'), onPressed: () => _rename(context), icon: const Icon(Icons.edit_rounded, color: Brand.cream)),
                          ]),
                          if ((c?.bonusPercent ?? 0) > 0) ...[const SizedBox(height: 20), Pressable(onTap: () => push(context, const BonusPage()), child: BonusCard(me['bonus'] as int? ?? 0))],
                        ]),
                ),
              ),
              const UpdateBanner(),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (me != null)
                    _Group([
                      _Row(Icons.favorite_rounded, tr('favorites'), note: favorites.value.isEmpty ? null : '${favorites.value.length}', onTap: () => push(context, const FavoritesPage())),
                      _Row(Icons.location_on_rounded, tr('my_addresses'), onTap: () => push(context, const AddressesPage())),
                      _Row(Icons.phone_rounded, me['phone_verified'] == true ? tr('phone') : tr('add_phone'), note: me['phone_verified'] == true ? phoneText(me['phone'] as String?) : null, onTap: () => push(context, const PhonePage())),
                      _Row(Icons.chat_bubble_rounded, tr('nav_chat'), note: unread.value > 0 ? '${unread.value}' : null, onTap: () => push(context, const ChatPage())),
                    ]),
                  const SizedBox(height: 22),
                  Text(tr('language'), style: display(20)),
                  const SizedBox(height: 10),
                  LanguagePicker(session),
                  if (c != null) ...[
                    const SizedBox(height: 22),
                    Text(c.name, style: display(20)),
                    const SizedBox(height: 10),
                    _Group([
                      if (c.phone.isNotEmpty) _Row(Icons.call_rounded, phoneText(c.phone), onTap: () => callPhone(c.phone)),
                      if (c.address.isNotEmpty) _Row(Icons.storefront_rounded, c.address, onTap: () => navigateTo(c.lat, c.lng)),
                      ExpansionTile(
                        shape: const Border(), leading: const Icon(Icons.schedule_rounded, color: Brand.red), title: Text(tr('working_hours'), style: const TextStyle(fontWeight: FontWeight.w600)), childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                        children: [for (final (i, h) in c.hours.indexed) Pair(tr('day_$i'), h['closed'] == true ? tr('day_off') : '${h['open']} – ${h['close']}')],
                      ),
                      ExpansionTile(
                        shape: const Border(), leading: const Icon(Icons.speed_rounded, color: Brand.red), title: Text(tr('delivery_price'), style: const TextStyle(fontWeight: FontWeight.w600)), childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                        children: [Pair(tr('tariff_base', {'km': c.tariff.baseKm}), sum(c.tariff.baseFare)), Pair(tr('tariff_km'), sum(c.tariff.perKm)), Pair(tr('tariff_wait', {'n': c.tariff.waitFreeMin}), sum(c.tariff.waitPerMin))],
                      ),
                    ]),
                  ],
                  if (me != null) ...[
                    const SizedBox(height: 26),
                    SizedBox(width: double.infinity, child: OutlinedButton.icon(icon: const Icon(Icons.logout_rounded), label: Text(tr('sign_out')), onPressed: () async { if (await confirm(context, tr('sign_out_q'), yes: tr('sign_out'))) await session.signOut(); })),
                    Center(
                      child: TextButton(
                        onPressed: () async {
                          if (!await confirm(context, tr('delete_account_q'), text: tr('delete_account_text'), yes: tr('delete'), danger: true)) return;
                          await guard(() async { await api.delete('/me'); await session.signOut(); cart.clear(); });
                        },
                        child: Text(tr('delete_account'), style: const TextStyle(color: Brand.muted)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const Center(child: Text('Baxa Chef $appVersion', style: TextStyle(color: Brand.muted, fontSize: 12))),
                ]),
              ),
            ]);
          },
        ),
      );
}

class _Group extends StatelessWidget {
  const _Group(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: softShadow),
        child: Material(type: MaterialType.transparency, child: Column(children: [for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(indent: 56), c]])),
      );
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.title, {required this.onTap, this.note});
  final IconData icon;
  final String title;
  final String? note;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: Brand.red), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (note != null) Text(note!, style: const TextStyle(color: Brand.muted, fontSize: 14)), const Icon(Icons.chevron_right_rounded, color: Brand.muted)]), onTap: onTap,
      );
}

/// Tilla bonus kartasi.
class BonusCard extends StatelessWidget {
  const BonusCard(this.balance, {super.key});
  final int balance;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          height: 128, decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFE9C479), Color(0xFFB98A3A), Color(0xFF8A6220)])),
          child: Stack(children: [
            const Positioned(right: -36, top: -30, bottom: -30, width: 190, child: Opacity(opacity: .28, child: PlateArt(seed: 0, background: false))),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Row(children: [const Icon(Icons.workspace_premium_rounded, color: Color(0xFF3F2500), size: 20), const SizedBox(width: 6), Text(tr('bonus_card'), style: const TextStyle(color: Color(0xFF3F2500), fontWeight: FontWeight.w700))]),
                CountUp(balance, format: sum, duration: const Duration(milliseconds: 900), style: display(32, color: const Color(0xFF2B1800))),
                Text(tr('bonus_rate', {'n': session.config?.bonusPercent ?? 0}), style: const TextStyle(color: Color(0xFF3F2500), fontSize: 13)),
              ]),
            ),
          ]),
        ),
      );
}

class BonusPage extends StatelessWidget {
  const BonusPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('bonus'))),
        body: Loader<Json>(
          load: () async => await api.get('/me/bonus') as Json,
          builder: (context, data, reload) {
            final history = (data['history'] as List).cast<Json>();
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.all(18), children: [
                BonusCard(data['balance'] as int),
                const SizedBox(height: 18),
                Text(tr('bonus_how', {'n': session.config?.bonusPercent ?? 0, 'max': session.config?.bonusMaxPercent ?? 0}), style: const TextStyle(color: Brand.muted, height: 1.5)),
                const SizedBox(height: 22),
                if (history.isNotEmpty) Text(tr('bonus_history'), style: display(21)),
                for (final h in history)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon((h['amount'] as int) > 0 ? Icons.add_circle_rounded : Icons.remove_circle_rounded, color: (h['amount'] as int) > 0 ? Brand.green : Brand.red),
                    title: Text(tr('bonus_${h['reason']}'), style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('${h['order_number'] == null ? '' : '№${h['order_number']} · '}${dateTimeText(DateTime.parse(h['created_at'] as String))}'),
                    trailing: Text('${(h['amount'] as int) > 0 ? '+' : ''}${digits(h['amount'] as int)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
              ]),
            );
          },
        ),
      );
}

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('favorites'))),
        body: ValueListenableBuilder(
          valueListenable: favorites,
          builder: (context, set, _) {
            final items = (menu.value?.items ?? const <MenuItem>[]).where((i) => set.contains(i.id)).toList();
            return items.isEmpty
                ? Empty(icon: Icons.favorite_border_rounded, title: tr('favorites_empty'), text: tr('favorites_empty_text'))
                : ListView(padding: const EdgeInsets.all(16), children: [for (final i in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: ItemRow(i, hero: 'fav'))]);
          },
        ),
      );
}
