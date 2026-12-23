import { many, one, tx } from "./db.js"
import { notFound } from "./errors.js"

type Names = Record<string, string>
export interface ItemInput {
  category_id: number; name: Names; description: Names; image: string | null; available: boolean; sort: number; tags?: string[]
  variants: { id?: number; name: Names; price: number }[]
  addons: { id?: number; name: Names; price: number }[]
}

/** Mijozga faqat faol bo'limlar, restoranga hammasi ko'rinadi. */
export async function getMenu(all: boolean) {
  const categories = await many(`SELECT * FROM categories ${all ? "" : "WHERE active"} ORDER BY sort, id`)
  const items = await many(`
    SELECT i.id, i.category_id, i.name, i.description, i.image, i.available, i.sort, i.tags,
      (SELECT round(avg(r.rating), 1)::float8 FROM review_items r WHERE r.item_id = i.id) AS rating,
      (SELECT count(*)::int FROM review_items r WHERE r.item_id = i.id) AS rating_count,
      (SELECT coalesce(sum(x.qty), 0)::int FROM order_items x JOIN orders o ON o.id = x.order_id WHERE x.item_id = i.id AND o.status = 'completed' AND o.created_at > now() - interval '60 days') AS sold,
      (SELECT coalesce(json_agg(json_build_object('id', v.id, 'name', v.name, 'price', v.price) ORDER BY v.sort, v.id), '[]') FROM item_variants v WHERE v.item_id = i.id) AS variants,
      (SELECT coalesce(json_agg(json_build_object('id', a.id, 'name', a.name, 'price', a.price) ORDER BY a.sort, a.id), '[]') FROM item_addons a WHERE a.item_id = i.id) AS addons
    FROM menu_items i JOIN categories c ON c.id = i.category_id
    WHERE NOT i.deleted ${all ? "" : "AND c.active"} ORDER BY i.sort, i.id`)
  const banners = await many(`SELECT b.id, b.title, b.text, b.image, b.promo_code, b.item_id, b.active, b.sort FROM banners b ${all ? "" : "WHERE b.active"} ORDER BY b.sort, b.id`)
  return { categories, items, banners }
}

export async function saveItem(id: number | null, input: ItemInput): Promise<number> {
  return tx(async (db) => {
    const values = [input.category_id, input.name, input.description, input.image, input.available, input.sort, JSON.stringify(input.tags ?? [])]
    const row = id === null
      ? await one("INSERT INTO menu_items (category_id, name, description, image, available, sort, tags) VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING id", values, db)
      : await one("UPDATE menu_items SET category_id=$1, name=$2, description=$3, image=$4, available=$5, sort=$6, tags=$7 WHERE id=$8 AND NOT deleted RETURNING id", [...values, id], db)
    if (!row) throw notFound()
    // Variant ID'lari saqlanadi: mijoz savatidagi taom narx o'zgargandan keyin ham topiladi
    for (const [table, list] of [["item_variants", input.variants], ["item_addons", input.addons]] as const) {
      const keep = list.flatMap((v) => (v.id ? [v.id] : []))
      await db.query(`DELETE FROM ${table} WHERE item_id = $1 AND NOT (id = ANY($2::int[]))`, [row.id, keep])
      for (const [sort, v] of list.entries()) {
        if (v.id) await db.query(`UPDATE ${table} SET name=$1, price=$2, sort=$3 WHERE id=$4 AND item_id=$5`, [v.name, v.price, sort, v.id, row.id])
        else await db.query(`INSERT INTO ${table} (item_id, name, price, sort) VALUES ($1,$2,$3,$4)`, [row.id, v.name, v.price, sort])
      }
    }
    return row.id as number
  })
}

/** Birinchi ishga tushishda namuna menyu. Narxlar shartli, egasi ilovadan almashtiradi. */
export async function seedMenu(): Promise<void> {
  if (await one("SELECT 1 FROM categories LIMIT 1")) return
  const n = (uz: string, ru: string, en: string): Names => ({ uz, ru, en })
  const half = n("0,5 porsiya", "0,5 порции", "Half portion")
  const full = n("1 porsiya", "1 порция", "1 portion")
  const kg = (v: string) => n(`${v} kg`, `${v} кг`, `${v} kg`)
  const addons = [{ name: n("Achchiq sous", "Острый соус", "Hot sauce"), price: 3000 }, { name: n("Piyozli salat", "Салат из лука", "Onion salad"), price: 4000 }]
  const menu: [Names, Omit<ItemInput, "category_id" | "image" | "available" | "sort">[]][] = [
    [n("Go'shtli taomlar", "Мясные блюда", "Meat dishes"), [
      { name: n("Qovurilgan qovurg'a", "Жареные рёбрышки", "Fried ribs"), description: n("Chayxananing asosiy taomi", "Фирменное блюдо чайханы", "The signature dish"), variants: [{ name: kg("0,5"), price: 75000 }, { name: kg("1"), price: 145000 }], addons },
      { name: n("Qozon kabob", "Казан-кебаб", "Kazan kebab"), description: n("Qozonda qovurilgan go'sht va kartoshka", "Мясо с картофелем в казане", "Meat and potatoes from the cauldron"), variants: [{ name: half, price: 40000 }, { name: full, price: 75000 }], addons },
    ]],
    [n("Osh va sho'rvalar", "Плов и супы", "Plov and soups"), [
      { name: n("To'y oshi", "Свадебный плов", "Wedding plov"), description: n("Devzira guruch, mol go'shti, sabzi", "Рис девзира, говядина, морковь", "Devzira rice, beef, carrot"), variants: [{ name: half, price: 22000 }, { name: full, price: 38000 }], addons },
      { name: n("Mastava", "Мастава", "Mastava"), description: n("Guruchli sho'rva", "Рисовый суп", "Rice soup"), variants: [{ name: full, price: 25000 }], addons: [] },
    ]],
    [n("Salatlar", "Салаты", "Salads"), [
      { name: n("Achichuk", "Ачичук", "Achichuk"), description: n("Pomidor, piyoz, qalampir", "Помидоры, лук, перец", "Tomato, onion, pepper"), variants: [{ name: full, price: 15000 }], addons: [] },
    ]],
    [n("Non va choy", "Хлеб и чай", "Bread and tea"), [
      { name: n("Tandir non", "Лепёшка из тандыра", "Tandoor bread"), description: {}, variants: [{ name: {}, price: 5000 }], addons: [] },
      { name: n("Ko'k choy", "Зелёный чай", "Green tea"), description: {}, variants: [{ name: {}, price: 5000 }], addons: [{ name: n("Limon", "Лимон", "Lemon"), price: 3000 }] },
    ]],
  ]
  for (const [ci, [name, items]] of menu.entries()) {
    const c = await one("INSERT INTO categories (name, sort) VALUES ($1, $2) RETURNING id", [name, ci])
    for (const [sort, item] of items.entries()) await saveItem(null, { ...item, category_id: c!.id, image: null, available: true, sort })
  }
}
