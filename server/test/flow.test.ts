import assert from "node:assert/strict"
import { after, before, test } from "node:test"
import { boot } from "./helper.js"

let x: Awaited<ReturnType<typeof boot>>
before(async () => { x = await boot() })
after(() => x.stop())

test("to'liq yetkazib berish: buyurtma, kuryer, pul, taksometr, topshirish", async () => {
  const c = await x.customer()
  const operator = await x.staff("operator", "operator1")
  const cook = await x.staff("cook", "oshpaz1")
  const courier = await x.staff("courier", "kuryer1")
  const [cWs, oWs, kWs, qWs] = await Promise.all([c, operator, cook, courier].map((p) => x.listen(p.token)))

  const quote = await x.must("POST", "/orders/quote", c.token, { type: "delivery", items: x.orderBody().items, lat: 41.335, lng: 69.285 })
  assert.equal(quote.items_total, 82_000) // (38 000 + 3 000) x 2
  const order = await x.must("POST", "/orders", c.token, x.orderBody({ expected_items_total: 82_000, change_from: 200_000 }))
  assert.equal(order.status, "new")
  assert.equal(order.customer_fee, quote.customer_fee)
  assert.equal(order.total, 82_000 + quote.customer_fee)
  await oWs!.wait("new_order", (d) => d.id === order.id)
  assert.equal(qWs!.events.some((e) => e.type === "offer"), false, "restoran qabul qilmaguncha kuryer taklif olmaydi")

  const accepted = await x.must("POST", `/desk/orders/${order.id}/accept`, operator.token, { prep_minutes: 25 })
  assert.equal(accepted.courier_state, "searching")
  const offer = await qWs!.wait("offer", (d) => d.id === order.id)
  assert.deepEqual([offer.pay_restaurant, offer.collect], [82_000, 82_000 + quote.customer_fee])
  assert.ok(offer.est_fee > 0, "kuryer haqini oldindan ko'radi")
  assert.equal(offer.customer, undefined, "taklifda mijoz telefoni bo'lmaydi")
  const kitchen = await kWs!.wait("order", (d) => d.id === order.id && d.status === "preparing")
  assert.equal(kitchen.customer, undefined)

  const taken = await x.must("POST", `/courier/offers/${order.id}/take`, courier.token)
  assert.equal(taken.customer.phone, "+998901234567")
  await cWs!.wait("order", (d) => d.courier?.name === "kuryer1")

  // Bosqichlarni sakrab o'tib bo'lmaydi
  assert.equal((await x.api("POST", `/desk/orders/${order.id}/handover`, operator.token)).body.error, "bad_state")
  assert.equal((await x.api("POST", `/courier/orders/${order.id}/start`, courier.token)).body.error, "bad_state")
  await x.must("POST", `/courier/orders/${order.id}/at-restaurant`, courier.token)
  await x.must("POST", `/desk/orders/${order.id}/ready`, cook.token)
  assert.equal((await x.api("POST", `/courier/orders/${order.id}/start`, courier.token)).body.error, "bad_state", "pul to'lanmaguncha yo'lga chiqolmaydi")
  await x.must("POST", `/desk/orders/${order.id}/handover`, operator.token)
  const onWay = await x.must("POST", `/courier/orders/${order.id}/start`, courier.token)
  assert.equal(onWay.status, "on_way")

  // Restorandan mijozgacha 40 bo'lak, har biri 15 soniya. Safar boshini o'tmishga suramiz
  await x.db.query("UPDATE trips SET started_at = now() - interval '11 minutes', anchor_at = now() - interval '11 minutes' WHERE order_id = $1", [order.id])
  const s = x.settings.defaultSettings
  const points = Array.from({ length: 41 }, (_, i) => ({
    lat: s.lat + ((41.335 - s.lat) * i) / 40, lng: s.lng + ((69.285 - s.lng) * i) / 40, accuracy: 8, mocked: false, age_ms: (40 - i) * 15_000,
  }))
  const meter = await x.must("POST", `/courier/orders/${order.id}/track`, courier.token, { points })
  assert.ok(meter.distance_m > 4300 && meter.distance_m < 4800, `${meter.distance_m}`)
  assert.equal(meter.fee, 16_500)
  await cWs!.wait("meter", (d) => d.order_id === order.id && d.fee === quote.customer_fee && d.distance_m === meter.distance_m)
  await oWs!.wait("meter", (d) => d.order_id === order.id && d.fee === 16_500)

  const arrived = await x.must("POST", `/courier/orders/${order.id}/arrive`, courier.token)
  assert.ok(arrived.meter.wait_started_at)
  await x.db.query("UPDATE trips SET wait_started_at = now() - interval '9 minutes 5 seconds' WHERE order_id = $1", [order.id])
  const done = await x.must("POST", `/courier/orders/${order.id}/complete`, courier.token)
  assert.equal(done.delivery_fee, 16_500 + 4 * 500)
  assert.equal(done.total, 82_000 + quote.customer_fee, "mijoz narxi taksometrga bog'liq emas")
  assert.equal(done.balance_change, 18_500 - quote.customer_fee)
  assert.equal(done.customer.phone, "", "yetkazilgandan keyin telefon yashiriladi")

  const history = await x.must("GET", "/courier/history", courier.token)
  assert.equal(history.sums.today, 18_500)
  const report = await x.must("GET", `/desk/report?from=2020-01-01&to=2100-01-01`, x.owner)
  assert.equal(report.totals.revenue, 82_000)
  const detail = await x.must("GET", `/desk/orders/${order.id}`, operator.token)
  assert.deepEqual(detail.events.map((e: any) => e.event), ["created", "accepted", "taken", "at_restaurant", "ready", "handover", "on_way", "arrived", "completed"])
  for (const w of [cWs, oWs, kWs, qWs]) w!.ws.close()
})

test("yozishma ilova va bot o'rtasida sinxron", async () => {
  const c = await x.customer()
  const operator = await x.staff("operator", "operator2")
  const [cWs, oWs] = await Promise.all([x.listen(c.token), x.listen(operator.token)])
  await x.must("POST", "/messages", c.token, { text: "Osh bormi?" })
  await oWs.wait("message", (d) => d.text === "Osh bormi?")
  await x.must("POST", `/desk/chats/${c.id}`, operator.token, { text: "Ha, bor" })
  await cWs.wait("message", (d) => d.text === "Ha, bor" && d.from_staff)
  await x.telegram.handleUpdate({ message: { chat: { type: "private", id: c.tgId }, from: { id: c.tgId, first_name: "A" }, text: "Rahmat" } })
  await cWs.wait("message", (d) => d.text === "Rahmat" && d.source === "bot")
  await oWs.wait("message", (d) => d.text === "Rahmat")
  await new Promise((r) => setTimeout(r, 50))
  const bot = x.tg.sent.filter((m) => m.chat_id === c.tgId).map((m) => m.text)
  assert.ok(bot.some((t) => t.includes("Osh bormi?")) && bot.some((t) => t.includes("Ha, bor")))
  assert.equal(bot.some((t) => t.includes("Rahmat")), false, "botda yozilgan xabar botga qaytarilmaydi")
  assert.deepEqual((await x.must("GET", "/messages", c.token)).map((m: any) => m.text), ["Rahmat", "Ha, bor", "Osh bormi?"])
  assert.equal((await x.must("GET", "/desk/chats", operator.token)).find((r: any) => r.user_id === c.id).unread, 2)
  cWs.ws.close(); oWs.ws.close()
})
