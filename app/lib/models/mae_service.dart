import 'dart:convert';

/// یکی از سرویس‌های فهرست MAE، با آنچه از پیش درباره‌اش می‌دانیم.
enum FailMode { open, closed }

class ServiceHints {
  const ServiceHints({
    this.likelyCensored = false,
    this.likelyGeoRestricted = false,
    this.usesUdp = false,
    this.prefersQuic = false,
    this.affinitySensitive = false,
    this.heavy = false,
    this.usExit = false,
    this.failMode = FailMode.open,
    this.requiresForeign = false,
    this.clientChecks = const <String>[],
  });

  final bool likelyCensored;
  final bool likelyGeoRestricted;
  final bool usesUdp;
  final bool prefersQuic;
  final bool affinitySensitive;
  final bool heavy;
  final bool usExit;
  final FailMode failMode;
  final bool requiresForeign;
  final List<String> clientChecks;

  /// آیا سرویس به مسیر بیرون از ایران نیاز دارد؟
  bool get wantsForeign => requiresForeign || likelyGeoRestricted;

  /// آیا ترافیک مستقیم آن فیلتر می‌شود؟
  bool get wantsBypass => likelyCensored;
}

class ProbeSpec {
  const ProbeSpec({
    required this.url,
    this.geoSignatures = const <String>[],
    this.okSignatures = const <String>[],
    this.readBytes = 0,
  });

  final String url;
  final List<String> geoSignatures;
  final List<String> okSignatures;
  final int readBytes;

  factory ProbeSpec.fromJson(Map<String, dynamic> json) => ProbeSpec(
        url: json['url'] as String? ?? '',
        geoSignatures: _strings(json['geoSignatures']),
        okSignatures: _strings(json['okSignatures']),
        readBytes: (json['readBytes'] as num?)?.toInt() ?? 0,
      );
}

class MaeService {
  const MaeService({
    required this.id,
    required this.nameKey,
    required this.displayName,
    this.packages = const <String>[],
    this.domains = const <String>[],
    this.ipRanges = const <String>[],
    this.probes = const <ProbeSpec>[],
    this.hints = const ServiceHints(),
    this.bundle = const <String>[],
    this.custom = false,
  });

  final String id;
  final String nameKey;
  final String displayName;
  final List<String> packages;
  final List<String> domains;
  final List<String> ipRanges;
  final List<ProbeSpec> probes;
  final ServiceHints hints;

  /// دامنه‌های وابسته که باید از همان خروجی این سرویس بروند.
  final List<String> bundle;
  final bool custom;

  /// آیا [host] به این سرویس تعلق دارد؟ زیردامنه‌ها هم حساب می‌شوند.
  bool owns(String host) => domainMatchesAny(host, domains);

  /// آیا [ip] در یکی از بازه‌های سرویس است؟
  bool ownsIp(String ip) {
    for (final range in ipRanges) {
      if (cidrContains(range, ip)) return true;
    }
    return false;
  }

  factory MaeService.fromJson(Map<String, dynamic> json) {
    final hintsJson = (json['hints'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    return MaeService(
      id: json['id'] as String? ?? '',
      nameKey: json['nameKey'] as String? ?? json['id'] as String? ?? '',
      displayName:
          json['displayName'] as String? ?? json['id'] as String? ?? '',
      packages: _strings(json['packages']),
      domains: _strings(json['domains']),
      ipRanges: _strings(json['ipRanges']),
      bundle: _strings(json['bundle']),
      probes: ((json['probes'] as List?) ?? const <dynamic>[])
          .whereType<Map>()
          .map((p) => ProbeSpec.fromJson(p.cast<String, dynamic>()))
          .toList(),
      hints: ServiceHints(
        likelyCensored: hintsJson['likelyCensored'] == true,
        likelyGeoRestricted: hintsJson['likelyGeoRestricted'] == true,
        usesUdp: hintsJson['usesUdp'] == true,
        prefersQuic: hintsJson['prefersQuic'] == true,
        affinitySensitive: hintsJson['affinitySensitive'] == true,
        heavy: hintsJson['heavy'] == true,
        usExit: hintsJson['usExit'] == true,
        failMode:
            hintsJson['failMode'] == 'CLOSED' ? FailMode.closed : FailMode.open,
        requiresForeign: hintsJson['requiresForeign'] == true,
        clientChecks: _strings(hintsJson['clientChecks']),
      ),
    );
  }

  /// خواندن کل فایل فهرست (`{"services": [...]}`).
  static List<MaeService> parseCatalog(String source) {
    final root = jsonDecode(source);
    if (root is! Map) return const <MaeService>[];
    final list = (root['services'] as List?) ?? const <dynamic>[];
    return list
        .whereType<Map>()
        .map((s) => MaeService.fromJson(s.cast<String, dynamic>()))
        .where((s) => s.id.isNotEmpty)
        .toList();
  }
}

/// دامنه‌ای که کاربر می‌نویسد را به شکل ساده‌اش می‌آورد.
/// `https://Www.Example.com/path` → `example.com`. برای IPv4 و متن نامعتبر null.
String? normalizeDomain(String input) {
  var s = input.trim().toLowerCase();
  if (s.isEmpty || s.length > 253) return null;
  if (s.contains('://')) s = s.split('://').skip(1).join('://');
  s = s.split('/').first.split('?').first.split('#').first;
  s = s.split('@').last;
  s = s.split(':').first;
  while (s.endsWith('.')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.startsWith('www.')) s = s.substring(4);
  if (s.isEmpty) return null;
  final labels = s.split('.');
  if (labels.length < 2) return null;
  final labelRe = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$');
  for (final label in labels) {
    if (!labelRe.hasMatch(label)) return null;
  }
  if (labels.last.split('').every((c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57)) {
    return null;
  }
  return s;
}

/// آیا [host] برابر [domain] است یا زیردامنهٔ آن؟
bool domainMatches(String host, String domain) {
  final h = host.trim().toLowerCase();
  final d = domain.trim().toLowerCase();
  if (h.isEmpty || d.isEmpty) return false;
  return h == d || h.endsWith('.$d');
}

bool domainMatchesAny(String host, Iterable<String> domains) =>
    domains.any((d) => domainMatches(host, d));

/// `CIDR` ساده: فقط IPv4. برای IPv6 مقدار false برمی‌گرداند.
bool cidrContains(String cidr, String ip) {
  final parts = cidr.split('/');
  if (parts.length != 2) return false;
  final base = _ipv4ToInt(parts[0]);
  final value = _ipv4ToInt(ip);
  final bits = int.tryParse(parts[1]);
  if (base == null || value == null || bits == null || bits < 0 || bits > 32) {
    return false;
  }
  if (bits == 0) return true;
  final mask = bits == 32 ? 0xFFFFFFFF : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF;
  return (base & mask) == (value & mask);
}

int? _ipv4ToInt(String ip) {
  final parts = ip.trim().split('.');
  if (parts.length != 4) return null;
  var value = 0;
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return null;
    value = (value << 8) | n;
  }
  return value;
}

List<String> _strings(Object? value) {
  if (value is! List) return const <String>[];
  return value.whereType<String>().toList();
}
