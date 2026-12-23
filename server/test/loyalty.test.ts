import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { after, before, test } from "node:test"
import { boot } from "./helper.js"

let x: Awaited<ReturnType<typeof boot>>
before(async () => { x = await boot() })
after(() => x.stop())
const code = async (p: Promise<{ body: any }>) => (await p).body.error
const bonus = async (id: string) => (await x.db.query("SELECT bonus_balance FROM users WHERE id = $1", [id])).rows[0].bonus_balance as number
const items = () => x.orderBody().items // 82 000 so'm

async function deliver(id: string, courier: string) {
  await x.must("POST", `/desk/orders/${id}/accept`, x.owner, { prep_minutes: 20 })
  await x.must("POST", `/courier/offers/${id}/take`, courier)
  await x.must("POST", `/courier/orders/${id}/at-restaurant`, courier)
  await x.must("POST", `/desk/orders/${id}/ready`, x.owner)
  await x.must("POST", `/desk/orders/${id}/handover`, x.owner)
  await x.must("POST", `/courier/orders/${id}/start`, courier)
  await x.must("POST", `/courier/orders/${id}/arrive`, courier)
  return x.must("POST", `/courier/orders/${id}/complete`, courier)
}

test("promokod: chegirma, chegaralar, qayta ishlatish va bekor qilish", async () => {
  await x.must("POST", "/desk/promos", x.owner, { code: "osh10", kind: "percent", value: 10, max_discount: 5000, min_order: 50_000 })
  assert.equal(await code(x.api("POST", "/desk/promos", x.owner, { code: "OSH10", kind: "fixed", value: 1000 })), "promo_exists")
  assert.equal((await x.api("POST", "/desk/promos", x.owner, { code: "XATO", kind: "percent", value: 120 })).status, 400)
  const c = await x.customer()
  const quote = (promo_code: string) => x.must("POST", "/orders/quote", c.token, { type: "pickup", items: items(), promo_code })
  assert.deepEqual([(await quote("Osh10")).discount, (await quote("Osh10")).total], [5000, 77_000])
  assert.equal((await quote("YOQ")).promo_error, "promo_not_found")
  const o = await x.must("POST", "/orders", c.token, x.orderBody({ promo_code: "OSH10", expected_food_total: 77_000 }))
  assert.deepEqual([o.items_total, o.discount, o.food_total, o.total], [82_000, 5000, 77_000, 77_000 + o.est_fee])
  assert.equal(await code(x.api("POST", "/orders", c.token, x.orderBody({ promo_code: "OSH10" }))), "promo_already_used")
  await x.must("POST", `/orders/${o.id}/cancel`, c.token)
  assert.equal((await quote("OSH10")).discount, 5000, "bekor bo'lgan buyurtma promokodni sarflamaydi")
})

test("bir kishilik promokodni parallel ikki marta ishlatib bo'lmaydi", async () => {
  await x.must("POST", "/desk/promos", x.owner, { code: "BIR", kind: "fixed", value: 10_000, usage_limit: 1 })
  const people = await Promise.all([1, 2, 3].map(() => x.customer()))
  const r = await Promise.all(people.map((c) => x.api("POST", "/orders", c.token, x.orderBody({ promo_code: "BIR" }))))
  assert.deepEqual(r.map((q) => q.status).sort(), [200, 409, 409])
})

test("bonus: topshirilganda beriladi, ishlatiladi, bekor bo'lsa qaytadi, ikki marta sarflanmaydi", async () => {
  const courier = await x.staff("courier", "bonus-kuryer")
  const c = await x.customer()
  const first = await deliver((await x.must("POST", "/orders", c.token, x.orderBody())).id, courier.token)
  assert.equal(first.bonus_earned, 2460) // 82 000 ning 3 foizi
  assert.equal(await bonus(c.id), 2460)
  await x.db.query("UPDATE users SET bonus_balance = 30000 WHERE id = $1", [c.id])
  const q = await x.must("POST", "/orders/quote", c.token, { type: "pickup", items: items(), use_bonus: true })
  assert.deepEqual([q.bonus_used, q.food_total], [24_600, 57_400]) // ko'pi bilan 30 foiz
  const both = await Promise.all([1, 2].map(() => x.api("POST", "/orders", c.token, x.orderBody({ use_bonus: true, expected_food_total: 57_400 }))))
  assert.deepEqual(both.map((b) => b.status).sort(), [200, 409])
  assert.equal(await bonus(c.id), 5400)
  const o = both.find((b) => b.status === 200)!.body
  await x.must("POST", `/orders/${o.id}/cancel`, c.token)
  assert.equal(await bonus(c.id), 30_000)
  const paid = await x.must("POST", "/orders", c.token, x.orderBody({ use_bonus: true }))
  const done = await deliver(paid.id, courier.token)
  assert.equal(done.total, 57_400 + done.delivery_fee)
  assert.equal(done.bonus_earned, 1722)
  assert.deepEqual((await x.must("GET", "/me/bonus", c.token)).history.map((h: any) => h.reason), ["earned", "spent", "returned", "spent", "earned"])
  const r = await x.must("GET", "/desk/report?from=2020-01-01&to=2020-01-31", x.owner)
  assert.equal(r.days.length, 31)
})

test("sharh: faqat olingan buyurtmaga, bir marta, taom bahosi menyuda chiqadi", async () => {
  const courier = await x.staff("courier", "sharh-kuryer")
  const c = await x.customer()
  const o = await x.must("POST", "/orders", c.token, x.orderBody())
  const body = { rating: 5, courier_rating: 4, comment: "Zo'r osh", items: [{ item_id: x.plov.id, rating: 5 }, { item_id: 99999, rating: 1 }] }
  assert.equal(await code(x.api("POST", `/orders/${o.id}/review`, c.token, body)), "bad_state")
  await deliver(o.id, courier.token)
  const other = await x.customer()
  assert.equal((await x.api("POST", `/orders/${o.id}/review`, other.token, body)).status, 404)
  assert.equal((await x.must("POST", `/orders/${o.id}/review`, c.token, body)).review.rating, 5)
  assert.equal(await code(x.api("POST", `/orders/${o.id}/review`, c.token, body)), "already_reviewed")
  await x.must("POST", `/desk/reviews/${o.id}/reply`, x.owner, { reply: "Rahmat!" })
  const plov = (await x.must("GET", "/menu")).items.find((i: any) => i.id === x.plov.id)
  assert.deepEqual([plov.rating, plov.rating_count], [5, 1])
  const [r] = await x.must("GET", `/items/${x.plov.id}/reviews`)
  assert.deepEqual([r.comment, r.reply, r.telegram_username], ["Zo'r osh", "Rahmat!", undefined])
  assert.equal((await x.must("GET", "/courier/history", courier.token)).all.rating, 4)
})

test("sevimlilar, bannerlar va hisobot", async () => {
  const c = await x.customer()
  await x.must("PUT", `/favorites/${x.plov.id}`, c.token, { on: true })
  await x.must("PUT", `/favorites/${x.plov.id}`, c.token, { on: true })
  assert.deepEqual(await x.must("GET", "/favorites", c.token), [x.plov.id])
  await x.must("PUT", `/favorites/${x.plov.id}`, c.token, { on: false })
  assert.deepEqual(await x.must("GET", "/favorites", c.token), [])
  const b = await x.must("POST", "/desk/banners", x.owner, { title: { uz: "Yangi yil" }, text: {}, active: false })
  assert.equal((await x.must("GET", "/menu")).banners.length, 0)
  await x.must("PUT", `/desk/banners/${b.id}`, x.owner, { title: { uz: "Yangi yil" }, text: {}, active: true })
  assert.equal((await x.must("GET", "/menu")).banners[0].title.uz, "Yangi yil")
  const operator = await x.staff("operator", "op-hisobot")
  for (const p of ["/desk/promos", "/desk/report?from=2026-01-01&to=2026-01-02"]) assert.equal((await x.api("GET", p, operator.token)).status, 403)
  const today = new Date(Date.now() + 5 * 3600_000).toISOString().slice(0, 10)
  const r = await x.must("GET", `/desk/report?from=${today}&to=${today}`, x.owner)
  const done = (await x.db.query("SELECT count(*)::int n, sum(items_total-discount-bonus_used)::int s FROM orders WHERE status='completed'")).rows[0]
  assert.deepEqual([r.totals.completed, r.totals.revenue], [done.n, done.s])
  assert.equal(r.hours.length, 24)
  assert.equal(r.days.reduce((s: number, d: any) => s + d.revenue, 0), done.s)
})

test("tezlik: jonli ko'rinadi, chegaradan oshgani yoziladi, navigator ruxsati", async () => {
  const [courier, other] = await Promise.all([x.staff("courier", "tez"), x.staff("courier", "tez2")])
  const c = await x.customer()
  const o = await x.must("POST", "/orders", c.token, x.orderBody())
  await x.must("POST", `/desk/orders/${o.id}/accept`, x.owner, { prep_minutes: 20 })
  await x.must("POST", `/courier/offers/${o.id}/take`, courier.token)
  const route = await x.must("GET", `/courier/orders/${o.id}/route?lat=41.30&lng=69.24`, courier.token)
  assert.equal(route.approx, true)
  assert.equal((await x.api("GET", `/courier/orders/${o.id}/route?lat=41.30&lng=69.24`, other.token)).status, 404)
  await x.must("POST", `/courier/orders/${o.id}/at-restaurant`, courier.token)
  await x.must("POST", `/desk/orders/${o.id}/ready`, x.owner)
  await x.must("POST", `/desk/orders/${o.id}/handover`, x.owner)
  await x.must("POST", `/courier/orders/${o.id}/start`, courier.token)
  await x.db.query("UPDATE trips SET anchor_at = now() - interval '2 minutes' WHERE order_id = $1", [o.id])
  const s = x.settings.defaultSettings
  const pt = (north: number, age: number, speed: number | null) => ({ lat: s.lat + north / 111_195, lng: s.lng, accuracy: 6, mocked: false, age_ms: age, speed })
  const m = await x.must("POST", `/courier/orders/${o.id}/track`, courier.token, { points: [pt(0, 30_000, 0), pt(220, 20_000, 22.5), pt(320, 10_000, null)] })
  assert.deepEqual([m.max_speed_kmh, m.speed_kmh, m.overspeed], [81, 36, 1])
  assert.ok(m.eta_s > 0 && m.remaining_m > 0)
  assert.equal((await x.must("GET", `/orders/${o.id}`, c.token)).meter.speed_kmh, 36)
})

test("1.0.0 bazasi ma'lumot yo'qotmasdan yangilanadi", async () => {
  const old = execFileSync("git", ["show", "7211ae5:server/src/schema.sql"], { encoding: "utf8" })
  const { migrate, pool } = await import("../src/db.js")
  await pool.query("CREATE SCHEMA eski")
  const client = await pool.connect()
  try {
    await client.query("SET search_path TO eski, public")
    await client.query(old)
    await client.query("INSERT INTO eski.users (telegram_id, name) VALUES (1, 'Eski mijoz')")
    await client.query("INSERT INTO eski.orders (client_key, user_id, type, items_total) SELECT gen_random_uuid(), id, 'pickup', 50000 FROM eski.users")
    const { readFileSync } = await import("node:fs")
    const next = readFileSync(new URL("../src/schema.sql", import.meta.url), "utf8")
    await client.query(next)
    await client.query(next)
    const r = await client.query("SELECT u.name, u.bonus_balance, o.items_total - o.discount - o.bonus_used AS net FROM eski.orders o JOIN eski.users u ON u.id = o.user_id")
    assert.deepEqual(r.rows, [{ name: "Eski mijoz", bonus_balance: 0, net: 50_000 }])
  } finally {
    await client.query("SET search_path TO public")
    client.release()
  }
  await migrate()
})
