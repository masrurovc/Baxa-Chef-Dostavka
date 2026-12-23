import { randomUUID } from "node:crypto"
import { mkdtempSync } from "node:fs"
import { createServer, type Server } from "node:http"
import type { AddressInfo } from "node:net"
import { tmpdir } from "node:os"
import { join } from "node:path"
import pg from "pg"
import { WebSocket } from "ws"

const ADMIN = process.env.TEST_DATABASE_URL ?? "postgres://baxa@127.0.0.1:5544/postgres"

/** Soxta Telegram: bot xabarlarini va Gateway kodlarini yig'ib boradi. */
export class FakeTelegram {
  sent: { chat_id: number; text: string; reply_markup?: any }[] = []
  codes: { phone_number: string; code: string }[] = []
  failNext = ""
  server: Server = createServer((req, res) => {
    let raw = ""
    req.on("data", (c) => (raw += c))
    req.on("end", () => {
      const body = raw ? JSON.parse(raw) : {}
      const method = req.url!.split("/").pop()
      const ok = (result: unknown) => res.setHeader("content-type", "application/json").end(JSON.stringify({ ok: true, result }))
      if (method === "getMe") return ok({ username: "BaxaTestBot" })
      if (method === "getUpdates") return void setTimeout(() => ok([]), 200)
      if (method === "sendMessage") this.sent.push(body)
      if (method === "sendVerificationMessage") {
        if (this.failNext) {
          const error = this.failNext
          this.failNext = ""
          return res.end(JSON.stringify({ ok: false, error }))
        }
        this.codes.push(body)
        return ok({ request_id: randomUUID() })
      }
      return ok(true)
    })
  })
}

export async function boot() {
  const name = `baxa_test_${randomUUID().slice(0, 8)}`
  const admin = new pg.Client(ADMIN)
  await admin.connect()
  await admin.query(`CREATE DATABASE ${name}`)
  const tg = new FakeTelegram()
  await new Promise<void>((r) => tg.server.listen(0, "127.0.0.1", r))
  const fake = `http://127.0.0.1:${(tg.server.address() as AddressInfo).port}`
  const url = new URL(ADMIN)
  url.pathname = `/${name}`
  Object.assign(process.env, {
    DATABASE_URL: url.toString(), DATA_DIR: mkdtempSync(join(tmpdir(), "baxa-")), OWNER_LOGIN: "egasi", OWNER_PASSWORD: "parol12345",
    TELEGRAM_BOT_TOKEN: "test", TELEGRAM_API_BASE: fake, TELEGRAM_GATEWAY_TOKEN: "test", TELEGRAM_GATEWAY_BASE: fake, PAYMENT_PROVIDER: "sandbox", ALLOW_TEST_PAYMENTS: "yes",
  })
  const db = await import("../src/db.js")
  const { buildApp } = await import("../src/app.js")
  const { ensureOwner } = await import("../src/auth.js")
  const { seedMenu } = await import("../src/menu.js")
  const telegram = await import("../src/telegram.js")
  const settings = await import("../src/settings.js")
  const orders = await import("../src/orders.js")
  await db.migrate()
  await ensureOwner()
  await seedMenu()
  await settings.saveSettings({ ...settings.defaultSettings, hours: Array.from({ length: 7 }, () => ({ closed: false, open: "00:00", close: "00:00" })) })
  const app = await buildApp()
  await app.listen({ port: 0, host: "127.0.0.1" })
  await telegram.startBot()
  while (!telegram.botUsername()) await new Promise((r) => setTimeout(r, 10))
  const port = (app.server.address() as AddressInfo).port

  const api = async (method: string, path: string, token = "", body?: unknown) => {
    const res = await fetch(`http://127.0.0.1:${port}${path}`, {
      method, headers: { ...(token && { authorization: `Bearer ${token}` }), ...(body !== undefined && { "content-type": "application/json" }) },
      body: body === undefined ? undefined : JSON.stringify(body),
    })
    return { status: res.status, body: (await res.json()) as any }
  }
  const must = async (method: string, path: string, token = "", body?: unknown) => {
    const r = await api(method, path, token, body)
    if (r.status !== 200) throw new Error(`${method} ${path}: ${r.status} ${JSON.stringify(r.body)}`)
    return r.body
  }
  let tgId = 1000
  const customer = async (phone: string | null = "+998901234567") => {
    const id = ++tgId
    const start = await must("POST", "/auth/telegram/start", "", { lang: "uz" })
    await telegram.handleUpdate({ message: { chat: { type: "private", id }, from: { id, first_name: `Mijoz${id}`, username: `user${id}` }, text: `/start ${start.id}` } })
    const { token, user } = await must("POST", "/auth/telegram/poll", "", { id: start.id, secret: start.secret })
    if (phone) {
      // Telefon tekshiruvi alohida sinaladi, bu yerda tezlik uchun to'g'ridan-to'g'ri belgilanadi
      await db.pool.query("UPDATE users SET phone = $1, phone_verified_at = now() WHERE id = $2", [phone, user.id])
    }
    return { token, id: user.id as string, tgId: id, loginId: start.id as string }
  }
  const owner = (await must("POST", "/auth/staff", "", { login: "egasi", password: "parol12345", app: "restaurant" })).token as string
  const staff = async (role: string, login: string) => {
    const s = await must("POST", "/desk/staff", owner, { role, login, name: login, password: "parol12345", phone: "+998900000000" })
    // Sessiya limiti testga xalaqit bermasligi uchun bazaga to'g'ridan-to'g'ri yoziladi
    const { hash } = await import("../src/auth.js")
    const token = randomUUID()
    await db.pool.query("INSERT INTO sessions (token_hash, staff_id) VALUES ($1, $2)", [hash(token), s.id])
    if (role === "courier") await must("PUT", "/courier/online", token, { online: true })
    return { token, id: s.id as string }
  }
  const listen = async (token: string) => {
    const events: { type: string; data: any }[] = []
    const ws = new WebSocket(`ws://127.0.0.1:${port}/ws`)
    await new Promise((r) => ws.once("open", r))
    ws.on("message", (m) => events.push(JSON.parse(String(m))))
    ws.send(JSON.stringify({ token }))
    const wait = async (type: string, check: (d: any) => boolean = () => true) => {
      for (let i = 0; i < 200; i++) {
        const e = events.find((x) => x.type === type && check(x.data))
        if (e) return e.data
        await new Promise((r) => setTimeout(r, 10))
      }
      throw new Error(`hodisa kelmadi: ${type}`)
    }
    await wait("ready")
    return { ws, events, wait }
  }
  const menu = await must("GET", "/menu")
  const plov = menu.items.find((i: any) => i.name.en === "Wedding plov")
  const orderBody = (over: object = {}) => ({
    client_key: randomUUID(), type: "delivery", items: [{ variant_id: plov.variants[1].id, addon_ids: [plov.addons[0].id], qty: 2 }],
    address: "Amir Temur 1", lat: 41.335, lng: 69.285, ...over,
  })
  const stop = async () => {
    telegram.stopBot()
    await app.close()
    await db.pool.end()
    tg.server.closeAllConnections()
    tg.server.close()
    await admin.query(`DROP DATABASE ${name} WITH (FORCE)`)
    await admin.end()
  }
  return { api, must, customer, owner, staff, listen, menu, plov, orderBody, tg, telegram, db: db.pool, settings, orders, stop }
}
