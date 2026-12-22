import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'home.dart';
import 'state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(Notifications.init());
  unawaited(session.init().then((_) => cart.restore()));
  runApp(BaxaApp(session: session, title: 'Baxa Chef', home: (_) => const HomePage()));
}
