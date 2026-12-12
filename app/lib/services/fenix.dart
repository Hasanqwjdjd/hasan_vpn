import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// FENIX — پورت `engines/fenix`: ورود با حساب فایرفاکس و اجرای ترافیک روی
/// پروکسی MASQUE موزیلا با هستهٔ Xray.
///
/// داده روی outbound نوع `http` می‌رود: TLS به سرور Fastly، پروتکل h2، و
/// `Proxy-Authorization: Bearer <pass>` روی هر CONNECT.
/// کلید دسترسی با پروتکل Hawk و رمز با onepw فایرفاکس ساخته می‌شود.

const String fenixAuthServer = 'https://api.accounts.firefox.com/v1';
const String fenixClientId = '5882386c6d801776';
const String fenixScope = 'profile https://identity.mozilla.com/apps/vpn';
const String fenixProtocol = 'identity.mozilla.com/picl/v1/';
const String fenixUserAgent = 'MozillaVPN/2.35.0 (sys:linux; iap:true)';
const String fenixGuardian = 'https://vpn.mozilla.org/api/v1/fpn';
const String fenixServerList =
    'https://firefox.settings.services.mozilla.com/v1/buckets/main/collections/vpn-serverlist/records';
const String fenixRemarks = 'hasan-fenix-v4';

class FenixApiError implements Exception {
  final String message;
  final int? errno;
  final int? status;
  const FenixApiError(this.message, {this.errno, this.status});
  @override
  String toString() => message;
}

class FenixSignedOut implements Exception {
  final String message;
  const FenixSignedOut(this.message);
  @override
  String toString() => message;
}

class FenixServer {
  final String country;
  final String name;
  final String host;
  final int port;
  const FenixServer(this.country, this.name, this.host, this.port);

  @override
  bool operator ==(Object other) =>
      other is FenixServer && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}

/// ابزار رمزنگاری فایرفاکس: HKDF، PBKDF2، onepw و Hawk.
class FenixCrypto {
  static Uint8List hmac(List<int> key, List<int> data) =>
      Uint8List.fromList(Hmac(sha256, key).convert(data).bytes);

  static Uint8List hkdf(List<int> ikm, String info, int length) {
    final prk = hmac(List<int>.filled(32, 0), ikm);
    final out = Uint8List(length);
    var prev = <int>[];
    var done = 0;
    var counter = 1;
    while (done < length) {
      final block = hmac(
          prk, [...prev, ...utf8.encode(info), counter]);
      final take = min(block.length, length - done);
      out.setRange(done, done + take, block);
      done += take;
      prev = block;
      counter++;
    }
    return out;
  }

  static Uint8List pbkdf2(
      List<int> password, List<int> salt, int rounds, int length) {
    final mac = Hmac(sha256, password);
    final blocks = (length + 31) ~/ 32;
    final out = BytesBuilder();
    for (var b = 1; b <= blocks; b++) {
      final blockSalt = [...salt, (b >> 24) & 0xff, (b >> 16) & 0xff, (b >> 8) & 0xff, b & 0xff];
      var u = Uint8List.fromList(mac.convert(blockSalt).bytes);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < rounds; i++) {
        u = Uint8List.fromList(mac.convert(u).bytes);
        for (var k = 0; k < t.length; k++) {
          t[k] ^= u[k];
        }
      }
      out.add(t);
    }
    return Uint8List.sublistView(out.takeBytes(), 0, length);
  }

  static String toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List fromHex(String hex) {
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// `authPW` از رمز کاربر. سرور با همین مقدار رمز را می‌شناسد.
  static String authPw(String email, String password) {
    final quick = pbkdf2(utf8.encode(password),
        utf8.encode('${fenixProtocol}quickStretch:$email'), 1000, 32);
    return toHex(hkdf(quick, '${fenixProtocol}authPW', 32));
  }

  /// شناسه و کلید Hawk از توکن نشست.
  static ({String id, Uint8List key}) hawkCredentials(String sessionHex) {
    final x = hkdf(fromHex(sessionHex), '${fenixProtocol}sessionToken', 64);
    return (id: toHex(x.sublist(0, 32)), key: Uint8List.sublistView(x, 32, 64));
  }

  static String hawkHeader({
    required String method,
    required Uri url,
    required String id,
    required Uint8List key,
    required List<int> body,
    int? timestamp,
    String? nonce,
  }) {
    final random = Random.secure();
    final ts = (timestamp ?? DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final n = nonce ??
        base64Url
            .encode(List<int>.generate(6, (_) => random.nextInt(256)))
            .replaceAll('=', '');
    final path = url.path + (url.query.isEmpty ? '' : '?${url.query}');
    var hash = '';
    if (body.isNotEmpty) {
      final digest = sha256.convert([
        ...utf8.encode('hawk.1.payload\napplication/json\n'),
        ...body,
        ...utf8.encode('\n'),
      ]);
      hash = base64.encode(digest.bytes);
    }
    final normalized = 'hawk.1.header\n$ts\n$n\n${method.toUpperCase()}\n$path\n'
        '${url.host}\n${url.port}\n$hash\n\n';
    final macValue = base64.encode(hmac(key, utf8.encode(normalized)));
    return 'Hawk id="$id", ts="$ts", nonce="$n", mac="$macValue"'
        '${hash.isEmpty ? '' : ', hash="$hash"'}';
  }
}

class FenixAccount {
  final String email;
  final String access;
  final String? refresh;
  final int expiresAt;
  final bool signedOut;

  const FenixAccount({
    required this.email,
    required this.access,
    this.refresh,
    this.expiresAt = 0,
    this.signedOut = false,
  });

  FenixAccount copyWith(
          {String? access, String? refresh, int? expiresAt, bool? signedOut}) =>
      FenixAccount(
        email: email,
        access: access ?? this.access,
        refresh: refresh ?? this.refresh,
        expiresAt: expiresAt ?? this.expiresAt,
        signedOut: signedOut ?? this.signedOut,
      );

  Map<String, Object?> toJson() => {
        'e': email,
        'a': access,
        if (refresh != null) 'r': refresh,
        'x': expiresAt,
        if (signedOut) 'so': true,
      };

  static FenixAccount from(Map<String, Object?> o) => FenixAccount(
        email: (o['e'] ?? '') as String,
        access: (o['a'] ?? '') as String,
        refresh: o['r'] as String?,
        expiresAt: (o['x'] as num?)?.toInt() ?? 0,
        signedOut: o['so'] == true,
      );
}

/// نگهداری حساب، فهرست سرورها و آخرین «گذر» در SharedPreferences.
class FenixStore {
  static const String key = 'fenix_v1';

  FenixAccount? account;
  String? serversJson;
  int serversAt = 0;

  static Future<FenixStore> load() async {
    final store = FenixStore();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return store;
    try {
      final map = jsonDecode(raw) as Map<String, Object?>;
      final acc = map['acc'];
      if (acc is Map<String, Object?>) store.account = FenixAccount.from(acc);
      store.serversJson = map['srv'] as String?;
      store.serversAt = (map['srvAt'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    return store;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode({
        if (account != null) 'acc': account!.toJson(),
        if (serversJson != null) 'srv': serversJson,
        if (serversAt != 0) 'srvAt': serversAt,
      }),
    );
  }

  Future<void> signOut() async {
    account = null;
    await save();
  }
}

class FenixAuth {
  final FenixStore store;
  String? _pendingSession;
  String? _pendingEmail;

  FenixAuth(this.store);

  bool get signedIn => store.account != null && !(store.account!.signedOut);

  /// یک درخواست به Firefox Accounts. برای پاسخ ۴۰۶ خطای [FenixApiError] می‌آید.
  Future<Map<String, Object?>> _call(
    String method,
    String path,
    Map<String, Object?> json, {
    String? session,
    int timeoutSeconds = 20,
  }) async {
    final url = Uri.parse('$fenixAuthServer$path');
    final bytes = utf8.encode(jsonEncode(json));
    final client = HttpClient()
      ..connectionTimeout = Duration(seconds: timeoutSeconds);
    try {
      final request = await client
          .openUrl(method, url)
          .timeout(Duration(seconds: timeoutSeconds));
      request.headers.set('User-Agent', fenixUserAgent);
      request.headers.set('Accept', 'application/json');
      request.headers.set('Content-Type', 'application/json');
      if (session != null) {
        final hawk = FenixCrypto.hawkCredentials(session);
        request.headers.set('Authorization',
            FenixCrypto.hawkHeader(
              method: method,
              url: url,
              id: hawk.id,
              key: hawk.key,
              body: bytes,
            ));
      }
      request.add(bytes);
      final response =
          await request.close().timeout(Duration(seconds: timeoutSeconds));
      final text = await utf8.decodeStream(response).timeout(
          Duration(seconds: timeoutSeconds));
      if (response.statusCode == 406) {
        throw FenixApiError('browser check needed at ${url.host}',
            status: 406);
      }
      if (response.statusCode >= 400) {
        var errno = -1;
        var message = 'HTTP ${response.statusCode}';
        try {
          final body = jsonDecode(text) as Map<String, Object?>;
          errno = (body['errno'] as num?)?.toInt() ?? -1;
          message = (body['message'] as String?) ?? message;
        } catch (_) {}
        throw FenixApiError(message,
            errno: errno < 0 ? null : errno, status: response.statusCode);
      }
      if (text.trim().isEmpty) return const {};
      return jsonDecode(text) as Map<String, Object?>;
    } on FenixApiError {
      rethrow;
    } catch (e) {
      throw FenixApiError('network: ${e.runtimeType}');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _login(String email, String password,
      {bool withMethod = true}) async {
    final body = <String, Object?>{
      'email': email,
      'authPW': FenixCrypto.authPw(email, password),
      if (withMethod) 'verificationMethod': 'email-2fa',
    };
    try {
      return await _call('POST', '/account/login', body);
    } on FenixApiError catch (e) {
      // حساب‌هایی که روش کد ایمیلی را نمی‌پذیرند ۱۰۷ می‌دهند.
      if (e.errno == 107 && withMethod) {
        return _login(email, password, withMethod: false);
      }
      rethrow;
    }
  }

  /// true یعنی کد ایمیلی لازم است.
  Future<bool> signIn(String email, String password) async {
    final data = await _login(email.trim(), password);
    final session = data['sessionToken'] as String?;
    if (session == null || session.isEmpty) {
      throw const FenixApiError('no session token');
    }
    _pendingSession = session;
    _pendingEmail = email.trim();
    if (data['verified'] != true) return true;
    await _complete(session);
    return false;
  }

  Future<void> verifyCode(String code) async {
    final session = _pendingSession;
    if (session == null) throw const FenixApiError('no pending sign-in');
    await _call('POST', '/session/verify_code', {'code': code.trim()},
        session: session);
    await _complete(session);
  }

  Future<void> _complete(String session) async {
    final data = await _call(
      'POST',
      '/oauth/token',
      {
        'client_id': fenixClientId,
        'grant_type': 'fxa-credentials',
        'scope': fenixScope,
        'access_type': 'offline',
      },
      session: session,
    );
    final access = data['access_token'] as String? ?? '';
    if (access.isEmpty) throw const FenixApiError('no access token');
    store.account = FenixAccount(
      email: _pendingEmail ?? '',
      access: access,
      refresh: (data['refresh_token'] as String?)?.isEmpty == true
          ? null
          : data['refresh_token'] as String?,
      expiresAt: _expiry(data),
    );
    _pendingSession = null;
    await store.save();
  }

  static int _expiry(Map<String, Object?> data) {
    final seconds = (data['expires_in'] as num?)?.toInt() ?? 0;
    return DateTime.now().millisecondsSinceEpoch ~/ 1000 +
        (seconds > 0 ? seconds : 86400);
  }

  /// توکن معتبر؛ در صورت نزدیک شدن انقضا تازه می‌شود.
  Future<String> accessToken({bool force = false}) async {
    final account = store.account;
    if (account == null) throw const FenixSignedOut('no account');
    if (account.signedOut) throw const FenixSignedOut('signed out');
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (!force && account.expiresAt - 120 > now) return account.access;
    final refresh = account.refresh;
    if (refresh == null) {
      store.account = account.copyWith(signedOut: true);
      await store.save();
      throw const FenixSignedOut('no refresh token');
    }
    try {
      final data = await _call('POST', '/oauth/token', {
        'client_id': fenixClientId,
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
        'scope': fenixScope,
      });
      final access = data['access_token'] as String? ?? '';
      if (access.isEmpty) throw const FenixApiError('no access token');
      store.account = account.copyWith(
        access: access,
        refresh: (data['refresh_token'] as String?)?.isEmpty == true
            ? refresh
            : data['refresh_token'] as String?,
        expiresAt: _expiry(data),
      );
      await store.save();
      return access;
    } on FenixApiError catch (e) {
      if (e.status == 400 || e.status == 401 || e.status == 403) {
        store.account = account.copyWith(signedOut: true);
        await store.save();
        throw FenixSignedOut(e.message);
      }
      rethrow;
    }
  }
}

/// گذر کوتاه‌عمر پروکسی و سهمیهٔ ماهانه.
class FenixPass {
  final String token;
  final int? quotaLimit;
  final int? quotaRemaining;
  const FenixPass(this.token, {this.quotaLimit, this.quotaRemaining});
}

class FenixGuardianClient {
  Future<FenixPass> pass(String access) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client
          .getUrl(Uri.parse('$fenixGuardian/token'))
          .timeout(const Duration(seconds: 25));
      request.headers.set('User-Agent', fenixUserAgent);
      request.headers.set('Accept', 'application/json');
      request.headers.set('Authorization', 'Bearer $access');
      final response =
          await request.close().timeout(const Duration(seconds: 25));
      final text = await utf8.decodeStream(response);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const FenixSignedOut('guardian rejected the token');
      }
      if (response.statusCode == 429) {
        throw const FenixApiError('monthly allowance used up', status: 429);
      }
      if (response.statusCode != 200) {
        throw FenixApiError('token: HTTP ${response.statusCode}',
            status: response.statusCode);
      }
      final body = jsonDecode(text) as Map<String, Object?>;
      final token = (body['token'] as String?) ?? '';
      if (token.isEmpty) throw const FenixApiError('empty proxy pass');
      int? headerInt(String name) =>
          int.tryParse(response.headers.value(name) ?? '');
      return FenixPass(
        token,
        quotaLimit: headerInt('x-quota-limit'),
        quotaRemaining: headerInt('x-quota-remaining'),
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// سرورهای FENIX: یک پروکسی Fastly MASQUE برای هر کشور، از فهرست عمومی موزیلا.
class FenixServers {
  static const String fastest = 'fastest';
  static const String recommended = 'REC';

  /// فهرست از حافظه وقتی تازه است، وگرنه از موزیلا.
  static Future<List<FenixServer>> list(FenixStore store,
      {bool force = false}) async {
    final cached = parse(store.serversJson ?? '');
    final fresh =
        DateTime.now().millisecondsSinceEpoch - store.serversAt < 12 * 3600000;
    if (!force && cached.isNotEmpty && fresh) return cached;
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      try {
        final request = await client
            .getUrl(Uri.parse(fenixServerList))
            .timeout(const Duration(seconds: 25));
        request.headers.set('User-Agent', fenixUserAgent);
        request.headers.set('Accept', 'application/json');
        final response =
            await request.close().timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) {
          throw FenixApiError('server list: HTTP ${response.statusCode}',
              status: response.statusCode);
        }
        final text = await utf8.decodeStream(response);
        final parsed = parse(text);
        if (parsed.isNotEmpty) {
          store.serversJson = text;
          store.serversAt = DateTime.now().millisecondsSinceEpoch;
          await store.save();
          return parsed;
        }
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
    return cached;
  }

  /// یک سرور برای هر کشور؛ ورودی «anycast» و سرور قرنطینه‌شده کنار گذاشته می‌شود.
  static List<FenixServer> parse(String json) {
    try {
      final root = jsonDecode(json) as Map<String, Object?>;
      final data = root['data'] as List<Object?>? ?? const [];
      final out = <String, FenixServer>{};
      for (final raw in data) {
        final record = raw as Map<String, Object?>;
        final country = (record['country'] as Map<String, Object?>?) ?? record;
        final code = ((country['code'] as String?) ?? '').toUpperCase();
        final name = (country['name'] as String?) ?? '';
        if (code.isEmpty || name.toLowerCase().contains('anycast')) continue;
        final cities = country['cities'] as List<Object?>?;
        if (cities == null) continue;
        var found = false;
        for (final rawCity in cities) {
          if (found) break;
          final servers =
              (rawCity as Map<String, Object?>)['servers'] as List<Object?>?;
          if (servers == null) continue;
          for (final rawServer in servers) {
            final server = rawServer as Map<String, Object?>;
            if (server['quarantined'] == true) continue;
            final host = (server['hostname'] as String?) ?? '';
            final port = (server['port'] as num?)?.toInt() ?? 0;
            if (host.isEmpty || port < 1 || port > 65535) continue;
            out.putIfAbsent(code, () => FenixServer(code, name, host, port));
            found = true;
            break;
          }
        }
      }
      return out.values.toList();
    } catch (_) {
      return const [];
    }
  }

  /// میلی‌ثانیهٔ دست‌دادن کامل TLS، یا null اگر در زمان مقرر پاسخ نیاید.
  static Future<int?> handshakeMs(FenixServer server,
      {int timeoutMs = 4000}) async {
    final watch = Stopwatch()..start();
    Socket? raw;
    try {
      raw = await Socket.connect(server.host, server.port,
          timeout: Duration(milliseconds: timeoutMs));
      final secure = await SecureSocket.secure(raw, host: server.host)
          .timeout(Duration(milliseconds: timeoutMs));
      secure.destroy();
      return watch.elapsedMilliseconds;
    } catch (_) {
      return null;
    } finally {
      raw?.destroy();
    }
  }
}

/// ساخت کانفیگ Xray برای FENIX. پروکسی فقط TCP می‌برد، پس QUIC رد می‌شود.
class FenixConfig {
  static const int socksPort = 10818;

  static List<String> lanRanges = const [
    '10.0.0.0/8',
    '172.16.0.0/12',
    '192.168.0.0/16',
    '127.0.0.0/8',
    '169.254.0.0/16',
    '100.64.0.0/10',
    'fe80::/10',
    'fd00::/8',
    '::1/128',
  ];

  static const List<String> blockPage = [
    '10.10.34.0/24',
    '2001:4188:2:600::/64',
  ];

  static Map<String, Object?> outbound(
    String tag,
    FenixServer server,
    String address,
    String token, {
    bool http1 = false,
  }) =>
      {
        'tag': tag,
        'protocol': 'http',
        'settings': {
          'servers': [
            {'address': address, 'port': server.port}
          ],
          'headers': {'Proxy-Authorization': 'Bearer $token'},
        },
        'streamSettings': {
          'network': 'tcp',
          'security': 'tls',
          'tlsSettings': {
            'serverName': server.host,
            'alpn': [http1 ? 'http/1.1' : 'h2'],
            'fingerprint': 'chrome',
          },
          'sockopt': {'tcpKeepAliveIdle': 30, 'tcpKeepAliveInterval': 15},
        },
      };

  /// تونل کامل: یک ورودی mixed، یک خروجی FENIX، DNS داخل تونل و UDP بسته.
  static String build(
    FenixServer server,
    String token, {
    String? address,
    int localPort = socksPort,
    bool http1 = false,
  }) {
    final dial = (address == null || address.isEmpty) ? server.host : address;
    final config = <String, Object?>{
      'remarks': fenixRemarks,
      'log': {'loglevel': 'warning'},
      'inbounds': [
        {
          'tag': 'socks',
          'port': localPort,
          'listen': '127.0.0.1',
          'protocol': 'mixed',
          'settings': {'auth': 'noauth', 'udp': true},
          'sniffing': {
            'enabled': true,
            'destOverride': ['http', 'tls'],
          },
        },
      ],
      'outbounds': [
        outbound('fenix-0', server, dial, token, http1: http1),
        {'tag': 'direct', 'protocol': 'freedom'},
        {'tag': 'dns-out', 'protocol': 'dns'},
        {'tag': 'blocked', 'protocol': 'blackhole'},
      ],
      'dns': {
        'tag': 'fenix-dns',
        'servers': [
          'fakedns',
          {'address': 'https://1.1.1.1/dns-query'},
          {'address': 'https://8.8.8.8/dns-query'},
        ],
        'queryStrategy': 'UseIPv4',
      },
      'fakedns': [
        {'ipPool': '198.18.0.0/15', 'poolSize': 65535}
      ],
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': [
          {
            'type': 'field',
            'port': '53',
            'outboundTag': 'dns-out',
          },
          {
            'type': 'field',
            'inboundTag': ['fenix-dns'],
            'outboundTag': 'fenix-0',
          },
          {
            'type': 'field',
            'ip': blockPage,
            'outboundTag': 'blocked',
          },
          {
            'type': 'field',
            'ip': lanRanges,
            'outboundTag': 'direct',
          },
          {
            'type': 'field',
            'network': 'udp',
            'outboundTag': 'blocked',
          },
          {
            'type': 'field',
            'network': 'tcp',
            'outboundTag': 'fenix-0',
          },
        ],
      },
    };
    return jsonEncode(config);
  }
}
