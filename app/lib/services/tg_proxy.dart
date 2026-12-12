import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;

import '../models/cf_account.dart';
import 'cf_api.dart';

/// نتیجهٔ استقرار: نام میزبان ورکر و لینکی که تلگرام می‌پذیرد.
class TgProxyResult {
  final String script;
  final String host;
  final String secret;

  const TgProxyResult({
    required this.script,
    required this.host,
    required this.secret,
  });

  String get link => TgProxy.link(host, secret);
}

/// پروکسی وب تلگرام روی ورکر کلادفلر خود کاربر.
///
/// ورکر از `assets/tgproxy_worker.js` خوانده می‌شود؛ همان اسکریپت MLM.
/// تلگرام آندروید ۱۲٫۱۰+ و دسکتاپ ۷٫۱+ این نوع پروکسی را می‌شناسند:
/// `tg://webproxy?server=<host>&secret=<hex>`.
class TgProxy {
  TgProxy._();

  static const String script = 'hasan-tgproxy';
  static const String moduleName = 'worker.js';
  static const String _assetPath = 'assets/tgproxy_worker.js';

  /// ۱۶ بایت تصادفی به شکل ۳۲ رقم هگزا؛ همان چیزی که ورکر می‌خواهد.
  static String newSecret([Random? random]) {
    final rnd = random ?? Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  static String link(String host, String secret) =>
      'tg://webproxy?server=$host&secret=$secret';

  static String host(String script, String subdomain) =>
      '$script.$subdomain.workers.dev';

  /// آیا سکرت شکل درست دارد؟
  static bool isSecret(String s) {
    final t = s.trim().toLowerCase();
    final hex = RegExp(r'^[0-9a-f]{32}$');
    if (hex.hasMatch(t)) return true;
    final padded = RegExp(r'^dd[0-9a-f]{32}$');
    return padded.hasMatch(t);
  }

  /// لینک `tg://webproxy` را برای نمایش و کپی به متن ساده تبدیل می‌کند.
  static Map<String, String>? parseLink(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri == null || uri.scheme != 'tg' || uri.host != 'webproxy') return null;
    final server = uri.queryParameters['server'] ?? '';
    final secret = (uri.queryParameters['secret'] ?? '').toLowerCase();
    if (server.isEmpty || !isSecret(secret)) return null;
    return {'host': server, 'secret': secret};
  }

  static Future<String> loadWorkerScript() => rootBundle.loadString(_assetPath);

  /// ورکر را می‌گذارد، مسیر workers.dev را روشن می‌کند و لینک را برمی‌گرداند.
  /// [existing] اگر سکرت قبلی معلوم است، همان می‌ماند تا لینک‌های قدیمی نمیرند.
  static Future<TgProxyResult> deploy(
    CfApi api,
    CfAccount account, {
    String? existingSecret,
    String? subdomainFallback,
  }) async {
    final scriptText = await loadWorkerScript();
    final secret =
        (existingSecret != null && isSecret(existingSecret)) ? existingSecret : newSecret();
    final sub = await api.subdomain(
      account,
      fallback: subdomainFallback ?? 'hasan-${account.name.toLowerCase()}',
    );
    await api.putWorker(
      account,
      script,
      module: scriptText,
      moduleName: moduleName,
      secrets: {'PROXY_SECRET': secret},
      plain: {'MLM_TGP_ID': 'hasan-vpn'},
    );
    await api.enableRoute(account, script);
    return TgProxyResult(
      script: script,
      host: host(script, sub),
      secret: secret,
    );
  }

  static Future<void> remove(CfApi api, CfAccount account) =>
      api.deleteWorker(account, script);
}
