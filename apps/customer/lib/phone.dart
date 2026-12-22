import 'dart:async';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/services.dart';

import 'state.dart';

/// Telefon raqami. Kod Telegramdagi "Verification Codes" chatiga keladi.
class PhonePage extends StatefulWidget {
  const PhonePage({super.key});
  @override
  State<PhonePage> createState() => _PhonePageState();
}

class _PhonePageState extends State<PhonePage> {
  final _phone = TextEditingController(text: '+998 ');
  final _code = TextEditingController();
  String? _sentTo;
  int _wait = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final phone = '+${_phone.text.replaceAll(RegExp(r'\D'), '')}';
    if (!RegExp(r'^\+998\d{9}$').hasMatch(phone) && !RegExp(r'^\+(?!998)[1-9]\d{8,14}$').hasMatch(phone)) return showMessage(tr('phone_wrong'));
    await api.post('/me/phone', {'phone': phone});
    if (!mounted) return;
    setState(() {
      _sentTo = phone;
      _wait = 60;
      _code.clear();
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (--_wait <= 0) t.cancel();
      setState(() {});
    });
  }

  Future<void> _verify() async {
    if (_code.text.length != 6) return showMessage(tr('code_enter'));
    await session.updateMe(await api.post('/me/phone/verify', {'code': _code.text}) as Json);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('phone_title'))),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text(_sentTo == null ? tr('phone_text') : tr('code_text', {'phone': phoneText(_sentTo)}), style: const TextStyle(fontSize: 16, height: 1.45)),
          const SizedBox(height: 20),
          if (_sentTo == null) ...[
            TextField(
              controller: _phone, autofocus: true, keyboardType: TextInputType.phone, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d+ ]')), LengthLimitingTextInputFormatter(20)],
              decoration: InputDecoration(labelText: tr('phone')),
            ),
            const SizedBox(height: 18),
            BusyButton(label: tr('send_code'), icon: Icons.send_rounded, onPressed: _send),
          ] else ...[
            TextField(
              controller: _code, autofocus: true, keyboardType: TextInputType.number, textAlign: TextAlign.center, autofillHints: const [AutofillHints.oneTimeCode],
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 10),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              onChanged: (v) {
                if (v.length == 6) unawaited(guard(_verify));
              },
              decoration: InputDecoration(labelText: tr('code')),
            ),
            const SizedBox(height: 18),
            BusyButton(label: tr('confirm'), onPressed: _verify),
            const SizedBox(height: 10),
            TextButton(onPressed: _wait > 0 ? null : () => guard(_send), child: Text(_wait > 0 ? tr('resend_in', {'s': _wait}) : tr('resend'))),
            TextButton(onPressed: () => setState(() => _sentTo = null), child: Text(tr('change_number'))),
          ],
        ]),
      );
}
