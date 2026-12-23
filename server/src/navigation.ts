import { config } from "./config.js"
import { haversine } from "./meter.js"

export interface Route {
  approx: boolean; distance_m: number; duration_s: number; points: [number, number][]
  steps: { type: string; modifier: string; name: string; distance_m: number; duration_s: number; exit: number; lat: number; lng: number }[]
}
const CITY_MS = 25 / 3.6

/** Burilishma-burilish yo'l. OSRM bo'lmasa yoki manzil xarita hududidan tashqarida bo'lsa, to'g'ri chiziq qaytadi. */
export async function findRoute(aLat: number, aLng: number, bLat: number, bLng: number, full = true): Promise<Route> {
  const direct = Math.round(haversine(aLat, aLng, bLat, bLng) * 1.3)
  const fallback: Route = { approx: true, distance_m: direct, duration_s: Math.round(direct / CITY_MS), points: [[aLat, aLng], [bLat, bLng]], steps: [] }
  if (!config.osrmUrl) return fallback
  try {
    const query = full ? "overview=full&geometries=geojson&steps=true" : "overview=false"
    const res = await fetch(`${config.osrmUrl}/route/v1/driving/${aLng},${aLat};${bLng},${bLat}?${query}`, { signal: AbortSignal.timeout(4000) })
    const body = (await res.json()) as any
    const r = body.routes?.[0]
    if (!r || (body.waypoints ?? []).some((w: any) => w.distance > 1500)) return fallback
    return {
      approx: false, distance_m: Math.round(r.distance),
      // OSRM bo'sh yo'l vaqtini beradi, shaharda svetofor va tirbandlik uchun 30% qo'shiladi
      duration_s: Math.round(r.duration * 1.3),
      points: full ? r.geometry.coordinates.map(([lng, lat]: [number, number]) => [lat, lng]) : [],
      steps: full ? r.legs[0].steps.map((s: any) => ({
        type: s.maneuver.type, modifier: s.maneuver.modifier ?? "", name: s.name || s.ref || "", distance_m: Math.round(s.distance),
        duration_s: Math.round(s.duration), exit: s.maneuver.exit ?? 0, lat: s.maneuver.location[1], lng: s.maneuver.location[0],
      })) : [],
    }
  } catch (e) {
    console.error("[osrm]", (e as Error).message)
    return fallback
  }
}
