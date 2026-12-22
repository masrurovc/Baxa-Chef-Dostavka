import 'api.dart';
import 'i18n.dart';

/// Server javobi ustidagi yengil, tiplangan qobiqlar.
DateTime? _date(dynamic v) => v == null ? null : DateTime.parse(v as String);
double? _double(dynamic v) => (v as num?)?.toDouble();
List<Json> _list(dynamic v) => (v as List? ?? const []).cast<Json>();

extension type Tariff(Json j) {
  int get baseFare => j['base_fare'] as int;
  num get baseKm => j['base_km'] as num;
  int get perKm => j['per_km'] as int;
  int get capPercent => j['cap_percent'] as int;
  int get waitFreeMin => j['wait_free_min'] as int;
  int get waitPerMin => j['wait_per_min'] as int;
  int get waitMaxMin => j['wait_max_min'] as int;
}

extension type RestaurantConfig(Json j) {
  String get name => j['name'] as String;
  String get phone => j['phone'] as String;
  String get address => j['address'] as String;
  double get lat => _double(j['lat'])!;
  double get lng => _double(j['lng'])!;
  bool get open => j['open'] as bool;
  bool get paused => j['paused'] as bool;
  int get minOrder => j['min_order'] as int;
  List<Json> get hours => _list(j['hours']);
  Tariff get tariff => Tariff(j['tariff'] as Json);
  String get bot => j['bot'] as String;
  Json get firebase => j['firebase'] as Json? ?? const {};
}

extension type Category(Json j) {
  int get id => j['id'] as int;
  String get name => localized(j['name']);
  bool get active => j['active'] as bool;
  int get sort => j['sort'] as int;
}

extension type Choice(Json j) {
  int get id => j['id'] as int;
  String get name => localized(j['name']);
  int get price => j['price'] as int;
}

extension type MenuItem(Json j) {
  int get id => j['id'] as int;
  int get categoryId => j['category_id'] as int;
  String get name => localized(j['name']);
  String get description => localized(j['description']);
  String? get image => j['image'] as String?;
  bool get available => j['available'] as bool;
  List<Choice> get variants => _list(j['variants']).map(Choice.new).toList();
  List<Choice> get addons => _list(j['addons']).map(Choice.new).toList();
  int get minPrice => variants.map((v) => v.price).reduce((a, b) => a < b ? a : b);
}

extension type OrderLine(Json j) {
  String get name => localized(j['name']);
  String get variant => localized(j['variant']);
  List<String> get addons => _list(j['addons']).map((a) => localized(a['name'])).toList();
  int get unitPrice => j['unit_price'] as int;
  int get qty => j['qty'] as int;
  String get comment => j['comment'] as String;
  int get total => unitPrice * qty;
}

extension type Meter(Json j) {
  int get distanceM => (j['distance_m'] as num).round();
  int get distanceFare => j['distance_fare'] as int;
  int get waitingMin => j['waiting_min'] as int;
  int get waitingFare => j['waiting_fare'] as int;
  int get fee => j['fee'] as int;
  int get maxFee => j['max_fee'] as int;
  bool get capped => j['capped'] as bool;
  bool get estimated => j['estimated'] as bool;
  DateTime? get waitStartedAt => _date(j['wait_started_at']);
  double? get lat => _double(j['lat']);
  double? get lng => _double(j['lng']);

  /// Kutish haqini server so'rovlari orasida jonli ko'rsatish uchun. Yakuniy summani baribir server hisoblaydi.
  Meter ticking(Tariff t) {
    final started = waitStartedAt;
    if (started == null) return this;
    final minutes = DateTime.now().difference(started).inMinutes - t.waitFreeMin;
    final paid = minutes.clamp(0, t.waitMaxMin);
    return Meter({...j, 'waiting_min': paid, 'waiting_fare': paid * t.waitPerMin, 'fee': distanceFare + paid * t.waitPerMin});
  }
}

const activeStatuses = {'preparing', 'ready', 'on_way', 'arrived'};

extension type Order(Json j) {
  String get id => j['id'] as String;
  int get number => j['number'] as int;
  String get type => j['type'] as String;
  bool get isPickup => type == 'pickup';
  String get status => j['status'] as String;
  String get courierState => j['courier_state'] as String? ?? 'none';
  List<OrderLine> get items => _list(j['items']).map(OrderLine.new).toList();
  int get itemsTotal => j['items_total'] as int;
  int get fee => j['fee'] as int;
  int get total => j['total'] as int;
  int get estFee => j['est_fee'] as int;
  int get maxFee => j['max_fee'] as int;
  int? get deliveryFee => j['delivery_fee'] as int?;
  int get estDistanceM => j['est_distance_m'] as int;
  String get address => j['address'] as String;
  String get details => j['address_details'] as String;
  double? get lat => _double(j['lat']);
  double? get lng => _double(j['lng']);
  bool get far => j['far'] as bool;
  String get comment => j['comment'] as String;
  int? get changeFrom => j['change_from'] as int?;
  int? get prepMinutes => j['prep_minutes'] as int?;
  String? get cancelReason => j['cancel_reason'] as String?;
  Tariff? get tariff => j['tariff'] == null ? null : Tariff(j['tariff'] as Json);
  Meter? get meter => j['meter'] == null ? null : Meter(j['meter'] as Json);
  Json? get courier => j['courier'] as Json?;
  Json? get customer => j['customer'] as Json?;
  Json? get dispute => j['dispute'] as Json?;
  List<String> get callHints => (j['call_hints'] as List? ?? const []).cast<String>();
  DateTime get createdAt => _date(j['created_at'])!;
  DateTime? get acceptedAt => _date(j['accepted_at']);
  DateTime? get readyAt => _date(j['ready_at']);
  DateTime? get finishedAt => _date(j['finished_at']);
  bool get active => status == 'new' || activeStatuses.contains(status);

  /// Jonli taksometr xabarini buyurtmaga qo'shadi.
  Order withMeter(Json meter) => Order({...j, 'meter': meter, 'fee': meter['fee'], 'total': meter['total']});
}

extension type Offer(Json j) {
  String get id => j['id'] as String;
  int get number => j['number'] as int;
  int get itemsTotal => j['items_total'] as int;
  String get address => j['address'] as String;
  bool get far => j['far'] as bool;
  int get estDistanceM => j['est_distance_m'] as int;
  int get estFee => j['est_fee'] as int;
  int get maxFee => j['max_fee'] as int;
  bool get ready => j['status'] == 'ready';
}

extension type Booking(Json j) {
  String get id => j['id'] as String;
  int get number => j['number'] as int;
  String? get userId => j['user_id'] as String?;
  String get name => j['name'] as String;
  String get phone => j['phone'] as String;
  int get guests => j['guests'] as int;
  DateTime get startsAt => _date(j['starts_at'])!;
  DateTime get endsAt => _date(j['ends_at'])!;
  String get comment => j['comment'] as String;
  String get status => j['status'] as String;
  int? get tableId => j['table_id'] as int?;
  String? get tableName => j['table_name'] as String?;
  String get staffNote => j['staff_note'] as String;
  String? get telegram => j['telegram_username'] as String?;
  int get noShowCount => j['no_show_count'] as int? ?? 0;
}

extension type ChatMessage(Json j) {
  int get id => j['id'] as int;
  String get userId => j['user_id'] as String;
  bool get fromStaff => j['from_staff'] as bool;
  String get source => j['source'] as String;
  String get text => j['text'] as String;
  DateTime get at => _date(j['created_at'])!;
}
