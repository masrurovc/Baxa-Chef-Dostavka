import { z } from "zod"
import { config } from "./config.js"
import { one, pool } from "./db.js"

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/)
const money = z.number().int().min(0).max(100_000_000)

export const tariffSchema = z.object({
  base_fare: money,
  base_km: z.number().min(0).max(100),
  per_km: money,
  round_to: z.number().int().min(1).max(10_000),
  cap_percent: z.number().int().min(0).max(300),
  wait_free_min: z.number().int().min(0).max(120),
  wait_per_min: money,
  wait_max_min: z.number().int().min(0).max(240),
})
export type Tariff = z.infer<typeof tariffSchema>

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
  tariff: tariffSchema,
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
  tariff: {
    base_fare: 10_000,
    base_km: 2,
    per_km: 2_500,
    round_to: 500,
    cap_percent: 20,
    wait_free_min: 5,
    wait_per_min: 500,
    wait_max_min: 30,
  },
}

let cache: Settings | null = null

export async function getSettings(): Promise<Settings> {
  if (cache) return cache
  const row = await one("SELECT data FROM settings WHERE id = 1")
  const data = (row?.data ?? {}) as Partial<Settings>
  cache = { ...defaultSettings, ...data, tariff: { ...defaultSettings.tariff, ...data.tariff } }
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
