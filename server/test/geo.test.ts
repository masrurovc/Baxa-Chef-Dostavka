import assert from "node:assert/strict"
import { createServer } from "node:http"
import type { AddressInfo } from "node:net"
import { after, before, test } from "node:test"

let reply: object = {}
const osrm = createServer((_req, res) => res.end(JSON.stringify(reply)))
let routeDistance: typeof import("../src/geo.js").routeDistance
before(async () => {
  await new Promise<void>((r) => osrm.listen(0, "127.0.0.1", r))
  process.env.OSRM_URL = `http://127.0.0.1:${(osrm.address() as AddressInfo).port}`
  ;({ routeDistance } = await import("../src/geo.js"))
})
after(() => { osrm.closeAllConnections(); osrm.close() })
const go = () => routeDistance(41.311081, 69.240562, 41.335, 69.285)

test("yo'l masofasi xaritadan olinadi", async () => {
  reply = { routes: [{ distance: 8511.6 }], waypoints: [{ distance: 12 }, { distance: 30 }] }
  assert.equal(await go(), 8512)
})
test("xarita hududidan tashqaridagi manzil kam hisoblanmaydi", async () => {
  reply = { routes: [{ distance: 900 }], waypoints: [{ distance: 12 }, { distance: 48_000 }] }
  assert.equal(await go(), 5935)
})
test("xarita xizmati xato bersa taxminiy masofa olinadi", async () => {
  reply = { code: "NoRoute" }
  assert.equal(await go(), 5935)
})
