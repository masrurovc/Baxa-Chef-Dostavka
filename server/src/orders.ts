import type { Actor } from "./auth.js"
import { many, one, pool, tx, type Db, type Row } from "./db.js"
import { AppError, badState, notFound } from "./errors.js"
import { routeDistance } from "./geo.js"
import { emit } from "./hub.js"
import { creditDispute, settleCourier } from "./ledger.js"
import { bonusFor, checkPromo, settleBonus, spendBonus } from "./loyalty.js"
import { distanceFare, haversine, judgePoint, maxFare, meterView, type MeterView, type Point, type TripState } from "./meter.js"
import { findRoute } from "./navigation.js"
import { cardEnabled, checkPayment, openPayment, openPayments, requestRefund, runRefunds } from "./payments.js"
import { push } from "./push.js"
import { courierBonuses, getSettings, isOpen } from "./settings.js"
import { money, text, type TextKey } from "./texts.js"

export const ACTIVE = ["preparing", "ready", "on_way", "arrived"]
const DESK = ["role:operator", "role:owner"]
const NEAR_ADDRESS_M = 500

// ---------- O'qish ----------

const SELECT = `
  SELECT o.*,
    (SELECT coalesce(json_agg(json_build_object('id', i.id, 'item_id', i.item_id, 'name', i.name, 'variant', i.variant,
       'variant_id', i.variant_id, 'addons', i.addons, 'unit_price', i.unit_price, 'qty', i.qty, 'comment', i.comment) ORDER BY i.id), '[]')
     FROM order_items i WHERE i.order_id = o.id) AS items,
    to_jsonb(t) AS trip, to_jsonb(d) AS dispute, to_jsonb(rv) AS review,
    (SELECT json_build_object('status', p.status, 'url', p.url, 'amount', p.amount, 'paid_at', p.paid_at, 'provider', p.provider,
       'refunded', (SELECT coalesce(sum(r.amount), 0) FROM refunds r WHERE r.payment_id = p.id AND r.status = 'done'),
       'refunding', (SELECT coalesce(sum(r.amount), 0) FROM refunds r WHERE r.payment_id = p.id AND r.status = 'pending'))
     FROM payments p WHERE p.order_id = o.id ORDER BY p.created_at DESC LIMIT 1) AS payment,
    u.name AS u_name, u.phone AS u_phone, u.telegram_id AS u_tg, u.telegram_username AS u_tg_name, u.lang AS u_lang,
    u.blocked AS u_blocked, u.staff_note AS u_note, u.no_show_count AS u_no_show, u.refused_count AS u_refused,
    (SELECT count(*)::int FROM orders x WHERE x.user_id = o.user_id AND x.status = 'completed') AS u_completed,
    c.name AS c_name, c.phone AS c_phone, c.transport AS c_transport, c.plate AS c_plate, c.last_lat AS c_lat, c.last_lng AS c_lng
  FROM orders o JOIN users u ON u.id = o.user_id
  LEFT JOIN staff c ON c.id = o.courier_id LEFT JOIN trips t ON t.order_id = o.id LEFT JOIN disputes d ON d.order_id = o.id LEFT JOIN reviews rv ON rv.order_id = o.id `

const reviveTrip = (t: any): Row | null =>
  t && {
    ...t, started_at: new Date(t.started_at), anchor_at: new Date(t.anchor_at),
    arrived_at: t.arrived_at && new Date(t.arrived_at), wait_started_at: t.wait_started_at && new Date(t.wait_started_at), last_at: t.last_at && new Date(t.last_at),
  }

export async function loadOrder(id: string, db: Db = pool): Promise<Row> {
  const row = await one(`${SELECT} WHERE o.id = $1`, [id], db)
  if (!row) throw notFound()
  row.trip = reviveTrip(row.trip)
  return row
}
export async function queryOrders(where: string, params: unknown[], tail = "ORDER BY o.created_at DESC LIMIT 100"): Promise<Row[]> {
  const rows = await many(`${SELECT} WHERE ${where} ${tail}`, params)
  for (const r of rows) r.trip = reviveTrip(r.trip)
  return rows
}

/** Chegirma va bonusdan keyingi taom puli. Naqdda kuryer restoranga shuni to'laydi, kartada mijoz to'lab bo'lgan. */
const foodTotal = (o: Row): number => o.items_total - o.discount - o.bonus_used

/** Mijoz to'laydigan jami summa: buyurtma paytida belgilanadi, taksometr uni o'zgartirmaydi. */
const orderTotal = (o: Row): number => foodTotal(o) + (o.customer_fee ?? 0)
/** Kuryer haqi: yakunlangan bo'lsa muzlatilgani, yo'lda bo'lsa taksometr, undan oldin taxminiy. */
const courierFee = (o: Row): number => (o.type === "pickup" ? 0 : (o.delivery_fee ?? (o.trip ? meterView(o, o.trip).fee : o.est_fee)))

/** Mijozga taksometrning puli emas, faqat harakati ko'rinadi. Uning narxi qat'iy. */
const movement = (m: MeterView, fee: number) => ({ ...m, distance_fare: fee, waiting_fare: 0, waiting_min: 0, bonus: 0, fee, max_fee: fee, capped: false, estimated: false })

const base = (o: Row) => {
  const meter = o.trip ? meterView(o, o.trip) : null
  const fee = courierFee(o)
  return {
    id: o.id, number: Number(o.number), type: o.type, status: o.status, courier_state: o.courier_state,
    items: o.items, items_total: o.items_total, address: o.address, address_details: o.address_details,
    lat: o.lat, lng: o.lng, far: o.far, comment: o.comment, change_from: o.change_from,
    est_distance_m: o.est_distance_m, est_fee: o.est_fee, max_fee: o.max_fee, delivery_fee: o.delivery_fee, tariff: o.tariff,
    discount: o.discount, promo_code: o.promo_code, bonus_used: o.bonus_used, bonus_earned: o.bonus_earned, food_total: foodTotal(o),
    customer_fee: o.customer_fee ?? 0, payment_method: o.payment_method, payment: o.payment && { ...o.payment, url: null },
    total: orderTotal(o), fee, meter, prep_minutes: o.prep_minutes, cancel_reason: o.cancel_reason,
    created_at: o.created_at, accepted_at: o.accepted_at, ready_at: o.ready_at, handover_at: o.handover_at, finished_at: o.finished_at,
  }
}
export const customerView = (o: Row) => ({
  ...base(o),
  // Kuryer haqi va restoran subsidiyasi mijozga yuborilmaydi
  fee: o.customer_fee ?? 0, est_fee: o.customer_fee ?? 0, max_fee: o.customer_fee ?? 0, delivery_fee: o.customer_fee ?? 0, tariff: null,
  meter: o.trip ? movement(meterView(o, o.trip), o.customer_fee ?? 0) : null,
  payment: o.payment && { ...o.payment, provider: undefined, url: o.status === "awaiting_payment" ? o.payment.url : null },
  courier: o.courier_id && (ACTIVE.includes(o.status) || o.status === "completed")
    ? { name: o.c_name, transport: o.c_transport, plate: o.c_plate, phone: ACTIVE.includes(o.status) ? o.c_phone : "" }
    : null,
  review: o.review && { rating: o.review.rating, courier_rating: o.review.courier_rating, comment: o.review.comment, reply: o.review.reply },
})
export const cookView = (o: Row) => ({
  id: o.id, number: Number(o.number), type: o.type, status: o.status, items: o.items, comment: o.comment,
  prep_minutes: o.prep_minutes, created_at: o.created_at, accepted_at: o.accepted_at, ready_at: o.ready_at,
})
/** Kuryer qo'lidagi pul: restoranga qancha beradi, mijozdan qancha oladi va qancha ishlaydi. */
const courierCash = (o: Row) => {
  const cash = o.payment_method === "cash"
  return {
    pay_restaurant: cash ? foodTotal(o) : 0, collect: cash ? orderTotal(o) : 0, balance_change: courierFee(o) - (cash ? (o.customer_fee ?? 0) : 0),
    courier_bonus: o.courier_bonus, courier_bonuses: o.courier_bonuses,
  }
}
export const courierView = (o: Row) => {
  const open = ACTIVE.includes(o.status) || o.dispute?.status === "open"
  return {
    ...base(o), ...courierCash(o),
    dispute: o.dispute,
    customer: open ? { name: o.u_name, phone: o.u_phone, telegram_username: o.u_tg_name } : { name: o.u_name, phone: "", telegram_username: null },
  }
}
export async function deskView(o: Row) {
  const s = await getSettings()
  const hints: string[] = []
  if (o.status === "new") {
    if (o.type === "pickup") hints.push("pickup")
    if (o.u_completed === 0) hints.push("new_customer")
    if (o.items_total >= s.big_order_sum) hints.push("big_order")
    if (o.u_refused + o.u_no_show > 0) hints.push("refused_before")
    if (o.far) hints.push("far")
  }
  return {
    ...base(o), ...courierCash(o), call_hints: hints, confirmed_call: o.confirmed_call,
    customer: {
      id: o.user_id, name: o.u_name, phone: o.u_phone, telegram_id: Number(o.u_tg), telegram_username: o.u_tg_name, blocked: o.u_blocked,
      staff_note: o.u_note, no_show_count: o.u_no_show, refused_count: o.u_refused, completed_count: o.u_completed,
    },
    courier: o.courier_id ? { id: o.courier_id, name: o.c_name, phone: o.c_phone, transport: o.c_transport, plate: o.c_plate, lat: o.c_lat, lng: o.c_lng } : null,
    dispute: o.dispute,
    review: o.review,
    trip_flags: o.trip ? { mocked: o.trip.mocked, rejected: o.trip.rejected, points: o.trip.points, arrived_far: o.trip.arrived_far } : null,
  }
}
export const offerView = (o: Row) => ({
  id: o.id, number: Number(o.number), status: o.status, items_total: foodTotal(o), address: o.address, lat: o.lat, lng: o.lng, far: o.far,
  est_distance_m: o.est_distance_m, est_fee: o.est_fee, max_fee: o.max_fee, payment_method: o.payment_method, ...courierCash(o), accepted_at: o.accepted_at, prep_minutes: o.prep_minutes,
})

/** O'zgargan buyurtmani hamma tegishli ilovalarga tarqatadi. */
async function broadcast(id: string): Promise<Row> {
  const o = await loadOrder(id)
  emit(`user:${o.user_id}`, "order", customerView(o))
  // To'lanmagan karta buyurtmasi restoranga ko'rinmaydi
  if (o.status === "awaiting_payment" || o.status === "expired") return o
  emit(DESK, "order", await deskView(o))
  emit("role:cook", "order", cookView(o))
  if (o.courier_id) emit(`staff:${o.courier_id}`, "order", courierView(o))
  return o
}
async function log(orderId: string, event: string, actor: Actor | null, note = "", db: Db = pool): Promise<void> {
  const who = actor ? `${actor.role}:${actor.row.name}` : "tizim"
  await db.query("INSERT INTO order_events (order_id, event, actor, note) VALUES ($1, $2, $3, $4)", [orderId, event, who, note])
}
function tell(o: Row, key: TextKey, vars: Record<string, string | number> = {}): void {
  push({ user: o.user_id }, key, { n: Number(o.number), ...vars }, { type: "order", order_id: o.id })
}
const isUnique = (e: unknown): boolean => (e as { code?: string }).code === "23505"

/** Holatni shartli UPDATE bilan o'zgartiradi: ikki kishi bir vaqtda bossa, faqat bittasi o'tadi. */
async function move(id: string, set: string, where: string, params: unknown[] = [], db: Db = pool): Promise<Row> {
  const row = await one(`UPDATE orders SET ${set} WHERE id = $1 AND ${where} RETURNING *`, [id, ...params], db)
  if (row) return row
  if (!(await one("SELECT 1 FROM orders WHERE id = $1", [id], db))) throw notFound()
  throw badState()
}

// ---------- Mijoz ----------

export interface OrderInput {
  client_key: string; type: "delivery" | "pickup"
  items: { variant_id: number; addon_ids: number[]; qty: number; comment: string }[]
  address: string; address_details: string; lat: number | null; lng: number | null
  comment: string; change_from: number | null; expected_items_total: number | null
  promo_code: string; use_bonus: boolean; expected_food_total: number | null
  payment_method: "cash" | "card"; expected_total: number | null
}

async function priceItems(items: OrderInput["items"]) {
  const variants = await many(
    `SELECT v.id, v.name AS variant, v.price, i.id AS item_id, i.name, i.available AND c.active AND NOT i.deleted AS available,
       (SELECT coalesce(json_agg(json_build_object('id', a.id, 'name', a.name, 'price', a.price)), '[]') FROM item_addons a WHERE a.item_id = i.id) AS addons
     FROM item_variants v JOIN menu_items i ON i.id = v.item_id JOIN categories c ON c.id = i.category_id WHERE v.id = ANY($1)`,
    [items.map((i) => i.variant_id)])
  return items.map((input) => {
    const v = variants.find((x) => x.id === input.variant_id)
    if (!v || !v.available) throw new AppError("item_unavailable", 409, { variant_id: input.variant_id, name: v?.name ?? null })
    const addons = [...new Set(input.addon_ids)].map((id) => {
      const a = v.addons.find((x: Row) => x.id === id)
      if (!a) throw new AppError("item_unavailable", 409, { variant_id: input.variant_id, name: v.name })
      return a
    })
    return {
      item_id: v.item_id, variant_id: v.id as number, name: v.name, variant: v.variant, addons, qty: input.qty, comment: input.comment,
      unit_price: v.price + addons.reduce((sum: number, a: Row) => sum + a.price, 0),
    }
  })
}

export async function quote(user: Actor, input: Pick<OrderInput, "type" | "items" | "lat" | "lng" | "promo_code" | "use_bonus">, db?: Db) {
  const s = await getSettings()
  const items = await priceItems(input.items)
  const items_total = items.reduce((sum, i) => sum + i.unit_price * i.qty, 0)
  const bonuses = input.type === "delivery" ? courierBonuses(s.tariff) : []
  const courier_bonus = bonuses.reduce((sum, b) => sum + b.amount, 0)
  let delivery = { est_distance_m: 0, est_fee: 0, max_fee: 0, far: false, customer_fee: 0 }
  if (input.type === "delivery") {
    if (input.lat == null || input.lng == null) throw new AppError("address_required")
    const meters = await routeDistance(s.lat, s.lng, input.lat, input.lng)
    const fare = distanceFare(s.tariff, meters)
    delivery = {
      est_distance_m: meters, est_fee: fare + courier_bonus, max_fee: maxFare(s.tariff, fare), far: meters > s.zone_km * 1000,
      customer_fee: distanceFare(s.delivery_tariff, meters),
    }
  }
  const promo = input.promo_code ? await checkPromo(input.promo_code, user.id, items_total, db) : { promo: null, discount: 0, error: null }
  const balance = (await one("SELECT bonus_balance FROM users WHERE id = $1", [user.id], db))!.bonus_balance as number
  const bonus_available = await bonusFor(balance, items_total - promo.discount)
  const bonus_used = input.use_bonus ? bonus_available : 0
  const food_total = items_total - promo.discount - bonus_used
  return {
    items, items_total, discount: promo.discount, promo_code: promo.promo?.code ?? null, promo_id: promo.promo?.id ?? null, promo_error: promo.error,
    bonus_balance: balance, bonus_available, bonus_used, bonus_earn: Math.floor((food_total * s.bonus_percent) / 100), food_total,
    ...delivery, courier_bonus, courier_bonuses: bonuses, total: food_total + delivery.customer_fee, min_order: s.min_order, open: isOpen(s), tariff: s.tariff, delivery_tariff: s.delivery_tariff,
  }
}
/** Mijozga ko'rinadigan hisob: kuryer tarifi va haqi bunda yo'q. */
export async function publicQuote(...args: Parameters<typeof quote>) {
  const { courier_bonus: _a, courier_bonuses: _b, tariff: _c, delivery_tariff, ...q } = await quote(...args)
  return { ...q, est_fee: q.customer_fee, max_fee: q.customer_fee, tariff: { ...delivery_tariff, cap_percent: 0, wait_free_min: 0, wait_per_min: 0, wait_max_min: 0 }, card: cardEnabled() }
}

export async function createOrder(user: Actor, input: OrderInput, baseUrl = "") {
  const existing = await one("SELECT id FROM orders WHERE user_id = $1 AND client_key = $2", [user.id, input.client_key])
  if (existing) return withPayment(existing.id, baseUrl)
  if (user.row.blocked) throw new AppError("blocked", 403)
  if (!user.row.phone_verified_at) throw new AppError("phone_required")
  const card = input.payment_method === "card"
  if (card && !cardEnabled()) throw new AppError("payment_unavailable", 503)
  const q = await quote(user, input)
  if (!q.open) throw new AppError("closed", 409)
  if (q.items_total < q.min_order) throw new AppError("min_order", 400, { min_order: q.min_order })
  if (input.expected_items_total != null && input.expected_items_total !== q.items_total) {
    throw new AppError("price_changed", 409, { items_total: q.items_total })
  }
  if (q.promo_error) throw new AppError(q.promo_error, 409)
  if (input.expected_food_total != null && input.expected_food_total !== q.food_total) throw new AppError("price_changed", 409, { items_total: q.items_total })
  if (input.expected_total != null && input.expected_total !== q.total) throw new AppError("price_changed", 409, { items_total: q.items_total })
  if (card && q.total <= 0) throw new AppError("invalid")
  if (input.type === "delivery" && !input.address.trim()) throw new AppError("address_required")
  const id = await tx(async (db) => {
    await one("SELECT 1 FROM users WHERE id = $1 FOR UPDATE", [user.id], db)
    const open = await one("SELECT count(*)::int AS n FROM orders WHERE user_id = $1 AND status IN ('awaiting_payment','new','preparing','ready','on_way','arrived')", [user.id], db)
    if (open!.n >= 3) throw new AppError("too_many_orders", 409)
    // Promokod va bonus foydalanuvchi qulflangan holda qayta tekshiriladi: ikki parallel buyurtma bitta bonusni ikki marta ishlata olmaydi
    if (input.promo_code) {
      const again = await checkPromo(input.promo_code, user.id, q.items_total, db)
      if (again.error || again.discount !== q.discount) throw new AppError(again.error ?? "price_changed", 409)
    }
    const balance = (await one("SELECT bonus_balance FROM users WHERE id = $1", [user.id], db))!.bonus_balance as number
    if (balance < q.bonus_used) throw new AppError("price_changed", 409)
    const delivery = input.type === "delivery"
    const o = await one(
      `INSERT INTO orders (client_key, user_id, type, items_total, address, address_details, lat, lng, far, comment, change_from,
         est_distance_m, est_fee, max_fee, tariff, discount, promo_id, promo_code, bonus_used,
         customer_fee, delivery_tariff, courier_bonus, courier_bonuses, payment_method, status)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22,$23,$24,$25) ON CONFLICT (user_id, client_key) DO NOTHING RETURNING id`,
      [input.client_key, user.id, input.type, q.items_total, delivery ? input.address : "", delivery ? input.address_details : "",
        delivery ? input.lat : null, delivery ? input.lng : null, q.far, input.comment, input.change_from,
        q.est_distance_m, q.est_fee, q.max_fee, JSON.stringify(q.tariff), q.discount, q.promo_id, q.promo_code, q.bonus_used,
        q.customer_fee, JSON.stringify(q.delivery_tariff), q.courier_bonus, JSON.stringify(q.courier_bonuses), input.payment_method, card ? "awaiting_payment" : "new"], db)
    if (!o) return (await one("SELECT id FROM orders WHERE user_id = $1 AND client_key = $2", [user.id, input.client_key], db))!.id as string
    await spendBonus(db, { id: o.id, user_id: user.id }, q.bonus_used)
    for (const i of q.items) {
      await db.query(
        "INSERT INTO order_items (order_id, item_id, name, variant, addons, unit_price, qty, comment, variant_id) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)",
        [o.id, i.item_id, i.name, i.variant, JSON.stringify(i.addons), i.unit_price, i.qty, i.comment, i.variant_id])
    }
    await log(o.id, "created", user, "", db)
    return o.id as string
  })
  if (card) return withPayment(id, baseUrl)
  return customerView(await announce(id))
}

/** Restoranga yangi buyurtmani bildiradi: naqdda darhol, kartada pul tushgach. */
async function announce(id: string): Promise<Row> {
  const o = await broadcast(id)
  emit(DESK, "new_order", { id })
  push({ roles: ["operator", "owner"] }, "staff_new_order", { n: Number(o.number), sum: money(foodTotal(o)) }, { type: "new_order", order_id: id }, true)
  return o
}

// ---------- Karta to'lovi ----------

/** To'lov kutayotgan buyurtma bo'lsa, bank havolasini ochadi. Bank ishlamasa ham buyurtma saqlanadi, mijoz qayta urinadi. */
export async function withPayment(id: string, baseUrl: string) {
  const o = await loadOrder(id)
  if (o.status !== "awaiting_payment") return customerView(o)
  await openPayment(id, baseUrl).catch((e) => { if (!(e instanceof AppError)) throw e })
  return customerView(await loadOrder(id))
}

/** Bank tasdiqlagan to'lov. Buyurtma allaqachon bekor bo'lgan bo'lsa, pul to'liq qaytariladi. */
async function onPaid(o: Row, db: Db): Promise<void> {
  if (o.status === "awaiting_payment") {
    // Restoran uchun buyurtma shu paytda boshlanadi: qabul qilish muddati to'lovdan hisoblanadi
    await db.query("UPDATE orders SET status = 'new', created_at = now() WHERE id = $1", [o.id])
    await log(o.id, "paid", null, "", db)
  } else await requestRefund(db, o.id, "late_payment")
}
export async function confirmPayment(paymentId: string): Promise<void> {
  const before = await one("SELECT o.id, o.status FROM payments p JOIN orders o ON o.id = p.order_id WHERE p.id = $1", [paymentId])
  if (!before) return
  const status = await checkPayment(paymentId, onPaid)
  const o = await loadOrder(before.id)
  if (before.status === "awaiting_payment" && o.status === "new") await announce(o.id)
  else if (status !== "created") {
    await broadcast(o.id)
    if (status === "mismatch") emit("role:owner", "payment_problem", { id: o.id, number: Number(o.number) })
  }
  await runRefunds()
}
/** Ilovaga qaytgan mijoz bankni kutmasligi uchun holat darhol so'raladi. */
export async function refreshPayment(user: Actor, id: string, baseUrl: string, open: boolean) {
  const o = await one("SELECT user_id FROM orders WHERE id = $1", [id])
  if (!o || o.user_id !== user.id) throw notFound()
  const p = await one("SELECT id FROM payments WHERE order_id = $1 AND status = 'created' AND external_id IS NOT NULL", [id])
  if (p) await confirmPayment(p.id)
  return open ? withPayment(id, baseUrl) : customerView(await loadOrder(id))
}
export async function sweepPayments(): Promise<void> {
  const s = await getSettings()
  for (const p of await openPayments()) await confirmPayment(p.id).catch((e) => console.error("[to'lov]", p.id, (e as Error).message))
  const late = await many("SELECT id FROM orders WHERE status = 'awaiting_payment' AND created_at < now() - make_interval(mins => $1)", [s.payment_timeout_min])
  for (const o of late) {
    await tx(async (db) => {
      await move(o.id, "status = 'expired', cancel_reason = 'unpaid', finished_at = now()", "status = 'awaiting_payment'", [], db)
      await settleBonus(db, o.id)
      await log(o.id, "expired", null, "", db)
    }).then(() => broadcast(o.id)).catch(() => {})
  }
  await runRefunds()
}
/** Bekor bo'lgan karta buyurtmasining puli shu tranzaksiyada qaytarishga yoziladi, keyin bankka yuboriladi. */
const sendRefunds = (): void => void runRefunds().catch((e) => console.error("[qaytarish]", (e as Error).message))

export async function cancelByCustomer(user: Actor, id: string) {
  const paid = await tx(async (db) => {
    const before = await one("SELECT status FROM orders WHERE id = $1 FOR UPDATE", [id], db)
    await move(id, "status = 'cancelled', cancel_reason = 'customer', finished_at = now()", "user_id = $2 AND status IN ('new','awaiting_payment')", [user.id], db)
    await settleBonus(db, id)
    await requestRefund(db, id, "customer")
    await log(id, "cancelled", user, "", db)
    return before!.status !== "awaiting_payment"
  })
  sendRefunds()
  const o = await broadcast(id)
  if (paid) push({ roles: ["operator", "owner"] }, "staff_cancelled", { n: Number(o.number) }, { type: "order", order_id: id })
  return customerView(o)
}

// ---------- Restoran ----------

async function sendOffer(id: string): Promise<void> {
  const o = await loadOrder(id)
  emit("role:courier", "offer", offerView(o))
  push({ freeCouriers: true }, "courier_offer",
    { n: Number(o.number), km: (o.est_distance_m / 1000).toFixed(1), fee: money(o.est_fee) }, { type: "offer", order_id: id }, true)
}

export async function accept(staff: Actor, id: string, prepMinutes: number, called: boolean) {
  const row = await one("SELECT type FROM orders WHERE id = $1", [id])
  if (!row) throw notFound()
  if (row.type === "pickup" && !called) throw new AppError("call_required")
  await move(id,
    `status = 'preparing', accepted_at = now(), prep_minutes = $2, confirmed_call = $3,
     courier_state = CASE WHEN type = 'delivery' THEN 'searching' ELSE 'none' END, offers_sent_at = now()`,
    "status = 'new'", [prepMinutes, called])
  await log(id, "accepted", staff, called ? "qo'ng'iroq bilan tasdiqlandi" : "")
  const o = await broadcast(id)
  tell(o, "order_preparing")
  if (o.type === "delivery") await sendOffer(id)
  return deskView(o)
}

export async function reject(staff: Actor | null, id: string, reason: string) {
  await tx(async (db) => {
    await move(id, "status = 'rejected', cancel_reason = $2, finished_at = now()", "status = 'new'", [reason], db)
    await settleBonus(db, id)
    await requestRefund(db, id, "rejected")
    await log(id, "rejected", staff, reason, db)
  })
  sendRefunds()
  const o = await broadcast(id)
  tell(o, "order_rejected", { reason: reason === "timeout" ? text("reason_timeout", o.u_lang) : reason })
  return deskView(o)
}

export async function cancelByStaff(staff: Actor, id: string, reason: string) {
  const courier = await tx(async (db) => {
    const before = await one("SELECT courier_id FROM orders WHERE id = $1 FOR UPDATE", [id], db)
    await move(id, "status = 'cancelled', courier_state = 'none', cancel_reason = $2, finished_at = now()",
      "status IN ('new','preparing','ready') AND courier_state <> 'paid'", [reason], db)
    await settleBonus(db, id)
    await requestRefund(db, id, "cancelled")
    await log(id, "cancelled", staff, reason, db)
    return before?.courier_id as string | null
  })
  sendRefunds()
  const o = await broadcast(id)
  emit("role:courier", "offer_gone", { id })
  if (courier) push({ staff: courier }, "courier_removed", { n: Number(o.number) }, { type: "order", order_id: id }, true)
  tell(o, "order_cancelled", { reason })
  return deskView(o)
}

export async function markReady(staff: Actor, id: string) {
  await move(id, "status = 'ready', ready_at = now()", "status = 'preparing'")
  await log(id, "ready", staff)
  const o = await broadcast(id)
  if (o.type === "pickup") tell(o, "order_ready_pickup")
  else if (o.courier_id) push({ staff: o.courier_id }, "courier_ready", { n: Number(o.number) }, { type: "order", order_id: id }, true)
  return staff.role === "cook" ? cookView(o) : deskView(o)
}

/** Restoran buyurtmani berdi. Naqdda kuryerdan taom pulini oladi, kartada kuryer hech narsa to'lamaydi. */
export async function handover(staff: Actor, id: string) {
  await move(id, "courier_state = 'paid', handover_at = now()", "type = 'delivery' AND status = 'ready' AND courier_state = 'at_restaurant'")
  await log(id, "handover", staff)
  return deskView(await broadcast(id))
}

export async function finishPickup(staff: Actor, id: string, came: boolean) {
  await tx(async (db) => {
    const o = await move(id, `status = '${came ? "completed" : "no_show"}', finished_at = now()`, "type = 'pickup' AND status = 'ready'", [], db)
    if (!came) await db.query("UPDATE users SET no_show_count = no_show_count + 1 WHERE id = $1", [o.user_id])
    await settleBonus(db, id)
    await log(id, came ? "completed" : "no_show", staff, "", db)
  })
  const o = await broadcast(id)
  if (came) tell(o, "order_completed")
  return deskView(o)
}

/** Kuryer topilmasa, operator qo'lda biriktiradi yoki almashtiradi. */
export async function assign(staff: Actor, id: string, courierId: string | null) {
  const previous = await tx(async (db) => {
    const before = await one("SELECT courier_id FROM orders WHERE id = $1 FOR UPDATE", [id], db)
    if (courierId) {
      const c = await one("SELECT 1 FROM staff WHERE id = $1 AND role = 'courier' AND active", [courierId], db)
      if (!c) throw notFound()
    }
    try {
      await move(id, "courier_id = $2, courier_state = CASE WHEN $2::uuid IS NULL THEN 'searching' ELSE 'assigned' END, offers_sent_at = now(), courier_alerted = false",
        "type = 'delivery' AND status IN ('preparing','ready') AND courier_state <> 'paid'", [courierId], db)
    } catch (e) {
      throw isUnique(e) ? new AppError("courier_busy", 409) : e
    }
    await log(id, courierId ? "assigned" : "unassigned", staff, "", db)
    return before!.courier_id as string | null
  })
  const o = await broadcast(id)
  if (previous && previous !== courierId) {
    emit(`staff:${previous}`, "order_removed", { id })
    push({ staff: previous }, "courier_removed", { n: Number(o.number) }, { type: "order", order_id: id }, true)
  }
  if (courierId) {
    emit("role:courier", "offer_gone", { id })
    push({ staff: courierId }, "courier_offer", { n: Number(o.number), km: (o.est_distance_m / 1000).toFixed(1), fee: money(o.est_fee) }, { type: "order", order_id: id }, true)
    tell(o, "courier_assigned", { name: o.c_name })
  } else await sendOffer(id)
  return deskView(o)
}

export async function resolveDispute(owner: Actor, id: string, input: { decision: "refund" | "no_refund" | "delivered"; refund_amount: number; customer_refund: number; note: string }) {
  await tx(async (db) => {
    const o = await one("SELECT * FROM orders WHERE id = $1 FOR UPDATE", [id], db)
    if (!o) throw notFound()
    const refund = input.decision === "refund" ? input.refund_amount : 0
    // Kartada kuryer taom puliga aralashmagan, unga faqat o'z haqi qaytariladi
    if (refund > (o.payment_method === "cash" ? foodTotal(o) : 0) + (o.delivery_fee ?? 0)) throw new AppError("refund_too_big")
    const d = await one(
      `UPDATE disputes SET status = 'resolved', decision = $2, refund_amount = $3, owner_note = $4, resolved_by = $5, resolved_at = now()
       WHERE order_id = $1 AND status = 'open' RETURNING *`, [id, input.decision, refund, input.note, owner.id], db)
    if (!d) throw badState()
    const delivered = input.decision === "delivered"
    await move(id, "status = $2, cancel_reason = $3", "status = 'disputed'", [delivered ? "completed" : "failed", delivered ? null : d.reason], db)
    if (!delivered) await db.query("UPDATE users SET refused_count = refused_count + 1 WHERE id = $1", [o.user_id])
    await settleBonus(db, id)
    await settleCourier(db, id)
    await creditDispute(db, o, refund)
    if (input.customer_refund > 0) await requestRefund(db, id, "dispute", input.customer_refund, owner.id)
    await log(id, `dispute_${input.decision}`, owner, input.note, db)
  })
  sendRefunds()
  const o = await broadcast(id)
  push({ staff: o.courier_id }, "courier_dispute", { n: Number(o.number), sum: money(o.dispute.refund_amount) }, { type: "order", order_id: id })
  return deskView(o)
}

// ---------- Kuryer ----------

export async function listOffers(courier: Actor) {
  const rows = await queryOrders(
    `o.courier_state = 'searching' AND o.status IN ('preparing','ready')
     AND NOT EXISTS (SELECT 1 FROM offer_declines x WHERE x.order_id = o.id AND x.courier_id = $1)`, [courier.id], "ORDER BY o.accepted_at LIMIT 30")
  return rows.map(offerView)
}

/** Birinchi bosgan kuryer oladi: shartli UPDATE va noyob indeks poygani bazaning o'zida hal qiladi. */
export async function takeOffer(courier: Actor, id: string) {
  if (!courier.row.online) throw new AppError("offline", 409)
  try {
    const row = await one(
      `UPDATE orders SET courier_id = $2, courier_state = 'assigned'
       WHERE id = $1 AND courier_state = 'searching' AND courier_id IS NULL AND status IN ('preparing','ready') RETURNING id`, [id, courier.id])
    if (!row) throw new AppError("offer_taken", 409)
  } catch (e) {
    throw isUnique(e) ? new AppError("courier_busy", 409) : e
  }
  await log(id, "taken", courier)
  emit("role:courier", "offer_gone", { id })
  const o = await broadcast(id)
  tell(o, "courier_assigned", { name: o.c_name })
  return courierView(o)
}
export async function declineOffer(courier: Actor, id: string): Promise<void> {
  await pool.query("INSERT INTO offer_declines (order_id, courier_id) SELECT id, $2 FROM orders WHERE id = $1 ON CONFLICT DO NOTHING", [id, courier.id])
}

export async function release(courier: Actor, id: string, reason: string): Promise<void> {
  await tx(async (db) => {
    await move(id, "courier_id = NULL, courier_state = 'searching', offers_sent_at = now(), courier_alerted = false",
      "courier_id = $2 AND courier_state IN ('assigned','at_restaurant') AND status IN ('preparing','ready')", [courier.id], db)
    await db.query("INSERT INTO offer_declines (order_id, courier_id) VALUES ($1, $2) ON CONFLICT DO NOTHING", [id, courier.id])
    await log(id, "released", courier, reason, db)
  })
  await broadcast(id)
  await sendOffer(id)
}

export async function atRestaurant(courier: Actor, id: string) {
  await move(id, "courier_state = 'at_restaurant'", "courier_id = $2 AND courier_state = 'assigned' AND status IN ('preparing','ready')", [courier.id])
  await log(id, "at_restaurant", courier)
  return courierView(await broadcast(id))
}

export async function startTrip(courier: Actor, id: string) {
  const s = await getSettings()
  await tx(async (db) => {
    await move(id, "status = 'on_way'", "courier_id = $2 AND courier_state = 'paid' AND status = 'ready'", [courier.id], db)
    await db.query("INSERT INTO trips (order_id, anchor_lat, anchor_lng, anchor_at) VALUES ($1, $2, $3, now())", [id, s.lat, s.lng])
    await log(id, "on_way", courier, "", db)
  })
  const o = await broadcast(id)
  tell(o, "order_on_way")
  return courierView(o)
}

export async function track(courier: Actor, id: string, points: (Omit<Point, "at"> & { age_ms: number })[]) {
  const now = Date.now()
  const limit = (await getSettings()).speed_limit
  await tx(async (db) => {
    const o = await one("SELECT * FROM orders WHERE id = $1 AND courier_id = $2 AND status IN ('on_way','arrived') FOR UPDATE", [id, courier.id], db)
    if (!o) throw badState()
    const t = (await one("SELECT * FROM trips WHERE order_id = $1 FOR UPDATE", [id], db))! as Row & TripState
    // Telefon soati noto'g'ri bo'lishi mumkin, shuning uchun vaqt server soati va nuqtaning "yoshi" bilan hisoblanadi
    const ordered = points.map((p) => ({ ...p, at: new Date(now - p.age_ms) })).sort((a, b) => a.at.getTime() - b.at.getTime())
    for (const p of ordered) {
      if (o.status === "arrived") {
        if (p.mocked || p.accuracy > 100) continue
        t.last_lat = p.lat
        t.last_lng = p.lng
        if (!t.wait_started_at && haversine(p.lat, p.lng, o.lat, o.lng) <= NEAR_ADDRESS_M) t.wait_started_at = new Date()
      } else {
        const verdict = judgePoint(t, p)
        if (verdict === "ok" && (t.speed_kmh ?? 0) > limit) t.overspeed = (t.overspeed ?? 0) + 1
        await db.query("INSERT INTO trip_points (order_id, at, lat, lng, distance_m, speed_kmh, accuracy, verdict) VALUES ($1,$2,$3,$4,$5,$6,$7,$8) ON CONFLICT DO NOTHING",
          [id, p.at, p.lat, p.lng, t.distance_m, verdict === "ok" ? t.speed_kmh : null, p.accuracy, verdict])
      }
    }
    await db.query(
      `UPDATE trips SET distance_m=$2, points=$3, rejected=$4, reject_streak=$5, mocked=$6, anchor_lat=$7, anchor_lng=$8, anchor_at=$9,
         last_lat=$10, last_lng=$11, wait_started_at=$12, last_at=$13, speed_kmh=$14, max_speed_kmh=$15, overspeed=$16 WHERE order_id=$1`,
      [id, t.distance_m, t.points, t.rejected, t.reject_streak, t.mocked, t.anchor_lat, t.anchor_lng, t.anchor_at, t.last_lat, t.last_lng, t.wait_started_at, t.last_at ?? null, t.speed_kmh ?? 0, t.max_speed_kmh ?? 0, t.overspeed ?? 0])
    if (t.last_lat != null) await db.query("UPDATE staff SET last_lat=$2, last_lng=$3, last_seen_at=now(), last_speed_kmh=$4 WHERE id=$1", [courier.id, t.last_lat, t.last_lng, o.status === "arrived" ? 0 : t.speed_kmh ?? 0])
  })
  const o = await loadOrder(id)
  await refreshEta(o)
  const meter = meterView(o, o.trip)
  const total = orderTotal(o)
  emit([...DESK, `staff:${courier.id}`], "meter", { order_id: id, total, ...meter })
  emit(`user:${o.user_id}`, "meter", { order_id: id, total, ...movement(meter, o.customer_fee) })
  return { total, ...meter }
}

const etaAt = new Map<string, number>()
/** Qolgan yo'l va vaqt: har 12 soniyada bir marta hisoblanadi, mijoz va restoran jonli ko'radi. */
async function refreshEta(o: Row): Promise<void> {
  if (o.status !== "on_way" || o.trip.last_lat == null || Date.now() - (etaAt.get(o.id) ?? 0) < 12_000) return
  if (etaAt.size > 500) etaAt.clear()
  etaAt.set(o.id, Date.now())
  const r = await findRoute(o.trip.last_lat, o.trip.last_lng, o.lat, o.lng, false)
  o.trip.eta_s = r.duration_s
  o.trip.remaining_m = r.distance_m
  await pool.query("UPDATE trips SET eta_s = $2, remaining_m = $3 WHERE order_id = $1", [o.id, r.duration_s, r.distance_m])
}

/** Xaritaga chiziladigan yo'l: kuryer yo'lda bo'lsa uning joyidan, bo'lmasa restorandan mijozgacha. */
export async function orderRoute(o: Row) {
  if (o.lat == null) throw notFound()
  const s = await getSettings()
  const moving = o.trip?.last_lat != null && ["on_way", "arrived"].includes(o.status)
  return findRoute(moving ? o.trip.last_lat : s.lat, moving ? o.trip.last_lng : s.lng, o.lat, o.lng)
}

export async function arrive(courier: Actor, id: string) {
  await tx(async (db) => {
    const o = await move(id, "status = 'arrived'", "courier_id = $2 AND status = 'on_way'", [courier.id], db)
    const t = (await one("SELECT * FROM trips WHERE order_id = $1 FOR UPDATE", [id], db))!
    // Kutish haqi faqat kuryer haqiqatan manzil yonida bo'lsa boshlanadi
    const near = t.last_lat != null && haversine(t.last_lat, t.last_lng, o.lat, o.lng) <= NEAR_ADDRESS_M
    await db.query("UPDATE trips SET arrived_at = now(), wait_started_at = CASE WHEN $2 THEN now() END, arrived_far = NOT $2 WHERE order_id = $1", [id, near])
    await log(id, "arrived", courier, near ? "" : "GPS manzildan uzoqda", db)
  })
  const o = await broadcast(id)
  if (o.payment_method === "cash") tell(o, "order_arrived", { sum: money(orderTotal(o)) })
  else tell(o, "order_arrived_paid")
  return courierView(o)
}

/** Taksometr jurnali: har bir nuqta, o'sha paytdagi masofa, tezlik va kuryer haqi. Restoran hisobni shundan tekshiradi. */
export async function taximeterLog(o: Row) {
  if (!o.trip) throw notFound()
  const points = await many("SELECT at, lat, lng, distance_m, speed_kmh, accuracy, verdict FROM trip_points WHERE order_id = $1 ORDER BY at", [o.id])
  const m = meterView(o, o.trip)
  return {
    order_id: o.id, number: Number(o.number), tariff: o.tariff, meter: m, est_distance_m: o.est_distance_m, est_fee: o.est_fee, customer_fee: o.customer_fee,
    courier_fee: courierFee(o), restaurant_part: (o.customer_fee ?? 0) - courierFee(o), bonuses: o.courier_bonuses, arrived_at: o.trip.arrived_at, finished_at: o.finished_at, arrived_far: o.trip.arrived_far,
    points: points.map((p) => ({ ...p, fee: p.distance_m == null ? null : Math.min(distanceFare(o.tariff, p.distance_m), o.max_fee) + (o.courier_bonus ?? 0) })),
  }
}

/** Yakuniy kuryer haqini server muzlatadi, ilovadan summa qabul qilinmaydi. */
async function freezeFee(id: string, db: Db): Promise<void> {
  const o = await loadOrder(id, db)
  await db.query("UPDATE orders SET delivery_fee = $2 WHERE id = $1", [id, meterView(o, o.trip).fee])
}

export async function complete(courier: Actor, id: string) {
  await tx(async (db) => {
    await move(id, "status = 'completed', finished_at = now()", "courier_id = $2 AND status = 'arrived'", [courier.id], db)
    await freezeFee(id, db)
    await settleBonus(db, id)
    await settleCourier(db, id)
    await log(id, "completed", courier, "", db)
  })
  const o = await broadcast(id)
  tell(o, "order_completed")
  return courierView(o)
}

export async function openDispute(courier: Actor, id: string, reason: string, note: string) {
  await tx(async (db) => {
    await move(id, "status = 'disputed', finished_at = now()", "courier_id = $2 AND status IN ('on_way','arrived')", [courier.id], db)
    await freezeFee(id, db)
    await db.query("INSERT INTO disputes (order_id, courier_id, reason, note) VALUES ($1,$2,$3,$4)", [id, courier.id, reason, note])
    await log(id, "disputed", courier, reason, db)
  })
  const o = await broadcast(id)
  push({ roles: ["owner", "operator"] }, "staff_dispute", { n: Number(o.number) }, { type: "order", order_id: id }, true)
  return courierView(o)
}

// ---------- Fon vazifasi ----------

export async function sweep(): Promise<void> {
  const s = await getSettings()
  if (s.accept_timeout_min > 0) {
    const stale = await many("SELECT id FROM orders WHERE status = 'new' AND created_at < now() - make_interval(mins => $1)", [s.accept_timeout_min])
    for (const o of stale) await reject(null, o.id, "timeout").catch(() => {})
  }
  const lost = await many(
    `UPDATE orders SET courier_alerted = true WHERE courier_state = 'searching' AND status IN ('preparing','ready') AND NOT courier_alerted
     AND accepted_at < now() - make_interval(mins => $1) RETURNING id, number`, [s.courier_alert_min])
  for (const o of lost) {
    emit(DESK, "no_courier", { id: o.id, number: Number(o.number) })
    push({ roles: ["operator", "owner"] }, "staff_no_courier", { n: Number(o.number) }, { type: "order", order_id: o.id }, true)
  }
  const again = await many(
    `UPDATE orders SET offers_sent_at = now() WHERE courier_state = 'searching' AND status IN ('preparing','ready')
     AND offers_sent_at < now() - interval '60 seconds' RETURNING id`)
  for (const o of again) await sendOffer(o.id)
  // Aloqasi 10 daqiqadan beri yo'q kuryer oflayn hisoblanadi
  const gone = await many(
    `UPDATE staff SET online = false WHERE role = 'courier' AND online AND coalesce(last_seen_at, created_at) < now() - interval '10 minutes'
     AND NOT EXISTS (SELECT 1 FROM orders o WHERE o.courier_id = staff.id AND o.status IN ('preparing','ready','on_way','arrived')) RETURNING id`)
  for (const c of gone) emit([`staff:${c.id}`, ...DESK], "courier_online", { id: c.id, online: false })
  await pool.query("DELETE FROM login_requests WHERE expires_at < now() - interval '1 day'")
}
