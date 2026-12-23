# Qabul qilingan qarorlar

Restoran egasi bilan kelishilgan qoidalar. O'zgartirishdan oldin shu yerni ko'ring.

- **To'lov:** naqd yoki karta. Naqdda kuryer taom pulini restoranga to'laydi va mijozdan jami summani oladi. Kartada mijoz oldindan to'liq to'laydi, kuryer hech kimga pul bermaydi va olmaydi; to'lanmagan buyurtma restoranga ko'rinmaydi.
- **Yetkazish narxi va kuryer haqi alohida.** Mijoz narxi restorandan masofaga qarab buyurtma paytida hisoblanadi va o'zgarmaydi. Kuryer taksometr ko'rsatganini oladi: bazaviy to'lov, masofa, kutish va bonuslar. Yetmaganini restoran qo'shadi (subsidiya), ortgani restoranda qoladi (daromad). Ikkala tarif sozlamalarda.
- **Kuryer balansi:** har buyurtmadan haqi yoziladi, mijozdan naqd olgan yetkazish puli ayiriladi. Yozuv o'chirilmaydi va o'zgartirilmaydi, xato teskari yozuv bilan tuzatiladi. Pul amallarini faqat egasi qiladi.
- **Mijoz kuryer haqini va subsidiyani ko'rmaydi**, faqat o'z narxi, kuryerning masofasi va tezligini ko'radi.
- **Mijoz rad etsa:** nizo ochiladi, har bir holatni egasi alohida hal qiladi.
- **Kuryerlar:** faqat restoran hisob ochgan kuryerlar. Taklif restoran qabul qilgandan keyin hammaga birdan boradi, birinchi bosgan oladi. Bir vaqtda bitta buyurtma.
- **Taksometr:** kuryer ilovasi ichida. Qoidani restoran qo'yadi, hisobni server qiladi, kuryer o'zgartira olmaydi. Kuryer haqi taxminiydan belgilangan foizdan ortiq oshmaydi. Restoran har bir GPS nuqtasi yozilgan jurnalni ko'radi, rad etilganlari sababi bilan. Kutish haqi bepul daqiqalardan keyin alohida qo'shiladi va faqat kuryer manzilga 500 m dan yaqin bo'lsa hisoblanadi.
- **Uzoq manzil:** buyurtma belgi bilan keladi, restoran qabul qiladi yoki rad etadi.
- **Olib ketish va stol band qilish:** restoran qo'ng'iroq qilib tasdiqlaydi. Stol so'rov orqali, taom oldindan buyurtma qilinmaydi.
- **Kirish:** Telegram bot orqali. Birinchi buyurtmadan oldin telefon raqami Telegram «Verification Codes» kodi bilan tasdiqlanadi.
- **Yozishma:** ilova va bot sinxron. Buyurtma holati faqat ilova bildirishnomasi bilan keladi.
- **Restoran rollari:** egasi, operator, oshpaz.
- **Menyu:** porsiya variantlari va pullik qo'shimchalar, uch til (o'zbek, rus, ingliz). Yopiq paytda buyurtma berilmaydi.
- **Chegirma va bonus:** promokod va mijoz bonusi restoran hisobidan, kuryer zarar ko'rmaydi.
- **Dizayn:** issiq va premium, o'z qiyofasi bilan. Emoji ishlatilmaydi, faqat ikonlar (test tekshiradi).
- **Navigator:** kuryer ilovasi ichida, xarita, strelka va ovoz bilan. Tezlik kuryer, restoran va mijozga ko'rinadi.
- **Texnik:** Linux VPS, `baxachef.uz`, OpenStreetMap. Android ilovalar APK bo'lib tarqatiladi, iOS kodi tayyor turadi.

## Ishlab chiqishda qo'shilgan qoidalar

Bular kelishuvda aytilmagan, sozlamalardan o'zgartiriladi yoki o'chiriladi:

- Restoran 15 daqiqa javob bermasa, buyurtma o'zi yopiladi (`0` yozilsa o'chadi).
- 5 daqiqada kuryer topilmasa, operator ogohlantiriladi va qo'lda biriktirishi mumkin.
- 10 daqiqa aloqasi yo'q kuryer liniyadan chiqariladi.
- Bitta mijozda bir vaqtda ko'pi bilan 3 ta faol buyurtma va 5 ta band.
- Botdagi «Bu men emasman» tugmasi begona qurilmani hisobdan chiqaradi.
- Karta bilan 15 daqiqada to'lanmagan buyurtma yopiladi. Bekor bo'lgan yoki kech to'langan buyurtmaning puli to'liq qaytadi.
- Nizoda kuryerga qaytariladigan pul uning balansiga yoziladi, mijoz kartasiga qaytarish alohida belgilanadi.
