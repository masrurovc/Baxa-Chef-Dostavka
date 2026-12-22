import { createSign } from "node:crypto"
import { config, readJson } from "./config.js"
import { many, pool } from "./db.js"
import { text, type TextKey } from "./texts.js"

interface ServiceAccount { project_id: string; client_email: string; private_key: string }
const account = readJson<ServiceAccount>(config.firebaseAccountFile)
export const pushEnabled = account !== null

let access: { token: string; until: number } | null = null
async function accessToken(a: ServiceAccount): Promise<string> {
  if (access && access.until > Date.now()) return access.token
  const now = Math.floor(Date.now() / 1000)
  const enc = (v: object) => Buffer.from(JSON.stringify(v)).toString("base64url")
  const unsigned = `${enc({ alg: "RS256", typ: "JWT" })}.${enc({
    iss: a.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600,
  })}`
  const assertion = `${unsigned}.${createSign("RSA-SHA256").update(unsigned).sign(a.private_key, "base64url")}`
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
    signal: AbortSignal.timeout(10_000),
  })
  const body = (await res.json()) as { access_token?: string; expires_in?: number }
  if (!body.access_token) throw new Error(`google oauth ${res.status}`)
  access = { token: body.access_token, until: Date.now() + (body.expires_in! - 120) * 1000 }
  return access.token
}

export type Target = { user: string } | { staff: string } | { roles: string[] } | { freeCouriers: true }

/** Push yuborish asosiy ishni hech qachon to'xtatmaydi, xatolar faqat logga yoziladi. */
export function push(
  target: Target, key: TextKey, vars: Record<string, string | number>, data: Record<string, string>, urgent = false,
): void {
  if (!account) return
  void send(account, target, key, vars, data, urgent).catch((e) => console.error("[push]", e.message))
}

async function send(
  a: ServiceAccount, target: Target, key: TextKey, vars: Record<string, string | number>,
  data: Record<string, string>, urgent: boolean,
): Promise<void> {
  const base = "SELECT d.token, d.platform, coalesce(s.lang, u.lang) AS lang FROM devices d LEFT JOIN staff s ON s.id = d.staff_id LEFT JOIN users u ON u.id = d.user_id WHERE "
  const rows =
    "user" in target ? await many(`${base} d.user_id = $1`, [target.user])
    : "staff" in target ? await many(`${base} d.staff_id = $1 AND s.active`, [target.staff])
    : "roles" in target ? await many(`${base} s.role = ANY($1) AND s.active`, [target.roles])
    : await many(`${base} s.role = 'courier' AND s.active AND s.online AND NOT EXISTS (
        SELECT 1 FROM orders o WHERE o.courier_id = s.id AND o.status IN ('preparing','ready','on_way','arrived'))
        AND NOT EXISTS (SELECT 1 FROM offer_declines x WHERE x.courier_id = s.id AND x.order_id = $1)`, [data.order_id])
  if (rows.length === 0) return
  const token = await accessToken(a)
  await Promise.all(rows.map(async (row) => {
    const channel = urgent ? "urgent" : "updates"
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${a.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token: row.token,
          notification: { title: "Baxa Chef", body: text(key, row.lang, vars) },
          data,
          android: { priority: "high", notification: { channel_id: channel, tag: data.order_id ?? data.type } },
          apns: { headers: { "apns-priority": "10" }, payload: { aps: { sound: "default" } } },
        },
      }),
      signal: AbortSignal.timeout(10_000),
    })
    if (res.status === 404 || res.status === 410) await pool.query("DELETE FROM devices WHERE token = $1", [row.token])
    else if (!res.ok) console.error("[push]", res.status, (await res.text()).slice(0, 300))
  }))
}

/** google-services.json ichidan har bir ilova uchun ochiq Firebase sozlamalari. */
export function firebaseOptions(): Record<string, object> {
  const g = readJson<any>(config.googleServicesFile)
  if (!g) return {}
  const out: Record<string, object> = {}
  for (const c of g.client ?? []) {
    out[c.client_info.android_client_info.package_name] = {
      api_key: c.api_key?.[0]?.current_key,
      app_id: c.client_info.mobilesdk_app_id,
      sender_id: g.project_info.project_number,
      project_id: g.project_info.project_id,
    }
  }
  return out
}
