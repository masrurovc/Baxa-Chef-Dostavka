import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

Future<bool> _open(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('Ochilmadi $url: $e');
    return false;
  }
}

Future<bool> callPhone(String phone) => _open('tel:${phone.replaceAll(RegExp(r'[^\d+]'), '')}');
Future<bool> openWeb(String url) => _open(url);

/// Avval Telegram ilovasining o'zi, u bo'lmasa t.me sahifasi ochiladi.
Future<bool> openBot(String bot, String start) async =>
    (!kIsWeb && await _open('tg://resolve?domain=$bot&start=$start')) || await _open('https://t.me/$bot?start=$start');

/// Mijozning Telegram profili: username bo'yicha, bo'lmasa telefon raqami bo'yicha.
Future<bool> openTelegramProfile({String? username, String? phone}) async {
  if (username != null && username.isNotEmpty) return _open('https://t.me/$username');
  if (phone != null && phone.isNotEmpty) return _open('https://t.me/$phone');
  return false;
}

/// Yandex Navigator, bo'lmasa Yandex Xarita yoki telefondagi istalgan xarita.
Future<bool> navigateTo(double lat, double lng) async =>
    (!kIsWeb && await _open('yandexnavi://build_route_on_map?lat_to=$lat&lon_to=$lng')) ||
    (!kIsWeb && await _open('geo:$lat,$lng?q=$lat,$lng')) ||
    await _open('https://yandex.uz/maps/?rtext=~$lat,$lng&rtt=auto');
