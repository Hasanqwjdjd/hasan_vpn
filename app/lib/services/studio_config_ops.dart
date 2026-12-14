import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../models/studio_config.dart';
import '../models/studio_draft.dart';
import '../models/studio_spec.dart';
import 'studio_templates.dart';

/// اعتبارنامه‌ها، مسیرها و لینک یک کانفیگ.
///
/// پورت `StudioCredentials.kt` و `StudioCombine.renderConfig`.
class StudioConfigOps {
  StudioConfigOps._();

  static final Random _rnd = Random.secure();

  /// چیزی که کلاینت کاربر نشان می‌دهد.
  ///
  /// VLESS شناسهٔ UUID را خودش می‌فرستد. Trojan هش SHA-224 رمز را می‌فرستد و
  /// رمز را نه؛ Workers این هش را ندارد، پس اینجا حساب می‌شود.
  static String newCredential(ConfigShape shape) {
    if (shape.protocol == ProtocolType.vless ||
        shape.protocol == ProtocolType.vmess) {
      return _uuid();
    }
    return _hex(16);
  }

  /// چیزی که موتور باید اعتبارنامه را با آن بسنجد، یا `null` وقتی خودِ
  /// اعتبارنامه فرستاده می‌شود.
  static String? authHash(ProtocolType protocol, String credential) =>
      protocol == ProtocolType.trojan
          ? sha224.convert(utf8.encode(credential)).toString()
          : null;

  /// مسیر این کانفیگ، یا `null` برای ریشه.
  ///
  /// ریشه پاسخ واقعی است، نه فراموشی: کانفیگ نخست هر کس روی `/` جواب می‌دهد،
  /// چون کلاینتی که مسیر تنظیم‌شده ندارد همین را می‌خواهد. هر کانفیگ بعدی
  /// مسیر خودش را می‌گیرد تا بدون دست زدن به اولی باطل شود.
  static String? routeKey({required bool supportsRouteKey, required String typed}) {
    if (!supportsRouteKey) return null;
    final clean = typed.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (clean.isNotEmpty) return clean;
    return 'u/${_hex(6)}';
  }

  /// الگوی کانفیگ برای یک کاربر.
  ///
  /// XHTTP اعتبارنامهٔ جدا نمی‌پذیرد؛ uuid کاربر را به کار می‌برد.
  static String templateFor({
    required ConfigShape shape,
    required ConfigFingerprint fingerprint,
    required bool useRootPath,
  }) =>
      StudioTemplates.templateFor(ConfigDraft(
        shape: shape,
        fingerprint: fingerprint,
        useRootPath: useRootPath,
      ));

  /// لینک یک کانفیگ، با میزبان خود نصب.
  ///
  /// میزبان نام خود نصب است، نه نشانی یک نقطهٔ اتصال: این لینک پایهٔ ساخت است
  /// و اگر از یک نقطهٔ اتصال شروع شود، نشانی آن در SNI می‌نشیند و دست‌دادن به
  /// نامی انجام می‌شود که کلادفلر جوابش نیست.
  static String? render(
    StudioConfigEntry config, {
    required String workerHost,
    required String username,
  }) {
    final template = config.uriTemplate;
    final credential = config.credential;
    if (template == null || credential == null || workerHost.isEmpty) {
      return null;
    }
    final path = config.routeKey == null ? '/' : '/${config.routeKey}';
    return StudioTemplates.render(
      template,
      credential: credential,
      host: workerHost,
      port: 443,
      sni: workerHost,
      path: path,
      remark: displayName(config, username),
    );
  }

  /// نامی که در فهرست سرورهای کاربر و در لینک دیده می‌شود.
  static String displayName(StudioConfigEntry config, String username) {
    final label = config.label;
    if (label == null || label.isEmpty) return username;
    return '$username · $label';
  }

  /// نام میزبان از آدرس ورکر.
  static String workerHost(String workerUrl) {
    final uri = Uri.tryParse(workerUrl);
    if (uri == null) return '';
    if (uri.host.isNotEmpty) return uri.host;
    // اگر کاربر آدرس را بدون `https://` نوشته باشد.
    final again = Uri.tryParse('https://$workerUrl');
    return again?.host ?? '';
  }

  static String _hex(int bytes) {
    final rnd = List<int>.generate(bytes, (_) => _rnd.nextInt(256));
    return rnd.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// UUID نسخهٔ ۴، تا کلاینتی که نسخه را بررسی می‌کند آن را بپذیرد.
  static String _uuid() {
    final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int from, int len) => b
        .sublist(from, from + len)
        .map((x) => x.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${h(0, 4)}-${h(4, 2)}-${h(6, 2)}-${h(8, 2)}-${h(10, 6)}';
  }
}
