import { config } from "./config.js"
import { many, one, pool, tx, type Db, type Row } from "./db.js"
import { AppError } from "./errors.js"
import { sandbox } from "./pay-sandbox.js"

/**
 * Onlayn to'lov. Bank shu interfeysni bajaradigan bitta fayl bilan ulanadi (docs/TOLOV.md).
 * Asosiy qoida: "to'landi" degan xabarga ishonilmaydi. Server har doim bankning o'zidan so'rab, summani solishtiradi.
 */
export interface Provider {
  name: string
  /** `key` takrorlansa, bank yangi to'lov ochmasligi kerak. */
  create(p: { key: string; amount: number; order: number; return_url: string; callback_url: string }): Promise<{ external_id: string; url: string }>
  status(external_id: string): Promise<{ state: "created" | "paid" | "failed"; amount: number }>
  /** `key` takrorlansa, pul ikkinchi marta qaytmasligi shart. */
  refund(external_id: string, amount: number, key: string): Promise<void>
  /** Bank xabaridan to'lov raqamini ajratadi, boshqa hech narsasi ishlatilmaydi. */
  callback(body: unknown): string | null
}

const PROVIDERS: Record<string, Provider> = { sandbox }
const active = (): Provider | null => {
  if (config.paymentProvider === "sandbox" && !config.allowTestPayments) return null
  return PROVIDERS[config.paymentProvider] ?? null
}
export const cardEnabled = (): boolean => active() !== null
export const testPayments = (): boolean => active()?.name === "sandbox"
const providerOf = (name: string): Provider => {
  const p = PROVIDERS[name]
  if (!p) throw new AppError("payment_unavailable", 503)
  return p
}

/** Buyurtma uchun to'lov havolasi. Qayta chaqirilsa, o'sha havola qaytadi. */
export async function openPayment(orderId: string, base: string): Promise<string> {
  const provider = active()
  if (!provider) throw new AppError("payment_unavailable", 503)
  const o = await one("SELECT *, items_total - discount - bonus_used + customer_fee AS total FROM orders WHERE id = $1", [orderId])
  if (o?.status !== "awaiting_payment") throw new AppError("bad_state", 409)
  await pool.query("INSERT INTO payments (order_id, provider, amount) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING", [orderId, provider.name, o.total])
  const p = (await one("SELECT * FROM payments WHERE order_id = $1 AND status IN ('created','paid')", [orderId]))!
  if (p.url) return p.url
  try {
    const r = await providerOf(p.provider).create({ key: p.id, amount: p.amount, order: Number(o.number), return_url: `${base}/pay/done`, callback_url: `${base}/pay/callback/${p.provider}` })
    await pool.query("UPDATE payments SET external_id = $2, url = $3, error = '' WHERE id = $1", [p.id, r.external_id, r.url])
    return r.url
  } catch (e) {
    console.error("[to'lov] ochilmadi:", (e as Error).message)
    await pool.query("UPDATE payments SET error = $2 WHERE id = $1", [p.id, (e as Error).message.slice(0, 300)])
    throw new AppError("payment_unavailable", 503)
  }
}

/** Bankdan holatni so'raydi. `onPaid` pul haqiqatan tushganda, faqat bir marta va shu tranzaksiya ichida chaqiriladi. */
export async function checkPayment(id: string, onPaid: (order: Row, db: Db) => Promise<void>): Promise<string> {
  const p = await one("SELECT * FROM payments WHERE id = $1", [id])
  if (!p || p.status !== "created" || !p.external_id) return p?.status ?? "failed"
  const r = await providerOf(p.provider).status(p.external_id)
  if (r.state === "created") return "created"
  return tx(async (db) => {
    // Avval buyurtma qulflanadi: bekor qilish va to'lov bir vaqtda kelsa, navbat bilan bajariladi
    const o = (await one("SELECT * FROM orders WHERE id = $1 FOR UPDATE", [p.order_id], db))!
    const now = (await one("SELECT status FROM payments WHERE id = $1 FOR UPDATE", [id], db))!
    if (now.status !== "created") return now.status as string
    const status = r.state === "failed" ? "failed" : r.amount === p.amount ? "paid" : "mismatch"
    await db.query("UPDATE payments SET status = $2, paid_at = CASE WHEN $2 IN ('paid','mismatch') THEN now() END, error = $3 WHERE id = $1",
      [id, status, status === "mismatch" ? `Bankda ${r.amount}, kutilgan ${p.amount}` : ""])
    if (status === "mismatch") console.error(`[to'lov] summa mos emas: ${id}`)
    if (status === "paid") await onPaid(o, db)
    return status
  })
}

/** Qaytarishga yoziladi, pul keyin `runRefunds` bilan yuboriladi. `amount` berilmasa, qolganining hammasi. */
export async function requestRefund(db: Db, orderId: string, reason: string, amount?: number, actor?: string, key?: string): Promise<number> {
  const p = await one("SELECT * FROM payments WHERE order_id = $1 AND status = 'paid' FOR UPDATE", [orderId], db)
  if (key && (await one("SELECT 1 FROM refunds WHERE client_key = $1", [key], db))) return 0
  if (!p) {
    if (amount) throw new AppError("refund_too_big")
    return 0
  }
  const left = p.amount - (await one("SELECT coalesce(sum(amount), 0)::int AS n FROM refunds WHERE payment_id = $1", [p.id], db))!.n
  const value = amount ?? left
  if (value > left) throw new AppError("refund_too_big")
  if (value > 0) await db.query("INSERT INTO refunds (payment_id, amount, reason, actor_id, client_key) VALUES ($1,$2,$3,$4,$5)", [p.id, value, reason, actor ?? null, key ?? null])
  return value
}

const MAX_ATTEMPTS = 10
export async function runRefunds(): Promise<void> {
  // Olingan qator 2 daqiqa band turadi: ikki jarayon bitta qaytarishni birga yubormaydi
  const list = await many(
    `UPDATE refunds r SET claimed_at = now(), attempts = attempts + 1 FROM payments p WHERE p.id = r.payment_id AND r.id IN (
       SELECT id FROM refunds WHERE status = 'pending' AND attempts < $1 AND (claimed_at IS NULL OR claimed_at < now() - interval '2 minutes') ORDER BY created_at LIMIT 10 FOR UPDATE SKIP LOCKED)
     RETURNING r.id, r.amount, p.provider, p.external_id`, [MAX_ATTEMPTS])
  for (const r of list) {
    try {
      await providerOf(r.provider).refund(r.external_id, r.amount, r.id)
      await pool.query("UPDATE refunds SET status = 'done', done_at = now(), error = '' WHERE id = $1", [r.id])
    } catch (e) {
      console.error("[qaytarish]", r.id, (e as Error).message)
      await pool.query("UPDATE refunds SET error = $2 WHERE id = $1", [r.id, (e as Error).message.slice(0, 300)])
    }
  }
}
/** Bank avtomatik qaytarmasa, egasi pulni o'zi qaytarib, shu yerda belgilaydi. */
export async function markRefunded(id: string, actor: string): Promise<void> {
  const r = await one("UPDATE refunds SET status = 'done', manual = true, done_at = now(), actor_id = $2 WHERE id = $1 AND status = 'pending' AND (attempts = 0 OR error <> '') RETURNING id", [id, actor])
  if (!r) throw new AppError("bad_state", 409)
}
export const openPayments = () => many("SELECT id FROM payments WHERE status = 'created' AND external_id IS NOT NULL ORDER BY created_at LIMIT 50")
export async function paymentByCallback(provider: string, body: unknown): Promise<string | null> {
  if (active()?.name !== provider) return null
  const external = providerOf(provider).callback(body)
  if (!external) return null
  return (await one("SELECT id FROM payments WHERE provider = $1 AND external_id = $2", [provider, external]))?.id ?? null
}
