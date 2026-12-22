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
