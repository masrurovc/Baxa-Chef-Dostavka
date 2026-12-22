import { createHash, randomBytes, randomInt, timingSafeEqual } from "node:crypto"
import bcrypt from "bcryptjs"
import type { FastifyRequest } from "fastify"
import { config } from "./config.js"
import { many, one, pool, tx, type Db, type Row } from "./db.js"
import { AppError, forbidden } from "./errors.js"
import { kick } from "./hub.js"

export const hash = (v: string): string => createHash("sha256").update(v).digest("hex")
const newToken = (bytes = 32): string => randomBytes(bytes).toString("base64url")
const same = (a: string, b: string): boolean => a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b))

export type Role = "customer" | "owner" | "operator" | "cook" | "courier"
export interface Actor { role: Role; id: string; row: Row; tokenHash: string }

export async function actorByToken(token: string): Promise<Actor | null> {
  if (!token) return null
  const tokenHash = hash(token)
  const s = await one("SELECT * FROM sessions WHERE token_hash = $1", [tokenHash])
  if (!s) return null
  if (Date.now() - s.last_used_at.getTime() > 3_600_000) {
    void pool.query("UPDATE sessions SET last_used_at = now() WHERE token_hash = $1", [tokenHash]).catch(() => {})
  }
  if (s.user_id) {
    const row = await one("SELECT * FROM users WHERE id = $1", [s.user_id])
    return row && { role: "customer", id: row.id, row, tokenHash }
  }
  const row = await one("SELECT * FROM staff WHERE id = $1 AND active", [s.staff_id])
  return row && { role: row.role, id: row.id, row, tokenHash }
}

export async function requireRole(req: FastifyRequest, ...roles: Role[]): Promise<Actor> {
  const header = req.headers.authorization ?? ""
  const actor = await actorByToken(header.startsWith("Bearer ") ? header.slice(7) : "")
  if (!actor) throw new AppError("unauthorized", 401)
  if (!roles.includes(actor.role)) throw forbidden()
  return actor
}

async function createSession(owner: { user: string } | { staff: string }, db: Db = pool): Promise<{ token: string; tokenHash: string }> {
  const token = newToken()
  const tokenHash = hash(token)
  await db.query("INSERT INTO sessions (token_hash, user_id, staff_id) VALUES ($1, $2, $3)", [
    tokenHash, "user" in owner ? owner.user : null, "staff" in owner ? owner.staff : null,
  ])
  return { token, tokenHash }
}
export async function logout(actor: Actor): Promise<void> {
  await pool.query("DELETE FROM sessions WHERE token_hash = $1", [actor.tokenHash])
  await pool.query("DELETE FROM devices WHERE user_id = $1 OR staff_id = $1", [actor.id])
  if (actor.role === "courier") await pool.query("UPDATE staff SET online = false WHERE id = $1", [actor.id])
}

// ---------- Mijoz: Telegram orqali kirish ----------

export async function startTelegramLogin(lang: string) {
  const id = newToken(18)
  const secret = newToken()
  await pool.query(
    "INSERT INTO login_requests (id, secret_hash, lang, expires_at) VALUES ($1, $2, $3, now() + interval '10 minutes')",
    [id, hash(secret), lang],
  )
  return { id, secret }
}

/** Bot /start olganda chaqiriladi: Telegram profili shu kirish so'roviga biriktiriladi. */
export async function confirmTelegramLogin(
  id: string, from: { id: number; username?: string; first_name: string; last_name?: string },
): Promise<Row | null> {
  return tx(async (db) => {
    const request = await one(
      "SELECT * FROM login_requests WHERE id = $1 AND user_id IS NULL AND expires_at > now() FOR UPDATE", [id], db)
    if (!request) return null
    const name = [from.first_name, from.last_name].filter(Boolean).join(" ").slice(0, 100) || "Mijoz"
    const user = await one(
      `INSERT INTO users (telegram_id, telegram_username, name, lang) VALUES ($1, $2, $3, $4)
       ON CONFLICT (telegram_id) DO UPDATE SET telegram_username = EXCLUDED.telegram_username, lang = EXCLUDED.lang
       RETURNING *`, [from.id, from.username ?? null, name, request.lang], db)
    await db.query("UPDATE login_requests SET user_id = $1 WHERE id = $2", [user!.id, id])
    return user
  })
}

export async function pollTelegramLogin(id: string, secret: string) {
  return tx(async (db) => {
    const r = await one("SELECT * FROM login_requests WHERE id = $1 FOR UPDATE", [id], db)
    if (!r || !same(r.secret_hash, hash(secret))) throw new AppError("not_found", 404)
    if (r.revoked || r.session_hash) throw new AppError("login_expired", 410)
    if (!r.user_id) {
      if (r.expires_at < new Date()) throw new AppError("login_expired", 410)
      return { status: "pending" as const }
    }
    const { token, tokenHash } = await createSession({ user: r.user_id }, db)
    await db.query("UPDATE login_requests SET session_hash = $1 WHERE id = $2", [tokenHash, id])
    return { status: "ok" as const, token, user_id: r.user_id as string }
  })
}

/** Botdagi "Bu men emasman" tugmasi: shu so'rov orqali ochilgan sessiyani yopadi. */
export async function revokeTelegramLogin(id: string, telegramId: number): Promise<boolean> {
  const r = await one(
    `UPDATE login_requests l SET revoked = true FROM users u
     WHERE l.id = $1 AND u.id = l.user_id AND u.telegram_id = $2 RETURNING l.session_hash, l.user_id`, [id, telegramId])
  if (!r) return false
  if (r.session_hash) await pool.query("DELETE FROM sessions WHERE token_hash = $1", [r.session_hash])
  await pool.query("DELETE FROM devices WHERE user_id = $1", [r.user_id])
  kick(`user:${r.user_id}`)
  return true
}

// ---------- Mijoz: telefon raqami, kod Telegram "Verification Codes" chatiga boradi ----------

async function gateway(method: string, body: object): Promise<any> {
  const res = await fetch(`${config.gatewayApi}/${method}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${config.gatewayToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(10_000),
  })
  return res.json()
}

export async function sendPhoneCode(userId: string, phone: string): Promise<void> {
  if (!config.gatewayToken) throw new AppError("gateway_not_configured", 503)
  const recent = await one(
    `SELECT count(*) FILTER (WHERE created_at > now() - interval '1 minute')::int AS minute,
            count(*) FILTER (WHERE created_at > now() - interval '1 day')::int AS day
     FROM phone_codes WHERE user_id = $1 OR phone = $2`, [userId, phone])
  if (recent!.minute >= 1 || recent!.day >= 8) throw new AppError("too_many_codes", 429)
  const code = String(randomInt(100_000, 1_000_000))
  const row = await one(
    `INSERT INTO phone_codes (user_id, phone, code_hash, expires_at)
     VALUES ($1, $2, $3, now() + interval '5 minutes') RETURNING id`, [userId, phone, hash(`${userId}:${code}`)])
  let result: any
  try {
    result = await gateway("sendVerificationMessage", { phone_number: phone, code, ttl: 300 })
  } catch (e) {
    console.error("[gateway]", (e as Error).message)
    throw new AppError("code_not_sent", 502)
  }
  if (!result.ok) {
    console.error("[gateway]", result.error)
    // Bu raqam Telegramda yo'q yoki kod qabul qila olmaydi
    const invalid = /PHONE|NOT_FOUND|NOT_AVAILABLE/i.test(String(result.error))
    throw new AppError(invalid ? "phone_no_telegram" : "code_not_sent", invalid ? 400 : 502)
  }
  await pool.query("UPDATE phone_codes SET request_id = $1 WHERE id = $2", [result.result.request_id, row!.id])
}

export async function verifyPhoneCode(userId: string, code: string): Promise<Row> {
  // Urinishlar soni kod tekshirilishidan oldin oshiriladi: parallel so'rovlar bilan taxmin qilib bo'lmaydi
  const row = await one(
    `UPDATE phone_codes SET attempts = attempts + 1 WHERE id = (
       SELECT id FROM phone_codes WHERE user_id = $1 AND request_id IS NOT NULL ORDER BY created_at DESC LIMIT 1
     ) AND NOT used AND expires_at > now() AND attempts < 5 RETURNING *`, [userId])
  if (!row) throw new AppError("code_expired")
  if (!same(row.code_hash, hash(`${userId}:${code}`))) throw new AppError("code_wrong")
  await pool.query("UPDATE phone_codes SET used = true WHERE id = $1", [row.id])
  void gateway("checkVerificationStatus", { request_id: row.request_id, code }).catch(() => {})
  return (await one("UPDATE users SET phone = $1, phone_verified_at = now() WHERE id = $2 RETURNING *", [row.phone, userId]))!
}

// ---------- Xodimlar ----------

const DUMMY_HASH = bcrypt.hashSync("mavjud-emas", 10)

export async function staffLogin(login: string, password: string, app: "restaurant" | "courier") {
  const row = await one("SELECT * FROM staff WHERE login = $1 AND active", [login.trim().toLowerCase()])
  const ok = await bcrypt.compare(password, row?.password_hash ?? DUMMY_HASH)
  if (!row || !ok) throw new AppError("bad_credentials", 401)
  if ((row.role === "courier") !== (app === "courier")) throw new AppError("wrong_app", 403)
  return { token: (await createSession({ staff: row.id })).token, staff: row }
}
export const hashPassword = (p: string): Promise<string> => bcrypt.hash(p, 10)

export async function endStaffSessions(id: string): Promise<void> {
  await pool.query("DELETE FROM sessions WHERE staff_id = $1", [id])
  await pool.query("DELETE FROM devices WHERE staff_id = $1", [id])
  kick(`staff:${id}`)
}

/** Birinchi ishga tushishda egasi hisobini .env dagi login va parol bilan ochadi. */
export async function ensureOwner(): Promise<void> {
  if ((await many("SELECT 1 FROM staff WHERE role = 'owner' LIMIT 1")).length > 0) return
  if (config.ownerPassword.length < 8) {
    throw new Error("OWNER_PASSWORD kamida 8 belgi bo'lishi kerak (.env faylini to'ldiring)")
  }
  await pool.query("INSERT INTO staff (role, login, password_hash, name) VALUES ('owner', $1, $2, 'Egasi')", [
    config.ownerLogin.toLowerCase(), await hashPassword(config.ownerPassword),
  ])
}
