import { many, one } from "./db.js"

const LOCAL = "(o.created_at AT TIME ZONE 'Asia/Tashkent')"
const RANGE = `${LOCAL}::date BETWEEN $1::date AND $2::date AND o.status NOT IN ('awaiting_payment','expired')`
const NET = "(o.items_total - o.discount - o.bonus_used)"
const DONE = "o.status = 'completed'"

const totalsSql = `
  SELECT count(*) FILTER (WHERE ${DONE})::int AS completed, count(*)::int AS all_orders,
    coalesce(sum(${NET}) FILTER (WHERE ${DONE}), 0)::float8 AS revenue,
    coalesce(sum(o.items_total) FILTER (WHERE ${DONE}), 0)::float8 AS gross,
    coalesce(sum(o.discount) FILTER (WHERE ${DONE}), 0)::float8 AS discounts,
    coalesce(sum(o.bonus_used) FILTER (WHERE ${DONE}), 0)::float8 AS bonus_used,
    coalesce(sum(o.bonus_earned) FILTER (WHERE ${DONE}), 0)::float8 AS bonus_earned,
    coalesce(sum(o.delivery_fee) FILTER (WHERE ${DONE}), 0)::float8 AS delivery_fees,
    coalesce(sum(o.customer_fee) FILTER (WHERE ${DONE}), 0)::float8 AS customer_fees,
    coalesce(sum(greatest(o.customer_fee - o.delivery_fee, 0)) FILTER (WHERE ${DONE} AND o.type = 'delivery'), 0)::float8 AS delivery_income,
    coalesce(sum(greatest(o.delivery_fee - o.customer_fee, 0)) FILTER (WHERE ${DONE} AND o.type = 'delivery'), 0)::float8 AS subsidy,
    count(*) FILTER (WHERE ${DONE} AND o.payment_method = 'card')::int AS card_orders,
    coalesce(sum(${NET} + o.customer_fee) FILTER (WHERE ${DONE} AND o.payment_method = 'card'), 0)::float8 AS card_sum,
    coalesce(round(avg(${NET}) FILTER (WHERE ${DONE})), 0)::float8 AS average,
    count(*) FILTER (WHERE ${DONE} AND o.type = 'pickup')::int AS pickups,
    count(*) FILTER (WHERE o.status IN ('rejected','cancelled'))::int AS cancelled,
    count(*) FILTER (WHERE o.status IN ('failed','no_show'))::int AS failed,
    count(DISTINCT o.user_id) FILTER (WHERE ${DONE})::int AS customers,
    count(DISTINCT o.user_id) FILTER (WHERE ${DONE} AND NOT EXISTS (SELECT 1 FROM orders p WHERE p.user_id = o.user_id AND p.status = 'completed' AND p.created_at < $1::date::timestamp AT TIME ZONE 'Asia/Tashkent'))::int AS new_customers,
    round(avg(extract(epoch FROM o.accepted_at - o.created_at) / 60) FILTER (WHERE ${DONE})::numeric, 1)::float8 AS accept_min,
    round(avg(extract(epoch FROM o.ready_at - o.accepted_at) / 60) FILTER (WHERE ${DONE})::numeric, 1)::float8 AS cook_min,
    round(avg(extract(epoch FROM o.finished_at - o.created_at) / 60) FILTER (WHERE ${DONE} AND o.type = 'delivery')::numeric, 1)::float8 AS delivery_min,
    (SELECT coalesce(sum(d.refund_amount), 0)::float8 FROM disputes d JOIN orders o ON o.id = d.order_id WHERE ${RANGE}) AS refunds,
    (SELECT round(avg(r.rating), 2)::float8 FROM reviews r JOIN orders o ON o.id = r.order_id WHERE ${RANGE}) AS rating,
    (SELECT count(*)::int FROM reviews r JOIN orders o ON o.id = r.order_id WHERE ${RANGE}) AS reviews
  FROM orders o WHERE ${RANGE}`

export async function report(from: string, to: string) {
  const p = [from, to]
  // Oldingi xuddi shuncha kunlik davr: o'sish yoki tushishni ko'rsatish uchun
  const previousRange = await one("SELECT to_char($1::date - ($2::date - $1::date + 1), 'YYYY-MM-DD') AS a, to_char($1::date - 1, 'YYYY-MM-DD') AS b", p)
  const [totals, previous, days, hours, weekdays, items, categories, couriers, statuses, promos] = await Promise.all([
    one(totalsSql, p),
    one(totalsSql, [previousRange!.a, previousRange!.b]),
    // Buyurtmasiz kunlar ham nol bo'lib chiqadi, aks holda chart yolg'on ko'rsatadi
    many(`SELECT to_char(g.d, 'YYYY-MM-DD') AS day, coalesce(x.orders, 0) AS orders, coalesce(x.revenue, 0) AS revenue, coalesce(x.delivery, 0) AS delivery, coalesce(x.pickup, 0) AS pickup
          FROM generate_series($1::date, $2::date, '1 day') AS g(d) LEFT JOIN (
            SELECT ${LOCAL}::date AS d, count(*)::int AS orders, sum(${NET})::float8 AS revenue,
              coalesce(sum(${NET}) FILTER (WHERE o.type = 'delivery'), 0)::float8 AS delivery, coalesce(sum(${NET}) FILTER (WHERE o.type = 'pickup'), 0)::float8 AS pickup
            FROM orders o WHERE ${RANGE} AND ${DONE} GROUP BY 1) x ON x.d = g.d ORDER BY g.d`, p),
    many(`SELECT g.h AS hour, coalesce(x.n, 0) AS orders, coalesce(x.r, 0) AS revenue FROM generate_series(0, 23) AS g(h) LEFT JOIN (
            SELECT extract(hour FROM ${LOCAL})::int AS h, count(*)::int AS n, sum(${NET})::float8 AS r FROM orders o WHERE ${RANGE} AND ${DONE} GROUP BY 1) x ON x.h = g.h ORDER BY g.h`, p),
    many(`SELECT extract(isodow FROM ${LOCAL})::int - 1 AS weekday, extract(hour FROM ${LOCAL})::int AS hour, count(*)::int AS orders FROM orders o WHERE ${RANGE} AND ${DONE} GROUP BY 1, 2`, p),
    many(`SELECT i.item_id, i.name, sum(i.qty)::int AS qty, sum(i.qty * i.unit_price)::float8 AS revenue,
            (SELECT round(avg(r.rating), 1)::float8 FROM review_items r WHERE r.item_id = i.item_id) AS rating
          FROM order_items i JOIN orders o ON o.id = i.order_id WHERE ${RANGE} AND ${DONE} GROUP BY i.item_id, i.name ORDER BY revenue DESC LIMIT 15`, p),
    many(`SELECT c.name, sum(i.qty * i.unit_price)::float8 AS revenue, sum(i.qty)::int AS qty FROM order_items i JOIN orders o ON o.id = i.order_id JOIN menu_items m ON m.id = i.item_id
          JOIN categories c ON c.id = m.category_id WHERE ${RANGE} AND ${DONE} GROUP BY c.id ORDER BY revenue DESC`, p),
    many(`SELECT s.id, s.name, count(*)::int AS orders, coalesce(sum(o.delivery_fee), 0)::float8 AS fees, coalesce(round(sum(t.distance_m)::numeric / 1000, 1), 0)::float8 AS km,
            coalesce(max(t.max_speed_kmh), 0)::int AS max_speed, coalesce(sum((t.overspeed > 0)::int), 0)::int AS overspeed_trips,
            round(avg(extract(epoch FROM t.arrived_at - t.started_at) / 60)::numeric, 1)::float8 AS trip_min,
            (SELECT round(avg(r.courier_rating), 1)::float8 FROM reviews r WHERE r.courier_id = s.id) AS rating
          FROM orders o JOIN staff s ON s.id = o.courier_id LEFT JOIN trips t ON t.order_id = o.id WHERE ${RANGE} AND ${DONE} GROUP BY s.id ORDER BY orders DESC`, p),
    many(`SELECT o.status, count(*)::int AS orders FROM orders o WHERE ${RANGE} GROUP BY 1 ORDER BY 2 DESC`, p),
    many(`SELECT o.promo_code AS code, count(*)::int AS orders, sum(o.discount)::float8 AS discount FROM orders o WHERE ${RANGE} AND ${DONE} AND o.promo_code IS NOT NULL GROUP BY 1 ORDER BY 2 DESC LIMIT 10`, p),
  ])
  return { from, to, totals, previous, days, hours, weekdays, items, categories, couriers, statuses, promos }
}

/** Kuryerning o'z hisoboti: oxirgi 14 kun, reyting, masofa, tezlik. */
export async function courierStats(id: string) {
  const [days, all] = await Promise.all([
    many(`SELECT to_char(g.d, 'YYYY-MM-DD') AS day, coalesce(x.orders, 0) AS orders, coalesce(x.fees, 0) AS fees, coalesce(x.km, 0) AS km
          FROM generate_series((now() AT TIME ZONE 'Asia/Tashkent')::date - 13, (now() AT TIME ZONE 'Asia/Tashkent')::date, '1 day') AS g(d) LEFT JOIN (
            SELECT (o.finished_at AT TIME ZONE 'Asia/Tashkent')::date AS d, count(*)::int AS orders, sum(o.delivery_fee)::float8 AS fees, round(sum(t.distance_m)::numeric / 1000, 1)::float8 AS km
            FROM orders o LEFT JOIN trips t ON t.order_id = o.id WHERE o.courier_id = $1 AND ${DONE} GROUP BY 1) x ON x.d = g.d ORDER BY g.d`, [id]),
    one(`SELECT count(*)::int AS orders, coalesce(sum(o.delivery_fee), 0)::float8 AS fees, coalesce(round(sum(t.distance_m)::numeric / 1000, 1), 0)::float8 AS km,
           coalesce(max(t.max_speed_kmh), 0)::int AS max_speed, round(avg(extract(epoch FROM t.arrived_at - t.started_at) / 60)::numeric, 1)::float8 AS trip_min,
           (SELECT round(avg(courier_rating), 1)::float8 FROM reviews WHERE courier_id = $1) AS rating, (SELECT count(courier_rating)::int FROM reviews WHERE courier_id = $1) AS reviews
         FROM orders o LEFT JOIN trips t ON t.order_id = o.id WHERE o.courier_id = $1 AND ${DONE}`, [id]),
  ])
  return { days, all }
}
