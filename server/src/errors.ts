/** Ilovalar `code` bo'yicha tarjima qilingan xabar ko'rsatadi. */
export class AppError extends Error {
  constructor(
    readonly code: string,
    readonly status = 400,
    readonly details: Record<string, unknown> = {},
  ) {
    super(code)
  }
}
export const notFound = () => new AppError("not_found", 404)
export const badState = () => new AppError("bad_state", 409)
export const forbidden = () => new AppError("forbidden", 403)
