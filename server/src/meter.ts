import type { Row } from "./db.js"
import type { Tariff } from "./settings.js"

/** Taksometr: barcha hisob shu yerda. Kuryer ilovasi faqat GPS nuqtalarini yuboradi. */

export interface Point { lat: number; lng: number; at: Date; accuracy: number; mocked: boolean; speed?: number | null }
export interface TripState {
  distance_m: number; points: number; rejected: number; reject_streak: number; mocked: number
  anchor_lat: number; anchor_lng: number; anchor_at: Date
  last_lat: number | null; last_lng: number | null
  last_at?: Date | null; speed_kmh?: number; max_speed_kmh?: number; overspeed?: number
}

const MAX_ACCURACY_M = 60
const MAX_SPEED_MS = 42 // ~150 km/soat, bundan tezi GPS sakrashi
const NEAR_START_M = 1000

export function haversine(aLat: number, aLng: number, bLat: number, bLng: number): number {
  const rad = Math.PI / 180
  const dLat = (bLat - aLat) * rad
  const dLng = (bLng - aLng) * rad
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(aLat * rad) * Math.cos(bLat * rad) * Math.sin(dLng / 2) ** 2
  return 6_371_000 * 2 * Math.asin(Math.min(1, Math.sqrt(h)))
}

const roundTo = (value: number, step: number) => Math.round(value / step) * step

export function distanceFare(t: Pick<Tariff, "base_fare" | "base_km" | "per_km" | "round_to">, meters: number): number {
  const paidKm = Math.max(0, meters / 1000 - t.base_km)
  return roundTo(t.base_fare + paidKm * t.per_km, t.round_to)
}
export function maxFare(t: Tariff, estimate: number): number {
  return Math.ceil((estimate * (100 + t.cap_percent)) / 100 / t.round_to) * t.round_to
}
export function waitingFare(t: Tariff, seconds: number): { minutes: number; fare: number } {
  const total = Math.floor(Math.max(0, seconds) / 60)
  const paid = Math.min(Math.max(0, total - t.wait_free_min), t.wait_max_min)
  return { minutes: paid, fare: paid * t.wait_per_min }
}

/** Jurnalga yoziladigan hukm: ok yoki rad etish sababi. */
export type Verdict = "ok" | "mocked" | "inaccurate" | "old" | "jump"
export const addPoint = (s: TripState, p: Point): boolean => judgePoint(s, p) === "ok"

/** Nuqtani qabul qiladi yoki rad etadi. GPS titrashi, sakrashi va soxta joylashuv hisobga olinmaydi. */
export function judgePoint(s: TripState, p: Point): Verdict {
  if (p.mocked) {
    s.mocked++
    return "mocked"
  }
  if (p.accuracy > MAX_ACCURACY_M || p.at.getTime() <= s.anchor_at.getTime()) {
    s.rejected++
    return p.accuracy > MAX_ACCURACY_M ? "inaccurate" : "old"
  }
  const d = haversine(s.anchor_lat, s.anchor_lng, p.lat, p.lng)
  const seconds = (p.at.getTime() - s.anchor_at.getTime()) / 1000
  const move = () => {
    s.anchor_lat = p.lat
    s.anchor_lng = p.lng
    s.anchor_at = p.at
  }
  // Birinchi nuqta: kuryer restoran yonida turibdi, masofa hali yurilmagan
  if (s.points === 0 && d < NEAR_START_M) move()
  else if (d / seconds > MAX_SPEED_MS) {
    s.rejected++
    // Tayanch nuqtaning o'zi xato bo'lsa, tiqilib qolmaslik uchun masofa qo'shmasdan ko'chiramiz
    if (++s.reject_streak >= 5) {
      s.reject_streak = 0
      move()
    }
    return "jump"
  } else if (d >= Math.max(12, p.accuracy * 0.6)) {
    s.distance_m += d
    move()
  }
  s.reject_streak = 0
  s.points++
  // GPS o'zi bergan tezlik (doppler) aniqroq; u bo'lmasa oxirgi nuqtadan hisoblanadi
  const gap = s.last_at && s.last_lat != null ? (p.at.getTime() - s.last_at.getTime()) / 1000 : 0
  const computed = gap > 0 ? haversine(s.last_lat!, s.last_lng!, p.lat, p.lng) / gap : 0
  const ms = p.speed != null && p.speed >= 0 ? p.speed : computed
  const kmh = ms > MAX_SPEED_MS ? 0 : ms * 3.6
  s.speed_kmh = kmh < 2 ? 0 : Math.round(kmh)
  s.max_speed_kmh = Math.max(s.max_speed_kmh ?? 0, s.speed_kmh)
  s.last_at = p.at
  s.last_lat = p.lat
  s.last_lng = p.lng
  return "ok"
}

export interface MeterView {
  distance_m: number; distance_fare: number; waiting_min: number; waiting_fare: number; bonus: number
  fee: number; max_fee: number; capped: boolean; estimated: boolean
  wait_started_at: Date | null; lat: number | null; lng: number | null
  speed_kmh: number; max_speed_kmh: number; overspeed: number; last_at: Date | null; eta_s: number | null; remaining_m: number | null; started_at: Date
}

/** Joriy narx. GPS umuman ishlamagan bo'lsa, oldindan ko'rsatilgan taxminiy narx olinadi. */
export function meterView(order: Row, trip: Row, now = new Date()): MeterView {
  const t = order.tariff as Tariff
  const estimated = trip.arrived_at != null && trip.points < 2
  const bonus = order.courier_bonus ?? 0
  const raw = estimated ? order.est_fee - bonus : distanceFare(t, trip.distance_m)
  const distance_fare = Math.min(raw, order.max_fee)
  const end = order.finished_at ?? now
  const wait = trip.wait_started_at ? (end.getTime() - trip.wait_started_at.getTime()) / 1000 : 0
  const waiting = waitingFare(t, wait)
  return {
    distance_m: Math.round(trip.distance_m),
    distance_fare,
    waiting_min: waiting.minutes,
    waiting_fare: waiting.fare,
    bonus,
    fee: distance_fare + waiting.fare + bonus,
    max_fee: order.max_fee,
    capped: raw > order.max_fee,
    estimated,
    wait_started_at: trip.wait_started_at,
    lat: trip.last_lat,
    lng: trip.last_lng,
    speed_kmh: trip.arrived_at ? 0 : trip.speed_kmh ?? 0,
    max_speed_kmh: trip.max_speed_kmh ?? 0,
    overspeed: trip.overspeed ?? 0,
    last_at: trip.last_at ?? null,
    eta_s: trip.arrived_at ? 0 : trip.eta_s ?? null,
    remaining_m: trip.arrived_at ? 0 : trip.remaining_m ?? null,
    started_at: trip.started_at,
  }
}
