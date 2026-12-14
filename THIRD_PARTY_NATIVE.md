# کتابخانه‌های native برای موتورهای باقی‌مانده

این فایل می‌گوید هر موتور به چه کتابخانه‌ای نیاز دارد، آن را از کجا آوردم و چه چیزی
هنوز کم است.

## آماده و در مخزن

### AmneziaWG (`amneziawg-android`)

- فایل: `android-extra/libs/amneziawg-android-2.1.13.aar`
- منبع: Maven Central، `com.zaneschepke:amneziawg-android:2.1.13`
- مخزن: https://github.com/zaneschepke/amneziawg-android
- مجوز: Apache-2.0
- SHA-256: `995f5329b94c29a5611026dbf827eab1f77614ab06382a56dd76e704a64d879a`
- درون فایل: `classes.jar` با کلاس‌های `org.amnezia.awg.backend.GoBackend` و
  `AbstractBackend$VpnService`، و برای هر ABI سه کتابخانه: `libam-go.so`،
  `libam.so`، `libam-quick.so`.
- همان کتابخانه‌ای است که MLM در `app/build.gradle` خط ۲۹۷ صدا می‌زند.

## دریافت شد ولی استفاده نشد

### OpenVPN

دو کتابخانهٔ آمادهٔ `ics-openvpn` 0.7.69 را گرفتم و بررسی کردم. استفاده نکردم:

- `libovpn3.so` آن فقط پل SWIG برای کلاس‌های `net.openvpn.ovpn3` را صادر می‌کند.
- کد اندروید MLM رابط خودش را می‌خواهد: کتابخانه‌ای به نام `libmlmopenvpn.so` با
  تابع `apiVersion()` که باید ۱ برگرداند (`OpenVpnNative.kt`).
- آن کتابخانه در مخزن MLM نیست و باید از سورس ساخته شود
  (`app/src/main/cpp/openvpn` هم در مخزن نیست).

نسخه‌های قفل‌شدهٔ سورس در `mlm/third_party/openvpn3/source-lock.json` است:

| بخش | نسخه | مجوز |
|---|---|---|
| OpenVPN 3 | `2986b58108726a7aff278a50caa0cff9c4cdf943` | MPL-2.0 |
| Mbed TLS | 3.6.7 | Apache-2.0 یا GPL-2.0-or-later |
| Asio | 1.30.2 | BSL-1.0 |
| LZ4 | 1.10.0 | BSD-2-Clause |
| fmt | 11.1.4 | MIT |

برای ساخت به Android NDK و یک پوشهٔ `cpp/` نیاز است که در این مخزن نیست.

### URnetwork

برنامهٔ Go آن کامل در `mlm/third_party/urnetwork-core` هست و با Go 1.26 ساخته
می‌شود (`CGO_ENABLED=0 GOOS=android GOARCH=arm64`). خروجی حدود ۴۸ مگابایت
(`liburnetwork.so`) و فقط arm64.

در این محیط ساخته نشد، چون Go نصب نیست و مخزن‌های قفل‌شده باید کنار هم کلون شوند.
دستور ساخت در همان پوشه، `build.sh`، هست.

### Windscribe (WSNet)

کتابخانهٔ `WSNet` بسته است و روی Maven یا GitHub منتشر نشده. دریافت نشد.

## چه چیزی هنوز کم است

پوشهٔ اندروید برنامهٔ Flutter (با `build.gradle` و `jniLibs`) در این مخزن نیست؛
`app/` فقط Dart و دارایی‌ها دارد و `app/plugins/` هم در `.gitignore` است. پس
کتابخانه‌ها را در `android-extra/` گذاشتم تا هنگام ساخت پروژهٔ اندروید اضافه شوند:

```gradle
dependencies {
    implementation files('libs/amneziawg-android-2.1.13.aar')
}
```

کتابخانه به این وابستگی‌های خودش هم نیاز دارد: `androidx.collection`،
`com.zaneschepke:hevtunnel`، `androidx.annotation`، `com.getkeepsafe.relinker`،
`okhttp` و `okhttp-dnsoverhttps` نسخهٔ ۵.۱.۰، و `com.github.seancfoley:ipaddress`.

هیچ‌کدام از این‌ها اینجا کامپایل یا روی گوشی آزموده نشده‌اند.
