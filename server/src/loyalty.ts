import { many, one, type Db, type Row } from "./db.js"
import { getSettings } from "./settings.js"

/** Promokod va bonus. Chegirmani restoran o'z hisobidan beradi: naqd buyurtmada kuryer restoranga chegirmadan keyingi summani to'laydi. */

export interface PromoResult { promo: Row | null; discount: number; error: string | null }

export async function checkPromo(code: string, userId: string, itemsTotal: number, db?: Db): Promise<PromoResult> {
  const fail = (error: string): PromoResult => ({ promo: null, discount: 0, error })
  const p = await one(`SELECT * FROM promos WHERE code = $1 AND active${db ? " FOR UPDATE" : ""}`, [code.trim().toUpperCase()], db)
  if (!p) return fail("promo_not_found")
  if (p.ends_at && p.ends_at < new Date()) return fail("promo_expired")
  if (itemsTotal < p.min_order) return fail("promo_min_order")
  // Bekor bo'lgan buyurtmalar hisobga olinmaydi, promokod qaytib ishlaydi
  const used = await one(
    `SELECT count(*) FILTER (WHERE promo_id = $1)::int AS total, count(*) FILTER (WHERE promo_id = $1 AND user_id = $2)::int AS mine,
       count(*) FILTER (WHERE user_id = $2)::int AS orders
     FROM orders WHERE status NOT IN ('rejected','cancelled','expired') AND (promo_id = $1 OR user_id = $2)`, [p.id, userId], db)
  if (p.usage_limit !== null && used!.total >= p.usage_limit) return fail("promo_used_up")
  if (used!.mine >= p.per_user_limit) return fail("promo_already_used")
  if (p.first_order && used!.orders > 0) return fail("promo_first_only")
  const raw = p.kind === "percent" ? Math.floor((itemsTotal * p.value) / 100) : p.value
  return { promo: p, discount: Math.min(raw, p.max_discount ?? raw, itemsTotal), error: null }
}

/** Shu buyurtmada ko'pi bilan qancha bonus ishlatsa bo'ladi. */
export async function bonusFor(balance: number, afterDiscount: number): Promise<number> {
  const s = await getSettings()
  return Math.max(0, Math.min(balance, Math.floor((afterDiscount * s.bonus_max_percent) / 100)))
}

async function record(db: Db, o: Row, reason: string, amount: number): Promise<void> {
  if (amount <= 0) return
  const row = await one("INSERT INTO bonus_log (user_id, order_id, reason, amount) VALUES ($1,$2,$3,$4) ON CONFLICT (order_id, reason) DO NOTHING RETURNING id",
    [o.user_id, o.id, reason, reason === "spent" ? -amount : amount], db)
  if (row) await db.query("UPDATE users SET bonus_balance = bonus_balance + $2 WHERE id = $1", [o.user_id, reason === "spent" ? -amount : amount])
}
export const spendBonus = (db: Db, o: Row, amount: number) => record(db, o, "spent", amount)

/** Buyurtma tugaganda: topshirilgan bo'lsa bonus beriladi, bo'lmasa ishlatilgan bonus qaytariladi. */
export async function settleBonus(db: Db, orderId: string): Promise<void> {
  const o = (await one("SELECT * FROM orders WHERE id = $1", [orderId], db))!
  if (o.status === "completed") {
    const s = await getSettings()
    const earned = Math.floor(((o.items_total - o.discount - o.bonus_used) * s.bonus_percent) / 100)
    await record(db, o, "earned", earned)
    await db.query("UPDATE orders SET bonus_earned = $2 WHERE id = $1", [orderId, earned])
  } else if (["rejected", "cancelled", "expired", "failed", "no_show"].includes(o.status)) await record(db, o, "returned", o.bonus_used)
}

export const bonusHistory = (userId: string) =>
  many(`SELECT b.id::int, b.reason, b.amount, b.created_at, o.number::int AS order_number FROM bonus_log b LEFT JOIN orders o ON o.id = b.order_id
    WHERE b.user_id = $1 ORDER BY b.id DESC LIMIT 60`, [userId])
