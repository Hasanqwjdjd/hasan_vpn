import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'mae_probe.dart';

/// ذخیرهٔ نتیجهٔ سنجش‌ها روی گوشی.
///
/// کلیدها `\<serviceId>|\<route>` هستند. سنجش تازه روی نتیجهٔ قبلی می‌نشیند،
/// تا یک شکست گذرا همهٔ دانش را پاک نکند.
class MaeStore {
  MaeStore._();

  static const String probeKey = 'mae_probe_v1';
  static const String applyKey = 'mae_apply_rules';

  /// متن ذخیره‌شده را به جدول نتیجه برمی‌گرداند. متن خراب، جدول خالی می‌دهد.
  static Map<String, MaeProbeResult> decode(String? raw) {
    if (raw == null || raw.isEmpty) return <String, MaeProbeResult>{};
    try {
      final root = jsonDecode(raw);
      if (root is! List) return <String, MaeProbeResult>{};
      final out = <String, MaeProbeResult>{};
      for (final item in root) {
        if (item is! Map) continue;
        final result = MaeProbeResult.fromJson(item.cast<String, dynamic>());
        if (result.serviceId.isEmpty) continue;
        out[key(result.serviceId, result.route)] = result;
      }
      return out;
    } catch (_) {
      return <String, MaeProbeResult>{};
    }
  }

  static String encode(Map<String, MaeProbeResult> results) => jsonEncode(
        <Map<String, dynamic>>[
          for (final result in results.values) result.toJson(),
        ],
      );

  static String key(String serviceId, String route) => '$serviceId|$route';

  static Future<Map<String, MaeProbeResult>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return decode(prefs.getString(probeKey));
  }

  /// نتیجه‌های تازه را می‌آمیزد و ذخیره می‌کند. جدول آميخته را برمی‌گرداند.
  static Future<Map<String, MaeProbeResult>> save(
      Iterable<MaeProbeResult> fresh) async {
    final prefs = await SharedPreferences.getInstance();
    final merged = decode(prefs.getString(probeKey));
    for (final result in fresh) {
      final k = key(result.serviceId, result.route);
      final older = merged[k];
      merged[k] = older == null ? result : result.merge(older);
    }
    await prefs.setString(probeKey, encode(merged));
    return merged;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(probeKey);
  }

  /// آیا MAE قاعده‌هایش را هنگام اتصال به کانفیگ تونل اضافه کند؟
  static Future<bool> applyEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(applyKey) ?? false;
  }

  static Future<void> setApplyEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(applyKey, value);
  }
}
