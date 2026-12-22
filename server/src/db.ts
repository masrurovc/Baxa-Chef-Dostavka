import { readFileSync } from "node:fs"
import pg from "pg"
import { config } from "./config.js"

export const pool = new pg.Pool({ connectionString: config.databaseUrl, max: 15 })
pool.on("error", (e) => console.error("[db]", e.message))

export type Row = Record<string, any>
export interface Db {
  query(sql: string, params?: unknown[]): Promise<{ rows: Row[]; rowCount: number | null }>
}

export async function many(sql: string, params: unknown[] = [], db: Db = pool): Promise<Row[]> {
  return (await db.query(sql, params)).rows
}
export async function one(sql: string, params: unknown[] = [], db: Db = pool): Promise<Row | null> {
  return (await db.query(sql, params)).rows[0] ?? null
}
export async function tx<T>(fn: (db: Db) => Promise<T>): Promise<T> {
  const client = await pool.connect()
  try {
    await client.query("BEGIN")
    const result = await fn(client)
    await client.query("COMMIT")
    return result
  } catch (e) {
    await client.query("ROLLBACK").catch(() => {})
    throw e
  } finally {
    client.release()
  }
}
export async function migrate(): Promise<void> {
  await pool.query(readFileSync(new URL("./schema.sql", import.meta.url), "utf8"))
}
