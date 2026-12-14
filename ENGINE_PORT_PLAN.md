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
| ۱۱ | Config Studio | ۴۲ فایل | گام ۱ انجام شد: سازندهٔ لینک و الگو (`studio_spec.dart`، `studio_builder.dart`، `studio_draft.dart`، `studio_templates.dart`) + صفحهٔ ساخت کانفیگ با VLESS/Trojan، WS/XHTTP، اثر انگشت TLS و ALPN + مقصد `configstudio`. گام ۲ انجام شد: «افزودن به فهرست سرورها» از همان مسیر `ServerRepository.addFromLink`، با خواندن پیش از افزودن تا پیام «تکراری» و «خوانده نشد» یکی نشوند + ۱۲ تست (یکی برای رفت‌وبرگشت هر سه شکل). گام ۳ انجام شد: نصب موتور روی کلادفلر (`studio_naming.dart`، `studio_engine.dart`: جست‌وجوی نصب موجود، نگهبان نسخه، D1، مهاجرت Durable Object با فرو افتادن به نصب بی‌محدودیت، راز bootstrap و گرفتن کلید، بازنشستن کلید قبلی) + شش تابع تازه در `cf_api.dart` + دارایی `assets/mlm_worker.js` + بخش «موتور» در صفحهٔ Config Studio + ۸ تست. استقرار واقعی روی حساب کلادفلر آزموده نشد. گام ۴ انجام شد: پنل کاربران و حجم (`studio_user.dart`، `studio_client.dart`، `studio_users_screen.dart`): فهرست، جست‌وجو، خلاصهٔ داشبورد، ساخت کاربر، کپی لینک اشتراک، تمدید ۳۰ روزه یا ۱۰ گیگابایتی، خاموش/روشن و حذف + ۱۲ تست با انتقال‌گر جایگزین. تماس واقعی با موتور آزموده نشد. گام ۵ انجام شد: کانفیگ هر کاربر روی موتور (`studio_config.dart`، `studio_config_ops.dart`، `studio_configs_screen.dart`): ساخت کانفیگ از شکل و اثر انگشت، اعتبارنامهٔ تازه، هش SHA-224 برای Trojan، مسیر ریشه برای کانفیگ نخست، کپی لینک از الگو و میزبان خود نصب، عوض کردن اعتبارنامه و حذف + ۱۲ تست. تماس واقعی با موتور آزموده نشد. تمام شد. | — |
| ۱۲ | OpenVPN | ۱۶ فایل | انجام شد: `openvpn_profile.dart` (خواندن `.ovpn` و بررسی `remote`) + `openvpn_service.dart` + `openvpn_screen.dart` + `OpenVpnHost.kt` (کتابخانهٔ `io.github.tim06:openvpn` 1.1.3؛ تونل در پردازهٔ `:openvpn`) + کپی AAR و وابستگی‌ها در گردش‌کار + مقصد `openvpn` + ۱۰ تست. پروفایل با نام کاربری و رمز پشتیبانی نمی‌شود. اتصال واقعی آزموده نشده. | زیاد |
| ۱۳ | Amnezia | ۱۵ فایل | انجام شد: `amnezia_profile.dart` (خواندن و بررسی کانفیگ و پارامترهای پنهان‌سازی) + `amnezia_service.dart` (پل کانال) + `amnezia_screen.dart` + `AmneziaService.kt` (تونل در پردازهٔ `:awg` با کتابخانهٔ `amneziawg-android` 2.1.13) + کپی AAR و وابستگی‌ها و سرویس‌های Manifest در گردش‌کار + مقصد `amnezia` + ۹ تست. اتصال واقعی روی گوشی آزموده نشده. | زیاد |
| ۱۴ | VPngate | ۱۱ فایل | انجام شد: `vpngate.dart` (خواندن CSV، چهار مسیر دریافت، ذخیره روی گوشی، فهرست همراه برنامه، تأخیر TCP، ساخت رله روی حساب کلادفلر کاربر) + `vpngate_screen.dart` (جستجو، تست تأخیر، اتصال با هستهٔ OpenVPN) + مقصد `vpngate` + دارایی‌های CSV و ورکر + ۱۰ تست. VPN Gate خودش SoftEther دارد؛ این پیاده‌سازی با OpenVPN وصل می‌شود. اتصال واقعی آزموده نشده. | زیاد |
| ۱۵ | URnetwork | ۱ فایل | انجام شد: `android-extra/jniLibs/arm64-v8a/liburnetwork.so` (۴۸ مگابایت، MPL-2.0، ساخته‌شده از سورس قفل‌شده) + `UrnetworkService.kt` (پردازهٔ فرزند: ساخت حساب و SOCKS محلی) + `urnetwork_service.dart` (اتصال با Xray از همان SOCKS) + `urnetwork_screen.dart` + مقصد `urnetwork` + ۴ تست. اتصال واقعی آزموده نشده. | زیاد |
| ۱۶ | اشتراک LAN | ۳ فایل | پروکسی محلی + PAC در اندروید. | متوسط |
| ۱۷ | گره (پیام‌رسان) | فورک تلگرام + هستهٔ Rust | پروژه‌ای در اندازهٔ یک برنامهٔ جدا. | بسیار زیاد |

## MAE — گام ۱ انجام شد

- `app/assets/mae/services.json` — همان فهرست ۱۹ سرویس MLM (نسخهٔ ۷).
- `app/lib/models/mae_service.dart` — خواندن سرویس، اشاره‌ها، آزمون‌ها، تطبیق دامنه و زیردامنه، `CIDR` نسخهٔ ۴.
- `app/lib/services/mae_registry.dart` — بارگذاری از دارایی و یافتن سرویس یک میزبان یا نشانی.
- `app/lib/services/mae_policy.dart` — `RouteScorer`، `CircuitBreaker` و `RouteMetrics` با همان وزن‌های MLM.
- `app/lib/services/mae_rules.dart` — ساخت قاعده‌های مسیریابی Xray و تزریق آن‌ها به کانفیگ.
- `app/lib/screens/mae_screen.dart` — فهرست، جست‌وجو، بررسی دامنه، جزئیات سرویس، ساخت و کپی قاعده‌ها.
- مقصد `mae` در برد. ۲۳ تست تازه.

## MAE — گام ۲ انجام شد

- `app/lib/services/mae_probe.dart` — سنجش واقعی هر سرویس: مسیر مستقیم با TLS (و تشخیص امضای «کشور شما»)، و مسیر تونل با `CONNECT` روی SOCKS محلی. چهار حالت: جواب داد، محدودیت کشوری، بی‌جواب، پاسخ ناشناس.
- `app/lib/services/mae_store.dart` — ذخیرهٔ نتیجه در `SharedPreferences` کلید `mae_probe_v1`؛ سنجش تازه روی نتیجهٔ قبلی می‌نشیند (جمع شمارش، میانگین متحرک زمان). کلید `mae_apply_rules` کلید روشن/خاموش اعمال قاعده‌ها.
- `app/lib/services/mae_router.dart` — نتیجه → نامزد مسیر → `RouteScorer` → قاعده. بدون سنجش هیچ قاعده‌ای ساخته نمی‌شود. سرویس فیلترشده یا نیازمند خروجی خارج هرگز قاعدهٔ `direct` نمی‌گیرد.
- `mae_screen.dart` — دکمهٔ «سنجش همهٔ سرویس‌ها»، نمایش نتیجهٔ هر مسیر در فهرست و صفحهٔ جزئیات، و کلید «اعمال قاعده‌ها هنگام اتصال» (پیش‌فرض خاموش).
- `V2RayEngine.startConfig` — اگر کلید روشن باشد و اتصال از یک سرور باشد، قاعده‌ها پیش از شروع به کانفیگ اضافه می‌شوند. خطای MAE جلوی اتصال را نمی‌گیرد. ۱۳ تست تازه.

مانده: سنجش تونل فقط بازشدن TCP را می‌گوید، نه محتوای صفحه (TLS روی SOCKS در Dart پیاده نشده)؛ کشور خروجی تونل سنجیده نمی‌شود. هیچ‌کدام روی گوشی واقعی آزموده نشده‌اند.

## Config Studio — گام ۳ انجام شد

- `app/assets/mlm_worker.js` — همان موتور MLM (ساخت ۲۴، ۶۲۲ کیلوبایت) که برنامهٔ اندروید می‌فرستاد؛ در `pubspec.yaml` اعلام شد.
- `app/lib/services/studio_naming.dart` — نام اسکریپت و دیتابیس از شناسهٔ حساب (فهرست پیشوند یخ‌زده)، تشخیص نام قدیمی `-mlm`، پارهٔ مسیر تصادفی، SHA-256.
- `app/lib/services/studio_engine.dart` — `scan` (فهرست ورکرها، بایندینگ D1 و مسیر، سنجش `/v1/health` و نشانهٔ پنل قدیمی)، `install` (نگهبان نسخه، زیردامنه، دیتابیس D1 یا ساختنش، آپلود با مهاجرت Durable Object و فرو افتادن به نصب بی‌محدودیت، روشن کردن آدرس، نوشتن راز bootstrap، گرفتن کلید با پنج کوشش، بازنشستن کلید قبلی)، `StudioEngineStore` با کلید `studio_engine_v1`.
- `cf_api.dart` — `workers`، `existingSubdomain`، `scriptSettings`، `putSecret`، `d1Databases`، `createD1`، `putWorkerRaw`.
- `config_studio_screen.dart` — بخش «موتور»: انتخاب حساب کلادفلر، نصب یا تعمیر، درصد و گام، آدرس و ساخت و وضعیت محدودیت دستگاه.
- تست: نام‌ها، تشخیص نام قدیمی، شمارهٔ ساخت از اسکریپت، تکه‌تکه‌کردن کلید، جدول مهاجرت، رفت‌وبرگشت JSON، و بودن موتور در دارایی‌ها.

آزموده نشد: هیچ استقراری روی حساب کلادفلر واقعی انجام نشد؛ ورکر آپلود نشد، Durable Object ساخته نشد، bootstrap و کلید آزموده نشد. صفحه باز و دیده نشد.

## Config Studio — گام ۴ انجام شد

- `app/lib/models/studio_user.dart` — کاربر، سیاست، مصرف، وضعیت، دلیل ایستادن، روزهای باقی‌مانده، بدنهٔ `policy` برای create و patch (با پاک کردن صریح سقف)، داشبورد و لینک اشتراک. صفر روی سیم یعنی «هرگز» و در مدل `null` است.
- `app/lib/services/studio_client.dart` — گفت‌وگو با `/v1` یک نصب: فهرست و ساخت و تمدید و خاموش/روشن و حذف کاربر، خواندن و چرخاندن لینک اشتراک، داشبورد. خطا با کد پایدار موتور برمی‌گردد (`username_taken`، `network`). انتقال‌گر قابل جایگزینی برای آزمون.
- `app/lib/screens/studio_users_screen.dart` — خلاصهٔ نصب، جست‌وجو، فهرست با «مصرف از سقف · روز باقی‌مانده · وضعیت»، ساخت کاربر، و برگهٔ کارها (کپی لینک، ۳۰ روز، ۱۰ گیگابایت، خاموش/روشن، حذف با تأیید).
- `config_studio_screen.dart` — ردیف «کاربران این نصب» وقتی موتور نصب است.
- تست: نگاشت کاربر، صفر یعنی هرگز، رد کاربر بی‌شناسه، ترتیب دلیل ایستادن، بدنهٔ سیاست و پاک کردن سقف، مسیر و سرصفحهٔ کلید، کد خطای موتور، خطای شبکه، تمدید، حذف، و خواندن بایت‌ها.

آزموده نشد: هیچ تماسی با موتور واقعی انجام نشد. صفحه باز و دیده نشد.

## Config Studio — گام ۵ انجام شد

- `app/lib/models/studio_config.dart` — یک کانفیگ روی موتور: پروتکل یک‌حرفی، ترابری، اعتبارنامه، الگو، مسیر، کشور خروجی.
- `app/lib/services/studio_config_ops.dart` — اعتبارنامهٔ تازه (UUID برای VLESS، ۳۲ نویسهٔ هگز برای Trojan)، هش SHA-224 برای Trojan (Workers این هش را ندارد)، مسیر `u/…` برای کانفیگ‌های بعد از اولی، ساخت الگو با `StudioTemplates`، و پر کردن لینک با شش جای‌نگهدار و میزبان خود نصب.
- `app/lib/services/studio_client.dart` — فهرست، ساخت، عوض کردن اعتبارنامه و حذف کانفیگ (`/users/{id}/configs`، `/configs`، `/configs/{id}:rotate`).
- `app/lib/screens/studio_configs_screen.dart` — فهرست کانفیگ‌های یک کاربر، ساخت کانفیگ (شکل و اثر انگشت)، کپی لینک، اعتبارنامهٔ تازه، حذف با تأیید.
- `studio_users_screen.dart` — ردیف «کانفیگ‌ها» در برگهٔ هر کاربر.
- تست: UUID و هگز، بردار SHA-224، مسیر، خواندن لینک ساخته‌شده با `LinkParser`، مسیر ریشه، XHTTP با `packet-up`، نگاشت کانفیگ، و بدنهٔ ساخت در کلاینت.

آزموده نشد: هیچ تماسی با موتور واقعی انجام نشد. صفحه باز و دیده نشد.

## Config Studio — گام ۶ انجام شد

- `app/lib/models/studio_exit.dart` — یک خروجی: کشور، نشانی، وضعیت، نشانی خروجی، تأخیر، زمان آزمون.
- `app/lib/services/studio_client.dart` — فهرست، افزودن دسته‌ای، وارد کردن از نشانی، وصله، حذف و آزمودن خروجی (`/exits`، `/exits:import`، `/exits/{id}:test`).
- `app/lib/screens/studio_exits_screen.dart` — فهرست، افزودن چند نشانی با کشور، وارد کردن فهرست، آزمودن، روشن/خاموش، حذف.
- `config_studio_screen.dart` — ردیف «خروجیها» وقتی موتور نصب است.

آزموده نشد: هیچ تماسی با موتور واقعی انجام نشد. صفحه باز و دیده نشد.

## Config Studio — گام ۷ انجام شد

- `app/lib/models/studio_plan.dart` — بسته: نام، حجم، مدت، انقضا، بازنشانی، محدودیتها، قالب.
- `app/lib/models/studio_template.dart` — قالب کانفیگ: پروتکل، ترابری، اثر انگشت، ALPN، مسیر خودش، نقاط.
- `app/lib/services/studio_client.dart` — فهرست/ذخیره/بایگانی/شمارش/اعمال بسته و قالب.
- `studio_plans_screen.dart`، `studio_plan_edit_screen.dart`، `studio_templates_screen.dart`، `studio_template_edit_screen.dart`.
- `config_studio_screen.dart` — ردیف «بسته‌ها» و «قالب‌ها» وقتی موتور نصب است.
- تست: نگاشت بسته و قالب.

آزموده نشد: هیچ تماسی با موتور واقعی انجام نشد. صفحه باز و دیده نشد.

## نکته‌های مهم

- موتورهای ۱۲ تا ۱۵ بدون کتابخانهٔ native کار نمی‌کنند. وضعیت هر کتابخانه در
  `THIRD_PARTY_NATIVE.md` است: Amnezia و OpenVPN و URnetwork آماده‌اند، WSNet
  منتشر نشده.
- ساخت APK در `.github/workflows/build-apk.yml` انجام می‌شود: پروژهٔ اندروید با
  `flutter create` ساخته می‌شود و `android-extra/kotlin`، `jniLibs` و `res` در آن
  کپی می‌شوند. پوشهٔ `android-extra/libs` باید در همان گردش‌کار کپی شود.
- هر موتور پس از کدنویسی باید روی گوشی واقعی آزموده شود؛ شبیه‌ساز جای تست تونل
  را نمی‌گیرد.
- مجوز MLM، GPL-3.0 با الزام ذکر منبع mlmvpn است. با افزودن کد آن، این شرط شامل
  Hasan هم می‌شود.
