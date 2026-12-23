import type { Actor } from "./auth.js"
import { many, one, tx } from "./db.js"
import { AppError, badState, notFound } from "./errors.js"
import { emit } from "./hub.js"

export interface ReviewInput { rating: number; courier_rating: number | null; comment: string; items: { item_id: number; rating: number }[] }

export async function addReview(user: Actor, orderId: string, input: ReviewInput): Promise<void> {
  const number = await tx(async (db) => {
    const o = await one("SELECT * FROM orders WHERE id = $1 AND user_id = $2", [orderId, user.id], db)
    if (!o) throw notFound()
    if (o.status !== "completed") throw badState()
    const row = await one(
      "INSERT INTO reviews (order_id, user_id, courier_id, rating, courier_rating, comment) VALUES ($1,$2,$3,$4,$5,$6) ON CONFLICT DO NOTHING RETURNING order_id",
      [orderId, user.id, o.courier_id, input.rating, o.courier_id ? input.courier_rating : null, input.comment], db)
    if (!row) throw new AppError("already_reviewed", 409)
    // Faqat shu buyurtmada bo'lgan taomlar baholanadi
    for (const i of input.items) {
      await db.query(`INSERT INTO review_items (order_id, item_id, rating) SELECT $1::uuid, $2::int, $3::int
        WHERE EXISTS (SELECT 1 FROM order_items WHERE order_id = $1::uuid AND item_id = $2::int) ON CONFLICT DO NOTHING`, [orderId, i.item_id, i.rating])
    }
    return Number(o.number)
  })
  emit(["role:operator", "role:owner"], "review", { order_id: orderId, number, rating: input.rating })
}

export const listReviews = () =>
  many(`SELECT r.order_id, r.rating, r.courier_rating, r.comment, r.reply, r.created_at, o.number::int AS number, u.name AS customer, u.id AS user_id, s.name AS courier,
      (SELECT coalesce(json_agg(json_build_object('name', m.name, 'rating', x.rating)), '[]') FROM review_items x JOIN menu_items m ON m.id = x.item_id WHERE x.order_id = r.order_id) AS items
    FROM reviews r JOIN orders o ON o.id = r.order_id JOIN users u ON u.id = r.user_id LEFT JOIN staff s ON s.id = r.courier_id ORDER BY r.created_at DESC LIMIT 200`)

/** Taom sahifasidagi sharhlar: mijozning faqat ismi (familiyasiz) ko'rinadi. */
export const itemReviews = (itemId: number) =>
  many(`SELECT x.rating, r.comment, r.reply, r.created_at, split_part(u.name, ' ', 1) AS name FROM review_items x JOIN reviews r ON r.order_id = x.order_id
    JOIN users u ON u.id = r.user_id WHERE x.item_id = $1 ORDER BY (r.comment <> '') DESC, r.created_at DESC LIMIT 30`, [itemId])
