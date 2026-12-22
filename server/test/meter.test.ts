import assert from "node:assert/strict"
import { test } from "node:test"
import { addPoint, distanceFare, haversine, maxFare, meterView, waitingFare, type TripState } from "../src/meter.js"
import { defaultSettings, isOpen, type Settings } from "../src/settings.js"

const t = defaultSettings.tariff // 10 000 + 2 km dan keyin 2 500/km, chegara +20%
const START = { lat: 41.311081, lng: 69.240562 }
const t0 = Date.parse("2026-01-05T10:00:00Z")
const trip = (): TripState => ({
  distance_m: 0, points: 0, rejected: 0, reject_streak: 0, mocked: 0,
  anchor_lat: START.lat, anchor_lng: START.lng, anchor_at: new Date(t0), last_lat: null, last_lng: null,
})
const at = (north: number, second: number, over: object = {}) => ({
  lat: START.lat + north / 111_195, lng: START.lng, at: new Date(t0 + second * 1000), accuracy: 8, mocked: false, ...over,
})

test("tarif: boshlang'ich masofa, har km va yaxlitlash", () => {
  assert.equal(distanceFare(t, 0), 10_000)
  assert.equal(distanceFare(t, 2000), 10_000)
  assert.equal(distanceFare(t, 6000), 20_000)
  assert.equal(distanceFare(t, 6090), 20_000)
  assert.equal(maxFare(t, 20_000), 24_000)
  assert.equal(maxFare(t, 10_500), 13_000) // 12 600 yuqoriga yaxlitlanadi
})
test("yurilgan masofa to'g'ri sanaladi", () => {
  const s = trip()
  for (let i = 1; i <= 100; i++) addPoint(s, at(i * 50, i * 5))
  assert.ok(Math.abs(s.distance_m - 4950) < 60, `${s.distance_m}`)
})
test("joyida turganda GPS titrashi km qo'shmaydi", () => {
  const s = trip()
  for (let i = 1; i <= 300; i++) addPoint(s, at((i % 2) * 7, i * 2))
  assert.equal(s.distance_m, 0)
})
test("GPS sakrashi, noaniq va soxta nuqtalar hisoblanmaydi", () => {
  const s = trip()
  addPoint(s, at(0, 1))
  assert.equal(addPoint(s, at(9000, 6)), false)
  assert.equal(addPoint(s, at(200, 20, { accuracy: 300 })), false)
  assert.equal(addPoint(s, at(400, 40, { mocked: true })), false)
  assert.equal(s.distance_m, 0)
  assert.equal(s.mocked, 1)
  addPoint(s, at(300, 60))
  assert.ok(Math.abs(s.distance_m - 300) < 5)
})
test("eski yoki takroriy nuqtalar ikki marta sanalmaydi", () => {
  const s = trip()
  addPoint(s, at(0, 1))
  addPoint(s, at(500, 60))
  const before = s.distance_m
  addPoint(s, at(500, 60))
  addPoint(s, at(0, 30))
  assert.equal(s.distance_m, before)
})
const order = { tariff: t, est_fee: 20_000, max_fee: 24_000, finished_at: null }
const state = (over: object) => ({ ...trip(), arrived_at: null, wait_started_at: null, ...over })
test("aylanma yo'l narxni chegaradan oshirmaydi", () => {
  const v = meterView(order, state({ distance_m: 25_000, points: 400 }))
  assert.equal(v.fee, 24_000)
  assert.equal(v.capped, true)
})
test("qisqa yo'l bo'lsa mijoz kamroq to'laydi", () => {
  assert.equal(meterView(order, state({ distance_m: 4000, points: 80 })).fee, 15_000)
})
test("GPS ishlamagan bo'lsa taxminiy narx olinadi", () => {
  const v = meterView(order, state({ arrived_at: new Date(), points: 0 }))
  assert.equal(v.fee, 20_000)
  assert.equal(v.estimated, true)
})
test("kutish: bepul daqiqalar va eng ko'p kutish", () => {
  assert.deepEqual(waitingFare(t, 5 * 60 + 59), { minutes: 0, fare: 0 })
  assert.deepEqual(waitingFare(t, 8 * 60), { minutes: 3, fare: 1500 })
  assert.deepEqual(waitingFare(t, 500 * 60), { minutes: 30, fare: 15_000 })
  const now = new Date()
  const v = meterView(order, state({ distance_m: 6000, points: 90, wait_started_at: new Date(now.getTime() - 7 * 60_000) }), now)
  assert.equal(v.fee, 21_000)
})
test("masofa formulasi", () => {
  assert.ok(Math.abs(haversine(41.2995, 69.2401, 39.6542, 66.9597) - 265_000) < 5000) // Toshkent - Samarqand
})
test("ish vaqti: oddiy kun, yarim tundan o'tish, dam olish, to'xtatib turish", () => {
  const s: Settings = structuredClone(defaultSettings)
  s.hours[0] = { closed: false, open: "10:00", close: "02:00" } // dushanba
  s.hours[1] = { closed: true, open: "09:00", close: "23:00" } // seshanba
  const tashkent = (iso: string) => new Date(`${iso}+05:00`)
  assert.equal(isOpen(s, tashkent("2026-01-05T09:59")), false)
  assert.equal(isOpen(s, tashkent("2026-01-05T10:00")), true)
  assert.equal(isOpen(s, tashkent("2026-01-06T01:59")), true)
  assert.equal(isOpen(s, tashkent("2026-01-06T02:00")), false)
  assert.equal(isOpen(s, tashkent("2026-01-06T12:00")), false)
  assert.equal(isOpen({ ...s, paused: true }, tashkent("2026-01-05T12:00")), false)
})
