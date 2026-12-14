import 'package:flutter/services.dart' show rootBundle;

import '../models/mae_service.dart';

/// فهرست سرویس‌های MAE، از دارایی `assets/mae/services.json`.
///
/// فقط داده است؛ چه چیزی روی این شبکه درست کار می‌کند را MAE در آزمون یاد
/// می‌گیرد، نه از این فایل.
class MaeRegistry {
  MaeRegistry._(this.services);

  final List<MaeService> services;
  static MaeRegistry? _instance;

  static const String assetPath = 'assets/mae/services.json';

  static MaeRegistry? get instance => _instance;

  static Future<MaeRegistry> load() async {
    if (_instance != null) return _instance!;
    final source = await rootBundle.loadString(assetPath);
    _instance = MaeRegistry._(MaeService.parseCatalog(source));
    return _instance!;
  }

  /// برای تست: فهرست از متن.
  static MaeRegistry fromSource(String source) =>
      _instance = MaeRegistry._(MaeService.parseCatalog(source));

  List<MaeService> get all => List<MaeService>.unmodifiable(services);

  MaeService? byId(String id) {
    for (final s in services) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// سرویسی که [host] مال آن است؛ بلندترین دامنه برنده است.
  MaeService? lookup(String host) {
    final normalized = normalizeDomain(host) ?? host.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    MaeService? best;
    var bestLength = 0;
    for (final s in services) {
      for (final d in s.domains) {
        if (normalizeDomain(d) != d) continue;
        if (domainMatches(normalized, d) && d.length > bestLength) {
          best = s;
          bestLength = d.length;
        }
      }
    }
    return best;
  }

  /// سرویسی که [ip] در بازه‌هایش است (فقط IPv4).
  MaeService? lookupIp(String ip) {
    for (final s in services) {
      if (s.ownsIp(ip)) return s;
    }
    return null;
  }

  /// سرویس‌هایی که ترافیکشان معمولاً فیلتر است.
  List<MaeService> get censored =>
      services.where((s) => s.hints.likelyCensored).toList();

  /// سرویس‌هایی که به خروجی بیرون از ایران نیاز دارند.
  List<MaeService> get foreignOnly => services
      .where((s) => s.hints.requiresForeign || s.hints.likelyGeoRestricted)
      .toList();
}
