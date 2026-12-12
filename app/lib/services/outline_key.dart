import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

/// کلید Outline (Shadowsocks).
///
/// Outline از لینک `ss://` و از آدرس `ssconf://` استفاده می‌کند. این کلاس
/// هر دو را می‌خواند و به یک لینک استاندارد `ss://` تبدیل می‌کند تا هستهٔ
/// Xray موجود برنامه (که outbound نوع shadowsocks می‌سازد) آن را اجرا کند.
///
/// فرمت‌های پشتیبانی‌شده:
///   1. SIP002:  ss://base64(method:password)@host:port#name
///   2. کلاسیک:  ss://base64(method:password@host:port)#name
///   3. ساده:    ss://method:password@host:port#name
///   4. ssconf://host/path  →  همان محتوا با https خوانده می‌شود و می‌تواند
///      یک لینک ss://، چند خط لینک، یا JSON با کلید `servers` باشد.
class OutlineKey {
  const OutlineKey({
    required this.method,
    required this.password,
    required this.host,
    required this.port,
    required this.name,
    this.plugin,
  });

  final String method;
  final String password;
  final String host;
  final int port;
  final String name;
  final String? plugin;

  /// روش‌های رمزنگاری که هستهٔ Xray می‌شناسد. روش‌های قدیمی مثل
  /// `aes-256-cfb` در Xray نیستند و اتصال با آن‌ها شکست می‌خورد.
  static const Set<String> supportedMethods = <String>{
    'aes-128-gcm',
    'aes-192-gcm',
    'aes-256-gcm',
    'chacha20-ietf-poly1305',
    'chacha20-poly1305',
    'xchacha20-ietf-poly1305',
    'xchacha20-poly1305',
    '2022-blake3-aes-128-gcm',
    '2022-blake3-aes-256-gcm',
    '2022-blake3-chacha20-poly1305',
  };

  bool get isSupportedMethod => supportedMethods.contains(method.toLowerCase());

  /// Outline برای بعضی سرورها پلاگین SIP003 می‌گذارد (obfs / v2ray-plugin).
  /// هستهٔ Xray این پلاگین‌ها را اجرا نمی‌کند؛ برای همین فقط هشدار می‌دهیم.
  bool get hasPlugin => (plugin ?? '').trim().isNotEmpty;

  /// لینک استاندارد SIP002 — همان چیزی که FlutterVless می‌فهمد.
  String toShareLink() {
    final userInfo =
        base64Url.encode(utf8.encode('$method:$password')).replaceAll('=', '');
    final hostPart = host.contains(':') ? '[$host]' : host;
    final query = hasPlugin
        ? '?${Uri(queryParameters: <String, String>{'plugin': plugin!}).query}'
        : '';
    final tag = name.trim().isEmpty ? '' : '#${Uri.encodeComponent(name)}';
    return 'ss://$userInfo@$hostPart:$port$query$tag';
  }

  static OutlineKey? parseSs(String raw) {
    var link = raw.trim();
    if (link.isEmpty) return null;
    final lower = link.toLowerCase();
    if (!lower.startsWith('ss://')) {
      // بعضی کلیدها بدون پیشوند ذخیره شده‌اند.
      if (lower.startsWith('ssconf://')) return null;
      link = 'ss://$link';
    }

    var body = link.substring('ss://'.length);

    var name = '';
    final hash = body.indexOf('#');
    if (hash >= 0) {
      name = _decode(body.substring(hash + 1));
      body = body.substring(0, hash);
    }

    String? plugin;
    final query = body.indexOf('?');
    if (query >= 0) {
      final q = Uri.splitQueryString(body.substring(query + 1));
      plugin = q['plugin'];
      body = body.substring(0, query);
    }
    while (body.endsWith('/')) {
      body = body.substring(0, body.length - 1);
    }
    if (body.isEmpty) return null;

    String credentials;
    String hostPort;

    final at = body.lastIndexOf('@');
    if (at >= 0) {
      credentials = body.substring(0, at);
      hostPort = body.substring(at + 1);
    } else {
      // کلاسیک: تمام بدنه base64 است.
      final decoded = _b64(body);
      if (decoded == null) return null;
      final innerAt = decoded.lastIndexOf('@');
      if (innerAt <= 0) return null;
      credentials = decoded.substring(0, innerAt);
      hostPort = decoded.substring(innerAt + 1);
    }

    credentials = _decodeMaybeBase64(credentials);
    final colon = credentials.indexOf(':');
    if (colon <= 0) return null;
    final method = credentials.substring(0, colon).trim();
    final password = credentials.substring(colon + 1);
    if (method.isEmpty) return null;

    final parsed = _hostPort(hostPort);
    if (parsed == null) return null;

    final cleanName =
        name.trim().isEmpty ? 'Outline · ${parsed.$1}' : name.trim();

    return OutlineKey(
      method: method,
      password: password,
      host: parsed.$1,
      port: parsed.$2,
      name: cleanName.length > 80 ? cleanName.substring(0, 80) : cleanName,
      plugin: plugin,
    );
  }

  /// محتوای یک کلید دسترسی / فایل ssconf را به چند کلید تبدیل می‌کند.
  /// پشتیبانی: یک لینک ss://، چند خط لینک، متن base64 از چند لینک، و
  /// JSON با کلید `servers` (Outline Server access keys).
  static List<OutlineKey> parseAccessKeyContent(String content) {
    final out = <OutlineKey>[];
    final text = content.trim();
    if (text.isEmpty) return out;

    // JSON
    if (text.startsWith('{') || text.startsWith('[')) {
      try {
        final decoded = jsonDecode(text);
        final list = <dynamic>[];
        if (decoded is List) {
          list.addAll(decoded);
        } else if (decoded is Map) {
          for (final key in const <String>['servers', 'accessKeys', 'keys']) {
            final value = decoded[key];
            if (value is List) list.addAll(value);
          }
          // کلید تکی به شکل {method, password, server, serverPort}
          if (list.isEmpty && decoded['method'] != null) list.add(decoded);
        }
        for (final item in list) {
          if (item is String) {
            final key = parseSs(item);
            if (key != null) out.add(key);
          } else if (item is Map) {
            final link = item['accessUrl'] ?? item['url'] ?? item['ss'];
            if (link is String) {
              final key = parseSs(link);
              if (key != null) {
                out.add(key);
                continue;
              }
            }
            final host = (item['server'] ?? item['host'] ?? item['address'])
                ?.toString()
                .trim();
            final method = item['method']?.toString().trim() ?? '';
            final password = item['password']?.toString() ?? '';
            final port = int.tryParse(
                (item['serverPort'] ?? item['port'] ?? '').toString());
            if (host != null &&
                host.isNotEmpty &&
                method.isNotEmpty &&
                port != null &&
                port > 0 &&
                port <= 65535) {
              out.add(OutlineKey(
                method: method,
                password: password,
                host: host,
                port: port,
                name: (item['name'] ?? item['remarks'])?.toString().trim() ??
                    'Outline · $host',
              ));
            }
          }
        }
        if (out.isNotEmpty) return out;
      } catch (e) {
        debugPrint('[Outline] json access key: $e');
      }
    }

    // متن ساده: هر خط، یا کل متن base64.
    for (final line in text.split(RegExp(r'[\r\n\s]+'))) {
      if (!line.toLowerCase().startsWith('ss://')) continue;
      final key = parseSs(line);
      if (key != null) out.add(key);
    }
    if (out.isNotEmpty) return out;

    final decoded = _b64(text);
    if (decoded != null) {
      for (final line in decoded.split(RegExp(r'[\r\n\s]+'))) {
        if (!line.toLowerCase().startsWith('ss://')) continue;
        final key = parseSs(line);
        if (key != null) out.add(key);
      }
    }
    return out;
  }

  /// ورودی کاربر را می‌خواند: لینک ss://، آدرس ssconf://، یا آدرس https.
  /// برای ssconf:// آدرس با https گرفته می‌شود (قرارداد Outline).
  static Future<List<OutlineKey>> load(
    String input, {
    http.Client? client,
  }) async {
    final value = input.trim();
    if (value.isEmpty) return const <OutlineKey>[];

    final lower = value.toLowerCase();
    if (lower.startsWith('ss://')) {
      final key = parseSs(value);
      return key == null ? const <OutlineKey>[] : <OutlineKey>[key];
    }

    String? url;
    if (lower.startsWith('ssconf://')) {
      var rest = value.substring('ssconf://'.length);
      if (!rest.toLowerCase().startsWith('http')) rest = 'https://$rest';
      url = rest;
    } else if (lower.startsWith('https://') || lower.startsWith('http://')) {
      url = value;
    }
    if (url == null) return const <OutlineKey>[];

    final owned = client == null;
    final c = client ?? http.Client();
    try {
      final response = await c
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('[Outline] ssconf status ${response.statusCode}');
        return const <OutlineKey>[];
      }
      return parseAccessKeyContent(utf8.decode(response.bodyBytes));
    } catch (e) {
      debugPrint('[Outline] ssconf fetch: $e');
      return const <OutlineKey>[];
    } finally {
      if (owned) c.close();
    }
  }

  // ---------------------------------------------------------------- helpers

  static (String, int)? _hostPort(String value) {
    var v = value.trim();
    if (v.isEmpty) return null;

    if (v.startsWith('[')) {
      final close = v.indexOf(']');
      if (close <= 1) return null;
      final host = v.substring(1, close);
      final rest = v.substring(close + 1);
      if (!rest.startsWith(':')) return (host, 443);
      final port = int.tryParse(rest.substring(1));
      return (host, _validPort(port) ? port! : 443);
    }

    final colon = v.lastIndexOf(':');
    if (colon <= 0 || colon == v.length - 1) return (v, 443);
    final host = v.substring(0, colon);
    final port = int.tryParse(v.substring(colon + 1));
    if (!_validPort(port)) return null;
    return (host, port!);
  }

  static bool _validPort(int? port) =>
      port != null && port > 0 && port <= 65535;

  static String? _b64(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('-', '+')
        .replaceAll('_', '/');
    if (cleaned.isEmpty) return null;
    try {
      return utf8.decode(base64.decode(base64.normalize(cleaned)),
          allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  /// اطلاعات کاربر می‌تواند base64 یا متن ساده (`method:password`) باشد.
  static String _decodeMaybeBase64(String value) {
    final decoded = _b64(value);
    if (decoded != null && decoded.contains(':')) return decoded;
    return _decode(value);
  }

  static String _decode(String value) {
    if (value.isEmpty) return value;
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return value;
    }
  }
}
