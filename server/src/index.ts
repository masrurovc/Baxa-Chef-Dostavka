import { buildApp } from "./app.js"
import { ensureOwner } from "./auth.js"
import { config } from "./config.js"
import { migrate, pool } from "./db.js"
import { seedMenu } from "./menu.js"
import { sweep, sweepPayments } from "./orders.js"
import { startBot, stopBot } from "./telegram.js"

await migrate()
await ensureOwner()
await seedMenu()
const app = await buildApp()
await app.listen({ port: config.port, host: config.host })
await startBot()
const timer = setInterval(() => {
  void sweep().catch((e) => console.error("[sweep]", e))
  void sweepPayments().catch((e) => console.error("[sweep-to'lov]", e))
}, 20_000)
console.log(`Baxa Chef server: ${config.host}:${config.port}`)

const stop = async () => {
  clearInterval(timer)
  stopBot()
  await app.close()
  await pool.end()
  process.exit(0)
}
process.on("SIGTERM", () => void stop())
process.on("SIGINT", () => void stop())
