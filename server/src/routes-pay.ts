import formbody from "node:querystring"
import type { FastifyInstance } from "fastify"
import { z } from "zod"
import { notFound } from "./errors.js"
import { fakeBank } from "./pay-sandbox.js"
import { paymentByCallback, testPayments } from "./payments.js"
import { confirmPayment } from "./orders.js"
import { money } from "./texts.js"

const page = (title: string, body: string) => `<!doctype html><html lang="uz"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title>
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#fbf6e9;color:#241414;font:17px/1.5 system-ui,sans-serif;text-align:center}main{padding:32px;max-width:360px}h1{color:#420000;font-size:26px;margin:18px 0 8px}
button{display:block;width:100%;margin-top:12px;padding:16px;border:0;border-radius:16px;background:#9b0510;color:#fff;font:700 17px system-ui}button.no{background:#fff;color:#9b0510;box-shadow:inset 0 0 0 1px #e4d8c4}</style><main>${body}</main></html>`
const check = `<svg width="72" height="72" viewBox="0 0 72 72" aria-hidden="true"><circle cx="36" cy="36" r="36" fill="#1f7a4d"/><path d="M21 37l10 10 21-22" fill="none" stroke="#fff" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/></svg>`

/** Bank bilan bog'liq ochiq sahifalar. Forma o'qigich faqat shu yerda yoqiladi. */
export async function paymentRoutes(app: FastifyInstance): Promise<void> {
  app.addContentTypeParser("application/x-www-form-urlencoded", { parseAs: "string" }, (_req, body, done) => done(null, formbody.parse(String(body))))

  // Bankning xabari faqat turtki: haqiqiy holat va summa bankning o'zidan so'raladi
  app.post("/pay/callback/:provider", async (req) => {
    const { provider } = z.object({ provider: z.string().max(30) }).parse(req.params)
    const id = await paymentByCallback(provider, req.body)
    if (id) await confirmPayment(id)
    return { ok: true }
  })
  app.get("/pay/done", (_req, reply) => reply.type("text/html").send(page("Baxa Chef", `${check}<h1>Rahmat!</h1><p>Ilovaga qayting, to'lov holati o'sha yerda ko'rinadi.</p>`)))

  const id = z.object({ id: z.string().max(100) })
  const fake = (params: unknown) => {
    const p = testPayments() ? fakeBank.list.get(id.parse(params).id) : undefined
    if (!p) throw notFound()
    return p
  }
  app.get("/pay/sandbox/:id", (req, reply) => {
    const p = fake(req.params)
    return reply.type("text/html").send(page("Sinov to'lovi", `<h1>Sinov to'lovi</h1><p>${money(p.amount)} so'm. Bu haqiqiy bank emas, pul yechilmaydi.</p><form method="post"><button name="state" value="paid">To'lash</button><button class="no" name="state" value="failed">Rad etish</button></form>`))
  })
  app.post("/pay/sandbox/:id", async (req, reply) => {
    const p = fake(req.params)
    if (p.state === "created") p.state = z.object({ state: z.enum(["paid", "failed"]) }).parse(req.body).state
    const pay = await paymentByCallback("sandbox", { id: id.parse(req.params).id })
    if (pay) await confirmPayment(pay)
    return reply.redirect("/pay/done", 303)
  })
}
