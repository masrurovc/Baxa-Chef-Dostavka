import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'home.dart';
import 'store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(Notifications.init());
  unawaited(session.init());
  runApp(
    BaxaApp(
      session: session,
      title: 'Baxa Chef Restoran',
      home: (_) => session.signedIn ? const HomePage() : StaffLogin(session: session, app: 'restaurant', title: tr('app_restaurant')),
    ),
  );
}
