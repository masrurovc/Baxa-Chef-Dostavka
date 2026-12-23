import assert from "node:assert/strict"
import { randomUUID } from "node:crypto"
import { after, before, beforeEach, test } from "node:test"
import { boot } from "./helper.js"

let x: Awaited<ReturnType<typeof boot>>
let bank: typeof import("../src/pay-sandbox.js").fakeBank
before(async () => {
  x = await boot()
  bank = (await import("../src/pay-sandbox.js")).fakeBank
})
after(() => x.stop())
beforeEach(() => { bank.failRefunds = false })
const err = async (p: Promise<{ body: any }>) => (await p).body.error
const settings = async (over: any) => x.settings.saveSettings({ ...(await x.settings.getSettings()), ...over })
const tariff = (over = {}) => ({ ...x.settings.defaultSettings.tariff, ...over })
const flat = (n: number) => ({ base_fare: n, base_km: 100, per_km: 0, round_to: 500 })
const balance = async (id: string) => (await x.must("GET", "/desk/finance?from=2020-01-01&to=2100-01-01", x.owner)).couriers.find((c: any) => c.id === id).balance as number
const place = (c: { token: string }, over = {}) => x.must("POST", "/orders", c.token, x.orderBody(over))
const pay = async (o: any, state = "paid") => {
  const res = await fetch(o.payment.url, { method: "POST", body: new URLSearchParams({ state }), redirect: "manual" })
  assert.equal(res.status, 303)
}
const external = async (id: string) => (await x.db.query("SELECT external_id FROM payments WHERE order_id = $1 ORDER BY created_at DESC", [id])).rows[0].external_id as string
const refunded = async (id: string) => [...bank.list.get(await external(id))!.refunds.values()].reduce((s, n) => s + n, 0)

/** Kuryer haqini aniq belgilash uchun: taksometrda bazaviy narx = haq. */
async function toDoor(id: string, courier: string) {
  await x.must("POST", `/desk/orders/${id}/accept`, x.owner, { prep_minutes: 20 })
  const taken = await x.must("POST", `/courier/offers/${id}/take`, courier)
  await x.must("POST", `/courier/orders/${id}/at-restaurant`, courier)
  await x.must("POST", `/desk/orders/${id}/ready`, x.owner)
  await x.must("POST", `/desk/orders/${id}/handover`, x.owner)
  await x.must("POST", `/courier/orders/${id}/start`, courier)
  await x.must("POST", `/courier/orders/${id}/track`, courier, { points: [2000, 1000].map((age_ms) => ({ lat: 41.311081, lng: 69.240562, accuracy: 5, mocked: false, age_ms })) })
  await x.must("POST", `/courier/orders/${id}/arrive`, courier)
  return taken
}
const complete = (id: string, courier: string) => x.must("POST", `/courier/orders/${id}/complete`, courier)

test("naqd: mijoz 12 000, kuryer 21 000 bo'lsa 9 000 subsidiya; 25 000 bo'lsa 4 000 daromad", async () => {
  const q = await x.staff("courier", "hisob1"), c = await x.customer()
  await settings({ tariff: tariff({ ...flat(21_000) }), delivery_tariff: flat(12_000) })
  const a = await place(c)
  assert.deepEqual([a.customer_fee, a.total, a.fee, a.est_fee, a.tariff], [12_000, 94_000, 12_000, 12_000, null], "mijoz kuryer haqini ko'rmaydi")
  const taken = await toDoor(a.id, q.token)
  assert.deepEqual([taken.est_fee, taken.pay_restaurant, taken.collect], [21_000, 82_000, 94_000])
  const done = await complete(a.id, q.token)
  assert.deepEqual([done.delivery_fee, done.balance_change], [21_000, 9_000])
  assert.equal(await balance(q.id), 9_000)
  await settings({ delivery_tariff: flat(25_000) })
  const b = await place(c)
  // Tarif keyin o'zgarsa ham berilgan buyurtma narxi o'zgarmaydi
  await settings({ delivery_tariff: flat(99_000) })
  await toDoor(b.id, q.token)
  await complete(b.id, q.token)
  assert.equal(await balance(q.id), 5_000)
  const f = await x.must("GET", "/desk/finance?from=2020-01-01&to=2100-01-01", x.owner)
  assert.deepEqual([f.totals.subsidy, f.totals.income, f.totals.net, f.totals.customer_fees, f.totals.courier_fees, f.totals.owed_to_couriers], [9_000, 4_000, -5_000, 37_000, 42_000, 5_000])
  const history = await x.must("GET", "/courier/history", q.token)
  assert.equal(history.balance, 5_000)
  assert.deepEqual(history.ledger.map((l: any) => [l.kind, l.amount, l.balance]), [["cash_fee", -25_000, 5_000], ["earning", 21_000, 30_000], ["cash_fee", -12_000, 9_000], ["earning", 21_000, 21_000]])
})

test("takror bosish pulni ikki marta yozmaydi, daftarni o'zgartirib bo'lmaydi", async () => {
  const q = await x.staff("courier", "hisob2"), c = await x.customer()
  await settings({ tariff: tariff(flat(20_000)), delivery_tariff: flat(10_000) })
  const o = await place(c)
  await toDoor(o.id, q.token)
  const r = await Promise.all([1, 2, 3, 4].map(() => x.api("POST", `/courier/orders/${o.id}/complete`, q.token)))
  assert.deepEqual(r.map((k) => k.status).sort(), [200, 409, 409, 409])
  assert.equal(await balance(q.id), 10_000)
  await assert.rejects(x.db.query("UPDATE courier_ledger SET amount = 1 WHERE courier_id = $1", [q.id]))
  await assert.rejects(x.db.query("DELETE FROM courier_ledger WHERE courier_id = $1", [q.id]))

  const url = `/desk/couriers/${q.id}/ledger`, key = randomUUID()
  const same = await Promise.all([1, 2, 3].map(() => x.api("POST", url, x.owner, { kind: "payout", amount: 6_000, client_key: key })))
  assert.deepEqual(same.map((k) => [k.status, k.body.balance]), [[200, 4_000], [200, 4_000], [200, 4_000]])
  const over = await Promise.all([1, 2].map(() => x.api("POST", url, x.owner, { kind: "payout", amount: 3_000, client_key: randomUUID() })))
  assert.deepEqual(over.map((k) => k.status).sort(), [200, 409], "qoldiqdan ortiq to'lab bo'lmaydi")
  await x.must("POST", url, x.owner, { kind: "fine", amount: 5_000, note: "kechikdi", client_key: randomUUID() })
  assert.equal(await err(x.api("POST", url, x.owner, { kind: "deposit", amount: 9_000, client_key: randomUUID() })), "deposit_too_big")
  assert.equal((await x.must("POST", url, x.owner, { kind: "deposit", amount: 4_000, client_key: randomUUID() })).balance, 0)
  const operator = await x.staff("operator", "op-pul")
  for (const [m, p, b] of [["GET", "/desk/finance?from=2020-01-01&to=2100-01-01"], ["POST", url, { kind: "payout", amount: 1, client_key: randomUUID() }]] as const) assert.equal((await x.api(m, p, operator.token, b)).status, 403)
  assert.equal((await x.api("GET", url, q.token)).status, 403)
})

test("kuryer bonusi: vaqt oralig'i, taklifda ko'rinadi, haqqa qo'shiladi", async () => {
  const all = [0, 1, 2, 3, 4, 5, 6]
  const { courierBonuses } = x.settings
  const rule = (from: string, to: string, days = all) => tariff({ bonuses: [{ name: "Tungi", amount: 4_000, days, from, to, active: true }] })
  const at = (h: number, day = 21) => new Date(Date.UTC(2026, 11, day, h - 5)) // 21-dekabr 2026: dushanba
  assert.equal(courierBonuses(rule("22:00", "02:00", [0]), at(23)).length, 1)
  assert.equal(courierBonuses(rule("22:00", "02:00", [0]), at(25)).length, 1, "dushanba kechasi seshanbaga o'tadi")
  assert.equal(courierBonuses(rule("22:00", "02:00", [0]), at(23, 22)).length, 0)
  assert.equal(courierBonuses(rule("12:00", "14:00"), at(14)).length, 0)
  const q = await x.staff("courier", "hisob3"), c = await x.customer()
  await settings({ tariff: { ...rule("00:00", "00:00"), ...flat(20_000) }, delivery_tariff: flat(10_000) })
  const o = await place(c)
  const taken = await toDoor(o.id, q.token)
  assert.deepEqual([taken.est_fee, taken.courier_bonuses], [24_000, [{ name: "Tungi", amount: 4_000 }]])
  await complete(o.id, q.token)
  assert.equal(await balance(q.id), 14_000)
  await settings({ tariff: tariff(flat(20_000)) })
})

test("karta: to'lanmaguncha restoran ko'rmaydi, bank tasdiqlagach keladi, kuryer pul ushlamaydi", async () => {
  const q = await x.staff("courier", "hisob4"), c = await x.customer(), operator = await x.staff("operator", "op-karta")
  await settings({ tariff: tariff(flat(20_000)), delivery_tariff: flat(12_000) })
  const ws = await x.listen(operator.token)
  const body = x.orderBody({ payment_method: "card", expected_total: 94_000 })
  const o = await x.must("POST", "/orders", c.token, body)
  assert.equal(o.status, "awaiting_payment")
  assert.equal((await x.must("POST", "/orders", c.token, body)).payment.url, o.payment.url, "takror so'rov ikkinchi to'lov ochmaydi")
  assert.equal((await x.must("GET", "/desk/orders", operator.token)).some((k: any) => k.id === o.id), false)
  // Soxta "to'landi" xabari: bank tasdiqlamagani uchun hech narsa o'zgarmaydi
  await x.must("POST", "/pay/callback/sandbox", "", { id: await external(o.id), status: "paid", amount: 94_000 })
  assert.equal((await x.must("GET", `/orders/${o.id}`, c.token)).status, "awaiting_payment")
  assert.equal(ws.events.some((e) => e.type === "new_order"), false)
  assert.equal(await err(x.api("POST", `/desk/orders/${o.id}/accept`, operator.token, { prep_minutes: 20 })), "bad_state")
  await pay(o)
  await ws.wait("new_order", (d) => d.id === o.id)
  await Promise.all([1, 2, 3].map(async () => x.must("POST", "/pay/callback/sandbox", "", { id: await external(o.id) })))
  assert.equal(ws.events.filter((e) => e.type === "new_order").length, 1, "takror xabar ikkinchi buyurtma bo'lmaydi")
  const taken = await toDoor(o.id, q.token)
  assert.deepEqual([taken.pay_restaurant, taken.collect, taken.payment.status, taken.payment.url], [0, 0, "paid", null])
  await complete(o.id, q.token)
  assert.equal(await balance(q.id), 20_000, "kartada kuryer haqini to'liq restoran beradi")
  const f = await x.must("GET", "/desk/finance?from=2020-01-01&to=2100-01-01", x.owner)
  assert.equal(f.payments.card_in, 94_000)

  // Egasining qisman qaytarishi: takror bosish va ortiqcha summa himoyasi
  const key = randomUUID()
  await Promise.all([1, 2].map(() => x.must("POST", `/desk/orders/${o.id}/refund`, x.owner, { amount: 30_000, client_key: key })))
  assert.equal(await refunded(o.id), 30_000)
  assert.equal(await err(x.api("POST", `/desk/orders/${o.id}/refund`, x.owner, { amount: 64_001, client_key: randomUUID() })), "refund_too_big")
  ws.ws.close()
})

test("karta: rad etish, bekor qilish, kechikkan to'lov va bank xatosida pul bir marta qaytadi", async () => {
  const c = await x.customer()
  const card = (over = {}) => place(c, { payment_method: "card", ...over })
  const a = await card()
  await pay(a)
  await x.must("POST", `/desk/orders/${a.id}/reject`, x.owner, { reason: "yo'q" })
  await x.orders.sweepPayments()
  assert.equal(await refunded(a.id), a.total)

  // Mijoz bekor qildi, keyin bankda baribir to'ladi
  const b = await card()
  await x.must("POST", `/orders/${b.id}/cancel`, c.token)
  await pay(b)
  await x.orders.sweepPayments()
  assert.equal((await x.must("GET", `/orders/${b.id}`, c.token)).status, "cancelled")
  assert.equal(await refunded(b.id), b.total)

  // Muddati o'tdi: promokod va bonus qaytadi, restoran tarixida ko'rinmaydi
  await x.db.query("UPDATE users SET bonus_balance = 20000 WHERE id = $1", [c.id])
  const d = await card({ use_bonus: true })
  await x.db.query("UPDATE orders SET created_at = now() - interval '20 minutes' WHERE id = $1", [d.id])
  await x.orders.sweepPayments()
  assert.equal((await x.must("GET", `/orders/${d.id}`, c.token)).status, "expired")
  assert.equal((await x.must("GET", "/me", c.token)).bonus, 20_000)

  // Bank rad etdi: mijoz yangi havola bilan qayta to'laydi
  const e = await card()
  await pay(e, "failed")
  assert.equal((await x.must("POST", `/orders/${e.id}/pay`, c.token, { open: false })).payment.status, "failed")
  const again = await x.must("POST", `/orders/${e.id}/pay`, c.token, {})
  assert.notEqual(again.payment.url, e.payment.url)
  await pay(again)
  assert.equal((await x.must("GET", `/orders/${e.id}`, c.token)).status, "new")

  // Bank qaytarishda javob bermadi: yozuv yo'qolmaydi, keyin bir marta qaytadi
  bank.failRefunds = true
  await x.must("POST", `/orders/${e.id}/cancel`, c.token)
  await new Promise((r) => setTimeout(r, 100))
  const f = await x.must("GET", "/desk/finance?from=2020-01-01&to=2100-01-01", x.owner)
  assert.deepEqual(f.attention.map((k: any) => [k.kind, k.amount, k.error]), [["refund", e.total, "bank javob bermadi"]])
  bank.failRefunds = false
  await x.db.query("UPDATE refunds SET claimed_at = now() - interval '3 minutes' WHERE status = 'pending'")
  await Promise.all([1, 2, 3].map(() => x.orders.sweepPayments()))
  assert.equal(await refunded(e.id), e.total)
  assert.equal((await x.must("GET", "/desk/finance?from=2020-01-01&to=2100-01-01", x.owner)).attention.length, 0)
})

test("karta: summa mos kelmasa buyurtma ochilmaydi", async () => {
  const c = await x.customer()
  const o = await place(c, { payment_method: "card" })
  const p = bank.list.get(await external(o.id))!
  p.amount -= 1000
  await pay(o)
  assert.equal((await x.must("GET", `/orders/${o.id}`, c.token)).status, "awaiting_payment")
  assert.equal((await x.must("GET", "/desk/finance?from=2020-01-01&to=2100-01-01", x.owner)).attention[0].kind, "mismatch")
  assert.equal(await err(x.api("POST", "/orders", c.token, x.orderBody({ expected_total: 1 }))), "price_changed")
})

test("nizo: naqdda kuryerning puli balansiga qaytadi, kartada mijozga alohida qaytariladi", async () => {
  const q = await x.staff("courier", "hisob5"), c = await x.customer()
  await settings({ tariff: tariff(flat(20_000)), delivery_tariff: flat(12_000) })
  const a = await place(c)
  await toDoor(a.id, q.token)
  await x.must("POST", `/courier/orders/${a.id}/dispute`, q.token, { reason: "refused" })
  assert.equal(await balance(q.id), 0)
  const r = await Promise.all([1, 2].map(() => x.api("POST", `/desk/orders/${a.id}/resolve`, x.owner, { decision: "refund", refund_amount: 102_000 })))
  assert.deepEqual(r.map((k) => k.status).sort(), [200, 409])
  assert.equal(await balance(q.id), 102_000)
  const b = await place(c, { payment_method: "card" })
  await pay(b)
  await toDoor(b.id, q.token)
  await x.must("POST", `/courier/orders/${b.id}/dispute`, q.token, { reason: "refused" })
  assert.equal(await err(x.api("POST", `/desk/orders/${b.id}/resolve`, x.owner, { decision: "refund", refund_amount: 20_001 })), "refund_too_big")
  await x.must("POST", `/desk/orders/${b.id}/resolve`, x.owner, { decision: "refund", refund_amount: 20_000, customer_refund: 50_000 })
  await x.orders.sweepPayments()
  assert.equal(await balance(q.id), 122_000)
  assert.equal(await refunded(b.id), 50_000)
})

test("taksometr jurnali: har nuqta, rad etish sababi va o'sha paytdagi haq", async () => {
  const q = await x.staff("courier", "hisob6"), c = await x.customer(), operator = await x.staff("operator", "op-jurnal")
  await settings({ tariff: tariff({ base_fare: 10_000, base_km: 0, per_km: 10_000 }), delivery_tariff: flat(12_000) })
  const o = await place(c)
  await toDoor(o.id, q.token).then(() => x.db.query("UPDATE orders SET status = 'on_way' WHERE id = $1", [o.id]))
  await x.db.query("UPDATE trips SET arrived_at = NULL, wait_started_at = NULL, anchor_at = now() - interval '2 minutes', last_at = NULL WHERE order_id = $1", [o.id])
  await x.db.query("DELETE FROM trip_points WHERE order_id = $1", [o.id])
  const p = (north: number, age: number, over = {}) => ({ lat: 41.311081 + north / 111_195, lng: 69.240562, accuracy: 5, mocked: false, speed: 10, age_ms: age * 1000, ...over })
  await x.must("POST", `/courier/orders/${o.id}/track`, q.token, { points: [p(0, 100), p(500, 60), p(700, 50, { mocked: true }), p(30_000, 40), p(600, 30, { accuracy: 200 }), p(1000, 10)] })
  const log = await x.must("GET", `/desk/orders/${o.id}/taximeter`, operator.token)
  const last = log.points
  assert.deepEqual(last.map((k: any) => k.verdict), ["ok", "ok", "mocked", "jump", "inaccurate", "ok"])
  assert.deepEqual([last[1].fee, last[5].fee, last[5].speed_kmh], [15_000, 20_000, 36])
  assert.deepEqual([log.meter.fee, log.customer_fee, log.restaurant_part], [20_000, 12_000, -8_000])
  assert.equal((await x.api("GET", `/desk/orders/${o.id}/taximeter`, c.token)).status, 403)
})
