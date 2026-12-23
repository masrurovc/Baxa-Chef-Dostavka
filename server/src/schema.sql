-- Baxa Chef Chayxana: ma'lumotlar bazasi. Pul birligi: butun so'm.
CREATE TABLE IF NOT EXISTS settings (
  id   int PRIMARY KEY CHECK (id = 1),
  data jsonb NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  telegram_id       bigint UNIQUE NOT NULL,
  telegram_username text,
  name              text NOT NULL,
  phone             text,
  phone_verified_at timestamptz,
  lang              text NOT NULL DEFAULT 'uz',
  blocked           boolean NOT NULL DEFAULT false,
  staff_note        text NOT NULL DEFAULT '',
  no_show_count     int NOT NULL DEFAULT 0,
  refused_count     int NOT NULL DEFAULT 0,
  created_at        timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS staff (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role          text NOT NULL CHECK (role IN ('owner','operator','cook','courier')),
  login         text UNIQUE NOT NULL,
  password_hash text NOT NULL,
  name          text NOT NULL,
  phone         text NOT NULL DEFAULT '',
  active        boolean NOT NULL DEFAULT true,
  lang          text NOT NULL DEFAULT 'uz',
  transport     text NOT NULL DEFAULT '',
  plate         text NOT NULL DEFAULT '',
  online        boolean NOT NULL DEFAULT false,
  last_lat      double precision,
  last_lng      double precision,
  last_seen_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sessions (
  token_hash   text PRIMARY KEY,
  user_id      uuid REFERENCES users(id) ON DELETE CASCADE,
  staff_id     uuid REFERENCES staff(id) ON DELETE CASCADE,
  created_at   timestamptz NOT NULL DEFAULT now(),
  last_used_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((user_id IS NULL) <> (staff_id IS NULL))
);

CREATE TABLE IF NOT EXISTS login_requests (
  id           text PRIMARY KEY,
  secret_hash  text NOT NULL,
  user_id      uuid REFERENCES users(id) ON DELETE CASCADE,
  session_hash text,
  revoked      boolean NOT NULL DEFAULT false,
  lang         text NOT NULL DEFAULT 'uz',
  created_at   timestamptz NOT NULL DEFAULT now(),
  expires_at   timestamptz NOT NULL
);

CREATE TABLE IF NOT EXISTS phone_codes (
  id         bigserial PRIMARY KEY,
  user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  phone      text NOT NULL,
  code_hash  text NOT NULL,
  request_id text,
  attempts   int NOT NULL DEFAULT 0,
  used       boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS phone_codes_user ON phone_codes(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS devices (
  token      text PRIMARY KEY,
  user_id    uuid REFERENCES users(id) ON DELETE CASCADE,
  staff_id   uuid REFERENCES staff(id) ON DELETE CASCADE,
  platform   text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Menyu. Nomlar: {"uz": "...", "ru": "...", "en": "..."}
CREATE TABLE IF NOT EXISTS categories (
  id     serial PRIMARY KEY,
  name   jsonb NOT NULL,
  sort   int NOT NULL DEFAULT 0,
  active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS menu_items (
  id          serial PRIMARY KEY,
  category_id int NOT NULL REFERENCES categories(id),
  name        jsonb NOT NULL,
  description jsonb NOT NULL DEFAULT '{}',
  image       text,
  available   boolean NOT NULL DEFAULT true,
  deleted     boolean NOT NULL DEFAULT false,
  sort        int NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS item_variants (
  id      serial PRIMARY KEY,
  item_id int NOT NULL REFERENCES menu_items(id) ON DELETE CASCADE,
  name    jsonb NOT NULL DEFAULT '{}',
  price   int NOT NULL CHECK (price >= 0),
  sort    int NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS item_addons (
  id      serial PRIMARY KEY,
  item_id int NOT NULL REFERENCES menu_items(id) ON DELETE CASCADE,
  name    jsonb NOT NULL,
  price   int NOT NULL CHECK (price >= 0),
  sort    int NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS addresses (
  id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  label   text NOT NULL DEFAULT '',
  address text NOT NULL,
  details text NOT NULL DEFAULT '',
  lat     double precision NOT NULL,
  lng     double precision NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- status: new, preparing, ready, on_way, arrived, disputed, completed, rejected, cancelled, failed, no_show
-- courier_state: none, searching, assigned, at_restaurant, paid
CREATE TABLE IF NOT EXISTS orders (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  number          bigserial UNIQUE,
  client_key      uuid NOT NULL,
  user_id         uuid NOT NULL REFERENCES users(id),
  type            text NOT NULL CHECK (type IN ('delivery','pickup')),
  status          text NOT NULL DEFAULT 'new',
  courier_state   text NOT NULL DEFAULT 'none',
  courier_id      uuid REFERENCES staff(id),
  items_total     int NOT NULL,
  address         text NOT NULL DEFAULT '',
  address_details text NOT NULL DEFAULT '',
  lat             double precision,
  lng             double precision,
  far             boolean NOT NULL DEFAULT false,
  comment         text NOT NULL DEFAULT '',
  change_from     int,
  est_distance_m  int NOT NULL DEFAULT 0,
  est_fee         int NOT NULL DEFAULT 0,
  max_fee         int NOT NULL DEFAULT 0,
  delivery_fee    int,
  tariff          jsonb,
  prep_minutes    int,
  confirmed_call  boolean NOT NULL DEFAULT false,
  cancel_reason   text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  accepted_at     timestamptz,
  ready_at        timestamptz,
  handover_at     timestamptz,
  finished_at     timestamptz,
  offers_sent_at  timestamptz,
  courier_alerted boolean NOT NULL DEFAULT false,
  UNIQUE (user_id, client_key)
);
CREATE INDEX IF NOT EXISTS orders_status ON orders(status);
CREATE INDEX IF NOT EXISTS orders_user ON orders(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS orders_courier ON orders(courier_id, created_at DESC);
-- Bitta kuryerda bir vaqtda faqat bitta faol buyurtma
CREATE UNIQUE INDEX IF NOT EXISTS orders_one_active_per_courier ON orders(courier_id)
  WHERE courier_id IS NOT NULL AND status IN ('preparing','ready','on_way','arrived');

CREATE TABLE IF NOT EXISTS order_items (
  id         bigserial PRIMARY KEY,
  order_id   uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  item_id    int REFERENCES menu_items(id),
  name       jsonb NOT NULL,
  variant    jsonb NOT NULL DEFAULT '{}',
  addons     jsonb NOT NULL DEFAULT '[]',
  unit_price int NOT NULL,
  qty        int NOT NULL CHECK (qty > 0),
  comment    text NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS order_items_order ON order_items(order_id);

CREATE TABLE IF NOT EXISTS order_events (
  id         bigserial PRIMARY KEY,
  order_id   uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  event      text NOT NULL,
  actor      text NOT NULL,
  note       text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS order_events_order ON order_events(order_id);

CREATE TABLE IF NOT EXISTS offer_declines (
  order_id   uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  courier_id uuid NOT NULL REFERENCES staff(id) ON DELETE CASCADE,
  PRIMARY KEY (order_id, courier_id)
);

-- Taksometr: masofani faqat server hisoblaydi
CREATE TABLE IF NOT EXISTS trips (
  order_id        uuid PRIMARY KEY REFERENCES orders(id) ON DELETE CASCADE,
  started_at      timestamptz NOT NULL DEFAULT now(),
  arrived_at      timestamptz,
  wait_started_at timestamptz,
  distance_m      double precision NOT NULL DEFAULT 0,
  points          int NOT NULL DEFAULT 0,
  rejected        int NOT NULL DEFAULT 0,
  reject_streak   int NOT NULL DEFAULT 0,
  mocked          int NOT NULL DEFAULT 0,
  anchor_lat      double precision NOT NULL,
  anchor_lng      double precision NOT NULL,
  anchor_at       timestamptz NOT NULL,
  last_lat        double precision,
  last_lng        double precision,
  arrived_far     boolean NOT NULL DEFAULT false
);
CREATE TABLE IF NOT EXISTS trip_points (
  order_id uuid NOT NULL REFERENCES trips(order_id) ON DELETE CASCADE,
  at       timestamptz NOT NULL,
  lat      double precision NOT NULL,
  lng      double precision NOT NULL,
  PRIMARY KEY (order_id, at)
);

CREATE TABLE IF NOT EXISTS disputes (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id      uuid UNIQUE NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  courier_id    uuid NOT NULL REFERENCES staff(id),
  reason        text NOT NULL,
  note          text NOT NULL DEFAULT '',
  status        text NOT NULL DEFAULT 'open' CHECK (status IN ('open','resolved')),
  decision      text CHECK (decision IN ('refund','no_refund','delivered')),
  refund_amount int NOT NULL DEFAULT 0,
  owner_note    text NOT NULL DEFAULT '',
  resolved_by   uuid REFERENCES staff(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  resolved_at   timestamptz
);

CREATE TABLE IF NOT EXISTS dining_tables (
  id       serial PRIMARY KEY,
  name     text NOT NULL,
  capacity int NOT NULL CHECK (capacity > 0),
  active   boolean NOT NULL DEFAULT true,
  sort     int NOT NULL DEFAULT 0
);
-- status: requested, confirmed, declined, cancelled, arrived, no_show
CREATE TABLE IF NOT EXISTS bookings (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  number     bigserial UNIQUE,
  user_id    uuid REFERENCES users(id),
  name       text NOT NULL,
  phone      text NOT NULL,
  guests     int NOT NULL CHECK (guests > 0),
  starts_at  timestamptz NOT NULL,
  ends_at    timestamptz NOT NULL,
  comment    text NOT NULL DEFAULT '',
  status     text NOT NULL DEFAULT 'requested',
  table_id   int REFERENCES dining_tables(id),
  staff_note text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS bookings_time ON bookings(starts_at);

CREATE TABLE IF NOT EXISTS messages (
  id         bigserial PRIMARY KEY,
  user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  from_staff boolean NOT NULL,
  staff_id   uuid REFERENCES staff(id),
  source     text NOT NULL CHECK (source IN ('app','bot','restaurant')),
  text       text NOT NULL,
  read       boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS messages_user ON messages(user_id, id DESC);

-- ===== 1.1.0: aksiya, promokod, bonus, sharh, sevimlilar, tezlik =====
-- Faqat qo'shimchalar: ishlab turgan bazada ham xavfsiz qayta bajariladi.
ALTER TABLE users ADD COLUMN IF NOT EXISTS bonus_balance int NOT NULL DEFAULT 0 CHECK (bonus_balance >= 0);
ALTER TABLE menu_items ADD COLUMN IF NOT EXISTS tags jsonb NOT NULL DEFAULT '[]';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS discount int NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS promo_id int;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS promo_code text;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS bonus_used int NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS bonus_earned int NOT NULL DEFAULT 0;
ALTER TABLE order_items ADD COLUMN IF NOT EXISTS variant_id int;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS last_at timestamptz;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS speed_kmh real NOT NULL DEFAULT 0;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS max_speed_kmh real NOT NULL DEFAULT 0;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS overspeed int NOT NULL DEFAULT 0;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS eta_s int;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS remaining_m int;
ALTER TABLE staff ADD COLUMN IF NOT EXISTS last_speed_kmh real NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS promos (
  id             serial PRIMARY KEY,
  code           text UNIQUE NOT NULL,
  kind           text NOT NULL CHECK (kind IN ('percent','fixed')),
  value          int NOT NULL CHECK (value > 0),
  max_discount   int,
  min_order      int NOT NULL DEFAULT 0,
  ends_at        timestamptz,
  usage_limit    int,
  per_user_limit int NOT NULL DEFAULT 1,
  first_order    boolean NOT NULL DEFAULT false,
  active         boolean NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS banners (
  id         serial PRIMARY KEY,
  title      jsonb NOT NULL,
  text       jsonb NOT NULL DEFAULT '{}',
  image      text,
  promo_code text,
  item_id    int REFERENCES menu_items(id) ON DELETE SET NULL,
  active     boolean NOT NULL DEFAULT true,
  sort       int NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS favorites (
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  item_id int NOT NULL REFERENCES menu_items(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, item_id)
);
CREATE TABLE IF NOT EXISTS reviews (
  order_id       uuid PRIMARY KEY REFERENCES orders(id) ON DELETE CASCADE,
  user_id        uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  courier_id     uuid REFERENCES staff(id),
  rating         int NOT NULL CHECK (rating BETWEEN 1 AND 5),
  courier_rating int CHECK (courier_rating BETWEEN 1 AND 5),
  comment        text NOT NULL DEFAULT '',
  reply          text NOT NULL DEFAULT '',
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS review_items (
  order_id uuid NOT NULL REFERENCES reviews(order_id) ON DELETE CASCADE,
  item_id  int NOT NULL REFERENCES menu_items(id) ON DELETE CASCADE,
  rating   int NOT NULL CHECK (rating BETWEEN 1 AND 5),
  PRIMARY KEY (order_id, item_id)
);
CREATE INDEX IF NOT EXISTS review_items_item ON review_items(item_id);
-- Har bir buyurtma uchun har bir sabab bir martagina yoziladi: bonus ikki marta berilmaydi
CREATE TABLE IF NOT EXISTS bonus_log (
  id         bigserial PRIMARY KEY,
  user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  order_id   uuid REFERENCES orders(id) ON DELETE CASCADE,
  reason     text NOT NULL CHECK (reason IN ('spent','returned','earned')),
  amount     int NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (order_id, reason)
);
CREATE INDEX IF NOT EXISTS bonus_log_user ON bonus_log(user_id, id DESC);


-- ===== 1.1.0: pul hisobi. Mijoz narxi va kuryer haqi alohida, karta to'lovi, kuryer balansi =====
-- orders.delivery_fee = kuryerning taksometr bo'yicha haqi, orders.customer_fee = mijoz to'laydigan qat'iy narx.
-- Yangi holatlar: awaiting_payment (karta to'lovi kutilmoqda), expired (to'lanmagan)
ALTER TABLE orders ADD COLUMN IF NOT EXISTS customer_fee int;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_tariff jsonb;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS courier_bonus int NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS courier_bonuses jsonb NOT NULL DEFAULT '[]';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_method text NOT NULL DEFAULT 'cash';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS settled_at timestamptz;
-- Eski buyurtmalarda mijoz taksometr narxini to'lagan: farq nol
UPDATE orders SET customer_fee = CASE WHEN type = 'pickup' THEN 0 ELSE coalesce(delivery_fee, est_fee) END WHERE customer_fee IS NULL;

-- Taksometr jurnali: qabul qilingan va rad etilgan har bir nuqta
ALTER TABLE trip_points ADD COLUMN IF NOT EXISTS distance_m real;
ALTER TABLE trip_points ADD COLUMN IF NOT EXISTS speed_kmh real;
ALTER TABLE trip_points ADD COLUMN IF NOT EXISTS accuracy real;
ALTER TABLE trip_points ADD COLUMN IF NOT EXISTS verdict text NOT NULL DEFAULT 'ok';

CREATE TABLE IF NOT EXISTS payments (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id    uuid NOT NULL REFERENCES orders(id),
  provider    text NOT NULL,
  amount      int NOT NULL CHECK (amount > 0),
  status      text NOT NULL DEFAULT 'created' CHECK (status IN ('created','paid','failed','mismatch')),
  external_id text,
  url         text,
  error       text NOT NULL DEFAULT '',
  created_at  timestamptz NOT NULL DEFAULT now(),
  paid_at     timestamptz,
  UNIQUE (provider, external_id)
);
-- Bitta buyurtmada bir vaqtda faqat bitta ochiq yoki to'langan to'lov
CREATE UNIQUE INDEX IF NOT EXISTS payments_one_per_order ON payments(order_id) WHERE status IN ('created','paid');
CREATE TABLE IF NOT EXISTS refunds (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id uuid NOT NULL REFERENCES payments(id),
  amount     int NOT NULL CHECK (amount > 0),
  reason     text NOT NULL,
  status     text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','done')),
  manual     boolean NOT NULL DEFAULT false,
  attempts   int NOT NULL DEFAULT 0,
  claimed_at timestamptz,
  error      text NOT NULL DEFAULT '',
  actor_id   uuid REFERENCES staff(id),
  client_key uuid UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  done_at    timestamptz
);
CREATE INDEX IF NOT EXISTS refunds_payment ON refunds(payment_id);

-- Kuryer hisob daftari. Musbat qoldiq: restoran kuryerga qarz. Manfiy: kuryer restoranga qarz.
-- earning: ish haqi, cash_fee: mijozdan naqd olingan yetkazish puli, dispute: nizo bo'yicha qaytarilgan,
-- payout: kuryerga to'landi, deposit: kuryer topshirdi, bonus / fine: egasi qo'shgan yoki ushlagan
CREATE TABLE IF NOT EXISTS courier_ledger (
  id         bigserial PRIMARY KEY,
  courier_id uuid NOT NULL REFERENCES staff(id),
  order_id   uuid REFERENCES orders(id),
  kind       text NOT NULL CHECK (kind IN ('earning','cash_fee','dispute','payout','deposit','bonus','fine')),
  amount     int NOT NULL CHECK (amount <> 0),
  note       text NOT NULL DEFAULT '',
  actor_id   uuid REFERENCES staff(id),
  client_key uuid UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (order_id, kind)
);
CREATE INDEX IF NOT EXISTS courier_ledger_courier ON courier_ledger(courier_id, id DESC);
-- Daftarga faqat qo'shiladi: xato yozuv teskari yozuv bilan tuzatiladi
CREATE OR REPLACE FUNCTION ledger_locked() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'courier_ledger faqat qo''shiladi'; END $$;
CREATE OR REPLACE TRIGGER courier_ledger_locked BEFORE UPDATE OR DELETE ON courier_ledger FOR EACH ROW EXECUTE FUNCTION ledger_locked();
