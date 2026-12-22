import type { FastifyInstance } from "fastify"
import { z } from "zod"
import { endStaffSessions, hashPassword, requireRole } from "./auth.js"
import * as bookings from "./bookings.js"
import { addMessage, listChats, listMessages } from "./chat.js"
import { many, one, pool } from "./db.js"
import { AppError, notFound } from "./errors.js"
import { getMenu, saveItem } from "./menu.js"
import * as orders from "./orders.js"
import { staffView } from "./routes-courier.js"
import { idParam } from "./routes-customer.js"
import { getSettings, saveSettings, settingsSchema } from "./settings.js"

const names = z.object({ uz: z.string().trim().max(200).default(""), ru: z.string().trim().max(200).default(""), en: z.string().trim().max(200).default("") })
const longNames = z.object({ uz: z.string().trim().max(1000).default(""), ru: z.string().trim().max(1000).default(""), en: z.string().trim().max(1000).default("") })
const required = names.refine((n) => n.uz !== "", { path: ["uz"] })
const price = z.number().int().min(0).max(100_000_000)
const intParam = z.object({ id: z.coerce.number().int() })
const reason = z.object({ reason: z.string().trim().min(1).max(300) })
const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/)

export function restaurantRoutes(app: FastifyInstance): void {
  const desk = (req: Parameters<typeof requireRole>[0]) => requireRole(req, "owner", "operator")

  // ---------- Buyurtmalar ----------
  app.get("/desk/orders", async (req) => {
    const a = await requireRole(req, "owner", "operator", "cook")
    if (a.role === "cook") {
      return (await orders.queryOrders("o.status IN ('preparing','ready')", [], "ORDER BY o.accepted_at")).map(orders.cookView)
    }
    return Promise.all((await orders.queryOrders("o.status IN ('new','preparing','ready','on_way','arrived','disputed')", [], "ORDER BY o.created_at")).map(orders.deskView))
  })
  app.get("/desk/history", async (req) => {
    await desk(req)
    const q = z.object({ day }).parse(req.query)
    return Promise.all((await orders.queryOrders("(o.created_at AT TIME ZONE 'Asia/Tashkent')::date = $1::date", [q.day], "ORDER BY o.created_at DESC LIMIT 500")).map(orders.deskView))
  })
  app.get("/desk/orders/:id", async (req) => {
    await desk(req)
    const { id } = idParam.parse(req.params)
    const events = await many("SELECT event, actor, note, created_at FROM order_events WHERE order_id = $1 ORDER BY id", [id])
    return { ...(await orders.deskView(await orders.loadOrder(id))), events }
  })
  app.post("/desk/orders/:id/accept", async (req) => {
    const b = z.object({ prep_minutes: z.number().int().min(1).max(600), called: z.boolean().default(false) }).parse(req.body)
    return orders.accept(await desk(req), idParam.parse(req.params).id, b.prep_minutes, b.called)
  })
  app.post("/desk/orders/:id/reject", async (req) => orders.reject(await desk(req), idParam.parse(req.params).id, reason.parse(req.body).reason))
  app.post("/desk/orders/:id/cancel", async (req) => orders.cancelByStaff(await desk(req), idParam.parse(req.params).id, reason.parse(req.body).reason))
  app.post("/desk/orders/:id/ready", async (req) => orders.markReady(await requireRole(req, "owner", "operator", "cook"), idParam.parse(req.params).id))
  app.post("/desk/orders/:id/handover", async (req) => orders.handover(await desk(req), idParam.parse(req.params).id))
  app.post("/desk/orders/:id/pickup", async (req) => orders.finishPickup(await desk(req), idParam.parse(req.params).id, z.object({ came: z.boolean() }).parse(req.body).came))
  app.post("/desk/orders/:id/assign", async (req) => orders.assign(await desk(req), idParam.parse(req.params).id, z.object({ courier_id: z.uuid().nullable() }).parse(req.body).courier_id))
  app.post("/desk/orders/:id/resolve", async (req) => {
    const b = z.object({ decision: z.enum(["refund", "no_refund", "delivered"]), refund_amount: price.default(0), note: z.string().trim().max(500).default("") }).parse(req.body)
    return orders.resolveDispute(await requireRole(req, "owner"), idParam.parse(req.params).id, b)
  })

  // ---------- Menyu ----------
  app.get("/desk/menu", async (req) => {
    await requireRole(req, "owner", "operator", "cook")
    return getMenu(true)
  })
  app.put("/desk/items/:id/available", async (req) => {
    await requireRole(req, "owner", "operator", "cook")
    const b = z.object({ available: z.boolean() }).parse(req.body)
    const row = await one("UPDATE menu_items SET available = $1 WHERE id = $2 AND NOT deleted RETURNING id", [b.available, intParam.parse(req.params).id])
    if (!row) throw notFound()
    return { ok: true }
  })
  const category = z.object({ name: required, sort: z.number().int().default(0), active: z.boolean().default(true) })
  app.post("/desk/categories", async (req) => {
    await requireRole(req, "owner")
    const b = category.parse(req.body)
    return one("INSERT INTO categories (name, sort, active) VALUES ($1,$2,$3) RETURNING *", [b.name, b.sort, b.active])
  })
  app.put("/desk/categories/:id", async (req) => {
    await requireRole(req, "owner")
    const b = category.parse(req.body)
    const row = await one("UPDATE categories SET name=$1, sort=$2, active=$3 WHERE id=$4 RETURNING *", [b.name, b.sort, b.active, intParam.parse(req.params).id])
    if (!row) throw notFound()
    return row
  })
  app.delete("/desk/categories/:id", async (req) => {
    await requireRole(req, "owner")
    const { id } = intParam.parse(req.params)
    if (await one("SELECT 1 FROM menu_items WHERE category_id = $1 AND NOT deleted", [id])) throw new AppError("category_not_empty", 409)
    // O'chirilgan taomlar eski buyurtmalar uchun bazada qoladi, shuning uchun bo'lim yashiriladi
    if (await one("SELECT 1 FROM menu_items WHERE category_id = $1", [id])) await pool.query("UPDATE categories SET active = false WHERE id = $1", [id])
    else await pool.query("DELETE FROM categories WHERE id = $1", [id])
    return { ok: true }
  })
  const item = z.object({
    category_id: z.number().int(), name: required, description: longNames, image: z.string().regex(/^\/uploads\/[\w-]+\.webp$/).nullable().default(null),
    available: z.boolean().default(true), sort: z.number().int().default(0),
    variants: z.array(z.object({ id: z.number().int().optional(), name: names, price })).min(1).max(20),
    addons: z.array(z.object({ id: z.number().int().optional(), name: required, price })).max(30).default([]),
  })
  app.post("/desk/items", async (req) => {
    await requireRole(req, "owner")
    return { id: await saveItem(null, item.parse(req.body)) }
  })
  app.put("/desk/items/:id", async (req) => {
    await requireRole(req, "owner")
    return { id: await saveItem(intParam.parse(req.params).id, item.parse(req.body)) }
  })
  app.delete("/desk/items/:id", async (req) => {
    await requireRole(req, "owner")
    await pool.query("UPDATE menu_items SET deleted = true, available = false WHERE id = $1", [intParam.parse(req.params).id])
    return { ok: true }
  })

  // ---------- Stollar va bandlar ----------
  app.get("/desk/tables", async (req) => {
    await desk(req)
    return many("SELECT * FROM dining_tables WHERE active ORDER BY sort, id")
  })
  const table = z.object({ name: z.string().trim().min(1).max(100), capacity: z.number().int().min(1).max(500), sort: z.number().int().default(0) })
  app.post("/desk/tables", async (req) => {
    await requireRole(req, "owner")
    const b = table.parse(req.body)
    return one("INSERT INTO dining_tables (name, capacity, sort) VALUES ($1,$2,$3) RETURNING *", [b.name, b.capacity, b.sort])
  })
  app.put("/desk/tables/:id", async (req) => {
    await requireRole(req, "owner")
    const b = table.parse(req.body)
    const row = await one("UPDATE dining_tables SET name=$1, capacity=$2, sort=$3 WHERE id=$4 RETURNING *", [b.name, b.capacity, b.sort, intParam.parse(req.params).id])
    if (!row) throw notFound()
    return row
  })
  app.delete("/desk/tables/:id", async (req) => {
    await requireRole(req, "owner")
    const { id } = intParam.parse(req.params)
    if (await one("SELECT 1 FROM bookings WHERE table_id = $1 AND status = 'confirmed' AND ends_at > now()", [id])) throw new AppError("table_busy", 409)
    await pool.query("UPDATE dining_tables SET active = false WHERE id = $1", [id])
    return { ok: true }
  })
  app.get("/desk/bookings", async (req) => {
    await desk(req)
    return bookings.listForDesk(z.object({ day }).parse(req.query).day)
  })
  app.post("/desk/bookings", async (req) => {
    await desk(req)
    return bookings.createByDesk(z.object({
      name: z.string().trim().min(1).max(100), phone: z.string().trim().min(3).max(30), guests: z.number().int().min(1).max(500),
      starts_at: z.coerce.date(), comment: z.string().trim().max(500).default(""), table_id: z.number().int(),
    }).parse(req.body))
  })
  app.post("/desk/bookings/:id/confirm", async (req) => {
    await desk(req)
    return bookings.confirm(idParam.parse(req.params).id, z.object({ table_id: z.number().int() }).parse(req.body).table_id)
  })
  app.post("/desk/bookings/:id/decline", async (req) => {
    await desk(req)
    return bookings.decline(idParam.parse(req.params).id, reason.parse(req.body).reason)
  })
  app.post("/desk/bookings/:id/finish", async (req) => {
    await desk(req)
    return bookings.finish(idParam.parse(req.params).id, z.object({ came: z.boolean() }).parse(req.body).came)
  })

  // ---------- Yozishma va mijozlar ----------
  app.get("/desk/chats", async (req) => {
    await desk(req)
    return listChats()
  })
  app.get("/desk/chats/:id", async (req) => {
    await desk(req)
    return listMessages(idParam.parse(req.params).id, z.object({ before: z.coerce.number().int().optional() }).parse(req.query).before ?? null, "staff")
  })
  app.post("/desk/chats/:id", async (req) => {
    const a = await desk(req)
    const user = await one("SELECT * FROM users WHERE id = $1", [idParam.parse(req.params).id])
    if (!user) throw notFound()
    return addMessage(user, z.object({ text: z.string().trim().min(1).max(2000) }).parse(req.body).text, "restaurant", a.id)
  })
  app.get("/desk/customers", async (req) => {
    await desk(req)
    const { q } = z.object({ q: z.string().trim().max(100).default("") }).parse(req.query)
    return many(
      `SELECT u.id, u.name, u.phone, u.telegram_id::text, u.telegram_username, u.blocked, u.staff_note, u.no_show_count, u.refused_count, u.created_at,
         count(o.id) FILTER (WHERE o.status = 'completed')::int AS completed_count, coalesce(sum(o.items_total) FILTER (WHERE o.status = 'completed'), 0)::bigint::text AS spent
       FROM users u LEFT JOIN orders o ON o.user_id = u.id
       WHERE u.telegram_id > 0 AND ($1 = '' OR position(lower($1) in lower(u.name)) > 0 OR position($1 in coalesce(u.phone, '')) > 0 OR position(lower($1) in lower(coalesce(u.telegram_username, ''))) > 0)
       GROUP BY u.id ORDER BY max(o.created_at) DESC NULLS LAST, u.created_at DESC LIMIT 100`, [q])
  })
  app.put("/desk/customers/:id", async (req) => {
    await desk(req)
    const b = z.object({ blocked: z.boolean(), staff_note: z.string().trim().max(500) }).parse(req.body)
    const row = await one("UPDATE users SET blocked = $1, staff_note = $2 WHERE id = $3 RETURNING id", [b.blocked, b.staff_note, idParam.parse(req.params).id])
    if (!row) throw notFound()
    return { ok: true }
  })

  // ---------- Xodimlar va kuryerlar ----------
  app.get("/desk/couriers", async (req) => {
    await desk(req)
    return (await many(
      `SELECT s.*, o.number AS busy_number FROM staff s LEFT JOIN orders o ON o.courier_id = s.id AND o.status = ANY($1)
       WHERE s.role = 'courier' AND s.active ORDER BY s.online DESC, s.name`, [orders.ACTIVE])).map((s) => ({ ...staffView(s), busy_number: s.busy_number && Number(s.busy_number) }))
  })
  app.get("/desk/staff", async (req) => {
    await requireRole(req, "owner")
    return (await many("SELECT * FROM staff ORDER BY active DESC, role, name")).map(staffView)
  })
  const person = z.object({
    role: z.enum(["owner", "operator", "cook", "courier"]), login: z.string().trim().toLowerCase().regex(/^[a-z0-9._-]{3,30}$/), name: z.string().trim().min(1).max(100),
    phone: z.string().trim().max(30).default(""), transport: z.string().trim().max(60).default(""), plate: z.string().trim().max(20).default(""),
  })
  const password = z.string().min(8).max(200)
  const unique = (e: unknown) => ((e as { code?: string }).code === "23505" ? new AppError("login_taken", 409) : e)
  app.post("/desk/staff", async (req) => {
    await requireRole(req, "owner")
    const b = person.extend({ password }).parse(req.body)
    try {
      return staffView((await one(
        "INSERT INTO staff (role, login, password_hash, name, phone, transport, plate) VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *",
        [b.role, b.login, await hashPassword(b.password), b.name, b.phone, b.transport, b.plate]))!)
    } catch (e) {
      throw unique(e)
    }
  })
  app.put("/desk/staff/:id", async (req) => {
    const me = await requireRole(req, "owner")
    const { id } = idParam.parse(req.params)
    const b = person.extend({ active: z.boolean(), password: password.optional() }).parse(req.body)
    const before = await one("SELECT * FROM staff WHERE id = $1", [id])
    if (!before) throw notFound()
    if (id === me.id && (!b.active || b.role !== "owner")) throw new AppError("cannot_disable_self")
    const changed = !b.active || b.role !== before.role || b.password !== undefined
    if ((!b.active || b.role !== before.role) && (await one("SELECT 1 FROM orders WHERE courier_id = $1 AND status = ANY($2)", [id, orders.ACTIVE]))) throw new AppError("has_active_order", 409)
    try {
      const row = await one(
        `UPDATE staff SET role=$2, login=$3, name=$4, phone=$5, transport=$6, plate=$7, active=$8, password_hash=coalesce($9, password_hash), online = online AND $8 WHERE id=$1 RETURNING *`,
        [id, b.role, b.login, b.name, b.phone, b.transport, b.plate, b.active, b.password ? await hashPassword(b.password) : null])
      if (changed && id !== me.id) await endStaffSessions(id)
      return staffView(row!)
    } catch (e) {
      throw unique(e)
    }
  })

  // ---------- Sozlamalar va hisobot ----------
  app.get("/desk/settings", async (req) => {
    await desk(req)
    return getSettings()
  })
  app.put("/desk/settings", async (req) => {
    await requireRole(req, "owner")
    return saveSettings(settingsSchema.parse(req.body))
  })
  app.put("/desk/paused", async (req) => {
    await desk(req)
    return saveSettings({ ...(await getSettings()), paused: z.object({ paused: z.boolean() }).parse(req.body).paused })
  })
  app.get("/desk/report", async (req) => {
    await requireRole(req, "owner")
    const q = z.object({ from: day, to: day }).parse(req.query)
    const range = "(o.created_at AT TIME ZONE 'Asia/Tashkent')::date BETWEEN $1::date AND $2::date"
    const p = [q.from, q.to]
    const [totals, days, items, couriers] = await Promise.all([
      one(`SELECT count(*) FILTER (WHERE status = 'completed')::int AS completed, coalesce(sum(items_total) FILTER (WHERE status = 'completed'), 0)::float8 AS revenue,
             coalesce(sum(delivery_fee) FILTER (WHERE status = 'completed'), 0)::float8 AS delivery_fees, coalesce(round(avg(items_total) FILTER (WHERE status = 'completed')), 0)::float8 AS average,
             count(*) FILTER (WHERE status = 'completed' AND type = 'pickup')::int AS pickups, count(*) FILTER (WHERE status IN ('rejected','cancelled'))::int AS cancelled,
             count(*) FILTER (WHERE status IN ('failed','no_show'))::int AS failed,
             (SELECT coalesce(sum(d.refund_amount), 0)::float8 FROM disputes d JOIN orders o ON o.id = d.order_id WHERE ${range}) AS refunds
           FROM orders o WHERE ${range}`, p),
      many(`SELECT to_char(o.created_at AT TIME ZONE 'Asia/Tashkent', 'YYYY-MM-DD') AS day, count(*)::int AS orders, sum(items_total)::float8 AS revenue FROM orders o WHERE ${range} AND status = 'completed' GROUP BY 1 ORDER BY 1`, p),
      many(`SELECT i.name, sum(i.qty)::int AS qty, sum(i.qty * i.unit_price)::float8 AS revenue FROM order_items i JOIN orders o ON o.id = i.order_id WHERE ${range} AND o.status = 'completed' GROUP BY i.item_id, i.name ORDER BY revenue DESC LIMIT 15`, p),
      many(`SELECT s.name, count(*)::int AS orders, sum(o.delivery_fee)::float8 AS fees, round(sum(t.distance_m)::numeric / 1000, 1)::float8 AS km
            FROM orders o JOIN staff s ON s.id = o.courier_id LEFT JOIN trips t ON t.order_id = o.id WHERE ${range} AND o.status = 'completed' GROUP BY s.id ORDER BY orders DESC`, p),
    ])
    return { totals, days, items, couriers }
  })
}
