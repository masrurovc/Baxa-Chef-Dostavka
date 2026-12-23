import type { Provider } from "./payments.js"

/** Sinov uchun soxta bank. Haqiqiy serverda yoqilmaydi: `ALLOW_TEST_PAYMENTS=yes` bo'lmasa, ishlamaydi. */
interface Fake { state: "created" | "paid" | "failed"; amount: number; refunds: Map<string, number> }
export const fakeBank = { list: new Map<string, Fake>(), failRefunds: false, calls: 0 }

export const sandbox: Provider = {
  name: "sandbox",
  async create(p) {
    const external_id = `sinov-${p.key}`
    if (!fakeBank.list.has(external_id)) fakeBank.list.set(external_id, { state: "created", amount: p.amount, refunds: new Map() })
    return { external_id, url: `${p.return_url.replace(/\/pay\/done$/, "")}/pay/sandbox/${external_id}` }
  },
  async status(id) {
    const p = fakeBank.list.get(id)
    return p ? { state: p.state, amount: p.amount } : { state: "failed", amount: 0 }
  },
  async refund(id, amount, key) {
    fakeBank.calls++
    if (fakeBank.failRefunds) throw new Error("bank javob bermadi")
    fakeBank.list.get(id)?.refunds.set(key, amount)
  },
  callback: (body) => {
    const id = (body as { id?: unknown } | null)?.id
    return typeof id === "string" ? id : null
  },
}
