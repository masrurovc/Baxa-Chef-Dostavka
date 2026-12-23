import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'state.dart';

/// Kirish kerak bo'lgan amal oldidan chaqiriladi.
Future<bool> requireSignIn(BuildContext context) async {
  if (session.signedIn) return true;
  await push(context, const LoginPage());
  return session.signedIn;
}

class SignInPrompt extends StatelessWidget {
  const SignInPrompt({super.key, required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          PageHeader(title),
          Expanded(child: Empty(icon: icon, title: tr('sign_in_needed'), text: text, action: FilledButton(onPressed: () => requireSignIn(context), child: Text(tr('sign_in'))))),
        ]),
      );
}

/// Telegram orqali kirish: bot ochiladi, Start bosilgach ilova o'zi davom etadi.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  Json? _request;
  Timer? _timer;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_poll());
  }

  Future<void> _start() async {
    final r = await api.post('/auth/telegram/start', {'lang': language.value}) as Json;
    setState(() => _request = r);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_poll()));
    if (!await _openBot()) showMessage(tr('telegram_missing'));
  }

  Future<bool> _openBot() => openBot(_request!['bot'] as String, _request!['id'] as String);

  Future<void> _poll() async {
    final r = _request;
    if (r == null || _polling) return;
    _polling = true;
    try {
      final result = await api.post('/auth/telegram/poll', {'id': r['id'], 'secret': r['secret']}) as Json;
      if (result['status'] != 'ok') return;
      _timer?.cancel();
      _request = null;
      await session.signIn(result['token'] as String, result['user'] as Json);
      showMessage(tr('welcome', {'name': session.me!['name']}));
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (e.code == 'network') return;
      _timer?.cancel();
      if (mounted) setState(() => _request = null);
      showMessage(e.text);
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Brand.maroon,
        body: SuzaniBackground(
          child: SafeArea(
            child: Column(children: [
              const Align(alignment: Alignment.centerLeft, child: BackButton(color: Brand.cream)),
              Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(children: [
                  const Logo(size: 190),
                  const SizedBox(height: 26),
                  Text(tr('login_title'), textAlign: TextAlign.center, style: display(33, color: Brand.cream)),
                  const SizedBox(height: 10),
                  Text(_request == null ? tr('login_text') : tr('login_waiting'), textAlign: TextAlign.center, style: TextStyle(color: Brand.cream.withValues(alpha: .8), fontSize: 15, height: 1.45)),
                  const SizedBox(height: 26),
                  if (_request == null)
                    BusyButton(label: tr('login_telegram'), icon: Icons.send_rounded, color: const Color(0xFF229ED9), onPressed: _start)
                  else ...[
                    const CircularProgressIndicator(color: Brand.cream),
                    const SizedBox(height: 22),
                    BusyButton(label: tr('login_reopen'), icon: Icons.send_rounded, color: const Color(0xFF229ED9), onPressed: _openBot),
                  ],
                  const SizedBox(height: 28),
                  LanguagePicker(session, dark: true),
                ]),
              ),
            ),
          ),
              ),
            ]),
          ),
        ),
      );
}
