export type Lang = "uz" | "ru" | "en"
export const asLang = (v: unknown): Lang => (v === "ru" || v === "en" ? v : "uz")
type T = Record<Lang, string>

/** Push bildirishnomalar va bot xabarlari. {n} kabi joylar almashtiriladi. */
export const texts = {
  order_preparing: { uz: "Buyurtma №{n} qabul qilindi, tayyorlanmoqda", ru: "Заказ №{n} принят и готовится", en: "Order #{n} accepted, now being prepared" },
  courier_assigned: { uz: "№{n}: kuryer topildi — {name}", ru: "№{n}: курьер найден — {name}", en: "#{n}: courier found — {name}" },
  order_ready_pickup: { uz: "Buyurtma №{n} tayyor, olib ketishingiz mumkin", ru: "Заказ №{n} готов, можно забирать", en: "Order #{n} is ready for pickup" },
  order_on_way: { uz: "№{n}: kuryer yo'lga chiqdi", ru: "№{n}: курьер в пути", en: "#{n}: courier is on the way" },
  order_arrived: { uz: "№{n}: kuryer yetib keldi. To'lov: {sum} so'm", ru: "№{n}: курьер прибыл. К оплате: {sum} сум", en: "#{n}: courier has arrived. To pay: {sum} UZS" },
  order_arrived_paid: { uz: "№{n}: kuryer yetib keldi. Buyurtma karta bilan to'langan", ru: "№{n}: курьер прибыл. Заказ оплачен картой", en: "#{n}: courier has arrived. Already paid by card" },
  order_completed: { uz: "№{n}: yoqimli ishtaha!", ru: "№{n}: приятного аппетита!", en: "#{n}: enjoy your meal!" },
  order_rejected: { uz: "Buyurtma №{n} qabul qilinmadi. {reason}", ru: "Заказ №{n} не принят. {reason}", en: "Order #{n} was declined. {reason}" },
  order_cancelled: { uz: "Buyurtma №{n} bekor qilindi. {reason}", ru: "Заказ №{n} отменён. {reason}", en: "Order #{n} was cancelled. {reason}" },
  booking_confirmed: { uz: "Joy band qilindi: {when}, {table}", ru: "Бронь подтверждена: {when}, {table}", en: "Booking confirmed: {when}, {table}" },
  booking_declined: { uz: "Joy band qilinmadi: {when}. {reason}", ru: "Бронь отклонена: {when}. {reason}", en: "Booking declined: {when}. {reason}" },
  new_message: { uz: "Baxa Chef'dan xabar", ru: "Сообщение от Baxa Chef", en: "Message from Baxa Chef" },
  reason_timeout: { uz: "Restoran javob bermadi", ru: "Ресторан не ответил", en: "The restaurant did not respond" },
  // Xodimlar uchun
  staff_new_order: { uz: "Yangi buyurtma №{n}: {sum} so'm", ru: "Новый заказ №{n}: {sum} сум", en: "New order #{n}: {sum} UZS" },
  staff_new_booking: { uz: "Stol so'rovi: {when}, {guests} kishi", ru: "Запрос на стол: {when}, гостей: {guests}", en: "Table request: {when}, {guests} guests" },
  staff_new_message: { uz: "{name}: {text}", ru: "{name}: {text}", en: "{name}: {text}" },
  staff_dispute: { uz: "№{n} bo'yicha nizo ochildi", ru: "Открыт спор по заказу №{n}", en: "Dispute opened for order #{n}" },
  staff_no_courier: { uz: "№{n} uchun kuryer topilmayapti", ru: "Для №{n} не находится курьер", en: "No courier found for #{n}" },
  staff_cancelled: { uz: "Mijoz №{n} buyurtmani bekor qildi", ru: "Клиент отменил заказ №{n}", en: "Customer cancelled order #{n}" },
  courier_offer: { uz: "Yangi buyurtma №{n}: {km} km, taxminan {fee} so'm", ru: "Новый заказ №{n}: {km} км, около {fee} сум", en: "New order #{n}: {km} km, about {fee} UZS" },
  courier_ready: { uz: "№{n} tayyor, olib ketishingiz mumkin", ru: "№{n} готов, можно забирать", en: "#{n} is ready to collect" },
  courier_removed: { uz: "№{n} sizdan olindi", ru: "№{n} снят с вас", en: "#{n} was taken off you" },
  courier_dispute: { uz: "№{n} nizosi hal qilindi. Qaytariladi: {sum} so'm", ru: "Спор по №{n} решён. К возврату: {sum} сум", en: "Dispute on #{n} resolved. Refund: {sum} UZS" },
  // Telegram bot
  bot_linked: { uz: "Ro'yxatdan o'tish muvaffaqiyatli! Endi siz ilovaga qaytishingiz mumkin.", ru: "Регистрация прошла успешно! Теперь вы можете вернуться в приложение.", en: "You are signed in! You can now return to the app." },
  bot_not_me: { uz: "Bu men emasman", ru: "Это не я", en: "This wasn't me" },
  bot_revoked: { uz: "Kirish bekor qilindi. O'sha qurilma hisobingizdan chiqarildi.", ru: "Вход отменён. Это устройство вышло из вашего аккаунта.", en: "Sign-in cancelled. That device has been signed out." },
  bot_expired: { uz: "Bu havola eskirgan. Ilovaga qaytib, kirish tugmasini qayta bosing.", ru: "Ссылка устарела. Вернитесь в приложение и нажмите кнопку входа ещё раз.", en: "This link has expired. Go back to the app and tap sign in again." },
  bot_hello: { uz: "Assalomu alaykum! Bu Baxa Chef Chayxana boti. Buyurtma berish uchun ilovamizdan foydalaning. Savolingizni shu yerga yozsangiz, xodimimiz javob beradi.", ru: "Здравствуйте! Это бот чайханы Baxa Chef. Для заказа используйте наше приложение. Напишите вопрос здесь, и сотрудник ответит.", en: "Hello! This is the Baxa Chef Chayxana bot. Use our app to order. Write your question here and our staff will reply." },
  bot_need_app: { uz: "Yozishish uchun avval ilovadan kiring.", ru: "Чтобы написать нам, сначала войдите через приложение.", en: "To message us, please sign in from the app first." },
  bot_text_only: { uz: "Hozircha faqat matnli xabar qabul qilamiz.", ru: "Пока принимаем только текстовые сообщения.", en: "We can only receive text messages for now." },
  bot_from_app: { uz: "Siz (ilovadan)", ru: "Вы (из приложения)", en: "You (from the app)" },
} satisfies Record<string, T>

export type TextKey = keyof typeof texts
export function text(key: TextKey, lang: unknown, vars: Record<string, string | number> = {}): string {
  return texts[key][asLang(lang)].replace(/\{(\w+)\}/g, (_, k: string) => String(vars[k] ?? "")).trim()
}
export const money = (n: number): string => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, " ")
export function when(at: Date): string {
  return new Intl.DateTimeFormat("ru-RU", {
    timeZone: "Asia/Tashkent", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit",
  }).format(at)
}
