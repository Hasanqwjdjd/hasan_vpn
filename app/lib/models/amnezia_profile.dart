/// یک پروفایل AmneziaWG.
///
/// AmneziaWG همان WireGuard است با چند پارامتر اضافه در `[Interface]`
/// (`Jc`، `Jmin`، `Jmax`، `S1`، `S2`، `H1`..`H4`). خود کانفیگ دست‌نخورده به
/// کتابخانهٔ native داده می‌شود؛ این کلاس فقط آن را بررسی و خلاصه می‌کند.
class AmneziaProfile {
  AmneziaProfile({
    required this.name,
    required this.endpoint,
    required this.config,
    required this.addedAt,
    this.obfuscation = const {},
  });

  final String name;
  final String endpoint;
  final String config;
  final int addedAt;

  /// پارامترهای پنهان‌سازی که در کانفیگ آمده‌اند (برای نمایش).
  final Map<String, int> obfuscation;

  static const List<String> _numbers = [
    'Jc',
    'Jmin',
    'Jmax',
    'S1',
    'S2',
    'H1',
    'H2',
    'H3',
    'H4',
  ];

  /// متن کانفیگ را می‌خواند. اگر لازم‌ها نبود، `FormatException` با دلیل
  /// انگلیسی کوتاه می‌دهد.
  static AmneziaProfile parse(String text, {String? name}) {
    final body = text.replaceAll('\r\n', '\n').trim();
    if (body.isEmpty) throw const FormatException('The config is empty');

    final sections = _sections(body);
    final iface = sections['interface'];
    final peer = sections['peer'];
    if (iface == null) throw const FormatException('No [Interface] section');
    if (peer == null) throw const FormatException('No [Peer] section');

    final key = iface['privatekey'] ?? '';
    if (key.isEmpty) throw const FormatException('No PrivateKey in [Interface]');
    if (!_isKey(key)) {
      throw const FormatException('The PrivateKey is not a WireGuard key');
    }

    final publicKey = peer['publickey'] ?? '';
    if (publicKey.isEmpty) throw const FormatException('No PublicKey in [Peer]');

    final endpoint = (peer['endpoint'] ?? '').trim();
    if (endpoint.isEmpty) throw const FormatException('No Endpoint in [Peer]');
    final host = endpoint.split(':').first;
    final port = int.tryParse(endpoint.split(':').last);
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      throw const FormatException('The Endpoint is not host:port');
    }

    final obfuscation = <String, int>{};
    for (final field in _numbers) {
      final raw = iface[field.toLowerCase()];
      if (raw == null) continue;
      final value = int.tryParse(raw);
      if (value == null || value < 0) {
        throw FormatException('$field is not a number');
      }
      obfuscation[field] = value;
    }

    return AmneziaProfile(
      name: (name == null || name.trim().isEmpty) ? host : name.trim(),
      endpoint: endpoint,
      config: body,
      addedAt: DateTime.now().millisecondsSinceEpoch,
      obfuscation: obfuscation,
    );
  }

  /// کلید WireGuard: ۳۲ بایت base64، پس ۴۳ یا ۴۴ نویسه.
  static bool _isKey(String value) {
    if (value.length < 43 || value.length > 44) return false;
    return RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(value);
  }

  /// پایین‌ترین سطح بخش‌ها: `{ 'interface': { 'privatekey': '…' }, 'peer': … }`.
  static Map<String, Map<String, String>> _sections(String body) {
    final out = <String, Map<String, String>>{};
    String? current;
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        current = line.substring(1, line.length - 1).trim().toLowerCase();
        out.putIfAbsent(current, () => <String, String>{});
        continue;
      }
      final at = line.indexOf('=');
      if (at <= 0 || current == null) continue;
      final field = line.substring(0, at).trim().toLowerCase();
      final value = line.substring(at + 1).trim();
      out[current]![field] = value;
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'endpoint': endpoint,
        'config': config,
        'addedAt': addedAt,
      };

  static AmneziaProfile? fromJson(Map<String, dynamic> json) {
    final config = json['config']?.toString() ?? '';
    if (config.isEmpty) return null;
    try {
      final parsed = parse(config, name: json['name']?.toString());
      return AmneziaProfile(
        name: parsed.name,
        endpoint: parsed.endpoint,
        config: parsed.config,
        addedAt: (json['addedAt'] as num?)?.toInt() ?? parsed.addedAt,
        obfuscation: parsed.obfuscation,
      );
    } on FormatException {
      return null;
    }
  }
}
