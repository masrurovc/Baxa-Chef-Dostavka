import { randomUUID } from "node:crypto"
import { mkdirSync } from "node:fs"
import { join as joinPath, resolve } from "node:path"
import cors from "@fastify/cors"
import multipart from "@fastify/multipart"
import rateLimit from "@fastify/rate-limit"
import fastifyStatic from "@fastify/static"
import Fastify, { type FastifyInstance } from "fastify"
import sharp from "sharp"
import { WebSocketServer } from "ws"
import { z, ZodError } from "zod"
import { actorByToken, hash, logout, requireRole } from "./auth.js"
import { config } from "./config.js"
import { one, pool } from "./db.js"
import { AppError } from "./errors.js"
import { osrmAlive, reverseGeocode, searchAddress, tile } from "./geo.js"
import { join } from "./hub.js"
import { getMenu } from "./menu.js"
import { cardEnabled, testPayments } from "./payments.js"
import { paymentRoutes } from "./routes-pay.js"
import { firebaseOptions, pushEnabled } from "./push.js"
import { courierRoutes } from "./routes-courier.js"
import { customerRoutes } from "./routes-customer.js"
import { restaurantRoutes } from "./routes-restaurant.js"
import { getSettings, isOpen } from "./settings.js"
import { botUsername } from "./telegram.js"

/** Tarqatilayotgan APK versiyasi: eski ilovalar yangilanish borligini shundan biladi. */
const APP_VERSION = "1.1.0"
const rating = async () => {
  const r = await one("SELECT round(avg(rating), 1)::float8 AS value, count(*)::int AS count FROM reviews")
  return r!.count > 0 ? r : null
}

export async function buildApp(): Promise<FastifyInstance> {
  const uploads = resolve(config.dataDir, "uploads")
  mkdirSync(uploads, { recursive: true })
  const app = Fastify({ trustProxy: true, bodyLimit: 1_000_000, forceCloseConnections: true })

  await app.register(cors, { origin: true, methods: ["GET", "POST", "PUT", "DELETE"] })
  // Mobil operatorlar ko'p abonentni bitta IP orqali chiqaradi, shuning uchun cheklov avvalo hisob (token) bo'yicha
  await app.register(rateLimit, {
    max: 600, timeWindow: "1 minute",
    keyGenerator: (req) => (req.headers.authorization ? hash(req.headers.authorization) : req.ip),
  })
  await app.register(multipart, { limits: { fileSize: 12_000_000, files: 1 } })
  await app.register(fastifyStatic, { root: uploads, prefix: "/uploads/", maxAge: "30d", immutable: true, index: false })

  app.setErrorHandler((e: Error & { statusCode?: number }, _req, reply) => {
    if (e instanceof AppError) return reply.status(e.status).send({ error: e.code, ...e.details })
    if (e instanceof ZodError) return reply.status(400).send({ error: "invalid", fields: e.issues.map((i) => i.path.join(".")) })
    if (e.statusCode === 429) return reply.status(429).send({ error: "too_many_requests" })
    if (e.statusCode && e.statusCode < 500) return reply.status(e.statusCode).send({ error: "invalid" })
    console.error("[api]", e)
    return reply.status(500).send({ error: "server" })
  })
  app.setNotFoundHandler((_req, reply) => reply.status(404).send({ error: "not_found" }))

  app.get("/health", async () => {
    await pool.query("SELECT 1")
    return { ok: true, bot: botUsername() !== "", gateway: config.gatewayToken !== "", push: pushEnabled, map: await osrmAlive(), card: cardEnabled() ? (testPayments() ? "sinov" : true) : false }
  })

  const firebase = firebaseOptions()
  app.get("/config", async () => {
    const s = await getSettings()
    return {
      name: s.name, phone: s.phone, address: s.address, lat: s.lat, lng: s.lng, hours: s.hours, paused: s.paused, open: isOpen(s),
      min_order: s.min_order, zone_km: s.zone_km, card: cardEnabled(), card_test: testPayments(),
      tariff: { ...s.delivery_tariff, cap_percent: 0, wait_free_min: 0, wait_per_min: 0, wait_max_min: 0 }, booking_hours: s.booking_hours, bot: botUsername(), firebase,
      bonus_percent: s.bonus_percent, bonus_max_percent: s.bonus_max_percent, speed_limit: s.speed_limit, version: APP_VERSION, rating: await rating(),
    }
  })
  app.get("/menu", () => getMenu(false))

  app.get("/tiles/:z/:x/:y", { config: { rateLimit: { max: 3000, timeWindow: "1 minute" } } }, async (req, reply) => {
    const p = z.object({ z: z.coerce.number(), x: z.coerce.number(), y: z.string().regex(/^\d+(\.png)?$/) }).parse(req.params)
    const body = await tile(p.z, p.x, Number.parseInt(p.y, 10))
    return reply.header("Cache-Control", "public, max-age=604800").type("image/png").send(body)
  })
  const lang = z.enum(["uz", "ru", "en"]).default("uz")
  app.get("/geo/reverse", async (req) => {
    await requireRole(req, "customer", "owner")
    const q = z.object({ lat: z.coerce.number().min(-90).max(90), lng: z.coerce.number().min(-180).max(180), lang }).parse(req.query)
    return { address: await reverseGeocode(q.lat, q.lng, q.lang) }
  })
  app.get("/geo/search", async (req) => {
    await requireRole(req, "customer", "owner")
    const q = z.object({ q: z.string().trim().min(3).max(100), lang }).parse(req.query)
    return searchAddress(q.q, q.lang)
  })

  app.post("/devices", async (req) => {
    const a = await requireRole(req, "customer", "owner", "operator", "cook", "courier")
    const b = z.object({ token: z.string().min(10).max(500), platform: z.enum(["android", "ios"]) }).parse(req.body)
    const customer = a.role === "customer"
    await pool.query(
      `INSERT INTO devices (token, user_id, staff_id, platform) VALUES ($1,$2,$3,$4)
       ON CONFLICT (token) DO UPDATE SET user_id = EXCLUDED.user_id, staff_id = EXCLUDED.staff_id, updated_at = now()`,
      [b.token, customer ? a.id : null, customer ? null : a.id, b.platform])
    return { ok: true }
  })
  app.post("/logout", async (req) => {
    await logout(await requireRole(req, "customer", "owner", "operator", "cook", "courier"))
    return { ok: true }
  })
  app.put("/lang", async (req) => {
    const a = await requireRole(req, "customer", "owner", "operator", "cook", "courier")
    const b = z.object({ lang: z.enum(["uz", "ru", "en"]) }).parse(req.body)
    await pool.query(`UPDATE ${a.role === "customer" ? "users" : "staff"} SET lang = $1 WHERE id = $2`, [b.lang, a.id])
    return { ok: true }
  })
  app.post("/upload", async (req) => {
    await requireRole(req, "owner")
    const file = await req.file()
    if (!file) throw new AppError("invalid")
    const name = `${randomUUID()}.webp`
    try {
      await sharp(await file.toBuffer()).rotate().resize(1200, 1200, { fit: "inside", withoutEnlargement: true }).webp({ quality: 82 }).toFile(joinPath(uploads, name))
    } catch {
      throw new AppError("bad_image")
    }
    return { image: `/uploads/${name}` }
  })

  customerRoutes(app)
  courierRoutes(app)
  restaurantRoutes(app)
  await app.register(paymentRoutes)
  attachSockets(app)
  return app
}

/** Jonli ulanish: birinchi xabarda token yuboriladi, u URL va loglarga tushmaydi. */
function attachSockets(app: FastifyInstance): void {
  const wss = new WebSocketServer({ noServer: true, maxPayload: 4096 })
  app.server.on("upgrade", (req, socket, head) => {
    if (req.url?.split("?")[0] !== "/ws") return socket.destroy()
    wss.handleUpgrade(req, socket, head, (ws) => {
      let alive = true
      const timer = setTimeout(() => ws.close(4000, "auth_timeout"), 10_000)
      const beat = setInterval(() => {
        if (!alive) return ws.terminate()
        alive = false
        ws.ping()
      }, 25_000)
      ws.on("pong", () => { alive = true })
      ws.on("error", () => ws.terminate())
      ws.on("close", () => { clearTimeout(timer); clearInterval(beat) })
      ws.once("message", async (raw) => {
        try {
          const actor = await actorByToken(String(JSON.parse(String(raw)).token ?? ""))
          if (!actor) return ws.close(4001, "session_ended")
          clearTimeout(timer)
          join(ws, actor.role === "customer" ? [`user:${actor.id}`] : [`staff:${actor.id}`, `role:${actor.role}`])
          if (actor.role === "courier") await one("UPDATE staff SET last_seen_at = now() WHERE id = $1", [actor.id])
          ws.send(JSON.stringify({ type: "ready", data: {} }))
        } catch {
          ws.close(4000, "bad_auth")
        }
      })
    })
  })
  app.addHook("onClose", async () => {
    for (const ws of wss.clients) ws.terminate()
    wss.close()
  })
}
