import 'package:baxa_core/baxa_core.dart';

import 'address.dart';
import 'login.dart';
import 'phone.dart';
import 'state.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('nav_profile'))),
        body: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final me = session.me;
            final c = session.config;
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (me == null)
                Panel(
                  child: Column(children: [
                    Text(tr('guest_profile'), textAlign: TextAlign.center, style: const TextStyle(height: 1.4)),
                    const SizedBox(height: 14),
                    FilledButton(onPressed: () => requireSignIn(context), child: Text(tr('sign_in'))),
                  ]),
                )
              else
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    ListTile(
                      leading: const Icon(Icons.person_rounded, color: Brand.red),
                      title: Text(me['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: me['telegram_username'] == null ? null : Text('@${me['telegram_username']}'),
                      trailing: const Icon(Icons.edit_rounded, size: 20),
                      onTap: () async {
                        final name = await askText(context, tr('your_name'), initial: me['name'] as String, keyboard: TextInputType.name);
                        if (name != null) await guard(() async => session.updateMe(await api.put('/me', {'name': name}) as Json));
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.phone_rounded, color: Brand.red),
                      title: Text(me['phone_verified'] == true ? phoneText(me['phone'] as String?) : tr('add_phone')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => push(context, const PhonePage()),
                    ),
                    const Divider(),
                    ListTile(leading: const Icon(Icons.location_on_rounded, color: Brand.red), title: Text(tr('my_addresses')), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => push(context, const AddressesPage())),
                  ]),
                ),
              SectionTitle(tr('language')),
              Align(alignment: Alignment.centerLeft, child: LanguagePicker(session)),
              if (c != null) ...[
                SectionTitle(c.name),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    if (c.phone.isNotEmpty) ListTile(leading: const Icon(Icons.call_rounded, color: Brand.red), title: Text(phoneText(c.phone)), onTap: () => callPhone(c.phone)),
                    if (c.address.isNotEmpty) ListTile(leading: const Icon(Icons.storefront_rounded, color: Brand.red), title: Text(c.address), onTap: () => navigateTo(c.lat, c.lng)),
                    ExpansionTile(
                      shape: const Border(),
                      leading: const Icon(Icons.schedule_rounded, color: Brand.red),
                      title: Text(tr('working_hours')),
                      childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      children: [for (final (i, h) in c.hours.indexed) Pair(tr('day_$i'), h['closed'] == true ? tr('day_off') : '${h['open']} – ${h['close']}')],
                    ),
                    ExpansionTile(
                      shape: const Border(),
                      leading: const Icon(Icons.speed_rounded, color: Brand.red),
                      title: Text(tr('delivery_price')),
                      childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      children: [
                        Pair(tr('tariff_base', {'km': c.tariff.baseKm}), sum(c.tariff.baseFare)),
                        Pair(tr('tariff_km'), sum(c.tariff.perKm)),
                        Pair(tr('tariff_wait', {'n': c.tariff.waitFreeMin}), sum(c.tariff.waitPerMin)),
                      ],
                    ),
                  ]),
                ),
              ],
              if (me != null) ...[
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  icon: const Icon(Icons.logout_rounded), label: Text(tr('sign_out')),
                  onPressed: () async {
                    if (await confirm(context, tr('sign_out_q'), yes: tr('sign_out'))) await session.signOut();
                  },
                ),
                TextButton(
                  onPressed: () async {
                    if (!await confirm(context, tr('delete_account_q'), text: tr('delete_account_text'), yes: tr('delete'), danger: true)) return;
                    await guard(() async {
                      await api.delete('/me');
                      await session.signOut();
                      cart.clear();
                    });
                  },
                  child: Text(tr('delete_account'), style: const TextStyle(color: Brand.muted)),
                ),
              ],
            ]);
          },
        ),
      );
}
