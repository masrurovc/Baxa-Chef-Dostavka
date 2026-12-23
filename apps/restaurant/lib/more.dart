import 'package:baxa_core/baxa_core.dart';

import 'finance.dart';
import 'live.dart';
import 'marketing.dart';
import 'people.dart';
import 'report.dart';
import 'settings.dart';
import 'store.dart';

class MorePage extends StatelessWidget {
  const MorePage({super.key});
  @override
  Widget build(BuildContext context) {
    final me = session.me ?? const {};
    final links = [
      if (!isCook) ('live_map', Icons.radar_rounded, const LivePage()),
      if (isOwner) ('report', Icons.insights_rounded, const ReportPage()),
      if (isOwner) ('finance', Icons.account_balance_wallet_rounded, const FinancePage()),
      if (isOwner) ('marketing', Icons.local_offer_rounded, const MarketingPage()),
      if (!isCook) ('reviews', Icons.star_rounded, const ReviewsPage()),
      if (!isCook) ('couriers', Icons.delivery_dining_rounded, const CouriersPage()),
      if (!isCook) ('customers', Icons.people_alt_rounded, const CustomersPage()),
      if (!isCook) ('order_history', Icons.history_rounded, const OrderHistoryPage()),
      if (isOwner) ('staff', Icons.badge_rounded, const StaffPage()),
      if (isOwner) ('settings', Icons.settings_rounded, const SettingsPage()),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('nav_more'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Panel(child: Row(children: [const Logo(size: 56), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${me['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), Text(tr('role_$role'), style: const TextStyle(color: Brand.muted))]))])),
            const SizedBox(height: 14),
            if (links.isNotEmpty)
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final (i, l) in links.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(leading: Icon(l.$2, color: Brand.red), title: Text(tr(l.$1), style: const TextStyle(fontWeight: FontWeight.w600)), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => push(context, l.$3)),
                  ],
                ]),
              ),
            SectionTitle(tr('language')),
            Align(alignment: Alignment.centerLeft, child: LanguagePicker(session)),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              icon: const Icon(Icons.logout_rounded), label: Text(tr('sign_out')),
              onPressed: () async {
                if (await confirm(context, tr('sign_out_q'), yes: tr('sign_out'))) await session.signOut();
              },
            ),
          ]),
        ),
      ),
    );
  }
}
