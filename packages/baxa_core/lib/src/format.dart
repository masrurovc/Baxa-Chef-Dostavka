import 'dart:math';

/// Barcha vaqtlar Toshkent vaqtida (UTC+5) ko'rsatiladi, telefon qaysi mintaqada bo'lishidan qat'i nazar.
const _tashkent = Duration(hours: 5);

DateTime tashkent(DateTime t) => t.toUtc().add(_tashkent);
DateTime tashkentNow() => tashkent(DateTime.now());

/// Tanlangan kun va soatni (Toshkent) UTC'ga o'giradi.
DateTime fromTashkent(int y, int m, int d, int h, int min) => DateTime.utc(y, m, d, h, min).subtract(_tashkent);

String pad2(int n) => n.toString().padLeft(2, '0');
String hhmm(DateTime t) {
  final l = tashkent(t);
  return '${pad2(l.hour)}:${pad2(l.minute)}';
}

String ddmm(DateTime t) {
  final l = tashkent(t);
  return '${pad2(l.day)}.${pad2(l.month)}';
}

String dateTimeText(DateTime t) => '${ddmm(t)} ${hhmm(t)}';

/// Serverga yuboriladigan kun: YYYY-MM-DD.
String dayKey(DateTime local) => '${local.year}-${pad2(local.month)}-${pad2(local.day)}';

String digits(num n) => n.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '\u00A0');
String km(num meters) => (meters / 1000).toStringAsFixed(1);
String phoneText(String? p) {
  final m = RegExp(r'^\+998(\d\d)(\d{3})(\d\d)(\d\d)$').firstMatch(p ?? '');
  return m == null ? (p ?? '') : '+998 ${m[1]} ${m[2]} ${m[3]} ${m[4]}';
}

/// Chart o'qi uchun qisqa yozuv: 1,2 mln, 850 ming.
String compact(num n, String thousand, String million) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(n % 1000000 == 0 || n >= 10000000 ? 0 : 1).replaceAll('.', ',')}\u00A0$million'
    : n >= 10000 ? '${(n / 1000).round()}\u00A0$thousand' : digits(n);

String mmss(Duration d) => '${pad2(d.inMinutes)}:${pad2(d.inSeconds % 60)}';

String newUuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
