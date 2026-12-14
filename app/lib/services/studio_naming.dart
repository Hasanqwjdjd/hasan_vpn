import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// نام چیزی که Config Studio روی کلادفلر می‌سازد — و راه شناختنش.
///
/// پورت `data/studio/StudioNaming.kt`. نام اسکریپت **از شناسهٔ حساب حساب
/// می‌شود، نه از ذخیرهٔ گوشی**. نام تصادفی که فقط در URL ذخیره‌شده پیدا می‌شد
/// باعث می‌شد گوشی دوم نام تازه بسازد و ورکر دوم کنار اولی بالا بیاید. نامی که
/// هر گوشی از حساب می‌سازد این خرابی را ندارد.
class StudioNaming {
  StudioNaming._();

  /// تگ مهاجرت Durable Object. فقط با تغییر کلاس‌ها جابه‌جا می‌شود، نه با شمارهٔ
  /// ساخت.
  static const String doTag = 'v1';

  /// **یخ‌زده. تغییر نده، ترتیب را عوض نکن، چیزی اضافه نکن.**
  ///
  /// پیشوند از هش شناسهٔ حساب در این فهرست انتخاب می‌شود. تغییر فهرست یعنی نام
  /// حسابی که نصب دارد عوض می‌شود، و جست‌وجو دیگر ورکر موجود را پیدا نمی‌کند.
  static const List<String> prefixes = <String>[
    'app-core',
    'edge-relay',
    'main-thunder',
    'cloud-sync',
    'data-stream',
    'net-bridge',
    'api-hub',
    'web-flow',
    'fast-route',
    'smart-gate',
    'node-link',
    'micro-svc',
    'auto-scale',
    'load-bal',
    'cdn-edge',
    'cache-opt',
    'log-svc',
    'auth-api',
    'user-svc',
    'task-run',
    'event-bus',
    'msg-queue',
    'file-io',
    'db-proxy',
  ];

  static const String _nameSalt = 'cs.v1.name';
  static const String _dbSalt = 'cs.v1.db';

  /// نام اسکریپت این حساب. بدون نام محصول، تا در دامنهٔ عمومی دیده نشود.
  static String scriptName(String accountId) {
    final h = _sha256(_nameSalt + accountId);
    final prefix = prefixes[h[0] % prefixes.length];
    return '$prefix-${_hex(h, 1, 4)}';
  }

  /// نام دیتابیس D1 برای نصب تازه.
  static String databaseName(String accountId) => 'cs_${_hex(_sha256(_dbSalt + accountId), 0, 5)}';

  /// نام‌هایی که نصب پیش از [scriptName] داشته است. فقط یک **نامزد**: همان
  /// حساب BPB و EDG و Nahan هم دارد و پذیرفتن یکی از آن‌ها و سپس آپلود رویش
  /// موتور دیگری را از بین می‌برد.
  static bool isLegacyScriptName(String name) =>
      name.toLowerCase().endsWith('-mlm');

  /// نام دیتابیسی که هر دو دوره استفاده کرده‌اند.
  static bool isStudioDatabaseName(String name) {
    final n = name.toLowerCase();
    return n.startsWith('mlm_db_') || n.startsWith('cs_');
  }

  /// پارهٔ مسیر تصادفی که API پشتش پنهان می‌شود، یک‌بار در هر نصب ساخته
  /// می‌شود. از حساب حساب نمی‌شود: چیزی لازم ندارد که بیرون از گوشی بازسازی شود.
  static String newApiRoute() => randomHex(8);

  static String randomHex(int bytes) {
    final rnd = Random.secure();
    return List<int>.generate(bytes, (_) => rnd.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static String sha256Hex(String s) => _sha256(s).map(_byte).join();

  static List<int> _sha256(String s) =>
      sha256.convert(utf8.encode(s)).bytes;

  static String _byte(int b) => b.toRadixString(16).padLeft(2, '0');

  static String _hex(List<int> bytes, int from, int len) {
    final sb = StringBuffer();
    final end = min(from + len, bytes.length);
    for (var i = from; i < end; i++) {
      sb.write(_byte(bytes[i]));
    }
    return sb.toString();
  }
}
