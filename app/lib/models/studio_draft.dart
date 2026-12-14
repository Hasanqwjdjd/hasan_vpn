import 'studio_spec.dart';

/// چه ترکیب‌هایی Config Studio می‌تواند بسازد.
///
/// فهرست کوتاه است و هر غیبت دلیلی در لایهٔ داده دارد: gRPC، TCP خام و
/// httpupgrade روی Worker قابل ساخت نیستند (Worker یک درخواست HTTP می‌گیرد و
/// سوکت خام نمی‌پذیرد).
enum ConfigShape {
  vlessWs(ProtocolType.vless, TransportType.ws, 'VLESS · WebSocket'),
  trojanWs(ProtocolType.trojan, TransportType.ws, 'Trojan · WebSocket'),
  vlessXhttp(ProtocolType.vless, TransportType.xhttp, 'VLESS · XHTTP');

  const ConfigShape(this.protocol, this.transport, this.label);

  final ProtocolType protocol;
  final TransportType transport;
  final String label;

  /// XHTTP با uuid کاربر احراز می‌کند، پس اعتبارنامهٔ جدا نمی‌پذیرد.
  bool get supportsOwnCredential => transport != TransportType.xhttp;

  /// XHTTP نمی‌تواند مسیر جدا بگیرد؛ مسیرش uuid نشست است.
  bool get supportsRouteKey => transport != TransportType.xhttp;

  /// XHTTP هر تکهٔ آپلود را یک درخواست Worker می‌شمارد.
  bool get isRequestHungry => transport == TransportType.xhttp;

  /// ALPN روی WebSocket انتخاب نیست: Xray فقط HTTP/1.1 حرف می‌زند.
  bool get alpnIsAChoice => transport != TransportType.ws;
}

/// اثر انگشت TLS که کلاینت نشان می‌دهد.
enum ConfigFingerprint {
  chrome('chrome'),
  firefox('firefox'),
  safari('safari'),
  ios('ios'),
  edge('edge'),
  random('random');

  const ConfigFingerprint(this.wire);
  final String wire;

  static ConfigFingerprint from(String? s) {
    for (final f in ConfigFingerprint.values) {
      if (f.wire.toLowerCase() == (s ?? '').toLowerCase()) return f;
    }
    return ConfigFingerprint.chrome;
  }
}

enum ConfigAlpn {
  h2AndHttp1(<String>['h2', 'http/1.1'], 'h2, http/1.1'),
  h2Only(<String>['h2'], 'h2'),
  http1Only(<String>['http/1.1'], 'http/1.1');

  const ConfigAlpn(this.alpns, this.label);
  final List<String> alpns;
  final String label;

  static ConfigAlpn from(List<String> list) {
    if (list.length == 1 && list.first == 'h2') return ConfigAlpn.h2Only;
    if (list.length == 1 && list.first.startsWith('http/1')) {
      return ConfigAlpn.http1Only;
    }
    return ConfigAlpn.h2AndHttp1;
  }
}

enum CredentialProblem { badCharacters, notAUuid, tooShort }

enum PathProblem { badCharacters, reserved }

/// هر چه کاربر دربارهٔ یک کانفیگ انتخاب می‌کند، پیش از آنکه وجود داشته باشد.
///
/// نشانی، پورت و نام سرور اینجا نیستند: آن‌ها مال «نقطهٔ اتصال»‌اند و از
/// فهرست نودها می‌آیند.
class ConfigDraft {
  const ConfigDraft({
    this.shape = ConfigShape.vlessWs,
    this.label = '',
    this.fingerprint = ConfigFingerprint.chrome,
    this.alpn = ConfigAlpn.h2AndHttp1,
    this.customCredential = '',
    this.customPath = '',
    this.useRootPath = false,
  });

  final ConfigShape shape;
  final String label;
  final ConfigFingerprint fingerprint;
  final ConfigAlpn alpn;

  /// خالی یعنی «یکی بساز». مقدار تایپ‌شده استفاده می‌شود، اگر بی‌ایراد باشد.
  final String customCredential;

  /// خالی یعنی «یکی بساز». اگر شکل مسیر نپذیرد، نادیده گرفته می‌شود.
  final String customPath;

  /// نخستین کانفیگ هر کس روی ریشه جواب می‌دهد.
  final bool useRootPath;

  bool get credentialIsForced => !shape.supportsOwnCredential;

  /// چرا این اعتبارنامه به کار نمی‌آید، یا `null` اگر به کار می‌آید.
  CredentialProblem? credentialProblem() {
    final c = customCredential.trim();
    if (c.isEmpty) return null;
    if (RegExp(r'[@/?#:&=%]').hasMatch(c) || c.contains(' ')) {
      return CredentialProblem.badCharacters;
    }
    if (shape.protocol == ProtocolType.vless && !uuidRe.hasMatch(c)) {
      return CredentialProblem.notAUuid;
    }
    if (shape.protocol == ProtocolType.trojan && c.length < 8) {
      return CredentialProblem.tooShort;
    }
    return null;
  }

  /// چرا این مسیر به کار نمی‌آید، یا `null` اگر به کار می‌آید.
  PathProblem? pathProblem() {
    final p = _trimSlashes(customPath.trim());
    if (p.isEmpty) return null;
    if (!pathRe.hasMatch(p)) return PathProblem.badCharacters;
    final head = p.split('/').first;
    if (reserved.contains(head)) return PathProblem.reserved;
    return null;
  }

  bool get isValid => credentialProblem() == null && pathProblem() == null;

  ConfigDraft copyWith({
    ConfigShape? shape,
    String? label,
    ConfigFingerprint? fingerprint,
    ConfigAlpn? alpn,
    String? customCredential,
    String? customPath,
    bool? useRootPath,
  }) =>
      ConfigDraft(
        shape: shape ?? this.shape,
        label: label ?? this.label,
        fingerprint: fingerprint ?? this.fingerprint,
        alpn: alpn ?? this.alpn,
        customCredential: customCredential ?? this.customCredential,
        customPath: customPath ?? this.customPath,
        useRootPath: useRootPath ?? this.useRootPath,
      );

  /// مسیری که در کانفیگ می‌نشیند: سفارشی، یا ریشه.
  String get path {
    final custom = _trimSlashes(customPath.trim());
    if (shape.supportsRouteKey && custom.isNotEmpty) return '/$custom';
    return useRootPath ? '/' : '/sub';
  }

  static String _trimSlashes(String s) {
    var out = s;
    while (out.startsWith('/')) {
      out = out.substring(1);
    }
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  static final RegExp uuidRe = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
  static final RegExp pathRe = RegExp(r'^[A-Za-z0-9._~/-]{1,64}$');
  static const Set<String> reserved = <String>{
    'api',
    'sub',
    'feed',
    'status',
    'admin',
    'locations',
    's',
    'p',
  };
}

/// چهار نقطهٔ شروع، هر یک با چیزی که واقعاً روی سیم فرق دارد.
enum TemplatePreset {
  stability(ConfigShape.vlessWs, ConfigFingerprint.chrome),
  mobile(ConfigShape.trojanWs, ConfigFingerprint.ios),
  gaming(ConfigShape.vlessWs, ConfigFingerprint.chrome),
  censorship(ConfigShape.vlessXhttp, ConfigFingerprint.chrome);

  const TemplatePreset(this.shape, this.fingerprint);
  final ConfigShape shape;
  final ConfigFingerprint fingerprint;

  ConfigDraft toDraft() => ConfigDraft(shape: shape, fingerprint: fingerprint);
}
