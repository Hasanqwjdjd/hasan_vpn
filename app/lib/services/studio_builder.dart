import 'dart:convert';

import '../models/studio_spec.dart';

/// تنها جایی که پروتکل × ترابری به چیزی تبدیل می‌شود که کلاینت می‌فهمد.
///
/// پورت `data/studio/config/ConfigBuilder.kt`. دو تابع خالص: لینک اشتراکی و
/// خروجی Xray. هر دو از یک مدل ساخته می‌شوند، پس لینکی که کاربر کپی می‌کند و
/// کانفیگی که برنامه می‌فرستد با هم اختلاف پیدا نمی‌کنند.
class StudioBuilder {
  StudioBuilder._();

  static const String browserUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  // ------------------------------------------------------------------ URI

  /// لینک قابل اشتراک.
  static String buildUri(ConfigSpec spec) {
    switch (spec.protocol.type) {
      case ProtocolType.vmess:
        return _vmessUri(spec);
      case ProtocolType.shadowsocks:
        return _shadowsocksUri(spec);
      case ProtocolType.vless:
      case ProtocolType.trojan:
        return _userinfoUri(spec);
    }
  }

  static String _userinfoUri(ConfigSpec spec) {
    final q = <String, String>{};
    if (spec.protocol.type == ProtocolType.vless) {
      q['encryption'] = 'none';
      final flow = spec.protocol.extra['flow'];
      if (flow != null && flow.isNotEmpty) q['flow'] = flow;
    }
    q['type'] = spec.transport.type.wire;
    q.addAll(_transportQuery(spec));
    q.addAll(_securityQuery(spec));

    final query = q.entries.map((e) => '${e.key}=${enc(e.value)}').join('&');
    final frag = spec.remark.isEmpty ? '' : '#${enc(spec.remark)}';
    return '${spec.protocol.type.wire}://${enc(spec.protocol.credential)}'
        '@${_hostPart(spec.host)}:${spec.port}?$query$frag';
  }

  static String _vmessUri(ConfigSpec spec) {
    final sec = spec.security;
    final json = <String, dynamic>{
      'v': '2',
      'ps': spec.remark,
      'add': spec.host,
      'port': '${spec.port}',
      'id': spec.protocol.credential,
      'aid': spec.protocol.extra['alterId'] ?? '0',
      'scy': spec.protocol.extra['security'] ?? 'auto',
      'net': spec.transport.type.wire,
      'type': 'none',
      'host': spec.transport.settings['host'] ?? sec.sni ?? '',
      'path': spec.transport.settings['path'] ?? '/',
      'tls': sec.type == SecurityType.none ? '' : sec.type.wire,
      'sni': sec.sni ?? '',
      'fp': sec.fingerprint ?? '',
      if (sec.alpn.isNotEmpty) 'alpn': effectiveAlpn(spec).join(','),
    };
    return 'vmess://${base64Encode(utf8.encode(jsonEncode(json)))}';
  }

  static String _shadowsocksUri(ConfigSpec spec) {
    final method = spec.protocol.extra['method'] ?? 'aes-256-gcm';
    final userinfo = base64Url
        .encode(utf8.encode('$method:${spec.protocol.credential}'))
        .replaceAll('=', '');
    final frag = spec.remark.isEmpty ? '' : '#${enc(spec.remark)}';
    return 'ss://$userinfo@${_hostPart(spec.host)}:${spec.port}$frag';
  }

  static Map<String, String> _transportQuery(ConfigSpec spec) {
    final s = spec.transport.settings;
    switch (spec.transport.type) {
      case TransportType.ws:
      case TransportType.httpupgrade:
        return <String, String>{
          'path': s['path'] ?? '/',
          if ((s['host'] ?? '').isNotEmpty) 'host': s['host']!,
        };
      case TransportType.xhttp:
        return <String, String>{
          'path': s['path'] ?? '/',
          if ((s['host'] ?? '').isNotEmpty) 'host': s['host']!,
          'mode': xhttpMode(s),
          if ((s['extra'] ?? '').isNotEmpty) 'extra': s['extra']!,
        };
      case TransportType.grpc:
        return <String, String>{
          'serviceName': s['serviceName'] ?? '',
          if ((s['mode'] ?? '').isNotEmpty) 'mode': s['mode']!,
        };
      case TransportType.tcp:
        return const <String, String>{};
    }
  }

  static Map<String, String> _securityQuery(ConfigSpec spec) {
    final sec = spec.security;
    if (sec.type == SecurityType.none) {
      return const <String, String>{'security': 'none'};
    }
    final q = <String, String>{'security': sec.type.wire};
    final sni = sec.sni;
    if (sni != null && sni.isNotEmpty) q['sni'] = sni;
    final fp = sec.fingerprint;
    if (fp != null && fp.isNotEmpty) q['fp'] = fp;
    final alpn = effectiveAlpn(spec);
    if (alpn.isNotEmpty) q['alpn'] = alpn.join(',');
    if (sec.allowInsecure) q['allowInsecure'] = '1';
    if (sec.type == SecurityType.reality) {
      final pbk = sec.extra['pbk'];
      if (pbk != null) q['pbk'] = pbk;
      q['sid'] = sec.extra['sid'] ?? '';
      q['spx'] = sec.extra['spx'] ?? '/';
    }
    return q;
  }

  // ------------------------------------------------------------ Xray JSON

  /// یک خروجی کامل و بی‌برچسب. `tag` را فراخوان می‌گذارد.
  static Map<String, dynamic> buildXrayOutbound(ConfigSpec spec) =>
      <String, dynamic>{
        'protocol': spec.protocol.type == ProtocolType.shadowsocks
            ? 'shadowsocks'
            : spec.protocol.type.wire,
        'settings': _outboundSettings(spec),
        'streamSettings': buildStreamSettings(spec),
      };

  static Map<String, dynamic> _outboundSettings(ConfigSpec spec) {
    final p = spec.protocol;
    switch (p.type) {
      case ProtocolType.vless:
        return <String, dynamic>{
          'vnext': <dynamic>[
            <String, dynamic>{
              'address': spec.host,
              'port': spec.port,
              'users': <dynamic>[
                <String, dynamic>{
                  'id': p.credential,
                  'encryption': 'none',
                  if ((p.extra['flow'] ?? '').isNotEmpty)
                    'flow': p.extra['flow'],
                },
              ],
            },
          ],
        };
      case ProtocolType.vmess:
        return <String, dynamic>{
          'vnext': <dynamic>[
            <String, dynamic>{
              'address': spec.host,
              'port': spec.port,
              'users': <dynamic>[
                <String, dynamic>{
                  'id': p.credential,
                  'alterId': int.tryParse(p.extra['alterId'] ?? '') ?? 0,
                  'security': (p.extra['security'] ?? '').isEmpty
                      ? 'auto'
                      : p.extra['security'],
                },
              ],
            },
          ],
        };
      case ProtocolType.trojan:
        return <String, dynamic>{
          'servers': <dynamic>[
            <String, dynamic>{
              'address': spec.host,
              'port': spec.port,
              'password': p.credential,
            },
          ],
        };
      case ProtocolType.shadowsocks:
        return <String, dynamic>{
          'servers': <dynamic>[
            <String, dynamic>{
              'address': spec.host,
              'port': spec.port,
              'method': p.extra['method'] ?? 'aes-256-gcm',
              'password': p.credential,
            },
          ],
        };
    }
  }

  static Map<String, dynamic> buildStreamSettings(ConfigSpec spec) {
    final stream = <String, dynamic>{
      'network': spec.transport.type.wire,
    };
    _applySecurity(stream, spec);
    final settings = _transportSettings(spec);
    if (settings != null) stream[settings.$1] = settings.$2;
    return stream;
  }

  /// کلید و مقدار بخش ترابری در `streamSettings`.
  static (String, Map<String, dynamic>)? _transportSettings(ConfigSpec spec) {
    final s = spec.transport.settings;
    switch (spec.transport.type) {
      case TransportType.ws:
        return (
          'wsSettings',
          <String, dynamic>{
            'path': (s['path'] ?? '').isEmpty ? '/' : s['path'],
            if ((s['host'] ?? '').isNotEmpty) 'host': s['host'],
            'headers': <String, dynamic>{'User-Agent': browserUa},
          },
        );
      case TransportType.httpupgrade:
        return (
          'httpupgradeSettings',
          <String, dynamic>{
            'path': (s['path'] ?? '').isEmpty ? '/' : s['path'],
            if ((s['host'] ?? '').isNotEmpty) 'host': s['host'],
          },
        );
      case TransportType.xhttp:
        final extra = s['extra'];
        return (
          'xhttpSettings',
          <String, dynamic>{
            'host': s['host'] ?? '',
            'path': (s['path'] ?? '').isEmpty ? '/' : s['path'],
            if (extra != null && extra.isNotEmpty)
              'extra': _tryJson(extra) ?? extra,
            'mode': xhttpMode(s),
          },
        );
      case TransportType.grpc:
        return (
          'grpcSettings',
          <String, dynamic>{
            'serviceName': s['serviceName'] ?? '',
            'multiMode': s['mode'] == 'multi',
          },
        );
      case TransportType.tcp:
        return null;
    }
  }

  static void _applySecurity(Map<String, dynamic> stream, ConfigSpec spec) {
    final sec = spec.security;
    if (sec.type == SecurityType.none) return;
    stream['security'] = sec.type.wire;

    final fingerprint = (sec.fingerprint ?? '').isEmpty
        ? 'chrome'
        : sec.fingerprint;
    final serverName = (sec.sni ?? '').isNotEmpty
        ? sec.sni
        : ((spec.transport.settings['host'] ?? '').isNotEmpty
            ? spec.transport.settings['host']
            : spec.host);

    if (sec.type == SecurityType.reality) {
      stream['realitySettings'] = <String, dynamic>{
        'serverName': serverName,
        'fingerprint': fingerprint,
        'publicKey': sec.extra['pbk'] ?? '',
        'shortId': sec.extra['sid'] ?? '',
        'spiderX':
            (sec.extra['spx'] ?? '').isEmpty ? '/' : sec.extra['spx'],
        'show': false,
      };
      return;
    }

    final tls = <String, dynamic>{
      'serverName': serverName,
      'fingerprint': fingerprint,
      if (sec.allowInsecure) 'allowInsecure': true,
    };
    final alpn = effectiveAlpn(spec);
    if (alpn.isNotEmpty) tls['alpn'] = alpn;
    stream['tlsSettings'] = tls;
  }

  /// ALPN بدون `h2` روی WebSocket — قانون درستی، نه سلیقه.
  ///
  /// ترابری WebSocket در Xray فقط HTTP/1.1 است. اگر h2 پیشنهاد شود، Cloudflare
  /// آن را انتخاب می‌کند و اتصال با خطای `protocol "h2" ... not supported`
  /// می‌میرد. فیلتر همین‌جا انجام می‌شود تا لینک خراب بیرون نرود.
  static List<String> effectiveAlpn(ConfigSpec spec) => spec.security.alpn
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .where((a) => !(spec.transport.type == TransportType.ws && a == 'h2'))
      .toList();

  /// حالت XHTTP. Cloudflare بدنهٔ درخواست را بافر می‌کند، پس تنها
  /// `packet-up` روی Worker کار می‌کند و `auto` هم حالت نیست.
  static String xhttpMode(Map<String, String> settings) {
    final mode = settings['mode'];
    return (mode == null || mode.isEmpty || mode == 'auto')
        ? 'packet-up'
        : mode;
  }

  static Object? _tryJson(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// IPv6 در بخش authority براکت می‌خواهد.
  static String _hostPart(String host) =>
      host.contains(':') && !host.startsWith('[') ? '[$host]' : host;

  /// مثل `URLEncoder` جاوا، با فاصلهٔ `%20` به‌جای `+`.
  static String enc(String s) =>
      Uri.encodeComponent(s).replaceAll('+', '%20');
}
