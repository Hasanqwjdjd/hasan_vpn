/// مدل کانفیگ Config Studio — همان تقسیم‌بندی MLM (`domain/Profiles.kt`).
///
/// هیچ فیلد مخصوص یک ترابری در این مدل نیست: هر ترابری گزینه‌هایش را در
/// نگاشت `settings` می‌گذارد، پس افزودن ترابری تازه فقط یک مقدار enum است.
enum ProtocolType {
  vless('vless'),
  trojan('trojan'),
  vmess('vmess'),
  shadowsocks('ss');

  const ProtocolType(this.wire);
  final String wire;

  static ProtocolType? from(String s) {
    final lower = s.toLowerCase();
    for (final p in ProtocolType.values) {
      if (p.wire == lower) return p;
    }
    return lower == 'shadowsocks' ? ProtocolType.shadowsocks : null;
  }
}

enum TransportType {
  ws('ws'),
  xhttp('xhttp'),
  grpc('grpc'),
  httpupgrade('httpupgrade'),
  tcp('tcp');

  const TransportType(this.wire);
  final String wire;

  static TransportType? from(String s) {
    final lower = s.toLowerCase();
    for (final t in TransportType.values) {
      if (t.wire == lower) return t;
    }
    return null;
  }
}

enum SecurityType {
  none('none'),
  tls('tls'),
  reality('reality');

  const SecurityType(this.wire);
  final String wire;

  static SecurityType? from(String s) {
    final lower = s.toLowerCase();
    for (final t in SecurityType.values) {
      if (t.wire == lower) return t;
    }
    return null;
  }
}

class ProtocolProfile {
  const ProtocolProfile(this.type, this.credential, {this.extra = const {}});

  final ProtocolType type;

  /// تنها اعتبارنامهٔ این پروتکل: uuid، رمز Trojan، یا psk در shadowsocks.
  final String credential;

  /// `flow` برای vless، `alterId`/`security` برای vmess، `method` برای ss.
  final Map<String, String> extra;
}

class TransportProfile {
  const TransportProfile(this.type, {this.settings = const {}});

  final TransportType type;

  /// `path`، `host`، `serviceName`، `mode`، `extra` — هر چه این ترابری لازم دارد.
  final Map<String, String> settings;
}

class SecurityProfile {
  const SecurityProfile(
    this.type, {
    this.sni,
    this.fingerprint,
    this.alpn = const <String>[],
    this.allowInsecure = false,
    this.extra = const {},
  });

  final SecurityType type;
  final String? sni;
  final String? fingerprint;
  final List<String> alpn;
  final bool allowInsecure;

  /// `pbk` / `sid` / `spx` برای REALITY.
  final Map<String, String> extra;
}

class ConfigSpec {
  const ConfigSpec({
    required this.protocol,
    required this.transport,
    required this.security,
    required this.host,
    required this.port,
    this.remark = '',
  });

  final ProtocolProfile protocol;
  final TransportProfile transport;
  final SecurityProfile security;
  final String host;
  final int port;
  final String remark;
}
