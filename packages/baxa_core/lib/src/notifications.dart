import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';
import 'session.dart';

/// Bildirishnomalar. Firebase kalitlari ilova ichida emas, serverning /config javobida keladi:
/// Firebase loyihasi keyin ochilsa ham APK'ni qayta yig'ish shart emas.
abstract final class Notifications {
  static final _local = FlutterLocalNotificationsPlugin();
  static final _taps = StreamController<Json>.broadcast();
  static bool _ready = false;
  static bool _firebase = false;

  /// Bildirishnoma bosilganda kelgan ma'lumot (type, order_id...).
  static Stream<Json> get taps => _taps.stream;

  static const _urgent = AndroidNotificationChannel(
    'urgent',
    'Yangi buyurtmalar',
    importance: Importance.max,
    sound: RawResourceAndroidNotificationSound('alarm'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );
  static const _updates = AndroidNotificationChannel('updates', 'Buyurtma holati', importance: Importance.high);

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<void> init() async {
    if (kIsWeb || _ready) return;
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
        onDidReceiveNotificationResponse: (r) {
          if (r.payload != null) _taps.add(jsonDecode(r.payload!) as Json);
        },
      );
      await _android?.createNotificationChannel(_urgent);
      await _android?.createNotificationChannel(_updates);
      _ready = true;
    } catch (e) {
      debugPrint('Bildirishnoma ishga tushmadi: $e');
    }
  }

  static Future<void> show(int id, String title, String body, {bool urgent = false, Json data = const {}}) async {
    if (!_ready) return;
    final channel = urgent ? _urgent : _updates;
    await _local.show(
      id: id,
      title: title,
      body: body,
      payload: jsonEncode(data),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(channel.id, channel.name, importance: channel.importance, priority: Priority.high),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }

  /// Kirilgandan keyin: ruxsat so'raydi, Firebase'ni yoqadi va qurilmani serverga yozadi.
  static Future<void> register(Session session) async {
    if (kIsWeb) return;
    try {
      await init();
      await _android?.requestNotificationsPermission();
      await _local.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, badge: true, sound: true);
      final o = session.config?.firebase[session.packageName] as Json?;
      if (o == null) return;
      if (!_firebase) {
        final options = FirebaseOptions(
          apiKey: o['api_key'] as String,
          appId: o['app_id'] as String,
          messagingSenderId: o['sender_id'] as String,
          projectId: o['project_id'] as String,
        );
        if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
        // BaxaApplication.kt shu qiymatlar bilan Firebase'ni ilova yopiq paytda ham ishga tushiradi
        for (final e in o.entries) {
          await session.prefs.setString('fb_${e.key}', '${e.value}');
        }
        _firebase = true;
        FirebaseMessaging.onMessageOpenedApp.listen((m) => _taps.add(m.data));
        final first = await FirebaseMessaging.instance.getInitialMessage();
        if (first != null) Timer(const Duration(seconds: 1), () => _taps.add(first.data));
        // ignore: deprecated_member_use
        FirebaseMessaging.instance.onTokenRefresh.listen((t) => unawaited(_send(session, t)));
      }
      // Yangi FID usuli token usulini butunlay o'chiradi, server esa token bilan ishlaydi
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _send(session, token);
    } catch (e) {
      debugPrint('Push sozlanmadi: $e');
    }
  }

  static Future<void> _send(Session session, String token) async {
    if (!session.signedIn) return;
    try {
      await session.api.post('/devices', {
        'token': token,
        'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      });
    } on ApiException catch (_) {}
  }
}
