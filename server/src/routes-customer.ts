import type { FastifyInstance, FastifyRequest } from "fastify"
import { z } from "zod"
import { hash, pollTelegramLogin, requireRole, sendPhoneCode, startTelegramLogin, verifyPhoneCode } from "./auth.js"
import * as bookings from "./bookings.js"
import { addMessage, listMessages } from "./chat.js"
import { config } from "./config.js"
import { many, one, pool, type Row } from "./db.js"
import { AppError, notFound } from "./errors.js"
import { bonusHistory } from "./loyalty.js"
import * as orders from "./orders.js"
import { addReview, itemReviews } from "./reviews.js"
import { botUsername } from "./telegram.js"

const userView = (u: Row) => ({
  id: u.id, name: u.name, phone: u.phone, phone_verified: u.phone_verified_at !== null, telegram_username: u.telegram_username, lang: u.lang, bonus: u.bonus_balance, since: u.created_at,
})
/** Bank qaytadigan manzil. PUBLIC_URL berilmasa, so'rov kelgan domen olinadi. */
export const publicUrl = (req: FastifyRequest): string => config.publicUrl || `${req.protocol}://${req.host}`
export const idParam = z.object({ id: z.uuid() })
const text = (max: number) => z.string().trim().max(max)
const orderItems = z.array(z.object({
  variant_id: z.number().int(), addon_ids: z.array(z.number().int()).max(20).default([]), qty: z.number().int().min(1).max(50), comment: text(200).default(""),
})).min(1).max(50)
const coords = { lat: z.number().min(-90).max(90).nullable().default(null), lng: z.number().min(-180).max(180).nullable().default(null) }
const loyalty = { promo_code: text(30).default(""), use_bonus: z.boolean().default(false) }
const orderBody = z.object({
  client_key: z.uuid(), type: z.enum(["delivery", "pickup"]), items: orderItems, address: text(300).default(""), address_details: text(300).default(""),
  ...coords, comment: text(500).default(""), change_from: z.number().int().min(0).max(100_000_000).nullable().default(null),
  expected_items_total: z.number().int().nullable().default(null), expected_food_total: z.number().int().nullable().default(null), ...loyalty,
  payment_method: z.enum(["cash", "card"]).default("cash"), expected_total: z.number().int().nullable().default(null),
})

export function customerRoutes(app: FastifyInstance): void {
  const strict = { config: { rateLimit: { max: 15, timeWindow: "1 minute" } } }

  const login = { config: { rateLimit: { max: 120, timeWindow: "1 minute", keyGenerator: (req: FastifyRequest) => req.ip } } }

  app.post("/auth/telegram/start", login, async (req) => {
    const b = z.object({ lang: z.enum(["uz", "ru", "en"]).default("uz") }).parse(req.body ?? {})
    if (!botUsername()) throw new AppError("bot_not_ready", 503)
    const r = await startTelegramLogin(b.lang)
    return { ...r, bot: botUsername(), url: `https://t.me/${botUsername()}?start=${r.id}` }
  })
  app.post("/auth/telegram/poll", async (req) => {
    const b = z.object({ id: z.string().max(100), secret: z.string().max(100) }).parse(req.body)
    const r = await pollTelegramLogin(b.id, b.secret)
    if (r.status === "pending") return r
    return { status: r.status, token: r.token, user: userView((await one("SELECT * FROM users WHERE id = $1", [r.user_id]))!) }
  })

  app.get("/me", async (req) => userView((await requireRole(req, "customer")).row))
  app.put("/me", async (req) => {
    const a = await requireRole(req, "customer")
    const b = z.object({ name: text(100).min(1) }).parse(req.body)
    return userView((await one("UPDATE users SET name = $1 WHERE id = $2 RETURNING *", [b.name, a.id]))!)
  })
  app.post("/me/phone", strict, async (req) => {
    const a = await requireRole(req, "customer")
    const b = z.object({ phone: z.string().regex(/^\+[1-9]\d{8,14}$/) }).parse(req.body)
    await sendPhoneCode(a.id, b.phone)
    return { ok: true }
  })
  app.post("/me/phone/verify", strict, async (req) => {
    const a = await requireRole(req, "customer")
    const b = z.object({ code: z.string().regex(/^\d{6}$/) }).parse(req.body)
    return userView(await verifyPhoneCode(a.id, b.code))
  })
  /** Hisobni o'chirish: shaxsiy ma'lumot tozalanadi, buyurtmalar hisobot uchun nomsiz qoladi. */
  app.delete("/me", async (req) => {
    const a = await requireRole(req, "customer")
    const busy = await one("SELECT 1 FROM orders WHERE user_id = $1 AND status IN ('awaiting_payment','new','preparing','ready','on_way','arrived','disputed')", [a.id])
    if (busy) throw new AppError("has_active_order", 409)
    const anonymous = -Number.parseInt(hash(a.id).slice(0, 12), 16)
    for (const sql of [
      "DELETE FROM addresses WHERE user_id = $1", "DELETE FROM favorites WHERE user_id = $1", "DELETE FROM bonus_log WHERE user_id = $1",
      "UPDATE reviews SET comment = '' WHERE user_id = $1", "DELETE FROM messages WHERE user_id = $1", "DELETE FROM phone_codes WHERE user_id = $1",
      "DELETE FROM devices WHERE user_id = $1", "DELETE FROM login_requests WHERE user_id = $1", "DELETE FROM sessions WHERE user_id = $1",
      "UPDATE bookings SET name = '', phone = '', comment = '', status = CASE WHEN status IN ('requested','confirmed') THEN 'cancelled' ELSE status END WHERE user_id = $1",
      "UPDATE orders SET address = '', address_details = '', comment = '', lat = NULL, lng = NULL WHERE user_id = $1",
      "DELETE FROM trip_points WHERE order_id IN (SELECT id FROM orders WHERE user_id = $1)",
    ]) await pool.query(sql, [a.id])
    await pool.query("UPDATE users SET telegram_id = $2, telegram_username = NULL, name = '—', phone = NULL, phone_verified_at = NULL, staff_note = '', bonus_balance = 0 WHERE id = $1", [a.id, anonymous])
    return { ok: true }
  })

  app.get("/addresses", async (req) => many("SELECT id, label, address, details, lat, lng FROM addresses WHERE user_id = $1 ORDER BY created_at DESC LIMIT 20", [(await requireRole(req, "customer")).id]))
  app.post("/addresses", async (req) => {
    const a = await requireRole(req, "customer")
    const b = z.object({ label: text(40).default(""), address: text(300).min(1), details: text(300).default(""), lat: z.number().min(-90).max(90), lng: z.number().min(-180).max(180) }).parse(req.body)
    return one("INSERT INTO addresses (user_id, label, address, details, lat, lng) VALUES ($1,$2,$3,$4,$5,$6) RETURNING id, label, address, details, lat, lng", [a.id, b.label, b.address, b.details, b.lat, b.lng])
  })
  app.delete("/addresses/:id", async (req) => {
    const a = await requireRole(req, "customer")
    await pool.query("DELETE FROM addresses WHERE id = $1 AND user_id = $2", [idParam.parse(req.params).id, a.id])
    return { ok: true }
  })

  app.post("/orders/quote", async (req) => {
    const a = await requireRole(req, "customer")
    return orders.publicQuote(a, z.object({ type: z.enum(["delivery", "pickup"]), items: orderItems, ...coords, ...loyalty }).parse(req.body))
  })
  app.post("/orders", async (req) => orders.createOrder(await requireRole(req, "customer"), orderBody.parse(req.body), publicUrl(req)))
  app.post("/orders/:id/pay", async (req) => orders.refreshPayment(await requireRole(req, "customer"), idParam.parse(req.params).id, publicUrl(req), z.object({ open: z.boolean().default(true) }).parse(req.body ?? {}).open))
  app.get("/orders", async (req) => {
    const a = await requireRole(req, "customer")
    return (await orders.queryOrders("o.user_id = $1", [a.id], "ORDER BY o.created_at DESC LIMIT 50")).map(orders.customerView)
  })
  app.get("/orders/:id", async (req) => {
    const a = await requireRole(req, "customer")
    const o = await orders.loadOrder(idParam.parse(req.params).id)
    if (o.user_id !== a.id) throw notFound()
    return orders.customerView(o)
  })
  app.post("/orders/:id/cancel", async (req) => orders.cancelByCustomer(await requireRole(req, "customer"), idParam.parse(req.params).id))

  app.get("/orders/:id/route", async (req) => {
    const a = await requireRole(req, "customer")
    const o = await orders.loadOrder(idParam.parse(req.params).id)
    if (o.user_id !== a.id) throw notFound()
    return orders.orderRoute(o)
  })
  app.post("/orders/:id/review", async (req) => {
    const a = await requireRole(req, "customer")
    const star = z.number().int().min(1).max(5)
    const b = z.object({ rating: star, courier_rating: star.nullable().default(null), comment: text(1000).default(""), items: z.array(z.object({ item_id: z.number().int(), rating: star })).max(50).default([]) }).parse(req.body)
    const { id } = idParam.parse(req.params)
    await addReview(a, id, b)
    return orders.customerView(await orders.loadOrder(id))
  })
  app.get("/items/:id/reviews", async (req) => itemReviews(z.object({ id: z.coerce.number().int() }).parse(req.params).id))
  app.get("/favorites", async (req) => (await many("SELECT item_id FROM favorites WHERE user_id = $1 ORDER BY created_at DESC", [(await requireRole(req, "customer")).id])).map((r) => r.item_id))
  app.put("/favorites/:id", async (req) => {
    const a = await requireRole(req, "customer")
    const { id } = z.object({ id: z.coerce.number().int() }).parse(req.params)
    const { on } = z.object({ on: z.boolean() }).parse(req.body)
    if (on) await pool.query("INSERT INTO favorites (user_id, item_id) SELECT $1, id FROM menu_items WHERE id = $2 ON CONFLICT DO NOTHING", [a.id, id])
    else await pool.query("DELETE FROM favorites WHERE user_id = $1 AND item_id = $2", [a.id, id])
    return { ok: true }
  })
  app.get("/me/bonus", async (req) => {
    const a = await requireRole(req, "customer")
    return { balance: a.row.bonus_balance, history: await bonusHistory(a.id) }
  })

  app.get("/bookings", async (req) => bookings.listForUser((await requireRole(req, "customer")).id))
  app.post("/bookings", async (req) => {
    const a = await requireRole(req, "customer")
    return bookings.request(a, z.object({ guests: z.number().int().min(1).max(500), starts_at: z.coerce.date(), comment: text(500).default("") }).parse(req.body))
  })
  app.post("/bookings/:id/cancel", async (req) => bookings.cancelByCustomer(await requireRole(req, "customer"), idParam.parse(req.params).id))

  app.get("/messages", async (req) => {
    const a = await requireRole(req, "customer")
    const q = z.object({ before: z.coerce.number().int().optional() }).parse(req.query)
    return listMessages(a.id, q.before ?? null, "user")
  })
  app.post("/messages", { config: { rateLimit: { max: 30, timeWindow: "1 minute" } } }, async (req) => {
    const a = await requireRole(req, "customer")
    return addMessage(a.row, z.object({ text: text(2000).min(1) }).parse(req.body).text, "app")
  })
}
