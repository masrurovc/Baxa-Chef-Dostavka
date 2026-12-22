import { many, one, pool, type Row } from "./db.js"
import { emit } from "./hub.js"
import { push } from "./push.js"
import { sendBotMessage } from "./telegram.js"
import { text } from "./texts.js"

const view = (m: Row) => ({
  id: Number(m.id), user_id: m.user_id, from_staff: m.from_staff, source: m.source, text: m.text, read: m.read, created_at: m.created_at,
})

/**
 * Yagona yozishma: xabar qaysi tomondan kelmasin, bazaga yoziladi va qolgan joylarda ko'rinadi.
 * Restoran -> ilova va bot; ilova -> restoran va bot; bot -> restoran va ilova.
 */
export async function addMessage(user: Row, body: string, source: "app" | "bot" | "restaurant", staffId: string | null = null) {
  const row = await one(
    "INSERT INTO messages (user_id, from_staff, staff_id, source, text) VALUES ($1, $2, $3, $4, $5) RETURNING *",
    [user.id, source === "restaurant", staffId, source, body])
  const message = view(row!)
  emit([`user:${user.id}`, "role:operator", "role:owner"], "message", { ...message, user_name: user.name })
  if (source === "restaurant") {
    void sendBotMessage(Number(user.telegram_id), `👨‍🍳 Baxa Chef:\n${body}`)
    push({ user: user.id }, "new_message", {}, { type: "message" })
  } else {
    if (source === "app") void sendBotMessage(Number(user.telegram_id), `💬 ${text("bot_from_app", user.lang)}:\n${body}`)
    push({ roles: ["operator", "owner"] }, "staff_new_message", { name: user.name, text: body.slice(0, 120) }, { type: "message", user_id: user.id })
  }
  return message
}

export async function listMessages(userId: string, beforeId: number | null, reader: "user" | "staff") {
  await pool.query("UPDATE messages SET read = true WHERE user_id = $1 AND from_staff = $2 AND NOT read", [userId, reader === "user"])
  const rows = await many(
    "SELECT * FROM messages WHERE user_id = $1 AND ($2::bigint IS NULL OR id < $2) ORDER BY id DESC LIMIT 50", [userId, beforeId])
  return rows.map(view)
}

export async function listChats() {
  return many(`
    SELECT u.id AS user_id, u.name, u.telegram_username, m.text, m.from_staff, m.created_at,
      (SELECT count(*)::int FROM messages x WHERE x.user_id = u.id AND NOT x.from_staff AND NOT x.read) AS unread
    FROM users u JOIN LATERAL (SELECT * FROM messages WHERE user_id = u.id ORDER BY id DESC LIMIT 1) m ON true
    ORDER BY m.id DESC LIMIT 200`)
}
