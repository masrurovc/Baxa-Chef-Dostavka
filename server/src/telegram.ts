import { confirmTelegramLogin, revokeTelegramLogin } from "./auth.js"
import { addMessage } from "./chat.js"
import { config } from "./config.js"
import { one } from "./db.js"
import { emit } from "./hub.js"
import { asLang, text } from "./texts.js"

let username = ""
let running = false
export const botUsername = (): string => username

async function call(method: string, body: object = {}, timeoutMs = 15_000): Promise<any> {
  const res = await fetch(`${config.telegramApi}/bot${config.botToken}/${method}`, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body),
    signal: AbortSignal.timeout(timeoutMs),
  })
  const data = (await res.json()) as { ok: boolean; result: any; description?: string }
  if (!data.ok) throw new Error(`${method}: ${data.description}`)
  return data.result
}

export async function sendBotMessage(chatId: number, body: string, extra: object = {}): Promise<void> {
  if (!config.botToken) return
  try {
    await call("sendMessage", { chat_id: chatId, text: body, ...extra })
  } catch (e) {
    // Mijoz botni bloklagan bo'lishi mumkin: xabar ilovada baribir ko'rinadi
    console.error("[bot]", (e as Error).message)
  }
}

export async function handleUpdate(update: any): Promise<void> {
  if (update.callback_query) {
    const q = update.callback_query
    const lang = asLang(q.from.language_code)
    if (String(q.data).startsWith("notme:")) {
      const done = await revokeTelegramLogin(String(q.data).slice(6), q.from.id)
      if (done) await sendBotMessage(q.from.id, text("bot_revoked", lang))
    }
    await call("answerCallbackQuery", { callback_query_id: q.id }).catch(() => {})
    return
  }
  const m = update.message
  if (!m || m.chat?.type !== "private" || !m.from || m.from.is_bot) return
  const start = /^\/start(?:\s+(\S+))?/.exec(m.text ?? "")
  if (start) {
    const lang = asLang(m.from.language_code)
    if (!start[1]) return sendBotMessage(m.chat.id, text("bot_hello", lang))
    const user = await confirmTelegramLogin(start[1], m.from)
    if (!user) return sendBotMessage(m.chat.id, text("bot_expired", lang))
    emit(`login:${start[1]}`, "login", {})
    return sendBotMessage(m.chat.id, text("bot_linked", user.lang), {
      reply_markup: { inline_keyboard: [[{ text: text("bot_not_me", user.lang), callback_data: `notme:${start[1]}` }]] },
    })
  }
  const user = await one("SELECT * FROM users WHERE telegram_id = $1", [m.from.id])
  if (!user) return sendBotMessage(m.chat.id, text("bot_need_app", m.from.language_code))
  if (!m.text) return sendBotMessage(m.chat.id, text("bot_text_only", user.lang))
  await addMessage(user, String(m.text).slice(0, 2000), "bot")
}

/** Long polling: alohida webhook sozlash shart emas. */
export async function startBot(): Promise<void> {
  if (!config.botToken) {
    console.warn("[bot] TELEGRAM_BOT_TOKEN kiritilmagan: mijozlar ilovaga kira olmaydi")
    return
  }
  running = true
  let offset = 0
  const pause = (ms: number) => new Promise((r) => setTimeout(r, ms))
  void (async () => {
    while (running) {
      try {
        if (!username) username = (await call("getMe")).username
        const updates = await call("getUpdates", { offset, timeout: 25, allowed_updates: ["message", "callback_query"] }, 40_000)
        for (const u of updates) {
          offset = u.update_id + 1
          await handleUpdate(u).catch((e) => console.error("[bot]", e))
        }
      } catch (e) {
        if (!running) return
        console.error("[bot]", (e as Error).message)
        await pause(3000)
      }
    }
  })()
}
export const stopBot = () => {
  running = false
}
