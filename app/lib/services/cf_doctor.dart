import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Cloudflare Doctor — پورت `engines/cfdoctor` (بخش مدل، دسته‌بندی و گزارش).
/// یک اجرا نشان می‌دهد این خط کاربر در کدام لایه به کلادفلر نمی‌رسد.
/// آزمون‌های شبکه در `cf_probes.dart` هستند؛ اجرای مرحله‌ای در `cf_doctor_run.dart`.

/// یک آزمون. هیچ نشانی، سرآیند یا پیام خطا داخل این مدل نمی‌رود.
class CfEvidence {
  final String id;
  final String route;
  final String code;
  final int http;
  final int elapsedMs;
  final int atMs;
  final List<int> errors;
  final Map<String, int> numbers;
  final String target;
  final Map<String, String> tags;

  const CfEvidence(
    this.id,
    this.route, {
    this.code = 'unknown',
    this.http = 0,
    this.elapsedMs = 0,
    this.atMs = 0,
    this.errors = const <int>[],
    this.numbers = const <String, int>{},
    this.target = '',
    this.tags = const <String, String>{},
  });

  bool get ok => code == 'ok';

  CfEvidence copyWith({
    String? code,
    int? http,
    int? elapsedMs,
    int? atMs,
    Map<String, int>? numbers,
    List<int>? errors,
    Map<String, String>? tags,
    String? target,
  }) =>
      CfEvidence(
        id,
        route,
        code: code ?? this.code,
        http: http ?? this.http,
        elapsedMs: elapsedMs ?? this.elapsedMs,
        atMs: atMs ?? this.atMs,
        errors: errors ?? this.errors,
        numbers: numbers ?? this.numbers,
        target: target ?? this.target,
        tags: tags ?? this.tags,
      );

  /// پاسخ HTTP را به شواهد تبدیل می‌کند. فقط نشانه‌ها، نه محتوا.
  static CfEvidence httpResult(
    String id,
    String route,
    int status,
    Map<String, String> headers,
    String body, {
    bool privateEndpoint = false,
    int elapsedMs = 0,
  }) {
    var errors = <int>[];
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['errors'] is List) {
        for (final e in (decoded['errors'] as List)) {
          if (e is Map && e['code'] is int) {
            final n = e['code'] as int;
            if (n > 0 && n < 100000 && errors.length < 6) errors.add(n);
          }
        }
      }
    } catch (_) {}
    final tags = <String, String>{};
    for (final e in headers.entries) {
      if (e.key.toLowerCase() != 'cf-ray') continue;
      final ray = e.value.split('-').last;
      if (RegExp(r'^[A-Z]{3}$').hasMatch(ray)) tags['colo'] = ray;
      break;
    }
    if (!privateEndpoint) {
      for (final line in const LineSplitter().convert(body)) {
        final i = line.indexOf('=');
        if (i <= 0) continue;
        final k = line.substring(0, i);
        final v = line.substring(i + 1);
        if (safeTag(k, v)) tags[k] = v;
      }
    }
    final blocked = body.contains('10.10.34.');
    return CfEvidence(
      id,
      route,
      code: blocked
          ? 'http_blockpage'
          : (status >= 200 && status <= 299 ? 'ok' : 'http_status'),
      http: status,
      elapsedMs: elapsedMs,
      errors: errors,
      numbers: {
        'bytes': utf8.encode(body).length,
        'private': privateEndpoint ? 1 : 0,
        'cf': headers.entries.any((e) =>
                e.key.toLowerCase() == 'server' &&
                e.value.toLowerCase() == 'cloudflare')
            ? 1
            : 0,
      },
      tags: tags,
    );
  }

  /// نام لایه از نوع خطا. پیام خطا هرگز ثبت نمی‌شود.
  static CfEvidence failure(
    String id,
    String route,
    String phase,
    Object error, {
    int ms = 0,
  }) {
    if (error is HandshakeException || error is TlsException) {
      return CfEvidence(id, route, code: 'cert_unexpected', elapsedMs: ms);
    }
    final kind = switch (error) {
      SocketException e => e.osError?.errorCode == 111
          ? 'refused'
          : (e.message.toLowerCase().contains('timed out') ? 'timeout' : 'reset'),
      TimeoutException() => 'timeout',
      FileSystemException() => 'error',
      _ => 'error',
    };
    return CfEvidence(id, route, code: '${phase}_$kind', elapsedMs: ms);
  }

  static bool safeTag(String key, String value) => switch (key) {
        'colo' => RegExp(r'^[A-Z]{3}$').hasMatch(value),
        'loc' => RegExp(r'^[A-Z]{2}$').hasMatch(value),
        'http' => const {'http/1.1', 'http/2', 'http/3', 'h2', 'h3'}
            .contains(value),
        'tls' => const {'TLSv1.2', 'TLSv1.3', 'off'}.contains(value),
        'sni' => const {'plaintext', 'encrypted', 'off'}.contains(value),
        'warp' => const {'on', 'off', 'plus'}.contains(value),
        'kex' => const {
            'X25519',
            'X25519MLKEM768',
            'X25519Kyber768Draft00',
            'P-256',
            'P-384'
          }.contains(value),
        'type' => const {
            'application/json',
            'text/plain',
            'text/html',
            'application/dns-message',
            'application/octet-stream'
          }.contains(value),
        _ => false,
      };
}

enum CfVerdict { pass, degraded, fail, skipped }

class CfStageResult {
  final CfVerdict verdict;
  final String layer;
  const CfStageResult(this.verdict, this.layer);
}

/// نشانی‌های خصوصی و نامعتبر. آزمون باید بداند پاسخ واقعی است یا نه.
class CfBogon {
  static bool isBogon(String ip) {
    final parsed = InternetAddress.tryParse(ip);
    if (parsed == null) return true;
    final bytes = parsed.rawAddress;
    if (bytes.length == 16) {
      if (bytes[0] != 0x26 || bytes[1] != 0x06) return true;
      final prefix = bytes.take(8).join(',');
      if (prefix == '32,1,65,136,0,2,6,0') return true;
      return false;
    }
    final a = bytes[0];
    final c = bytes[1];
    if (a == 0 || a == 10 || a == 127 || a >= 224) return true;
    if (a == 100 && c >= 64 && c <= 127) return true;
    if (a == 169 && c == 254) return true;
    if (a == 172 && c >= 16 && c <= 31) return true;
    if (a == 192 && (c == 0 || c == 168)) return true;
    if (a == 198 && (c == 18 || c == 19 || c == 51)) return true;
    if (a == 203 && c == 0) return true;
    return false;
  }

  static const List<String> ranges = [
    '173.245.48.0/20',
    '103.21.244.0/22',
    '103.22.200.0/22',
    '103.31.4.0/22',
    '141.101.64.0/18',
    '108.162.192.0/18',
    '190.93.240.0/20',
    '188.114.96.0/20',
    '197.234.240.0/22',
    '198.41.128.0/17',
    '162.158.0.0/15',
    '104.16.0.0/13',
    '104.24.0.0/14',
    '172.64.0.0/13',
    '131.0.72.0/22',
  ];

  static bool isCloudflare(String ip) {
    if (isBogon(ip)) return false;
    if (ip.contains(':')) return ip.toLowerCase().startsWith('2606:4700:');
    final parsed = InternetAddress.tryParse(ip);
    if (parsed == null) return false;
    final bytes = parsed.rawAddress;
    final value = (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    for (final range in ranges) {
      final parts = range.split('/');
      final bits = int.parse(parts[1]);
      final base = InternetAddress.tryParse(parts[0]);
      if (base == null) continue;
      final b = base.rawAddress;
      final baseValue =
          (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
      final mask = bits == 0 ? 0 : (0xffffffff << (32 - bits)) & 0xffffffff;
      if (value & mask == baseValue & mask) return true;
    }
    return false;
  }
}

class CfDoctorPlan {
  final String version;
  final List<String> ips;
  final List<String> hosts;
  final List<int> ports;
  final int maxAttempts;
  final Duration maxTime;
  final int timeoutMs;
  final int repeats;
  final Set<String> core;
  final Map<String, Set<String>> mapping;
  final Set<String> all;

  const CfDoctorPlan({
    this.version = '1',
    this.ips = defaultIps,
    this.hosts = defaultHosts,
    this.ports = const [443, 8443, 2053, 2083, 2087, 2096],
    this.maxAttempts = 900,
    this.maxTime = const Duration(minutes: 8),
    this.timeoutMs = 4000,
    this.repeats = 2,
    this.core = coreIds,
    this.mapping = flagMapping,
    this.all = allIds,
  });

  /// بازه‌های anycast کلادفلر؛ دو نشانی از هر /16.
  static const List<String> defaultIps = [
    '104.16.113.28', '104.16.179.102', '104.17.120.41', '104.17.190.119',
    '104.18.127.54', '104.18.201.136', '104.19.134.67', '104.19.212.153',
    '104.20.141.80', '104.20.223.170', '104.21.148.93', '104.21.234.187',
    '104.22.155.106', '104.22.245.204', '104.23.162.119', '104.23.6.221',
    '104.24.169.132', '104.24.17.38', '104.25.176.145', '104.25.28.55',
    '104.26.183.158', '104.26.39.72', '104.27.190.171', '104.27.50.89',
    '172.64.72.232', '172.64.82.98', '172.65.77.235', '172.65.91.105',
    '172.66.82.238', '172.66.100.112', '172.67.87.41', '172.67.109.119',
    '172.68.92.44', '172.68.118.126', '172.69.97.47', '172.69.127.133',
    '172.70.102.50', '172.70.136.140', '172.71.107.53', '172.71.145.147',
    '188.114.96.98', '188.114.96.140', '188.114.97.101', '188.114.97.145',
    '188.114.98.104', '188.114.98.150', '188.114.99.107', '188.114.99.155',
  ];

  static const List<String> defaultHosts = [
    'api.cloudflare.com',
    'www.cloudflare.com',
    'workers.dev',
    'cloudflare-ech.com',
    'dash.cloudflare.com',
    'speed.cloudflare.com',
    'cdnjs.cloudflare.com',
    'challenges.cloudflare.com',
    'one.one.one.one',
    'cloudflare-dns.com',
    'api.cloudflareclient.com',
    'engage.cloudflareclient.com',
    'crypto.cloudflare.com',
  ];

  static const List<String> witnesses = [
    'www.google.com',
    'www.wikipedia.org',
    'www.msftconnecttest.com',
    'www.aparat.com',
    'www.digikala.com',
  ];

  static const Set<String> coreIds = {
    'T6', 'D1', 'D2', 'D5', 'D7', 'D10', 'T1', 'T2',
    'S1', 'S2', 'S3', 'F1', 'F3', 'F6', 'F8', 'X1', 'X2', 'Q1', 'R1',
  };

  static const Set<String> allIds = {
    'D1', 'D2', 'D3', 'D4', 'D5', 'D6', 'D7', 'D8', 'D9', 'D10', 'D11',
    'T1', 'T2', 'T3', 'T4', 'T5', 'T6',
    'S1', 'S2', 'S3', 'S4', 'S5', 'S6',
    'H1', 'H2', 'H3', 'H4',
    'X1', 'X2', 'X3', 'X4',
    'Q1', 'Q2', 'R1', 'R2', 'W1', 'W2',
    'C1', 'C2', 'C3', 'C4', 'C5', 'C6', 'C7', 'C8', 'C9', 'C10',
  };

  static const Map<String, Set<String>> flagMapping = {
    'DNS_POISONED': {'D3', 'D4', 'D6', 'D8', 'D9', 'D11'},
    'IP_BLOCK_ALL': {'T1', 'T2', 'T3', 'T4', 'T5', 'C5'},
    'IP_BLOCK_PARTIAL': {'T1', 'T2', 'T3', 'T4', 'T5', 'C5'},
    'SNI_BLOCK': {'S1', 'S4', 'S5', 'S6', 'F2', 'F4', 'F5', 'F7', 'F9'},
    'TLS_BLOCK_ALL': {'S1', 'S4', 'S5', 'S6', 'F2', 'F4', 'F5', 'F7', 'F9'},
    'SILENT_AFTER_TLS': {'X3', 'X4', 'W1', 'F10', 'F11', 'H4', 'Q2'},
    'UDP_SUSPECT': {'Q2'},
  };
}

/// خطای کاربر را به یک یا چند پرچم تبدیل می‌کند. خالص، پس آزمون‌پذیر.
class CfTriage {
  static Set<String> classify(List<CfEvidence> rows) {
    final flags = <String>{};
    final domestic = rows.where((r) => r.id == 'T6' && r.route == 'domestic');
    final foreign = rows.where((r) => r.id == 'T6' && r.route == 'foreign');
    final reached = rows.any((r) =>
        r.ok && const {'T1', 'X1', 'X2'}.contains(r.id));
    final controlsComplete = domestic.length >= 2 && foreign.length >= 3;
    if (controlsComplete &&
        domestic.every((r) => !r.ok) &&
        foreign.every((r) => !r.ok) &&
        !reached) {
      flags.add('NO_CONNECTIVITY');
    }
    if (controlsComplete &&
        domestic.any((r) => r.ok) &&
        foreign.every((r) => !r.ok) &&
        !reached) {
      flags.add('NO_INTERNATIONAL');
    }
    if (rows.any((r) => r.code == 'dns_bogon')) flags.add('DNS_POISONED');
    final tcp = rows.where((r) => r.id == 'T1').toList();
    if (tcp.isNotEmpty && tcp.every((r) => !r.ok)) {
      flags.add('IP_BLOCK_ALL');
    } else if (tcp.any((r) => !r.ok)) {
      flags.add('IP_BLOCK_PARTIAL');
    }
    final tls = rows.where((r) => r.id == 'S1').toList();
    if (tls.isNotEmpty &&
        tls.every((r) => r.numbers['tls'] != 1) &&
        tcp.any((r) => r.ok)) {
      flags.add('TLS_BLOCK_ALL');
    }
    if (tls.any((r) => r.numbers['tls'] == 1) &&
        tls.any((r) => r.code.startsWith('tls_'))) {
      flags.add('SNI_BLOCK');
    }
    if (rows.any((r) =>
        r.numbers['tls'] == 1 &&
        const {'http_timeout', 'http_eof', 'stall'}.contains(r.code))) {
      flags.add('SILENT_AFTER_TLS');
    }
    if (rows.any((r) => r.id == 'Q1' && !r.ok)) flags.add('UDP_SUSPECT');
    if (flags.isEmpty && rows.any((r) => r.id == 'X1' && r.ok)) {
      flags.add('OK');
    }
    return flags;
  }
}

enum CfOverall { noInternet, noInternational, allGood, problems, partial }

enum CfFinding {
  dnsPoisoned,
  ipBlockAll,
  ipBlockPartial,
  sniBlock,
  tlsBlockAll,
  silentAfterTls,
  udpSuspect,
  accountNetwork,
  accountRouteOnly,
  accountAuth,
  accountRatelimit,
  accountSetup,
  accountServer,
  accountSomeFailed,
  panelHost,
  panelSub,
  panelParse,
  configTcp,
  configTls,
  configWs,
  configQuota,
  configProxy,
  configEgress,
  configApp,
  configCore,
  configSomeFailed,
  scanNotCdn,
  scanTcp,
  scanTls,
  scanWs,
  scanProxy,
  scanEgress,
  scanCore,
}

enum CfWorks {
  doh,
  dot,
  fakeSniDns,
  altPort,
  noSni,
  fakeSni,
  mixedCaseSni,
  fragment,
  tls12,
  tls13,
  http2,
  configFragment,
  configFingerprint,
  configTlsShape,
  configEch,
  configXhttp,
  configCleanIp,
  configPort,
  configMixedSni,
  scanCanWork,
}

class CfAdvice {
  final CfOverall overall;
  final List<CfFinding> findings;
  final List<CfWorks> works;
  final List<CfFinding> notes;

  const CfAdvice(this.overall, this.findings, this.works,
      [this.notes = const []]);

  bool get allGood => overall == CfOverall.allGood;

  /// چیزی که کاربر باید بخواند؛ کوتاه و به ترتیب اهمیت.
  static String findingText(CfFinding f, bool fa) {
    const fa1 = {
      'dnsPoisoned': 'پاسخ DNS این خط دستکاری شده است.',
      'ipBlockAll': 'هیچ نشانی کلادفلر از این خط باز نمی‌شود.',
      'ipBlockPartial': 'بخشی از نشانی‌های کلادفلر بسته است.',
      'sniBlock': 'با نام دامنه، دست‌دادن TLS قطع می‌شود.',
      'tlsBlockAll': 'دست‌دادن TLS به کلادفلر کامل بسته است.',
      'silentAfterTls': 'TLS برقرار می‌شود ولی پاسخ داده نمی‌شود.',
      'udpSuspect': 'UDP بسته است یا بی‌پاسخ می‌ماند.',
      'accountNetwork': 'حساب کلادفلر از این خط در دسترس نیست.',
      'accountRouteOnly': 'حساب فقط از مسیر جایگزین پاسخ داد.',
      'accountAuth': 'کلید حساب پذیرفته نشد.',
      'accountRatelimit': 'کلادفلر درخواست را محدود کرده است.',
      'accountSetup': 'حساب آماده نیست: زیردامنه یا ایمیل تأیید نشده.',
      'accountServer': 'خطای سمت سرور کلادفلر.',
      'accountSomeFailed': 'یکی از حساب‌ها کار نکرد.',
      'panelHost': 'میزبان پنل پاسخ نداد.',
      'panelSub': 'اشتراک پنل خوانده نشد.',
      'panelParse': 'بخشی از کانفیگ‌های پنل خوانده نشد.',
      'configTcp': 'اتصال TCP به کانفیگ برقرار نشد.',
      'configTls': 'TLS کانفیگ برقرار نشد.',
      'configWs': 'WebSocket کانفیگ بسته شد.',
      'configQuota': 'کانفیگ سهمیه تمام کرده یا خطا می‌دهد.',
      'configProxy': 'دست‌دادن پروکسی انجام نشد.',
      'configEgress': 'کانفیگ وصل شد ولی خروجی ندارد.',
      'configApp': 'درخواست نهایی از کانفیگ انجام نشد.',
      'configCore': 'هستهٔ اتصال کانفیگ را نپذیرفت.',
      'configSomeFailed': 'بعضی کانفیگ‌ها وصل نشدند.',
      'scanNotCdn': 'کانفیگ اسکن مال کلادفلر نیست.',
      'scanTcp': 'اسکنر به کانفیگ نرسید.',
      'scanTls': 'اسکنر TLS را کامل نکرد.',
      'scanWs': 'اسکنر WebSocket را رد نکرد.',
      'scanProxy': 'اسکنر پروکسی را رد نکرد.',
      'scanEgress': 'اسکنر خروجی نگرفت.',
      'scanCore': 'هستهٔ اسکن کانفیگ را نپذیرفت.',
    };
    const en = {
      'dnsPoisoned': 'DNS answers are tampered with on this line.',
      'ipBlockAll': 'No Cloudflare address is reachable.',
      'ipBlockPartial': 'Some Cloudflare addresses are blocked.',
      'tlsBlockAll': 'The TLS handshake to Cloudflare fails.',
      'sniBlock': 'The TLS handshake fails when the name is sent.',
      'silentAfterTls': 'TLS opens, then the server stays silent.',
      'udpSuspect': 'UDP is blocked or silent.',
      'accountNetwork': 'The Cloudflare account is unreachable.',
      'accountRouteOnly': 'The account answered only on another route.',
      'accountAuth': 'Cloudflare rejected the key.',
      'accountRatelimit': 'Cloudflare is rate limiting requests.',
      'accountSetup': 'The account is not ready: subdomain or email.',
      'accountServer': 'Cloudflare returned a server error.',
      'accountSomeFailed': 'One account failed.',
      'panelHost': 'The panel host did not answer.',
      'panelSub': 'The panel subscription could not be read.',
      'panelParse': 'Some panel configs could not be read.',
      'configTcp': 'TCP to the config failed.',
      'configTls': 'TLS for the config failed.',
      'configWs': 'The config WebSocket closed.',
      'configQuota': 'The config is out of quota or broken.',
      'configProxy': 'The proxy handshake failed.',
      'configEgress': 'The config connected but has no egress.',
      'configApp': 'The final request through the config failed.',
      'configCore': 'The core does not run the config.',
      'configSomeFailed': 'Some configs did not connect.',
      'scanNotCdn': 'The scan config is not on Cloudflare.',
      'scanTcp': 'The scanner did not reach the config.',
      'scanTls': 'The scanner did not finish TLS.',
      'scanWs': 'The scanner did not pass WebSocket.',
      'scanProxy': 'The scanner did not pass the proxy.',
      'scanEgress': 'The scanner got no egress.',
      'scanCore': 'The scan core does not run the config.',
    };
    return (fa ? fa1 : en)[f.name] ?? f.name;
  }

  static String worksText(CfWorks w, bool fa) {
    const fa1 = {
      'doh': 'DNS رمزنگاری‌شده (DoH) کار می‌کند',
      'dot': 'DNS روی TLS کار می‌کند',
      'fakeSniDns': 'DNS با نام جعلی کار می‌کند',
      'altPort': 'پورت جایگزین کلادفلر باز است',
      'noSni': 'TLS بدون نام کار می‌کند',
      'fakeSni': 'TLS با نام جعلی کار می‌کند',
      'mixedCaseSni': 'تغییر بزرگی حروف نام کار می‌کند',
      'fragment': 'تکه‌تکه‌کردن ClientHello کار می‌کند',
      'tls12': 'TLS 1.2 کار می‌کند',
      'tls13': 'TLS 1.3 کار می‌کند',
      'http2': 'HTTP/2 کار می‌کند',
      'configFragment': 'کانفیگ با fragment وصل می‌شود',
      'configFingerprint': 'کانفیگ با fingerprint دیگر وصل می‌شود',
      'configTlsShape': 'کانفیگ با شکل TLS دیگر وصل می‌شود',
      'configEch': 'کانفیگ با ECH وصل می‌شود',
      'configXhttp': 'کانفیگ با XHTTP وصل می‌شود',
      'configCleanIp': 'کانفیگ با IP تمیز وصل می‌شود',
      'configPort': 'کانفیگ با پورت دیگر وصل می‌شود',
      'configMixedSni': 'کانفیگ با نام دیگر وصل می‌شود',
      'scanCanWork': 'اسکنر از این خط کار می‌کند',
    };
    const en = {
      'doh': 'Encrypted DNS (DoH) works',
      'dot': 'DNS over TLS works',
      'fakeSniDns': 'DNS works with a fake name',
      'altPort': 'An alternate Cloudflare port is open',
      'noSni': 'TLS works with no name',
      'fakeSni': 'TLS works with a fake name',
      'mixedCaseSni': 'Changing the case of the name works',
      'fragment': 'Splitting ClientHello works',
      'tls12': 'TLS 1.2 works',
      'tls13': 'TLS 1.3 works',
      'http2': 'HTTP/2 works',
      'configFragment': 'The config connects with fragment',
      'configFingerprint': 'The config connects with another fingerprint',
      'configTlsShape': 'The config connects with another TLS shape',
      'configEch': 'The config connects with ECH',
      'configXhttp': 'The config connects with XHTTP',
      'configCleanIp': 'The config connects with a clean IP',
      'configPort': 'The config connects on another port',
      'configMixedSni': 'The config connects with another name',
      'scanCanWork': 'The scanner works on this line',
    };
    return (fa ? fa1 : en)[w.name] ?? w.name;
  }
}

/// تبدیل شواهد به چند جملهٔ ساده برای کاربر. خالص.
class CfAdviceBuilder {
  static CfAdvice build(
    List<CfEvidence> rows,
    Set<String> flags, {
    required bool complete,
  }) {
    final findings = <CfFinding>[];
    final notes = <CfFinding>[];
    if (flags.contains('IP_BLOCK_ALL')) {
      findings.add(CfFinding.ipBlockAll);
    } else if (flags.contains('IP_BLOCK_PARTIAL')) {
      notes.add(CfFinding.ipBlockPartial);
    }
    if (flags.contains('TLS_BLOCK_ALL')) {
      findings.add(CfFinding.tlsBlockAll);
    } else if (flags.contains('SNI_BLOCK')) {
      notes.add(CfFinding.sniBlock);
    }
    if (flags.contains('DNS_POISONED')) notes.add(CfFinding.dnsPoisoned);
    if (flags.contains('SILENT_AFTER_TLS')) {
      notes.add(CfFinding.silentAfterTls);
    }
    if (flags.contains('UDP_SUSPECT')) notes.add(CfFinding.udpSuspect);

    final ok = rows.where((r) => r.ok).toList();
    bool any(List<String> ids) => ok.any((r) => ids.contains(r.id));

    final works = <CfWorks>[];
    if (any(const ['D2', 'D3', 'D4', 'D5', 'D6', 'D9'])) {
      works.add(CfWorks.doh);
    }
    if (any(const ['D8'])) works.add(CfWorks.dot);
    if (any(const ['D10'])) works.add(CfWorks.fakeSniDns);
    if (ok.any((r) => r.id == 'T2' && !r.route.endsWith(':443'))) {
      works.add(CfWorks.altPort);
    }
    if (any(const ['S3', 'S4'])) works.add(CfWorks.mixedCaseSni);
    if (any(const ['S5'])) works.add(CfWorks.fakeSni);
    if (any(const ['H3', 'H4'])) works.add(CfWorks.http2);

    final overall = flags.contains('NO_CONNECTIVITY')
        ? CfOverall.noInternet
        : flags.contains('NO_INTERNATIONAL')
            ? CfOverall.noInternational
            : findings.isEmpty && complete
                ? CfOverall.allGood
                : findings.isEmpty
                    ? CfOverall.partial
                    : CfOverall.problems;
    return CfAdvice(overall, findings, works, notes);
  }
}

/// گزارش متنی برای فرستادن به پشتیبانی. نشانی و محتوا در آن نیست.
class CfDoctorReport {
  static String token(String s) => s
      .substring(0, s.length > 64 ? 64 : s.length)
      .replaceAll(RegExp(r'[^A-Za-z0-9_.:(),+/-]'), '_');

  static String hash(String value) {
    var h = 0;
    for (final unit in utf8.encode(value)) {
      h = (h * 31 + unit) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0').substring(0, 6);
  }

  static String render({
    required String plan,
    required List<CfEvidence> rows,
    required Set<String> flags,
    required List<String> decisions,
    required bool complete,
    Map<String, String> environment = const {},
    required CfAdvice advice,
  }) {
    final buffer = StringBuffer()
      ..writeln('HEADER MLMVPN DOCTOR v3 plan=${token(plan)} complete=$complete');
    for (final entry in environment.entries) {
      buffer.writeln('${token(entry.key)}=${token(entry.value)}');
    }
    final sortedFlags = flags.toList()..sort();
    buffer.writeln('TRIAGE flags=${sortedFlags.map(token).join(',')}');
    for (final d in decisions.take(200)) {
      buffer.writeln(token(d));
    }
    buffer.writeln(
        'SUMMARY DOCTOR v3 flags=${sortedFlags.map(token).join(',')} overall=${advice.overall.name}');
    buffer.writeln(
        'VERDICT ${complete ? 'finished' : 'partial:interrupted_or_budget'}');
    final winners = rows
        .where((r) => r.ok && (r.http >= 200 && r.http <= 299))
        .map((r) => '${r.id}:${r.route}')
        .toSet()
        .take(50)
        .map(token);
    buffer.writeln('WINNERS ${winners.join(',')}');
    buffer.writeln(
        'TABLES attempts=${rows.length} success=${rows.where((r) => r.ok).length} failed=${rows.where((r) => !r.ok).length}');
    buffer.writeln('RAW');
    for (final r in rows.take(900)) {
      final map = <String, Object?>{
        'id': token(r.id),
        'r': token(r.route),
        'c': token(r.code),
        'ms': r.elapsedMs,
        'at': r.atMs,
        if (r.http != 0) 'h': r.http,
        if (r.errors.isNotEmpty) 'e': r.errors.take(6).toList(),
        if (r.numbers.isNotEmpty)
          'n': r.numbers.map((k, v) => MapEntry(token(k), v)),
      };
      buffer.writeln(jsonEncode(map));
    }
    return buffer.toString();
  }
}
