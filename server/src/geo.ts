import { mkdir, readFile, rename, stat, writeFile } from "node:fs/promises"
import { dirname, join } from "node:path"
import { config } from "./config.js"
import { AppError } from "./errors.js"
import { haversine } from "./meter.js"

const UA = "BaxaChefServer/1.0"
// O'zbekiston va atrofi: xarita va manzil qidiruvi shu hudud bilan cheklanadi
const BOX = { minLat: 36.5, maxLat: 46.2, minLng: 55.0, maxLng: 74.2 }

/** Yo'l masofasi (metr). OSRM ishlamasa, to'g'ri chiziq x 1.3 olinadi. */
export async function routeDistance(aLat: number, aLng: number, bLat: number, bLng: number): Promise<number> {
  const fallback = Math.round(haversine(aLat, aLng, bLat, bLng) * 1.3)
  if (!config.osrmUrl) return fallback
  try {
    const url = `${config.osrmUrl}/route/v1/driving/${aLng},${aLat};${bLng},${bLat}?overview=false`
    const res = await fetch(url, { signal: AbortSignal.timeout(4000) })
    const body = (await res.json()) as { routes?: { distance: number }[]; waypoints?: { distance: number }[] }
    const distance = body.routes?.[0]?.distance
    // Xaritada faqat restoran atrofi bor. Undan tashqaridagi manzil chetdagi yo'lga "yopishib", masofa kam chiqmasin
    const outside = (body.waypoints ?? []).some((w) => w.distance > 1500)
    return distance === undefined || outside ? fallback : Math.round(distance)
  } catch (e) {
    console.error("[osrm]", (e as Error).message)
    return fallback
  }
}

/** Xarita xizmati haqiqatan javob beryaptimi: /health shu orqali ko'rsatadi. */
export async function osrmAlive(): Promise<boolean> {
  if (!config.osrmUrl) return false
  try {
    return (await fetch(`${config.osrmUrl}/nearest/v1/driving/69.2406,41.3111`, { signal: AbortSignal.timeout(1500) })).ok
  } catch {
    return false
  }
}

const geoCache = new Map<string, unknown>()
let queue: Promise<unknown> = Promise.resolve()

/** Nominatim qoidasi: sekundiga ko'pi bilan bitta so'rov, natijalar keshlanadi. */
async function nominatim(path: string): Promise<any> {
  if (geoCache.has(path)) return geoCache.get(path)
  const run = queue.then(async () => {
    const res = await fetch(`${config.nominatimUrl}${path}`, {
      headers: { "User-Agent": UA }, signal: AbortSignal.timeout(6000),
    })
    if (!res.ok) throw new Error(`nominatim ${res.status}`)
    return res.json()
  })
  queue = run.catch(() => {}).then(() => new Promise((r) => setTimeout(r, 1100)))
  const body = await run
  if (geoCache.size > 5000) geoCache.clear()
  geoCache.set(path, body)
  return body
}
const shortAddress = (r: any): string => {
  const a = r.address ?? {}
  const street = [a.road ?? a.neighbourhood ?? a.suburb, a.house_number].filter(Boolean).join(" ")
  const parts = [street, a.neighbourhood ?? a.suburb, a.city ?? a.town ?? a.village ?? a.county]
  return [...new Set(parts.filter(Boolean))].join(", ") || r.display_name || ""
}
export async function reverseGeocode(lat: number, lng: number, lang: string): Promise<string> {
  try {
    const q = `lat=${lat.toFixed(5)}&lon=${lng.toFixed(5)}&accept-language=${lang}`
    return shortAddress(await nominatim(`/reverse?format=jsonv2&zoom=18&${q}`))
  } catch (e) {
    console.error("[geo]", (e as Error).message)
    return ""
  }
}
export async function searchAddress(text: string, lang: string) {
  try {
    const box = `${BOX.minLng},${BOX.maxLat},${BOX.maxLng},${BOX.minLat}`
    const rows = (await nominatim(
      `/search?format=jsonv2&addressdetails=1&limit=8&countrycodes=uz&viewbox=${box}` +
        `&accept-language=${lang}&q=${encodeURIComponent(text)}`,
    )) as any[]
    return rows.map((r) => ({ address: shortAddress(r), lat: Number(r.lat), lng: Number(r.lon) }))
  } catch (e) {
    console.error("[geo]", (e as Error).message)
    return []
  }
}

const TILE_TTL_MS = 30 * 24 * 3600 * 1000

/** Xarita bo'laklari o'z serverimizda keshlanadi, OpenStreetMap serveriga ortiqcha yuk tushmaydi. */
export async function tile(z: number, x: number, y: number): Promise<Buffer> {
  const n = 2 ** z
  if (![z, x, y].every(Number.isInteger) || z < 0 || z > 19 || x < 0 || y < 0 || x >= n || y >= n) {
    throw new AppError("not_found", 404)
  }
  if (z > 6) {
    const lng = (v: number) => (v / n) * 360 - 180
    const lat = (v: number) => (Math.atan(Math.sinh(Math.PI * (1 - (2 * v) / n))) * 180) / Math.PI
    if (lng(x + 1) < BOX.minLng || lng(x) > BOX.maxLng || lat(y) < BOX.minLat || lat(y + 1) > BOX.maxLat) {
      throw new AppError("not_found", 404)
    }
  }
  const file = join(config.dataDir, "tiles", `${z}`, `${x}`, `${y}.png`)
  const cached = await stat(file).catch(() => null)
  if (cached && Date.now() - cached.mtimeMs < TILE_TTL_MS) return readFile(file)
  try {
    const url = config.tileUrl.replace("{z}", `${z}`).replace("{x}", `${x}`).replace("{y}", `${y}`)
    const res = await fetch(url, { headers: { "User-Agent": UA }, signal: AbortSignal.timeout(8000) })
    if (!res.ok) throw new Error(`tile ${res.status}`)
    const body = Buffer.from(await res.arrayBuffer())
    await mkdir(dirname(file), { recursive: true })
    const temp = `${file}.${process.pid}.${Math.random().toString(36).slice(2)}`
    await writeFile(temp, body)
    await rename(temp, file)
    return body
  } catch (e) {
    if (cached) return readFile(file)
    console.error("[tile]", (e as Error).message)
    throw new AppError("tile_unavailable", 502)
  }
}
