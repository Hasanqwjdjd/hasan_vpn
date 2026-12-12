# مقایسهٔ Hasan VPN و MLM VPN

این سند اندازه و قابلیت‌های دو برنامه را کنار هم می‌گذارد تا روشن شود «افزودن همهٔ
بخش‌های MLM» یعنی چه کاری و از کجا باید شروع کرد.

## اندازه

| | Hasan VPN | MLM VPN |
|---|---|---|
| زبان | Dart (Flutter) | Kotlin (Jetpack Compose) |
| فایل کد برنامه | ۱۴۲ فایل، ۶۳٬۳۰۳ خط | ۸۴۷ فایل، ۲۴۵٬۹۱۱ خط |
| پیام‌رسان | ندارد (وب‌ویو mini-app) | «گره»: فورک تلگرام + هستهٔ Rust + رله |
| موتور اتصال | ۹ موتور (Xray، WARP، MASQUE، Psiphon، Tor، Geph، Lantern، FLUX، رایگان) | بیش از ۲۰ موتور |
| پنل کلادفلر | اتصال به پنل موجود | اتصال + استقرار ورکر + Config Studio + Doctor |
| مجوز | — | GPL-3.0 + الزام ذکر منبع mlmvpn |

اختلاف حجم حدود چهار برابر است؛ پیام‌رسان و ابزارهای ابری هم جدا حساب می‌شوند.

## ماتریس قابلیت‌ها

| بخش | MLM | Hasan | وضعیت |
|---|---|---|---|
| Xray/VLESS/VMess/Trojan/SS | دارد | دارد | کامل |
| اسکنر IP تمیز | دارد | دارد | کامل |
| FLUX | دارد | دارد | Hasan نسخهٔ سخت‌شده‌تر دارد |
| WARP / MASQUE / WARP-in-WARP (Aether) | دارد | دارد | Hasan هستهٔ 2.4.0 دارد |
| WireGuard | دارد | دارد | کامل |
| Psiphon / Tor / Geph / Lantern | دارد | دارد | کامل (Lantern در پردازهٔ جدا) |
| کانفیگ رایگان | دارد | دارد | کامل |
| اشتراک و QR | دارد | دارد | کامل |
| مسیریابی و تونل هر برنامه | دارد | دارد | Hasan فقط per-app |
| گیم بوستر | دارد | دارد | Hasan سبک‌تر |
| استور و ویجت استودیو | دارد | دارد | کامل |
| پشتیبان‌گیری و به‌روزرسانی | دارد | دارد | کامل |
| **Amnezia (AmneziaWG / Hysteria2)** | ۱۵ فایل | ندارد | **کم است** |
| **FENIX (VPN فایرفاکس)** | ۹ فایل | دارد (افزوده شد) | ورود با حساب فایرفاکس، فهرست کشورها، گذر Guardian و اتصال روی پروکسی MASQUE موزیلا — تست واحد دارد |
| **Proton VPN** | ۶ فایل | ندارد | **کم است** |
| **Windscribe** | ۱۰ فایل | ندارد | **کم است** |
| **Outline** | ۹ فایل | دارد (افزوده شد) | کلید `ss://` و `ssconf://`، صفحه و اتصال روی Xray — تست واحد دارد |
| **OpenVPN** | دارد | ندارد | **کم است** |
| **NPV** | ۲ فایل | دارد (افزوده شد) | لینک‌های استاندارد روی Xray، کتابخانه و تست تاخیر — تست واحد دارد |
| **VPngate** | ۱۱ فایل | ندارد | **کم است** |
| **URnetwork** | دارد | ندارد | **کم است** |
| **MAE (موتور تطبیقی)** | ۲۶ فایل | ندارد | **کم است** |
| **Config Studio** | ۴۲ فایل | ندارد | **کم است** |
| **Cloudflare Doctor** | ۲۵ فایل | دارد (افزوده شد) | آزمون DNS/TCP/TLS/HTTP/DoH/QUIC روی خط کاربر، دسته‌بندی مانع و گزارش — تست واحد دارد |
| **Scout (سنجش همهٔ روش‌ها)** | ۳۳ فایل | دارد (گام ۱) | سنجش خط (DNS، IPv4/IPv6، UDP، TLS، سرعت) + قاعده و امتیاز روش‌ها — تست واحد دارد؛ تست موتورها روی خط هنوز نیست |
| **GitHub Tunnel** | ۸ فایل | `github_tunnel.dart`، `gh_tunnel_screen.dart`، assets `gt/`، ۳ تست | کم است (اجرا واقعی تست نشده) |
| **Telegram Proxy** | ۱۷ فایل | `cf_api.dart`، `cf_accounts.dart`، `tg_proxy.dart`، `tg_proxy_screen.dart`، ورکر `assets/tgproxy_worker.js`، ۵ تست | کم است (استقرار واقعی تست نشده) |
| **MITM / دامین‌فرانتینگ بدون سرور** | دارد | ندارد | **کم است** |
| **اشتراک در شبکهٔ محلی (LAN)** | دارد | ندارد | **کم است** |
| **گره (پیام‌رسان بی‌سرور)** | دارد | ندارد | **کم است** |

برچسب‌های چند بخش (MAE، Config Studio، Doctor، OpenVPN، GitHub Tunnel) در فایل
رشته‌های Hasan هست، ولی کد و صفحه‌ای پشتشان نیست.

## پیشرفت پورت

| # | بخش | وضعیت |
|---|---|---|
| ۱ | Outline | انجام شد: `services/outline_key.dart`، `screens/outline_screen.dart`، اصلاح پارس `ss://` در `link_parser.dart`، ۱۰ تست واحد |
| ۲ | NPV | انجام شد: `services/npv_library.dart` (کتابخانهٔ لینک، حذف تکراری، مرتب‌سازی بر پایهٔ تاخیر) و `screens/npv_screen.dart` (افزودن، تست همه، اتصال روی هستهٔ Xray)، ۱۳ تست واحد. فایل `.npvt` پورت نشد. |
| ۳ | Doctor | انجام شد: `services/cf_doctor.dart`، `services/cf_probes.dart`، `services/cf_doctor_run.dart`، `screens/doctor_screen.dart`، ۱۶ تست واحد. مراحل حساب/پنل/اسکن/اتصال و تکه‌تکه‌کردن ClientHello پورت نشد. |
| ۴ | Scout | گام ۱ و ۲ الف/ب انجام شد: `services/scout_rules.dart`، `services/scout_line.dart`، `services/scout_run.dart`، `services/scout_methods.dart` (تست و رتبهٔ کانفیگ‌های کاربر، و سنجش دادهٔ واقعی روش وصل‌شده)، `screens/scout_screen.dart`، ۲۵ تست واحد. `services/scout_engines.dart` پنج موتور Tor، WARP MASQUE، Lantern، Geph و Psiphon را بالا می‌آورد، از پورت SOCKS آن‌ها داده می‌فرستد و خاموش می‌کند؛ ۵ تست. FLUX تست نشده چون خودش موتور نیست و روی کانفیگ‌های کاربر مسابقه می‌دهد.
| ۶ | Proton | مسدود: کوکی نشست از WebView دارت خواندنی نیست و پوشهٔ اندروید در مخزن نیست.
| ۷ | Windscribe | مسدود: کتابخانهٔ native `WSNet` در پوشه نیست. |
| ۵ | FENIX | انجام شد: `services/fenix.dart`، `screens/fenix_screen.dart`، ۱۳ تست واحد. اتصال روی هستهٔ Xray با outbound نوع `http` انجام می‌شود. |
| ۶ تا ۱۷ | FENIX، Proton، Windscribe، Telegram Proxy، GitHub Tunnel، MAE، Config Studio، OpenVPN، Amnezia، VPngate، URnetwork، LAN، گره | انجام نشده |

موتورهای ۲ تا ۱۱ به کد و سرویس بیرونی نیاز دارند و موتورهای ۱۲ تا ۱۵ به
کتابخانهٔ native (که در مخزن MLM نیست). گره یک فورک کامل تلگرام است.

## دو راه واقع‌بینانه

### راه ۱ — Hasan پایه بماند و بخش‌ها یکی‌یکی پورت شوند
هر موتور و هر صفحه در Flutter از نو نوشته می‌شود. ترتیب پیشنهادی:
۱) Amnezia ۲) OpenVPN ۳) Outline ۴) FENIX ۵) Proton ۶) Windscribe ۷) NPV و
VPngate ۸) MAE ۹) Config Studio ۱۰) Doctor ۱۱) Scout ۱۲) GitHub Tunnel و
Telegram Proxy ۱۳) LAN ۱۴) گره.

هزینه: هر مورد از چند روز تا چند هفته. پیام‌رسان گره تقریباً یک پروژهٔ جداست،
چون فورک تلگرام و هستهٔ Rust دارد.

### راه ۲ — MLM پایه شود و بخش‌های Hasan رویش بیاید
همهٔ قابلیت‌ها از قبل هست. کار لازم: بیلد با Gradle، هسته‌های native (`.so`) که در
مخزن نیستند و داخل APK نسخه‌ها هستند، کلید امضا، و ذکر منبع mlmvpn طبق GPL.
سپس فقط تغییرهای Hasan (پردازهٔ جدا برای Lantern، هستهٔ Aether 2.4.0، سخت‌سازی
FLUX) روی آن اعمال می‌شود.

هزینه: چند روز تا یک هفته برای رسیدن به برنامهٔ کامل و قابل بیلد.

## نکتهٔ مجوز
MLM تحت GPL-3.0 با شرط ذکر منبع است. هر فورک یا نسخهٔ ساخته‌شده باید نام
**mlmvpn** را در «دربارهٔ برنامه» و README نشان دهد و سورس را همان مجوز منتشر کند.
