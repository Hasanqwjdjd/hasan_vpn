# کتابخانه‌های native برای موتورهای باقی‌مانده

این فایل می‌گوید هر موتور به چه کتابخانه‌ای نیاز دارد، آن را از کدام مخزن گرفتم،
و چه چیزی هنوز کم است.

فایل‌ها در `android-extra/libs/` هستند. ساخت APK در
`.github/workflows/build-apk.yml` پروژهٔ اندروید را با `flutter create` می‌سازد و
`android-extra/kotlin`، `android-extra/jniLibs` و `android-extra/res` را در آن
کپی می‌کند. پوشهٔ `libs` امروز فقط با `fileTree` خوانده می‌شود؛ کپی از
`android-extra/libs` هنوز در گردش‌کار نیست (پایین نوشته شده).

## ۱. AmneziaWG — `amneziawg-android-2.1.13.aar`

- منبع: Maven Central، `com.zaneschepke:amneziawg-android:2.1.13`
- مخزن: https://github.com/zaneschepke/amneziawg-android
- مجوز: Apache-2.0
- SHA-256: `995f5329b94c29a5611026dbf827eab1f77614ab06382a56dd76e704a64d879a`
- درون فایل: `classes.jar` با `org.amnezia.awg.backend.GoBackend` و
  `AbstractBackend$VpnService`، و برای هر ABI سه کتابخانه: `libam-go.so`،
  `libam.so`، `libam-quick.so`.
- همان کتابخانه‌ای است که MLM در `mlm/app/build.gradle` خط ۲۹۷ صدا می‌زند.
- وابستگی‌های خودش: `androidx.collection:1.5.0`،
  `com.zaneschepke:hevtunnel:1.0.1`، `androidx.annotation:1.9.1`،
  `com.getkeepsafe.relinker:1.4.5`، `okhttp:5.1.0`،
  `okhttp-dnsoverhttps:5.1.0`، `com.github.seancfoley:ipaddress:5.5.1`.

## ۲. OpenVPN — `openvpn-1.1.3.aar`

- منبع: Maven Central، `io.github.tim06:openvpn:1.1.3`
- مخزن: https://github.com/tim06/VPNProtocols
- مجوز: Apache-2.0
- SHA-256: `a7c590f36cda78cd7ee0a2c44eeaa6b7b91e6290c9e416668b7e4c0c0c5a8322`
- درون فایل: `classes.jar` با کلاس‌های `com.tim.openvpn.*` (از جمله
  `OpenVPNConfigParser`، پردازش‌گرهای پیام، `VpnStatus`)، `libovpn3.so` برای
  arm64-v8a، armeabi-v7a و x86، و یک باینری کمکی `pie_openvpn.*` برای هر ABI.
- وابستگی‌های خودش: `io.github.tim06:basevpnprotocols:1.1.0`،
  `io.github.tim06:vpnprotocolsnotification:1.1.0`، `kotlin-stdlib:1.9.24`.

این کتابخانهٔ کامل OpenVPN اندروید است و به جای دو کتابخانهٔ خام `ics-openvpn`
که قبلاً گرفتم استفاده می‌شود. آن دو با رابط کد MLM (`libmlmopenvpn.so` با
`apiVersion()==1`) هم‌خوان نبودند. رابط MLM در مخزن نیست و ساختش به NDK و
سورس `cpp/openvpn` نیاز دارد؛ نسخه‌های قفل‌شدهٔ سورس در
`mlm/third_party/openvpn3/source-lock.json` است.

## ۳. URnetwork — `liburnetwork-arm64.so`

از سورس خود URnetwork ساخته شد، نه از APK کسی.

| بخش | مخزن | کامیت |
|---|---|---|
| برنامهٔ ما | `mlm/third_party/urnetwork-core` | همان فایل‌های مخزن |
| sdk | https://github.com/urnetwork/sdk | `a9197cdc58535131442ee683b1dc32096f0245aa` |
| connect | https://github.com/urnetwork/connect | `3514941067d8939b6d661ff9875aa773e97b259b` |
| glog | https://github.com/urnetwork/glog | `fe810311aa908259ff133ce502bbf0618dd46a0c` |
| goidenticons | https://github.com/urnetwork/goidenticons | `e94d63579c6b9031d8e110d75cb1f0a9d15ea30a` |
| gvisor | https://github.com/urnetwork/gvisor | `c0783dba2eeff7b79692a7f122ffee5f8bd837c1` |

- مجوز: MPL-2.0
- SHA-256: `01a51a2da9af61593575911de5ca44e202fca7cb3006a1cfdbc4cecc78d0c209`
- اندازه: ۴۸ مگابایت، فقط arm64.
- ساخت: Go 1.26.5، `CGO_ENABLED=0 GOOS=android GOARCH=arm64 go build -trimpath -ldflags "-s -w -checklinkname=0"`.
- بررسی: `file` می‌گوید ELF 64-bit ARM aarch64، برای `/system/bin/linker64`.
  همان سورس برای لینوکس amd64 هم ساخته شد و اجرا شد؛ فهرست گزینه‌هایش
  (`-create`، `-restore`، `-api`، `-socks`، `-tun-sock`، `-control`) درست
  آمد.

## ۴. Windscribe (WSNet) — دریافت نشد

- مخزن‌ها باز هستند: https://github.com/windscribe/wsnet (زبان C++، GPL-2.0) و
  https://github.com/windscribe/Android-App (GPL-2.0).
- نسخهٔ wsnet: 1.4.8. هیچ فایل ساخته‌شده‌ای در release‌ها نیست.
- ساختنش به Android NDK و CMake نیاز دارد که در این ماشین نیست. کتابخانه‌ای هم
  روی Maven نیست.

## وضعیت اتصال

### Amnezia — وصل شد

- گردش‌کار `build-apk.yml` فایل `amneziawg-android-2.1.13.aar` را با هش ثابت به
  `build_src/android/app/libs` کپی می‌کند و هفت وابستگی AAR را در
  `dependencies` می‌نویسد.
- `AmneziaService.kt` تونل را در پردازهٔ `:awg` بالا می‌آورد؛ Manifest هم سرویس
  ما و هم `org.amnezia.awg.backend.AbstractBackend$VpnService` را در همان
  پردازه ثبت می‌کند.
- سمت Dart: `amnezia_service.dart` (کانال) و `amnezia_screen.dart` (مقصد
  `amnezia`).
- روی گوشی آزموده نشده است.

### OpenVPN — وصل شد

- گردش‌کار AAR را با هش ثابت کپی می‌کند و هشت وابستگی‌اش را می‌نویسد.
- `OpenVpnHost.kt` متن کامل کانفیگ را به `OpenVPNService.startService` می‌دهد و
  با `OpenVPNConnection` وضعیت را می‌گیرد و قطع می‌کند. Manifest سرویس از خود
  AAR می‌آید؛ سرویس در پردازهٔ `:openvpn` است و `BIND_VPN_SERVICE` دارد.
- سمت Dart: `openvpn_service.dart` و `openvpn_screen.dart` (مقصد `openvpn`).
- محدودیت: پروفایل با نام کاربری و رمز کار نمی‌کند (کتابخانه جایی برای رمز
  ندارد)؛ در Dart رد می‌شود.
- روی گوشی آزموده نشده است.

### URnetwork — وصل شد

- فایل به `android-extra/jniLibs/arm64-v8a/liburnetwork.so` رفت؛ گردش‌کار
  `jniLibs` را در پروژهٔ اندروید کپی می‌کند.
- `UrnetworkService.kt` آن را پردازهٔ فرزند اجرا می‌کند: `-create` برای ساخت
  حساب (عبارت بازیابی برمی‌گردد) و `-socks 127.0.0.1:<port> -control` برای
  اجرای دستگاه.
- سمت Dart: `urnetwork_service.dart` هسته را بالا می‌آورد، منتظر SOCKS
  می‌ماند، یک درخواست واقعی از آن می‌فرستد، بعد Xray را روی همان SOCKS وصل
  می‌کند. `urnetwork_screen.dart` صفحه و عبارت بازیابی است.
- روی گوشی آزموده نشده است.

از این‌ها فقط Dart با `flutter analyze` و تست‌ها آزموده شد؛ هیچ کد کاتلین
کامپایل یا روی گوشی اجرا نشد.
