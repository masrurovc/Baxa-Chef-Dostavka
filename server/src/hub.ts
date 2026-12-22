import type { WebSocket } from "ws"

/** Jonli ulanishlar. Kanallar: user:<id>, staff:<id>, role:<rol>. */
const channels = new Map<string, Set<WebSocket>>()

export function join(ws: WebSocket, names: string[]): void {
  for (const name of names) {
    if (!channels.has(name)) channels.set(name, new Set())
    channels.get(name)!.add(ws)
  }
  ws.once("close", () => {
    for (const name of names) {
      const set = channels.get(name)
      set?.delete(ws)
      if (set?.size === 0) channels.delete(name)
    }
  })
}
export function emit(names: string | string[], type: string, data: unknown): void {
  const text = JSON.stringify({ type, data })
  const sent = new Set<WebSocket>()
  for (const name of Array.isArray(names) ? names : [names]) {
    for (const ws of channels.get(name) ?? []) {
      if (sent.has(ws) || ws.readyState !== ws.OPEN) continue
      sent.add(ws)
      ws.send(text)
    }
  }
}
/** Sessiya bekor qilinganda yoki xodim o'chirilganda ulanishni uzadi. */
export function kick(name: string): void {
  for (const ws of channels.get(name) ?? []) ws.close(4001, "session_ended")
}
