import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'i18n.dart';
import 'models.dart';
import 'notifications.dart';
import 'realtime.dart';

/// Uchala ilova uchun umumiy sessiya: token, til, restoran sozlamalari va jonli ulanish.
class Session extends ChangeNotifier with WidgetsBindingObserver {
  Session({required this.packageName, required this.mePath});

  /// Firebase sozlamasini tanlash uchun: uz.baxachef.customer va hokazo.
  final String packageName;
  final String mePath;
  final api = Api();
  final live = Realtime();
  late final SharedPreferences prefs;
  static const _secure = FlutterSecureStorage();

  Json? me;
  RestaurantConfig? config;
  bool loading = true;
  bool get signedIn => me != null;

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    prefs = await SharedPreferences.getInstance();
    language.value = prefs.getString('lang') ?? _deviceLang();
    api.onUnauthorized = () => unawaited(_clear());
    live.onSessionEnded = () => unawaited(refreshMe());
    final cached = prefs.getString('config');
    if (cached != null) config = RestaurantConfig(jsonDecode(cached) as Json);
    api.token = await _secure.read(key: 'token').catchError((_) => null);
    final cachedMe = prefs.getString('me');
    if (api.token != null && cachedMe != null) me = jsonDecode(cachedMe) as Json;
    loading = false;
    notifyListeners();
    await refreshConfig();
    if (api.token != null) {
      await refreshMe();
      if (signedIn) _connect();
    }
  }

  String _deviceLang() {
    final code = PlatformDispatcher.instance.locale.languageCode;
    return code == 'ru' || code == 'en' ? code : 'uz';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      live.nudge();
      unawaited(refreshConfig());
    }
  }

  Future<void> refreshConfig() async {
    try {
      final j = await api.get('/config') as Json;
      config = RestaurantConfig(j);
      await prefs.setString('config', jsonEncode(j));
      notifyListeners();
    } on ApiException catch (_) {
      // Internet yo'q: oxirgi saqlangan sozlamalar bilan ishlayveramiz
    }
  }

  Future<void> refreshMe() async {
    try {
      await updateMe(await api.get(mePath) as Json);
    } on ApiException catch (_) {}
  }

  Future<void> updateMe(Json value) async {
    me = value;
    await prefs.setString('me', jsonEncode(value));
    notifyListeners();
  }

  Future<void> signIn(String token, Json user) async {
    api.token = token;
    await _secure.write(key: 'token', value: token);
    await updateMe(user);
    _connect();
    unawaited(_sendLang());
  }

  void _connect() {
    live.start(api.token!);
    unawaited(Notifications.register(this));
  }

  Future<void> signOut() async {
    try {
      await api.post('/logout');
    } on ApiException catch (_) {}
    await _clear();
  }

  Future<void> _clear() async {
    live.stop();
    api.token = null;
    me = null;
    await _secure.delete(key: 'token');
    await prefs.remove('me');
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    language.value = code;
    await prefs.setString('lang', code);
    notifyListeners();
    if (signedIn) unawaited(_sendLang());
  }

  Future<void> _sendLang() async {
    try {
      await api.put('/lang', {'lang': language.value});
    } on ApiException catch (_) {}
  }
}
