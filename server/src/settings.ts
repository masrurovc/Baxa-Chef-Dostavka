import { z } from "zod"
import { config } from "./config.js"
import { one, pool } from "./db.js"

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/)
const money = z.number().int().min(0).max(100_000_000)

/** Kuryer uchun qo'shimcha: tanlangan kun va soatlarda berilgan buyurtmalarga. Vaqt yarim tundan o'tishi mumkin. */
export const courierBonusSchema = z.object({
  name: z.string().trim().min(1).max(60), amount: money.min(1), days: z.array(z.number().int().min(0).max(6)).min(1).max(7), from: time, to: time, active: z.boolean(),
})
export type CourierBonus = z.infer<typeof courierBonusSchema>

/** Kuryer tarifi: taksometr shu bo'yicha ishlaydi. */
export const tariffSchema = z.object({
  base_fare: money,
  base_km: z.number().min(0).max(100),
  per_km: money,
  round_to: z.number().int().min(1).max(10_000),
  cap_percent: z.number().int().min(0).max(300),
  wait_free_min: z.number().int().min(0).max(120),
  wait_per_min: money,
  wait_max_min: z.number().int().min(0).max(240),
  bonuses: z.array(courierBonusSchema).max(20).default([]),
})
export type Tariff = z.infer<typeof tariffSchema>
/** Mijoz tarifi: kuryer haqiga bog'liq emas, narx buyurtma paytida belgilanadi va o'zgarmaydi. */
export const deliveryTariffSchema = z.object({ base_fare: money, base_km: z.number().min(0).max(100), per_km: money, round_to: z.number().int().min(1).max(10_000) })
export type DeliveryTariff = z.infer<typeof deliveryTariffSchema>

export const settingsSchema = z.object({
  name: z.string().min(1).max(100),
  phone: z.string().max(30),
  address: z.string().max(300),
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  paused: z.boolean(),
  hours: z.array(z.object({ closed: z.boolean(), open: time, close: time })).length(7),
  min_order: money,
  zone_km: z.number().min(0.1).max(500),
  big_order_sum: money,
  accept_timeout_min: z.number().int().min(0).max(240),
  courier_alert_min: z.number().int().min(1).max(120),
  booking_hours: z.number().int().min(1).max(24),
  bonus_percent: z.number().int().min(0).max(50).default(3),
  bonus_max_percent: z.number().int().min(0).max(100).default(30),
  speed_limit: z.number().int().min(20).max(150).default(70),
  payment_timeout_min: z.number().int().min(5).max(120).default(15),
  tariff: tariffSchema,
  delivery_tariff: deliveryTariffSchema,
})
export type Settings = z.infer<typeof settingsSchema>

/** Boshlang'ich qiymatlar. Egasi ularni restoran ilovasida o'zgartiradi. */
export const defaultSettings: Settings = {
  name: "Baxa Chef Chayxana",
  phone: "",
  address: "",
  lat: 41.311081,
  lng: 69.240562,
  paused: false,
  hours: Array.from({ length: 7 }, () => ({ closed: false, open: "09:00", close: "23:00" })),
  min_order: 0,
  zone_km: 7,
  big_order_sum: 500_000,
  accept_timeout_min: 15,
  courier_alert_min: 5,
  booking_hours: 3,
  bonus_percent: 3,
  bonus_max_percent: 30,
  speed_limit: 70,
  payment_timeout_min: 15,
  delivery_tariff: { base_fare: 10_000, base_km: 2, per_km: 2_500, round_to: 500 },
  tariff: {
    base_fare: 10_000,
    base_km: 2,
    per_km: 2_500,
    round_to: 500,
    cap_percent: 20,
    wait_free_min: 5,
    wait_per_min: 500,
    wait_max_min: 30,
    bonuses: [],
  },
}

let cache: Settings | null = null

export async function getSettings(): Promise<Settings> {
  if (cache) return cache
  const row = await one("SELECT data FROM settings WHERE id = 1")
  const data = (row?.data ?? {}) as Partial<Settings>
  const tariff = { ...defaultSettings.tariff, ...data.tariff }
  // Mijoz tarifi hali alohida sozlanmagan bo'lsa, narx avvalgi (yagona) tarif bo'yicha qoladi
  const { base_fare, base_km, per_km, round_to } = tariff
  cache = { ...defaultSettings, ...data, tariff, delivery_tariff: data.delivery_tariff ?? { base_fare, base_km, per_km, round_to } }
  return cache
}
export async function saveSettings(next: Settings): Promise<Settings> {
  await pool.query(
    "INSERT INTO settings (id, data) VALUES (1, $1) ON CONFLICT (id) DO UPDATE SET data = EXCLUDED.data",
    [JSON.stringify(next)],
  )
  cache = next
  return next
}
export const clearSettingsCache = () => {
  cache = null
}

const minutes = (t: string): number => Number(t.slice(0, 2)) * 60 + Number(t.slice(3))

/** Toshkent vaqti bo'yicha hafta kuni (0 = dushanba) va kun boshidan daqiqalar. */
export function localClock(at: Date): { day: number; minute: number } {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: config.timezone, weekday: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(at)
  const get = (type: string) => parts.find((p) => p.type === type)!.value
  return {
    day: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].indexOf(get("weekday")),
    minute: Number(get("hour")) * 60 + Number(get("minute")),
  }
}

/** Ish vaqti yarim tundan o'tishi mumkin (masalan 10:00-02:00). */
export function withinHours(s: Settings, at: Date): boolean {
  const { day, minute } = localClock(at)
  const today = s.hours[day]!
  const yesterday = s.hours[(day + 6) % 7]!
  if (!today.closed) {
    const open = minutes(today.open)
    const close = minutes(today.close)
    if (open === close) return true
    if (close > open ? minute >= open && minute < close : minute >= open) return true
  }
  if (!yesterday.closed) {
    const open = minutes(yesterday.open)
    const close = minutes(yesterday.close)
    if (close < open && minute < close) return true
  }
  return false
}
export const isOpen = (s: Settings, at = new Date()): boolean => !s.paused && withinHours(s, at)

/** Shu paytda berilgan buyurtma uchun kuryerga qo'shiladigan bonuslar. */
export function courierBonuses(t: Tariff, at = new Date()): { name: string; amount: number }[] {
  const { day, minute } = localClock(at)
  return t.bonuses.filter((b) => {
    if (!b.active) return false
    const from = minutes(b.from), to = minutes(b.to), today = b.days.includes(day), yesterday = b.days.includes((day + 6) % 7)
    if (from === to) return today
    return from < to ? today && minute >= from && minute < to : (today && minute >= from) || (yesterday && minute < to)
  }).map(({ name, amount }) => ({ name, amount }))
}
