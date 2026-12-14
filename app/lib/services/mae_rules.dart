import 'dart:convert';

import '../models/mae_service.dart';

/// قاعده‌های مسیریابی Xray برای سرویس‌های MAE.
///
/// قرارداد نام برچسب‌ها همان است که موتورهای برنامه می‌سازند:
/// `proxy` (تونل)، `direct` (مسیر عادی)، `block`.
class MaeRules {
  MaeRules._();

  /// یک قاعدهٔ دامنه برای هر سرویس. فقط TCP؛ UDP دست نمی‌خورد.
  static Map<String, dynamic> ruleFor(MaeService service, String outboundTag) {
    final domains = <String>{
      for (final d in service.domains) 'domain:$d',
      for (final d in service.bundle) 'domain:$d',
    };
    final rule = <String, dynamic>{
      'type': 'field',
      'network': 'tcp',
    };
    if (domains.isNotEmpty) rule['domain'] = domains.toList();
    final ips = [for (final ip in service.ipRanges) 'ip:$ip'];
    if (ips.isNotEmpty) {
      // ترافیکی که نام میزبان ندارد (MTProto، QUIC) با نشانی شناخته می‌شود.
      rule['network'] = 'tcp,udp';
      rule['ip'] = ips;
    }
    rule['outboundTag'] = outboundTag;
    return rule;
  }

  /// قاعده‌ها به ترتیب: مسدودها، بعد مستقیم‌ها. بقیه پیش‌فرض `proxy` می‌مانند.
  static List<Map<String, dynamic>> build({
    Iterable<MaeService> blocked = const <MaeService>[],
    Iterable<MaeService> direct = const <MaeService>[],
  }) =>
      <Map<String, dynamic>>[
        for (final s in blocked) ruleFor(s, 'block'),
        for (final s in direct) ruleFor(s, 'direct'),
      ];

  /// قاعده‌ها را به ابتدای `routing.rules` یک کانفیگ Xray اضافه می‌کند.
  /// کانفیگ نامعتبر یا بدون بخش routing را همان‌طور که هست برمی‌گرداند.
  static String inject(String configJson, List<Map<String, dynamic>> rules) {
    if (rules.isEmpty) return configJson;
    try {
      final root = jsonDecode(configJson);
      if (root is! Map) return configJson;
      final routing = (root['routing'] as Map?)?.cast<String, dynamic>();
      if (routing == null) return configJson;
      final existing =
          ((routing['rules'] as List?) ?? const <dynamic>[]).toList();
      routing['rules'] = <dynamic>[...rules, ...existing];
      return jsonEncode(root);
    } catch (_) {
      return configJson;
    }
  }

  /// برای نمایش: قاعده‌ها به‌صورت JSON خوانا.
  static String asJson(List<Map<String, dynamic>> rules) =>
      const JsonEncoder.withIndent('  ').convert(rules);
}
