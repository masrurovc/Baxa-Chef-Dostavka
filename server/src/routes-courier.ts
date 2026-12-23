import type { FastifyInstance, FastifyRequest } from "fastify"
import { z } from "zod"
import { requireRole, staffLogin } from "./auth.js"
import { one, pool, type Row } from "./db.js"
import { AppError, notFound } from "./errors.js"
import { emit } from "./hub.js"
import { balanceOf, ledgerOf } from "./ledger.js"
import { findRoute } from "./navigation.js"
import * as orders from "./orders.js"
import { courierStats } from "./report.js"
import { getSettings } from "./settings.js"
import { idParam } from "./routes-customer.js"

export const staffView = (s: Row) => ({
  id: s.id, role: s.role, login: s.login, name: s.name, phone: s.phone, active: s.active, lang: s.lang, transport: s.transport, plate: s.plate,
  online: s.online, last_lat: s.last_lat, last_lng: s.last_lng, last_seen_at: s.last_seen_at, last_speed_kmh: s.last_speed_kmh,
})
const DESK = ["role:operator", "role:owner"]

export function courierRoutes(app: FastifyInstance): void {
  app.post("/auth/staff", { config: { rateLimit: { max: 10, timeWindow: "1 minute", keyGenerator: (req: FastifyRequest) => req.ip } } }, async (req) => {
    const b = z.object({ login: z.string().min(1).max(50), password: z.string().min(1).max(200), app: z.enum(["restaurant", "courier"]) }).parse(req.body)
    const r = await staffLogin(b.login, b.password, b.app)
    return { token: r.token, staff: staffView(r.staff) }
  })
  app.get("/staff/me", async (req) => staffView((await requireRole(req, "owner", "operator", "cook", "courier")).row))

  app.put("/courier/online", async (req) => {
    const a = await requireRole(req, "courier")
    const { online } = z.object({ online: z.boolean() }).parse(req.body)
    if (!online && (await one("SELECT 1 FROM orders WHERE courier_id = $1 AND status = ANY($2)", [a.id, orders.ACTIVE]))) throw new AppError("has_active_order", 409)
    const row = await one("UPDATE staff SET online = $2, last_seen_at = now() WHERE id = $1 RETURNING *", [a.id, online])
    emit(DESK, "courier_online", { id: a.id, online })
    return staffView(row!)
  })
  app.post("/courier/location", async (req) => {
    const a = await requireRole(req, "courier")
    const b = z.object({ lat: z.number().min(-90).max(90), lng: z.number().min(-180).max(180), speed: z.number().nullable().default(null) }).parse(req.body)
    await pool.query("UPDATE staff SET last_lat = $2, last_lng = $3, last_seen_at = now(), last_speed_kmh = $4 WHERE id = $1", [a.id, b.lat, b.lng, Math.min(150, Math.max(0, Math.round((b.speed ?? 0) * 3.6)))])
    emit(DESK, "courier_location", { id: a.id, ...b })
    return { ok: true }
  })

  app.get("/courier/state", async (req) => {
    const a = await requireRole(req, "courier")
    const [active] = await orders.queryOrders("o.courier_id = $1 AND o.status = ANY($2)", [a.id, orders.ACTIVE])
    return { me: staffView(a.row), tariff: (await getSettings()).tariff, balance: await balanceOf(a.id), active: active ? orders.courierView(active) : null, offers: active ? [] : await orders.listOffers(a) }
  })
  app.get("/courier/history", async (req) => {
    const a = await requireRole(req, "courier")
    const list = await orders.queryOrders("o.courier_id = $1 AND o.status IN ('completed','failed','disputed')", [a.id], "ORDER BY o.finished_at DESC LIMIT 100")
    const sums = await one(`
      SELECT coalesce(sum(delivery_fee) FILTER (WHERE d >= date_trunc('day', n)), 0)::int AS today, count(*) FILTER (WHERE d >= date_trunc('day', n))::int AS today_count,
        coalesce(sum(delivery_fee) FILTER (WHERE d >= date_trunc('week', n)), 0)::int AS week, count(*) FILTER (WHERE d >= date_trunc('week', n))::int AS week_count,
        coalesce(sum(delivery_fee) FILTER (WHERE d >= date_trunc('month', n)), 0)::int AS month, count(*) FILTER (WHERE d >= date_trunc('month', n))::int AS month_count
      FROM (SELECT delivery_fee, finished_at AT TIME ZONE 'Asia/Tashkent' AS d, now() AT TIME ZONE 'Asia/Tashkent' AS n FROM orders WHERE courier_id = $1 AND status = 'completed') x`, [a.id])
    return { sums, balance: await balanceOf(a.id), ledger: await ledgerOf(a.id, 60), ...(await courierStats(a.id)), orders: list.map(orders.courierView) }
  })
  app.get("/courier/orders/:id", async (req) => {
    const a = await requireRole(req, "courier")
    const o = await orders.loadOrder(idParam.parse(req.params).id)
    if (o.courier_id !== a.id) throw notFound()
    return orders.courierView(o)
  })

  /** Ilova ichidagi navigator: kuryer turgan joydan restorangacha yoki mijozgacha. */
  app.get("/courier/orders/:id/route", async (req) => {
    const a = await requireRole(req, "courier")
    const q = z.object({ lat: z.coerce.number().min(-90).max(90), lng: z.coerce.number().min(-180).max(180) }).parse(req.query)
    const o = await orders.loadOrder(idParam.parse(req.params).id)
    if (o.courier_id !== a.id) throw notFound()
    const s = await getSettings()
    const toCustomer = o.courier_state === "paid"
    return findRoute(q.lat, q.lng, toCustomer ? o.lat : s.lat, toCustomer ? o.lng : s.lng)
  })
  app.post("/courier/offers/:id/take", async (req) => orders.takeOffer(await requireRole(req, "courier"), idParam.parse(req.params).id))
  app.post("/courier/offers/:id/decline", async (req) => {
    await orders.declineOffer(await requireRole(req, "courier"), idParam.parse(req.params).id)
    return { ok: true }
  })
  app.post("/courier/orders/:id/release", async (req) => {
    const b = z.object({ reason: z.string().trim().min(1).max(300) }).parse(req.body)
    await orders.release(await requireRole(req, "courier"), idParam.parse(req.params).id, b.reason)
    return { ok: true }
  })
  app.post("/courier/orders/:id/at-restaurant", async (req) => orders.atRestaurant(await requireRole(req, "courier"), idParam.parse(req.params).id))
  app.post("/courier/orders/:id/start", async (req) => orders.startTrip(await requireRole(req, "courier"), idParam.parse(req.params).id))
  app.post("/courier/orders/:id/arrive", async (req) => orders.arrive(await requireRole(req, "courier"), idParam.parse(req.params).id))
  app.post("/courier/orders/:id/complete", async (req) => orders.complete(await requireRole(req, "courier"), idParam.parse(req.params).id))
  app.post("/courier/orders/:id/track", async (req) => {
    const b = z.object({
      points: z.array(z.object({
        lat: z.number().min(-90).max(90), lng: z.number().min(-180).max(180), accuracy: z.number().min(0), mocked: z.boolean(), speed: z.number().nullable().default(null), age_ms: z.number().min(0).max(6 * 3600_000),
      })).min(1).max(1000),
    }).parse(req.body)
    return orders.track(await requireRole(req, "courier"), idParam.parse(req.params).id, b.points)
  })
  app.post("/courier/orders/:id/dispute", async (req) => {
    const b = z.object({ reason: z.enum(["refused", "no_answer", "wrong_address", "other"]), note: z.string().trim().max(500).default("") }).parse(req.body)
    return orders.openDispute(await requireRole(req, "courier"), idParam.parse(req.params).id, b.reason, b.note)
  })
}
