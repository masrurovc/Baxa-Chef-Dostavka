import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brand.dart';
import 'format.dart';
import 'i18n.dart';
import 'models.dart';
import 'motion.dart';
import 'ornament.dart';
import 'realtime.dart';
import 'session.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Uchala ilovaning umumiy qobig'i: mavzu, til va oxirgi ulanish holati.
class BaxaApp extends StatelessWidget {
  const BaxaApp({super.key, required this.session, required this.title, required this.home});
  final Session session;
  final String title;
  final WidgetBuilder home;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: language,
        builder: (context, lang, _) => MaterialApp(
          title: title,
          debugShowCheckedModeBanner: false,
          theme: baxaTheme(),
          navigatorKey: navigatorKey,
          scaffoldMessengerKey: messengerKey,
          locale: Locale(lang),
          supportedLocales: const [Locale('uz'), Locale('ru'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Til almashganda butun ekran qayta quriladi, o'zgarmas (const) qismlar ham
          home: KeyedSubtree(key: ValueKey(lang), child: ListenableBuilder(listenable: session, builder: (context, _) => session.loading ? const Splash() : home(context))),
        ),
      );
}

class Splash extends StatelessWidget {
  const Splash({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(backgroundColor: Brand.maroon, body: Center(child: Logo(size: 180)));
}

/// Server aytgan versiya shu APK'dan yangiroqmi.
bool newerVersion(String? server) {
  List<int> parse(String v) => v.split('.').map((x) => int.tryParse(x) ?? 0).toList();
  if (server == null) return false;
  final a = parse(server), b = parse(appVersion);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

String etaText(int seconds) => tr('eta_min', {'n': (seconds / 60).ceil().clamp(1, 999)});

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/logo.webp', package: 'baxa_core', width: size, height: size, semanticLabel: 'Baxa Chef Chayxana');
}

String sum(num n) => tr('money', {'n': digits(n)});

void showMessage(String text) => messengerKey.currentState
  ?..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Amalni bajaradi, xatoni tushunarli matnda ko'rsatadi. Muvaffaqiyatda true qaytaradi.
Future<bool> guard(Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on ApiException catch (e) {
    showMessage(e.text);
    return false;
  }
}

/// Bosilganda band holatga o'tadi: ikki marta bosishdan himoya.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon, this.color, this.outlined = false, this.expand = true});
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final Color? color;
  final bool outlined;
  final bool expand;
  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await guard(widget.onPressed!);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || widget.onPressed == null ? null : _run;
    final child = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (_busy)
          const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
        else if (widget.icon != null)
          Icon(widget.icon, size: 20),
        if (_busy || widget.icon != null) const SizedBox(width: 10),
        Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
      ],
    );
    return widget.outlined
        ? OutlinedButton(onPressed: onPressed, style: OutlinedButton.styleFrom(foregroundColor: widget.color), child: child)
        : FilledButton(onPressed: onPressed, style: FilledButton.styleFrom(backgroundColor: widget.color), child: child);
  }
}

/// Yuklash, xato va bo'sh holatlarni bir xil ko'rsatadigan qobiq.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.live, this.reloadOn = const {}, this.loading});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  /// Berilsa, shu turdagi jonli hodisalarda (va qayta ulanganda) o'zi yangilanadi.
  final Realtime? live;
  final Set<String> reloadOn;

  /// Yuklanayotgandagi ko'rinish (skelet).
  final Widget? loading;
  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  T? _data;
  ApiException? _error;
  StreamSubscription<LiveEvent>? _sub;
  Timer? _debounce;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    unawaited(reload());
    _sub = widget.live?.events.listen((e) {
      if (e.type != 'ready' && !widget.reloadOn.contains(e.type)) return;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 250), reload);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> reload() async {
    final run = ++_run;
    try {
      final data = await widget.load();
      if (mounted && run == _run) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (!mounted || run != _run) return;
      if (_data != null) return showMessage(e.text);
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data, reload);
    if (_error != null) {
      return Empty(icon: Icons.cloud_off_rounded, title: _error!.text, action: OutlinedButton(onPressed: () => setState(() { _error = null; unawaited(reload()); }), child: Text(tr('retry'))));
    }
    return widget.loading ?? const Center(child: CircularProgressIndicator());
  }
}

class Empty extends StatelessWidget {
  const Empty({super.key, required this.icon, required this.title, this.text, this.action});
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 52, color: Brand.red.withValues(alpha: .55)),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            if (text != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(text!, textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted, height: 1.4))),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 18), child: action),
          ]),
        ),
      );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card(
        color: color,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          ?trailing,
        ]),
      );
}

class Pair extends StatelessWidget {
  const Pair(this.label, this.value, {super.key, this.bold = false, this.color});
  final String label;
  final String value;
  final bool bold;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: bold ? 17 : 15, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 5, child: Text(label, style: bold ? style : style.copyWith(color: color ?? Brand.muted))),
        const SizedBox(width: 12),
        Expanded(
          flex: 4,
          // Yirik summa bir qatorda qoladi, oddiy matn esa kichraymaydi, keyingi qatorga o'tadi
          child: bold ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(value, style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))) : Text(value, textAlign: TextAlign.end, style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ]),
    );
  }
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.icon = Icons.info_outline_rounded, this.color = Brand.amber});
  final String text;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600, height: 1.35))),
        ]),
      );
}

Color statusColor(String status) => switch (status) {
      'new' || 'requested' || 'awaiting_payment' => Brand.flame,
      'preparing' => Brand.amber,
      'ready' || 'completed' || 'confirmed' || 'arrived' => Brand.green,
      'on_way' => Brand.blue,
      'disputed' => Brand.red,
      _ => Brand.muted,
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.prefix = 'status'});
  final String status;
  final String prefix;
  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
      child: Text(tr('${prefix}_$status'), style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700)),
    );
  }
}

class FoodImage extends StatelessWidget {
  const FoodImage(this.path, {super.key, this.width, this.height, this.radius = 12, this.seed = 0});
  final String? path;
  final double? width;
  final double? height;
  final double radius;

  /// Rasmsiz taomda naqsh shu songa qarab chiziladi: har bir taomning lagani o'ziniki.
  final int seed;
  @override
  Widget build(BuildContext context) {
    final empty = PlateArt(seed: seed, width: width, height: height);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: path == null
          ? empty
          : CachedNetworkImage(imageUrl: imageUrl(path!), width: width, height: height, fit: BoxFit.cover, fadeInDuration: const Duration(milliseconds: 250), placeholder: (_, _) => Shimmer(width: width, height: height, radius: 0), errorWidget: (_, _, _) => empty),
    );
  }
}

/// Buyurtma tarkibi: uchala ilovada bir xil ko'rinadi.
class OrderLines extends StatelessWidget {
  const OrderLines(this.items, {super.key, this.prices = true, this.large = false});
  final List<OrderLine> items;
  final bool prices;
  final bool large;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final i in items)
          Padding(
            padding: EdgeInsets.symmetric(vertical: large ? 7 : 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: large ? 46 : 36, child: Text('${i.qty}×', style: TextStyle(fontSize: large ? 20 : 15, fontWeight: FontWeight.w800, color: Brand.red))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([i.name, if (i.variant.isNotEmpty) i.variant].join(' · '), style: TextStyle(fontSize: large ? 19 : 15, fontWeight: FontWeight.w600)),
                  if (i.addons.isNotEmpty) Text('+ ${i.addons.join(', ')}', style: TextStyle(fontSize: large ? 16 : 13, color: Brand.muted)),
                  if (i.comment.isNotEmpty) Text('“${i.comment}”', style: TextStyle(fontSize: large ? 16 : 13, color: Brand.amber, fontWeight: FontWeight.w600)),
                ]),
              ),
              if (prices) Text(sum(i.total), style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
      ]);
}

Future<bool> confirm(BuildContext context, String title, {String? text, String? yes, bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: text == null ? null : Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 44), backgroundColor: danger ? Brand.red : null),
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes ?? tr('yes')),
          ),
        ],
      ),
    ) ??
    false;

/// Sabab yoki izoh so'raydi. Tayyor variantlar bosilsa matn o'zi to'ladi.
Future<String?> askText(BuildContext context, String title, {String? hint, List<String> options = const [], String initial = '', bool required = true, TextInputType? keyboard}) =>
    showDialog<String>(context: context, builder: (_) => _AskText(title, hint, options, initial, required, keyboard));

class _AskText extends StatefulWidget {
  const _AskText(this.title, this.hint, this.options, this.initial, this.required, this.keyboard);
  final String title;
  final String? hint;
  final List<String> options;
  final String initial;
  final bool required;
  final TextInputType? keyboard;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _text = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.options.isNotEmpty)
              Wrap(spacing: 8, children: [for (final o in widget.options) ActionChip(label: Text(o), onPressed: () => setState(() => _text.text = o))]),
            const SizedBox(height: 12),
            TextField(controller: _text, autofocus: widget.options.isEmpty, keyboardType: widget.keyboard, maxLines: widget.keyboard == null ? 3 : 1, minLines: 1, maxLength: 300, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: widget.hint, counterText: '')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 44)),
            onPressed: widget.required && _text.text.trim().isEmpty ? null : () => Navigator.pop(context, _text.text.trim()),
            child: Text(tr('ok')),
          ),
        ],
      );
}

class LanguagePicker extends StatelessWidget {
  const LanguagePicker(this.session, {super.key, this.dark = false});
  final Session session;
  final bool dark;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
        for (final e in languages.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: language.value == e.key,
            showCheckmark: false,
            // Fon aniq beriladi: mavzudagi oq rang to'q fonda yozuvni o'qib bo'lmaydigan qiladi
            color: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? (dark ? Brand.cream : Brand.red) : (dark ? Brand.maroon : Colors.white)),
            side: BorderSide(color: dark ? Brand.cream.withValues(alpha: .4) : Brand.sand),
            labelStyle: TextStyle(fontWeight: FontWeight.w600, color: language.value == e.key ? (dark ? Brand.maroon : Colors.white) : (dark ? Brand.cream : Brand.ink)),
            onSelected: (_) => session.setLanguage(e.key),
          ),
      ]);
}

/// Aloqa uzilganda ekranning tepasida ko'rinadigan chiziq.
class ConnectionBar extends StatelessWidget {
  const ConnectionBar(this.session, {super.key});
  final Session session;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: session.live.connected,
        builder: (context, ok, _) => AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: ok || !session.signedIn
              ? const SizedBox(width: double.infinity)
              : Container(
                  width: double.infinity, color: Brand.amber, padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(tr('connecting'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                ),
        ),
      );
}

/// Kuryer va restoran ilovalari uchun login oynasi.
class StaffLogin extends StatefulWidget {
  const StaffLogin({super.key, required this.session, required this.app, required this.title});
  final Session session;
  final String app;
  final String title;
  @override
  State<StaffLogin> createState() => _StaffLoginState();
}

class _StaffLoginState extends State<StaffLogin> {
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_login.text.trim().isEmpty || _password.text.isEmpty) return showMessage(tr('fill_login'));
    final r = await widget.session.api.post('/auth/staff', {'login': _login.text.trim(), 'password': _password.text, 'app': widget.app}) as Json;
    await widget.session.signIn(r['token'] as String, r['staff'] as Json);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Brand.maroon,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(children: [
                  const Logo(size: 150),
                  const SizedBox(height: 16),
                  Text(widget.title, style: const TextStyle(color: Brand.cream, fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 24),
                  Panel(
                    padding: const EdgeInsets.all(20),
                    child: AutofillGroup(
                      child: Column(children: [
                        TextField(controller: _login, autocorrect: false, autofillHints: const [AutofillHints.username], textInputAction: TextInputAction.next, decoration: InputDecoration(labelText: tr('login'), prefixIcon: const Icon(Icons.person_outline_rounded))),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _password, obscureText: _hidden, autofillHints: const [AutofillHints.password], onSubmitted: (_) => guard(_submit),
                          decoration: InputDecoration(
                            labelText: tr('password'), prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(tooltip: tr('password'), icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _hidden = !_hidden)),
                          ),
                        ),
                        const SizedBox(height: 18),
                        BusyButton(label: tr('sign_in'), onPressed: _submit),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 22),
                  LanguagePicker(widget.session, dark: true),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Kun va soat tanlash (Toshkent vaqti). Mijoz va operator stol band qilishda ishlatadi.
class DateTimeFields extends StatelessWidget {
  const DateTimeFields({super.key, required this.day, required this.time, required this.onChanged});
  final DateTime day;
  final TimeOfDay time;
  final void Function(DateTime, TimeOfDay) onChanged;
  @override
  Widget build(BuildContext context) {
    final now = tashkentNow();
    final today = DateTime(now.year, now.month, now.day);
    return Row(children: [
      Expanded(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.calendar_month_rounded), label: Text(MaterialLocalizations.of(context).formatShortMonthDay(DateTime(day.year, day.month, day.day))),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: DateTime(day.year, day.month, day.day), firstDate: today, lastDate: today.add(const Duration(days: 59)));
            if (d != null) onChanged(d, time);
          },
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.schedule_rounded), label: Text('${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}'),
          onPressed: () async {
            final t = await showTimePicker(context: context, initialTime: time, builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
            if (t != null) onChanged(day, t);
          },
        ),
      ),
    ]);
  }
}

/// Uzun formalarda doim ko'rinib turadigan «Saqlash» tugmasi.
class SaveBar extends StatelessWidget {
  const SaveBar({super.key, required this.onSave});
  final Future<void> Function() onSave;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 648), child: BusyButton(label: tr('save'), onPressed: onSave)),
          ),
        ),
      );
}

/// Hisob daftarining bitta qatori: kuryerda ham, restoranda ham bir xil ko'rinadi.
class LedgerRow extends StatelessWidget {
  const LedgerRow(this.l, {super.key, this.onOrder});
  final Json l;
  final VoidCallback? onOrder;
  @override
  Widget build(BuildContext context) {
    final amount = l['amount'] as int, order = l['order_number'];
    final row = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([tr('entry_${l['kind']}'), if (order != null) '№$order'].join(' '), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text([dateTimeText(DateTime.parse(l['created_at'] as String)), if (l['actor'] != null) l['actor']].join(' · '), style: const TextStyle(color: Brand.muted, fontSize: 12.5)),
          if (l['note'] != '') Text(l['note'] as String, style: const TextStyle(fontSize: 13.5, height: 1.35)),
        ]),
      ),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(signed(amount), style: TextStyle(fontWeight: FontWeight.w800, color: amount > 0 ? Brand.green : Brand.red, fontFeatures: const [FontFeature.tabularFigures()])),
        Text(tr('balance_n', {'sum': digits(l['balance'] as int)}), style: const TextStyle(color: Brand.muted, fontSize: 12)),
      ]),
    ]);
    return onOrder == null ? row : InkWell(onTap: onOrder, child: row);
  }
}

/// Qoldiq va farqlar uchun: +9 000 so'm yoki −4 000 so'm.
String signed(num n) => n == 0 ? sum(0) : '${n > 0 ? '+' : '−'}${sum(n.abs())}';
