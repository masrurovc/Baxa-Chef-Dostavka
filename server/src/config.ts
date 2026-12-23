import { readFileSync } from "node:fs"

const env = (key: string, fallback = ""): string => process.env[key] || fallback

export const config = {
  port: Number(env("PORT", "8080")),
  host: env("HOST", "0.0.0.0"),
  databaseUrl: env("DATABASE_URL", "postgres://baxa@127.0.0.1:5432/baxa"),
  dataDir: env("DATA_DIR", "./data"),
  ownerLogin: env("OWNER_LOGIN", "egasi"),
  ownerPassword: env("OWNER_PASSWORD"),
  botToken: env("TELEGRAM_BOT_TOKEN"),
  telegramApi: env("TELEGRAM_API_BASE", "https://api.telegram.org"),
  gatewayToken: env("TELEGRAM_GATEWAY_TOKEN"),
  gatewayApi: env("TELEGRAM_GATEWAY_BASE", "https://gatewayapi.telegram.org"),
  osrmUrl: env("OSRM_URL"),
  nominatimUrl: env("NOMINATIM_URL", "https://nominatim.openstreetmap.org"),
  tileUrl: env("TILE_URL", "https://tile.openstreetmap.org/{z}/{x}/{y}.png"),
  googleServicesFile: env("GOOGLE_SERVICES_FILE"),
  firebaseAccountFile: env("FIREBASE_ACCOUNT_FILE"),
  /** Bank "sandbox" bo'lsa, faqat ALLOW_TEST_PAYMENTS=yes bilan ishlaydi: aks holda har kim bepul "to'lab" qo'yardi */
  paymentProvider: env("PAYMENT_PROVIDER"),
  allowTestPayments: env("ALLOW_TEST_PAYMENTS") === "yes",
  publicUrl: env("PUBLIC_URL"),
  timezone: "Asia/Tashkent",
}

export function readJson<T>(path: string): T | null {
  if (!path) return null
  try {
    return JSON.parse(readFileSync(path, "utf8")) as T
  } catch {
    return null
  }
}
