import assert from "node:assert/strict"
import { after, before, test } from "node:test"
import { boot } from "./helper.js"

let x: Awaited<ReturnType<typeof boot>>
before(async () => { x = await boot() })
after(() => x.stop())

const code = async (p: Promise<{ status: number; body: any }>) => (await p).body.error
async function preparing() {
  const c = await x.customer()
  const o = await x.must("POST", "/orders", c.token, x.orderBody())
  await x.must("POST", `/desk/orders/${o.id}/accept`, x.owner, { prep_minutes: 20 })
  return { c, id: o.id as string }
}
async function onWay(courier: { token: string }) {
  const { c, id } = await preparing()
  await x.must("POST", `/courier/offers/${id}/take`, courier.token)
  await x.must("POST", `/courier/orders/${id}/at-restaurant`, courier.token)
  await x.must("POST", `/desk/orders/${id}/ready`, x.owner)
  await x.must("POST", `/desk/orders/${id}/handover`, x.owner)
  await x.must("POST", `/courier/orders/${id}/start`, courier.token)
  return { c, id }
}

test("10 kuryer bir vaqtda bosganda faqat bittasi oladi", async () => {
  const couriers = await Promise.all(Array.from({ length: 10 }, (_, i) => x.staff("courier", `poyga${i}`)))
  const { id } = await preparing()
  const results = await Promise.all(couriers.map((k) => x.api("POST", `/courier/offers/${id}/take`, k.token)))
  assert.equal(results.filter((r) => r.status === 200).length, 1)
  assert.ok(results.filter((r) => r.status !== 200).every((r) => r.body.error === "offer_taken"))
  // G'olib ikkinchi buyurtmani ololmaydi
  const winner = couriers[results.findIndex((r) => r.status === 200)]!
  const second = await preparing()
  assert.equal(await code(x.api("POST", `/courier/offers/${second.id}/take`, winner.token)), "courier_busy")
  assert.equal(await code(x.api("POST", `/desk/orders/${second.id}/assign`, x.owner, { courier_id: (await x.must("GET", "/staff/me", winner.token)).id })), "courier_busy")
})

test("oflayn kuryer olmaydi, voz kechilgan buyurtma qayta qidiriladi", async () => {
  const [a, b] = await Promise.all([x.staff("courier", "xodim-a1"), x.staff("courier", "xodim-b1")])
  await x.must("PUT", "/courier/online", a.token, { online: false })
  const { id } = await preparing()
  assert.equal(await code(x.api("POST", `/courier/offers/${id}/take`, a.token)), "offline")
  await x.must("POST", `/courier/offers/${id}/take`, b.token)
  assert.equal(await code(x.api("PUT", "/courier/online", b.token, { online: false })), "has_active_order")
  await x.must("POST", `/courier/orders/${id}/release`, b.token, { reason: "G'ildirak teshildi" })
  assert.equal((await x.must("GET", "/courier/state", b.token)).offers.some((o: any) => o.id === id), false)
  await x.must("PUT", "/courier/online", a.token, { online: true })
  assert.equal((await x.must("GET", "/courier/state", a.token)).offers.some((o: any) => o.id === id), true)
})

test("ruxsatlar: har kim faqat o'z ishini qiladi", async () => {
  const [cook, operator, courier, other] = await Promise.all([x.staff("cook", "osh2"), x.staff("operator", "xodim-op2"), x.staff("courier", "xodim-k2"), x.staff("courier", "xodim-k3")])
  const { c, id } = await onWay(courier)
  const stranger = await x.customer()
  const denied: [string, string, string, unknown?][] = [
    ["POST", `/desk/orders/${id}/cancel`, cook.token, { reason: "x" }],
    ["GET", "/desk/customers", cook.token],
    ["PUT", "/desk/settings", operator.token, {}],
    ["GET", "/desk/staff", operator.token],
    ["GET", "/desk/report?from=2026-01-01&to=2026-01-02", operator.token],
    ["POST", `/desk/orders/${id}/resolve`, operator.token, { decision: "no_refund" }],
    ["GET", "/desk/orders", courier.token],
    ["PUT", "/desk/settings", courier.token, {}],
    ["GET", "/desk/orders", c.token],
    ["POST", "/orders", courier.token, x.orderBody()],
  ]
  for (const [m, p, t, b] of denied) assert.equal((await x.api(m, p, t, b)).status, 403, `${m} ${p}`)
  assert.equal((await x.api("GET", "/me")).status, 401)
  assert.equal((await x.api("GET", `/orders/${id}`, stranger.token)).status, 404)
  assert.equal((await x.api("GET", `/courier/orders/${id}`, other.token)).status, 404)
  for (const step of ["arrive", "complete"]) assert.equal(await code(x.api("POST", `/courier/orders/${id}/${step}`, other.token)), "bad_state")
  assert.equal(await code(x.api("POST", `/courier/orders/${id}/track`, other.token, { points: [{ lat: 41, lng: 69, accuracy: 5, mocked: false, age_ms: 0 }] })), "bad_state")
})

test("kuryer uzoqdan 'yetib keldim' bossa kutish haqi yozilmaydi", async () => {
  const courier = await x.staff("courier", "xodim-k4")
  const { id } = await onWay(courier)
  const o = await x.must("POST", `/courier/orders/${id}/arrive`, courier.token)
  assert.equal(o.meter.wait_started_at, null)
  const near = await x.must("POST", `/courier/orders/${id}/track`, courier.token, { points: [{ lat: 41.3351, lng: 69.2851, accuracy: 9, mocked: false, age_ms: 0 }] })
  assert.ok(near.wait_started_at)
  assert.equal((await x.must("GET", `/desk/orders/${id}`, x.owner)).trip_flags.arrived_far, true)
  assert.equal((await x.must("POST", `/courier/orders/${id}/complete`, courier.token)).delivery_fee, o.est_fee)
})

test("nizo: mijoz rad etdi, egasi qaror qiladi", async () => {
  const courier = await x.staff("courier", "xodim-k5")
  const { c, id } = await onWay(courier)
  const d = await x.must("POST", `/courier/orders/${id}/dispute`, courier.token, { reason: "no_answer", note: "3 marta qo'ng'iroq" })
  assert.equal(d.status, "disputed")
  assert.equal((await x.must("GET", "/courier/state", courier.token)).active, null, "nizo paytida kuryer yangi buyurtma ola oladi")
  assert.equal(await code(x.api("POST", `/desk/orders/${id}/resolve`, x.owner, { decision: "refund", refund_amount: 9_000_000 })), "refund_too_big")
  const r = await x.must("POST", `/desk/orders/${id}/resolve`, x.owner, { decision: "refund", refund_amount: 82_000 })
  assert.equal(r.status, "failed")
  assert.equal(r.customer.refused_count, 1)
  assert.equal(await code(x.api("POST", `/desk/orders/${id}/resolve`, x.owner, { decision: "no_refund" })), "bad_state")
  const next = await x.must("POST", "/orders", c.token, x.orderBody())
  assert.ok((await x.must("GET", `/desk/orders/${next.id}`, x.owner)).call_hints.includes("refused_before"))
})

test("buyurtma tekshiruvlari: narx, takror yuborish, telefon, blok, yopiq vaqt", async () => {
  const c = await x.customer()
  assert.equal(await code(x.api("POST", "/orders", c.token, x.orderBody({ expected_items_total: 1000 }))), "price_changed")
  const body = x.orderBody()
  const [a, b] = await Promise.all([x.must("POST", "/orders", c.token, body), x.must("POST", "/orders", c.token, body)])
  assert.equal(a.id, b.id, "qayta yuborilgan so'rov ikkinchi buyurtma ochmaydi")
  assert.equal(await code(x.api("POST", "/orders", (await x.customer(null)).token, x.orderBody())), "phone_required")
  await x.must("PUT", `/desk/items/${x.plov.id}/available`, x.owner, { available: false })
  assert.equal(await code(x.api("POST", "/orders", c.token, x.orderBody())), "item_unavailable")
  await x.must("PUT", `/desk/items/${x.plov.id}/available`, x.owner, { available: true })
  await x.must("PUT", "/desk/paused", x.owner, { paused: true })
  assert.equal(await code(x.api("POST", "/orders", c.token, x.orderBody())), "closed")
  await x.must("PUT", "/desk/paused", x.owner, { paused: false })
  await x.must("PUT", `/desk/customers/${c.id}`, x.owner, { blocked: true, staff_note: "" })
  assert.equal(await code(x.api("POST", "/orders", c.token, x.orderBody())), "blocked")
  const far = await x.must("POST", "/orders/quote", c.token, { type: "delivery", items: body.items, lat: 41.45, lng: 69.6 })
  assert.equal(far.far, true)
})

test("mijoz faqat qabul qilinmagan buyurtmani bekor qiladi; javobsiz buyurtma o'zi yopiladi", async () => {
  const { c, id } = await preparing()
  assert.equal(await code(x.api("POST", `/orders/${id}/cancel`, c.token)), "bad_state")
  const o = await x.must("POST", "/orders", c.token, x.orderBody())
  await x.db.query("UPDATE orders SET created_at = now() - interval '20 minutes' WHERE id = $1", [o.id])
  await x.orders.sweep()
  const after = await x.must("GET", `/orders/${o.id}`, c.token)
  assert.deepEqual([after.status, after.cancel_reason], ["rejected", "timeout"])
})

test("olib ketish: qo'ng'iroqsiz qabul qilinmaydi, kuryer qidirilmaydi, kelmagan belgilanadi", async () => {
  const c = await x.customer()
  const o = await x.must("POST", "/orders", c.token, x.orderBody({ type: "pickup", address: "", lat: null, lng: null }))
  assert.equal(o.total, 82_000)
  assert.equal(await code(x.api("POST", `/desk/orders/${o.id}/accept`, x.owner, { prep_minutes: 10 })), "call_required")
  const a = await x.must("POST", `/desk/orders/${o.id}/accept`, x.owner, { prep_minutes: 10, called: true })
  assert.equal(a.courier_state, "none")
  await x.must("POST", `/desk/orders/${o.id}/ready`, x.owner)
  const done = await x.must("POST", `/desk/orders/${o.id}/pickup`, x.owner, { came: false })
  assert.deepEqual([done.status, done.customer.no_show_count], ["no_show", 1])
})

test("stol: bir stol bir vaqtga ikki marta band bo'lmaydi", async () => {
  const c = await x.customer()
  const table = await x.must("POST", "/desk/tables", x.owner, { name: "1-xona", capacity: 10 })
  const starts_at = new Date(Date.now() + 26 * 3600_000).toISOString()
  const [a, b] = await Promise.all([1, 2].map(() => x.must("POST", "/bookings", c.token, { guests: 6, starts_at })))
  assert.equal(a.status, "requested")
  const results = await Promise.all([a, b].map((r) => x.api("POST", `/desk/bookings/${r.id}/confirm`, x.owner, { table_id: table.id })))
  assert.deepEqual(results.map((r) => r.status).sort(), [200, 409])
  assert.equal(await code(x.api("POST", "/desk/bookings", x.owner, { name: "Ali", phone: "+998901112233", guests: 4, starts_at, table_id: table.id })), "table_busy")
  assert.equal(await code(x.api("POST", "/bookings", c.token, { guests: 2, starts_at: "2020-01-01T10:00:00Z" })), "booking_past")
})

test("kirish: havola bir marta ishlaydi, maxfiy kalit kerak, 'Bu men emasman' sessiyani yopadi", async () => {
  const start = await x.must("POST", "/auth/telegram/start", "", { lang: "ru" })
  assert.equal(start.url, `https://t.me/BaxaTestBot?start=${start.id}`)
  assert.equal((await x.must("POST", "/auth/telegram/poll", "", { id: start.id, secret: start.secret })).status, "pending")
  assert.equal((await x.api("POST", "/auth/telegram/poll", "", { id: start.id, secret: "taxmin" })).status, 404)
  const say = (id: number) => x.telegram.handleUpdate({ message: { chat: { type: "private", id }, from: { id, first_name: "Vali" }, text: `/start ${start.id}` } })
  await say(777)
  await say(888) // boshqa odam shu havolani ishlata olmaydi
  assert.ok(x.tg.sent.some((m) => m.chat_id === 777 && m.text.includes("Регистрация")))
  assert.ok(x.tg.sent.some((m) => m.chat_id === 888 && !m.text.includes("Регистрация")))
  const { token } = await x.must("POST", "/auth/telegram/poll", "", { id: start.id, secret: start.secret })
  assert.equal((await x.api("POST", "/auth/telegram/poll", "", { id: start.id, secret: start.secret })).status, 410)
  await x.telegram.handleUpdate({ callback_query: { id: "1", from: { id: 888 }, data: `notme:${start.id}` } })
  assert.equal((await x.api("GET", "/me", token)).status, 200, "begona odam sessiyani yopa olmaydi")
  await x.telegram.handleUpdate({ callback_query: { id: "2", from: { id: 777 }, data: `notme:${start.id}` } })
  assert.equal((await x.api("GET", "/me", token)).status, 401)
})

test("telefon kodi: to'g'ri kod o'tadi, taxmin qilish cheklangan", async () => {
  const c = await x.customer(null)
  await x.must("POST", "/me/phone", c.token, { phone: "+998935554433" })
  assert.equal(await code(x.api("POST", "/me/phone", c.token, { phone: "+998935554433" })), "too_many_codes")
  const sent = x.tg.codes.find((k) => k.phone_number === "+998935554433")!
  const wrong = sent.code === "000000" ? "111111" : "000000"
  assert.equal(await code(x.api("POST", "/me/phone/verify", c.token, { code: wrong })), "code_wrong")
  const me = await x.must("POST", "/me/phone/verify", c.token, { code: sent.code })
  assert.deepEqual([me.phone, me.phone_verified], ["+998935554433", true])
  const d = await x.customer(null)
  await x.must("POST", "/me/phone", d.token, { phone: "+998935554434" })
  const right = x.tg.codes.find((k) => k.phone_number === "+998935554434")!.code
  const bad = right === "000000" ? "111111" : "000000"
  await Promise.all(Array.from({ length: 5 }, () => x.api("POST", "/me/phone/verify", d.token, { code: bad })))
  assert.equal(await code(x.api("POST", "/me/phone/verify", d.token, { code: right })), "code_expired")
  const e = await x.customer(null)
  x.tg.failNext = "PHONE_NUMBER_NOT_FOUND"
  assert.equal(await code(x.api("POST", "/me/phone", e.token, { phone: "+998935554435" })), "phone_no_telegram")
})

test("menyu tahriri: eski buyurtma narxi o'zgarmaydi, xodim o'chirilsa darhol chiqadi", async () => {
  const c = await x.customer()
  const o = await x.must("POST", "/orders", c.token, x.orderBody())
  const { id, ...item } = x.plov
  await x.must("PUT", `/desk/items/${id}`, x.owner, { ...item, variants: item.variants.map((v: any) => ({ ...v, price: v.price * 2 })) })
  assert.equal((await x.must("GET", `/orders/${o.id}`, c.token)).items_total, 82_000)
  assert.equal((await x.must("POST", "/orders/quote", c.token, { type: "pickup", items: x.orderBody().items })).items_total, 158_000)
  await x.must("PUT", `/desk/items/${id}`, x.owner, item)
  const s = await x.staff("operator", "op9")
  await x.must("PUT", `/desk/staff/${s.id}`, x.owner, { role: "operator", login: "op9", name: "op9", active: false })
  assert.equal((await x.api("GET", "/desk/orders", s.token)).status, 401)
  assert.equal(await code(x.api("POST", "/desk/staff", x.owner, { role: "cook", login: "op9", name: "x", password: "parol12345" })), "login_taken")
})

test("hisobni o'chirish shaxsiy ma'lumotni tozalaydi", async () => {
  const c = await x.customer()
  const o = await x.must("POST", "/orders", c.token, x.orderBody())
  assert.equal(await code(x.api("DELETE", "/me", c.token)), "has_active_order")
  await x.must("POST", `/orders/${o.id}/cancel`, c.token)
  await x.must("DELETE", "/me", c.token)
  assert.equal((await x.api("GET", "/me", c.token)).status, 401)
  const row = (await x.db.query("SELECT phone, telegram_username, name FROM users WHERE id = $1", [c.id])).rows[0]
  assert.deepEqual(row, { phone: null, telegram_username: null, name: "—" })
})

test("cheklov: parolni taxmin qilish to'siladi", async () => {
  const tries = await Promise.all(Array.from({ length: 12 }, () => x.api("POST", "/auth/staff", "", { login: "egasi", password: "xato-parol", app: "restaurant" })))
  assert.ok(tries.some((r) => r.status === 429))
  assert.ok(tries.every((r) => r.status === 401 || r.status === 429))
})
