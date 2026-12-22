import type { Actor } from "./auth.js"
import { many, one, tx, type Row } from "./db.js"
import { AppError, badState, notFound } from "./errors.js"
import { emit } from "./hub.js"
import { push } from "./push.js"
import { getSettings, withinHours } from "./settings.js"
import { when } from "./texts.js"

const DESK = ["role:operator", "role:owner"]
const SELECT = `SELECT b.*, t.name AS table_name, u.telegram_username, u.no_show_count FROM bookings b
  LEFT JOIN dining_tables t ON t.id = b.table_id LEFT JOIN users u ON u.id = b.user_id `

const view = (b: Row) => ({
  id: b.id, number: Number(b.number), user_id: b.user_id, name: b.name, phone: b.phone, guests: b.guests, starts_at: b.starts_at, ends_at: b.ends_at,
  comment: b.comment, status: b.status, table_id: b.table_id, table_name: b.table_name, staff_note: b.staff_note, created_at: b.created_at,
  telegram_username: b.telegram_username, no_show_count: b.no_show_count ?? 0,
})
const customerView = (b: Row) => {
  const { telegram_username: _u, no_show_count: _n, ...rest } = view(b)
  return rest
}
async function load(id: string): Promise<Row> {
  const b = await one(`${SELECT} WHERE b.id = $1`, [id])
  if (!b) throw notFound()
  return b
}
async function broadcast(id: string): Promise<Row> {
  const b = await load(id)
  emit(DESK, "booking", view(b))
  if (b.user_id) emit(`user:${b.user_id}`, "booking", customerView(b))
  return b
}

export const listForUser = async (userId: string) =>
  (await many(`${SELECT} WHERE b.user_id = $1 ORDER BY b.starts_at DESC LIMIT 50`, [userId])).map(customerView)

/** Kun bo'yicha ro'yxat va hali javob berilmagan barcha so'rovlar. */
export const listForDesk = async (day: string) =>
  (await many(`${SELECT} WHERE (b.starts_at AT TIME ZONE 'Asia/Tashkent')::date = $1::date OR (b.status = 'requested' AND b.starts_at > now() - interval '3 hours')
    ORDER BY b.starts_at`, [day])).map(view)

async function checkTime(startsAt: Date): Promise<Date> {
  const s = await getSettings()
  if (startsAt.getTime() < Date.now()) throw new AppError("booking_past")
  if (startsAt.getTime() > Date.now() + 60 * 24 * 3600_000) throw new AppError("booking_too_far")
  if (!withinHours(s, startsAt)) throw new AppError("booking_closed_time")
  return new Date(startsAt.getTime() + s.booking_hours * 3600_000)
}

export async function request(user: Actor, input: { guests: number; starts_at: Date; comment: string }) {
  if (user.row.blocked) throw new AppError("blocked", 403)
  if (!user.row.phone_verified_at) throw new AppError("phone_required")
  const endsAt = await checkTime(input.starts_at)
  const open = await one("SELECT count(*)::int AS n FROM bookings WHERE user_id = $1 AND status IN ('requested','confirmed') AND starts_at > now()", [user.id])
  if (open!.n >= 5) throw new AppError("too_many_bookings", 409)
  const row = await one(
    "INSERT INTO bookings (user_id, name, phone, guests, starts_at, ends_at, comment) VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING id",
    [user.id, user.row.name, user.row.phone, input.guests, input.starts_at, endsAt, input.comment])
  const b = await broadcast(row!.id)
  emit(DESK, "new_booking", { id: b.id })
  push({ roles: ["operator", "owner"] }, "staff_new_booking", { when: when(b.starts_at), guests: b.guests }, { type: "booking", booking_id: b.id }, true)
  return customerView(b)
}

export async function cancelByCustomer(user: Actor, id: string) {
  const row = await one("UPDATE bookings SET status = 'cancelled' WHERE id = $1 AND user_id = $2 AND status IN ('requested','confirmed') RETURNING id", [id, user.id])
  if (!row) throw badState()
  return customerView(await broadcast(id))
}

/** Telefon qilgan mijoz uchun operator qo'lda band qiladi. */
export async function createByDesk(input: { name: string; phone: string; guests: number; starts_at: Date; comment: string; table_id: number }) {
  const endsAt = await checkTime(input.starts_at)
  const id = await tx(async (db) => {
    await lockFreeTable(db, input.table_id, input.starts_at, endsAt, null)
    return (await one(
      "INSERT INTO bookings (name, phone, guests, starts_at, ends_at, comment, status, table_id) VALUES ($1,$2,$3,$4,$5,$6,'confirmed',$7) RETURNING id",
      [input.name, input.phone, input.guests, input.starts_at, endsAt, input.comment, input.table_id], db))!.id as string
  })
  return view(await broadcast(id))
}

async function lockFreeTable(db: Parameters<Parameters<typeof tx>[0]>[0], tableId: number, from: Date, to: Date, except: string | null): Promise<void> {
  // Stol qatori qulflanadi: ikki operator bitta stolni bir vaqtda band qila olmaydi
  const table = await one("SELECT * FROM dining_tables WHERE id = $1 AND active FOR UPDATE", [tableId], db)
  if (!table) throw notFound()
  const busy = await one(
    `SELECT 1 FROM bookings WHERE table_id = $1 AND status IN ('confirmed','arrived') AND starts_at < $3 AND ends_at > $2 AND ($4::uuid IS NULL OR id <> $4)`,
    [tableId, from, to, except], db)
  if (busy) throw new AppError("table_busy", 409)
}

export async function confirm(id: string, tableId: number) {
  await tx(async (db) => {
    const b = await one("SELECT * FROM bookings WHERE id = $1 FOR UPDATE", [id], db)
    if (!b) throw notFound()
    if (!["requested", "confirmed"].includes(b.status)) throw badState()
    await lockFreeTable(db, tableId, b.starts_at, b.ends_at, id)
    await db.query("UPDATE bookings SET status = 'confirmed', table_id = $2 WHERE id = $1", [id, tableId])
  })
  const b = await broadcast(id)
  if (b.user_id) push({ user: b.user_id }, "booking_confirmed", { when: when(b.starts_at), table: b.table_name }, { type: "booking", booking_id: id })
  return view(b)
}
export async function decline(id: string, reason: string) {
  const row = await one("UPDATE bookings SET status = 'declined', staff_note = $2 WHERE id = $1 AND status IN ('requested','confirmed') RETURNING id", [id, reason])
  if (!row) throw badState()
  const b = await broadcast(id)
  if (b.user_id) push({ user: b.user_id }, "booking_declined", { when: when(b.starts_at), reason }, { type: "booking", booking_id: id })
  return view(b)
}
export async function finish(id: string, came: boolean) {
  await tx(async (db) => {
    const b = await one("UPDATE bookings SET status = $2 WHERE id = $1 AND status = 'confirmed' RETURNING *", [id, came ? "arrived" : "no_show"], db)
    if (!b) throw badState()
    if (!came && b.user_id) await db.query("UPDATE users SET no_show_count = no_show_count + 1 WHERE id = $1", [b.user_id])
  })
  return view(await broadcast(id))
}
