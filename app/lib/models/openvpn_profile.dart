/// یک پروفایل OpenVPN (`.ovpn`).
///
/// متن کانفیگ دست‌نخورده به هستهٔ native می‌رود؛ این کلاس فقط آن را بررسی
/// می‌کند و نام و سرور را برای نمایش بیرون می‌کشد.
class OpenVpnProfile {
  OpenVpnProfile({
    required this.name,
    required this.host,
    required this.port,
    required this.proto,
    required this.config,
    required this.addedAt,
  });

  final String name;
  final String host;
  final int port;

  /// `udp`، `tcp` یا رشتهٔ خالی اگر در کانفیگ نبود.
  final String proto;
  final String config;
  final int addedAt;

  /// متن کانفیگ را می‌خواند. اگر لازم‌ها نبود، `FormatException` می‌دهد.
  static OpenVpnProfile parse(String text, {String? name}) {
    final body = text.replaceAll('\r\n', '\n').trim();
    if (body.isEmpty) throw const FormatException('The config is empty');

    final lines =
        body.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    // پروفایل با نام کاربری و رمز: کتابخانه جای وارد کردن رمز ندارد.
    for (final line in lines) {
      if (line.startsWith('auth-user-pass')) {
        throw const FormatException(
            'Username and password profiles are not supported');
      }
    }

    String? host;
    var port = 0;
    var proto = '';
    var hostPortInRemote = false;
    for (final line in lines) {
      if (!line.startsWith('remote ')) continue;
      final parts = line.split(RegExp(r'\s+'));
      if (parts.length < 2) continue;
      host = parts[1];
      if (parts.length >= 3) {
        final p = int.tryParse(parts[2]);
        if (p != null) {
          port = p;
          hostPortInRemote = true;
        }
      }
      if (parts.length >= 4) proto = parts[3].toLowerCase();
      break;
    }

    if (host == null || host.isEmpty) {
      throw const FormatException('No remote line in the config');
    }
    if (!hostPortInRemote) {
      for (final line in lines) {
        if (line.startsWith('port ')) {
          port = int.tryParse(line.split(RegExp(r'\s+'))[1]) ?? 0;
        }
      }
    }
    if (port < 1 || port > 65535) {
      throw const FormatException('The remote port is missing or wrong');
    }

    if (proto.isEmpty) {
      for (final line in lines) {
        if (line.startsWith('proto ')) {
          final value = line.split(RegExp(r'\s+'))[1].toLowerCase();
          proto = value.endsWith('-client') ? value.split('-').first : value;
        }
      }
    }

    return OpenVpnProfile(
      name: (name == null || name.trim().isEmpty) ? host : name.trim(),
      host: host,
      port: port,
      proto: proto,
      config: body,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'host': host,
        'port': port,
        'proto': proto,
        'config': config,
        'addedAt': addedAt,
      };

  static OpenVpnProfile? fromJson(Map<String, dynamic> json) {
    final config = json['config']?.toString() ?? '';
    if (config.isEmpty) return null;
    try {
      final parsed = parse(config, name: json['name']?.toString());
      return OpenVpnProfile(
        name: parsed.name,
        host: parsed.host,
        port: parsed.port,
        proto: parsed.proto,
        config: parsed.config,
        addedAt: (json['addedAt'] as num?)?.toInt() ?? parsed.addedAt,
      );
    } on FormatException {
      return null;
    }
  }
}
