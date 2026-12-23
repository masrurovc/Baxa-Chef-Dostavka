import { many, one, tx, type Db, type Row } from "./db.js"
import { AppError, notFound } from "./errors.js"

/** Kuryer hisob daftari. Qoldiq hech qayerda alohida saqlanmaydi: u doim yozuvlar yig'indisi. */
export type Entry = "earning" | "cash_fee" | "dispute"

async function add(db: Db, o: Row, kind: Entry, amount: number): Promise<void> {
  // (order_id, kind) noyob: bitta buyurtma uchun pul ikki marta yozilmaydi
  if (amount !== 0) await db.query("INSERT INTO courier_ledger (courier_id, order_id, kind, amount) VALUES ($1,$2,$3,$4) ON CONFLICT (order_id, kind) DO NOTHING", [o.courier_id, o.id, kind, amount])
}

/** Buyurtma topshirilganda: kuryer haqi yoziladi, naqd bo'lsa mijozdan olgan yetkazish puli ayiriladi. */
export async function settleCourier(db: Db, orderId: string): Promise<void> {
  const o = await one("UPDATE orders SET settled_at = now() WHERE id = $1 AND settled_at IS NULL AND status = 'completed' AND type = 'delivery' AND courier_id IS NOT NULL RETURNING *", [orderId], db)
  if (!o) return
  await add(db, o, "earning", o.delivery_fee)
  if (o.payment_method === "cash") await add(db, o, "cash_fee", -o.customer_fee)
}
export const creditDispute = (db: Db, o: Row, amount: number) => add(db, o, "dispute", amount)

export const balanceOf = async (courierId: string, db?: Db): Promise<number> =>
  (await one("SELECT coalesce(sum(amount), 0)::int AS n FROM courier_ledger WHERE courier_id = $1", [courierId], db))!.n

/** Egasining amallari. `client_key` takrorlansa (tugma ikki marta bosilsa), ikkinchi yozuv qo'shilmaydi. */
export async function manualEntry(actor: string, courierId: string, b: { kind: "payout" | "deposit" | "bonus" | "fine"; amount: number; note: string; client_key: string }): Promise<{ balance: number }> {
  return tx(async (db) => {
    // Kuryer qatori qulflanadi: ikki kishi bir vaqtda to'lasa ham qoldiqdan ortiq chiqmaydi
    if (!(await one("SELECT 1 FROM staff WHERE id = $1 AND role = 'courier' FOR UPDATE", [courierId], db))) throw notFound()
    const same = await one("SELECT courier_id FROM courier_ledger WHERE client_key = $1", [b.client_key], db)
    if (!same) {
      const balance = await balanceOf(courierId, db)
      if (b.kind === "payout" && b.amount > balance) throw new AppError("payout_too_big", 409, { balance })
      if (b.kind === "deposit" && b.amount > -balance) throw new AppError("deposit_too_big", 409, { balance })
      const sign = b.kind === "payout" || b.kind === "fine" ? -1 : 1
      await db.query("INSERT INTO courier_ledger (courier_id, kind, amount, note, actor_id, client_key) VALUES ($1,$2,$3,$4,$5,$6)", [courierId, b.kind, sign * b.amount, b.note, actor, b.client_key])
    }
    return { balance: await balanceOf(courierId, db) }
  })
}

export const ledgerOf = (courierId: string, limit = 200) =>
  many(`SELECT l.id::int, l.kind, l.amount, l.note, l.created_at, o.number::int AS order_number, l.order_id, a.name AS actor,
      (sum(l.amount) OVER (ORDER BY l.id))::int AS balance
    FROM courier_ledger l LEFT JOIN orders o ON o.id = l.order_id LEFT JOIN staff a ON a.id = l.actor_id WHERE l.courier_id = $1 ORDER BY l.id DESC LIMIT $2`, [courierId, limit])

const DAY = "(o.finished_at AT TIME ZONE 'Asia/Tashkent')::date"
/** Moliya sahifasi: yetkazishdan tushgan daromad, restoran qoplagan subsidiya, kuryerlar qoldig'i, karta to'lovlari. */
export async function finance(from: string, to: string) {
  const p = [from, to]
  const done = `${DAY} BETWEEN $1::date AND $2::date AND o.status = 'completed' AND o.type = 'delivery'`
  const [totals, days, couriers, payments, attention] = await Promise.all([
    one(`SELECT count(*)::int AS orders, coalesce(sum(o.customer_fee), 0)::float8 AS customer_fees, coalesce(sum(o.delivery_fee), 0)::float8 AS courier_fees,
           coalesce(sum(greatest(o.customer_fee - o.delivery_fee, 0)), 0)::float8 AS income, coalesce(sum(greatest(o.delivery_fee - o.customer_fee, 0)), 0)::float8 AS subsidy,
           coalesce(sum(o.courier_bonus), 0)::float8 AS bonuses FROM orders o WHERE ${done}`, p),
    many(`SELECT to_char(g.d, 'YYYY-MM-DD') AS day, coalesce(x.income, 0) AS income, coalesce(x.subsidy, 0) AS subsidy FROM generate_series($1::date, $2::date, '1 day') AS g(d) LEFT JOIN (
            SELECT ${DAY} AS d, sum(greatest(o.customer_fee - o.delivery_fee, 0))::float8 AS income, sum(greatest(o.delivery_fee - o.customer_fee, 0))::float8 AS subsidy
            FROM orders o WHERE ${done} GROUP BY 1) x ON x.d = g.d ORDER BY g.d`, p),
    many(`SELECT s.id, s.name, s.active, coalesce(sum(l.amount), 0)::int AS balance,
            coalesce(sum(l.amount) FILTER (WHERE l.kind = 'earning' AND l.d BETWEEN $1::date AND $2::date), 0)::int AS earned,
            coalesce(-sum(l.amount) FILTER (WHERE l.kind = 'cash_fee' AND l.d BETWEEN $1::date AND $2::date), 0)::int AS cash_kept,
            coalesce(-sum(l.amount) FILTER (WHERE l.kind = 'payout' AND l.d BETWEEN $1::date AND $2::date), 0)::int AS paid_out,
            coalesce(sum(l.amount) FILTER (WHERE l.kind = 'deposit' AND l.d BETWEEN $1::date AND $2::date), 0)::int AS deposited
          FROM staff s LEFT JOIN (SELECT *, (created_at AT TIME ZONE 'Asia/Tashkent')::date AS d FROM courier_ledger) l ON l.courier_id = s.id
          WHERE s.role = 'courier' GROUP BY s.id HAVING s.active OR coalesce(sum(l.amount), 0) <> 0 ORDER BY abs(coalesce(sum(l.amount), 0)) DESC, s.name`, p),
    one(`SELECT coalesce((SELECT sum(amount) FROM payments WHERE status = 'paid' AND (paid_at AT TIME ZONE 'Asia/Tashkent')::date BETWEEN $1::date AND $2::date), 0)::float8 AS card_in,
           coalesce((SELECT sum(amount) FROM refunds WHERE status = 'done' AND (done_at AT TIME ZONE 'Asia/Tashkent')::date BETWEEN $1::date AND $2::date), 0)::float8 AS card_refunded,
           coalesce((SELECT sum(o.items_total - o.discount - o.bonus_used) FROM orders o WHERE ${DAY} BETWEEN $1::date AND $2::date AND o.status = 'completed' AND o.payment_method = 'cash'), 0)::float8 AS cash_in`, p),
    many(`SELECT r.id, 'refund' AS kind, r.amount, r.attempts, r.error, r.reason, r.created_at, o.number::int AS order_number, o.id AS order_id FROM refunds r JOIN payments p ON p.id = r.payment_id JOIN orders o ON o.id = p.order_id WHERE r.status = 'pending'
          UNION ALL SELECT p.id, 'mismatch', p.amount, 0, p.error, '', p.created_at, o.number::int, o.id FROM payments p JOIN orders o ON o.id = p.order_id WHERE p.status = 'mismatch' ORDER BY created_at`),
  ])
  const owed = couriers.reduce((s, c) => s + Math.max(0, c.balance), 0), debt = couriers.reduce((s, c) => s + Math.max(0, -c.balance), 0)
  return { from, to, totals: { ...totals, net: totals!.income - totals!.subsidy, owed_to_couriers: owed, owed_by_couriers: debt }, days, couriers, payments, attention }
}
