# نقشهٔ افزودن موتورهای MLM به Hasan VPN

برنامهٔ Hasan با Flutter (Dart) نوشته شده و MLM با Kotlin/Compose. پس هر موتور باید
در Dart بازنویسی شود یا کتابخانهٔ native آن به لایهٔ اندروید اضافه شود.
کتابخانه‌های `.so` و `.aar` در مخزن MLM نیستند و فقط داخل APK نسخه‌ها هستند.

## چه چیزی الان در Hasan هست

Xray (VLESS/VMess/Trojan/SS/Hysteria2 در پارس)، WARP، MASQUE، WARP-in-WARP با هستهٔ
Aether 2.4.0، Psiphon، Tor، Geph، Lantern، کانفیگ رایگان، FLUX، اسکنر IP، اشتراک،
QR، مسیریابی، گیم بوستر، استور، ویجت، پشتیبان‌گیری، به‌روزرسانی.

کتابخانه‌های native موجود: `libaether.so`، `libtor.so`، `libPsiphon`،
`libsnowflake.so`، `libconjure.so`، `libPingNG.so`.

## ترتیب کار

| # | موتور | منبع در MLM | چه چیزی لازم دارد | هزینه |
|---|---|---|---|---|
| ۱ | Outline ✅ | ۹ فایل | انجام شد: `outline_key.dart` + `outline_screen.dart` + اصلاح پارس `ss://`. اتصال روی هستهٔ Xray. | کم |
| ۲ | NPV ✅ | ۲ فایل | انجام شد: `npv_library.dart` + `npv_screen.dart` + مقصد `npv` + ۱۳ تست. لینک‌های vless/vmess/trojan/ss/hysteria2 روی Xray؛ `.npvt` پورت نشد (نه فایل‌گزین هست و نه NPV Tunnel). | کم |
| ۳ | Cloudflare Doctor ✅ | ۲۵ فایل | انجام شد: `cf_doctor.dart` (مدل، دسته‌بندی، نصیحت، گزارش) + `cf_probes.dart` (DNS، TCP، TLS، HTTP، DoH، QUIC) + `cf_doctor_run.dart` + `doctor_screen.dart` + مقصد `doctor` + ۱۶ تست. آنچه پورت نشد: تکه‌تکه‌کردن ClientHello (F)، انتخاب نسخهٔ TLS (H1/H2) و چهار مرحلهٔ حساب/پنل/اسکن/اتصال (ST1..ST4). | کم |
| ۴ | Scout (گام ۱ و ۲ الف/ب) ✅ | ۳۳ فایل | انجام شد: `scout_rules.dart` (مدل، قاعده، امتیاز) + `scout_line.dart` (DNS، IPv4/IPv6، TCP، TLS، HTTP، UDP، QUIC، تأخیر، سرعت) + `scout_run.dart` + `scout_methods.dart` (تست و رتبهٔ کانفیگ‌های کاربر، و سنجش دادهٔ واقعی روش وصل‌شده از پورت SOCKS هسته) + `scout_screen.dart` + مقصد `scout` + `scout_engines.dart` (تست Tor، WARP MASQUE، Lantern، Geph و Psiphon: موتور بالا می‌آید، درخواست واقعی از پورت SOCKS رد می‌شود، بعد خاموش می‌شود) + ۳۰ تست. FLUX تست نشده: FLUX خودش موتور نیست، مسابقهٔ کانفیگ‌های کاربر است و از مسیر اتصال اصلی اجرا می‌شود. | متوسط |
| ۵ | FENIX ✅ | ۹ فایل | انجام شد: `fenix.dart` (ورود Hawk/onepw، تازه‌سازی توکن، گذر Guardian، فهرست کشورها، کانفیگ Xray روی پروکسی MASQUE) + `fenix_screen.dart` + مقصد `fenix` + ۱۳ تست. اتصال روی هستهٔ Xray است، نه WireGuard. | متوسط |
| ۶ | Proton VPN | ۶ فایل | مسدود: ورود به حساب پروتون کوکی `AUTH-<UID>` می‌دهد که از WebView دارت خواندنی نیست؛ پوشهٔ اندروید اپ هم در این مخزن نیست تا پل بومی اضافه شود. موتور API و ساخت کانفیگ WireGuard نوشته نشد چون بدون کوکی کار نمی‌کند. | متوسط |
| ۷ | Windscribe | ۱۰ فایل | مسدود: به کتابخانهٔ native `WSNet` (سرور API و امضای درخواست‌ها) نیاز دارد و در پوشه نیست. | متوسط |
| ۸ | Telegram Proxy ✅ | ۱۷ فایل | انجام شد: `cf_api.dart` (حساب، زیردامنه، گذاشتن اسکریپت، مسیر workers.dev، حذف) + `cf_accounts.dart` (ذخیرهٔ توکن روی گوشی) + `tg_proxy.dart` (سکرت، لینک `tg://webproxy`، استقرار) + `tg_proxy_screen.dart` + ورکر از `assets/tgproxy_worker.js` (همان اسکریپت MLM) + مقصد `tgproxy` + ۵ تست. اجرای واقعی استقرار روی حساب کلادفلر تست نشده است. | متوسط |
| ۹ | GitHub Tunnel ✅ | ۸ فایل | انجام شد: `github_tunnel.dart` (ساخت مخزن، گذاشتن فایل‌های runner، dispatch workflow، انتظار session.json، باز کردن sealed session با X25519+HKDF+AES-GCM، ساخت کانفیگ Xray) + `gh_tunnel_screen.dart` + assets `assets/gt/` + مقصد `ghtunnel` + ۳ تست. اجرا واقعی تست نشده است. | متوسط |
| ۱۰ | MAE | ۲۶ فایل | نیازمند یک کار جدا: موتور سیاست (۲۶ فایل، ۵۵۰۰+ خط) + ورکر کلادفلر برای خروجی. حساب کلادفلر اکنون در برنامه پشتیبانی می‌شود (cf_accounts)، پس پایه آماده است. پورت کامل در یک گام شدنی نیست. | زیاد |
| ۱۱ | Config Studio | ۴۲ فایل | نیازمند یک کار جدا: ورکر + پنل مدیریت کاربر و حجم (۴۲ فایل). حساب کلادفلر پشتیبانی می‌شود. پورت کامل در یک گام شدنی نیست. | زیاد |
| ۱۲ | OpenVPN | ۱۶ فایل | کتابخانهٔ آماده موجود نیست: رابط اندروید MLM (`libmlmopenvpn.so`، `apiVersion()==1`) باید از سورس OpenVPN 3 ساخته شود. نسخه‌های قفل‌شده و مجوزها در `THIRD_PARTY_NATIVE.md` است. | زیاد |
| ۱۳ | Amnezia | ۱۵ فایل | کتابخانهٔ `amneziawg-android` 2.1.13 از Maven Central گرفته شد و در `android-extra/libs/` است (Apache-2.0). برای اتصال، پروژهٔ اندروید باید آن را در Gradle بیاورد؛ آن پروژه در این مخزن نیست. | زیاد |
| ۱۴ | VPngate | ۱۱ فایل | فهرست سرورها + OpenVPN (وابسته به ۱۲). | زیاد |
| ۱۵ | URnetwork | ۱ فایل | برنامهٔ Go در `mlm/third_party/urnetwork-core` است؛ ساخت به Go 1.26 و کلون مخزن‌های قفل‌شده نیاز دارد (حدود ۴۸ مگابایت، فقط arm64). | زیاد |
| ۱۶ | اشتراک LAN | ۳ فایل | پروکسی محلی + PAC در اندروید. | متوسط |
| ۱۷ | گره (پیام‌رسان) | فورک تلگرام + هستهٔ Rust | پروژه‌ای در اندازهٔ یک برنامهٔ جدا. | بسیار زیاد |

## نکته‌های مهم

- موتورهای ۱۲ تا ۱۵ بدون کتابخانهٔ native کار نمی‌کنند. وضعیت هر کتابخانه در
  `THIRD_PARTY_NATIVE.md` است: Amnezia آماده است، OpenVPN و URnetwork باید ساخته
  شوند، WSNet منتشر نشده.
- پوشهٔ اندروید برنامه (با `build.gradle` و `jniLibs`) در این مخزن نیست. هر کار
  native باید در همان پروژه انجام شود و اینجا فقط فایل و سند آماده می‌شود.
- هر موتور پس از کدنویسی باید روی گوشی واقعی آزموده شود؛ شبیه‌ساز جای تست تونل
  را نمی‌گیرد.
- مجوز MLM، GPL-3.0 با الزام ذکر منبع mlmvpn است. با افزودن کد آن، این شرط شامل
  Hasan هم می‌شود.
