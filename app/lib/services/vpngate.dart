import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cf_account.dart';
import '../models/openvpn_profile.dart';
import 'cf_api.dart';
import 'openvpn_service.dart';

/// یک سطر از فهرست عمومی VPN Gate.
///
/// همان پانزده ستون CSV تارنمای `vpngate.net/api/iphone/`.
class VpnGateServer {
  VpnGateServer({
    required this.hostName,
    required this.ip,
    required this.score,
    required this.ping,
    required this.speedBps,
    required this.countryLong,
    required this.countryShort,
    required this.sessions,
    required this.uptimeMs,
    required this.operator,
    required this.configBase64,
    required this.remoteHost,
    required this.remotePort,
  });

  final String hostName;
  final String ip;
  final int score;
  final int ping;
  final int speedBps;
  final String countryLong;
  final String countryShort;
  final int sessions;
  final int uptimeMs;
  final String operator;

  /// متن `.ovpn` این سرور، base64.
  final String configBase64;
  final String remoteHost;
  final int remotePort;

  String get id => 'vpngate_$hostName';

  /// سرعت را VPN Gate با بایت بر ثانیه می‌دهد.
  double speedMbps() => speedBps * 8.0 / 1000000.0;

  /// رله‌های خود پروژه (`public-vpn-*`) پایدارترند.
  bool get isOfficialRelay => hostName.startsWith('public-vpn-');

  /// متن کانفیگ OpenVPN این سرور.
  String ovpnText() => utf8.decode(base64.decode(configBase64));
}

/// خواندن CSV فهرست VPN Gate.
///
/// یک سطر خراب کل فهرست را از بین نمی‌برد.
class VpnGateCsv {
  VpnGateCsv._();

  static final RegExp _remote =
      RegExp(r'^\s*remote\s+(\S+)\s+(\d+)', multiLine: true);

  static List<VpnGateServer> parse(String csv) {
    final out = <VpnGateServer>[];
    for (final raw in const LineSplitter().convert(csv)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      // سرآغاز `*vpn_servers`، ستون‌ها و پایان `*` را رد می‌کند.
      if (line.startsWith('*') || line.startsWith('#')) continue;

      final parts = line.split(',');
      if (parts.length < 15) continue;

      final configBase64 = parts[14].trim();
      final hostName = parts[0].trim();
      if (configBase64.isEmpty || hostName.isEmpty) continue;

      var remoteHost = parts[1].trim();
      var remotePort = 0;
      try {
        final text = utf8.decode(base64.decode(configBase64));
        final match = _remote.firstMatch(text);
        if (match != null) {
          remoteHost = match.group(1)!;
          remotePort = int.tryParse(match.group(2)!) ?? 0;
        }
      } catch (_) {
        // base64 خراب: سطر با IP و پورت صفر می‌ماند.
      }

      final short = parts[6].trim().toUpperCase();
      out.add(VpnGateServer(
        hostName: hostName,
        ip: parts[1].trim(),
        score: int.tryParse(parts[2].trim()) ?? 0,
        ping: int.tryParse(parts[3].trim()) ?? -1,
        speedBps: int.tryParse(parts[4].trim()) ?? 0,
        countryLong: parts[5].trim(),
        countryShort: RegExp(r'^[A-Z]{2}$').hasMatch(short) ? short : 'XX',
        sessions: int.tryParse(parts[7].trim()) ?? 0,
        uptimeMs: int.tryParse(parts[8].trim()) ?? 0,
        operator: parts[12].trim(),
        configBase64: configBase64,
        remoteHost: remoteHost,
        remotePort: remotePort,
      ));
    }
    return out;
  }
}

/// فهرست سرورهای VPN Gate و اتصال به آن‌ها.
///
/// مسیرها به ترتیب: مستقیم، سه رلهٔ متنی، بعد نسخهٔ ذخیره‌شده روی گوشی، و در
/// آخر فهرست داخل برنامه. `vpngate.net` در ایران مسدود است، پس رله لازم می‌شود.
class VpnGateService {
  VpnGateService._();

  static const String _api = 'http://www.vpngate.net/api/iphone/';
  static const String _csvKey = 'vpngate_csv_v1';
  static const String _fetchedKey = 'vpngate_fetched_v1';
  static const String _asset = 'assets/vpngate_default_servers.csv';
  static const String _relayAsset = 'assets/vpngate_relay_worker.js';
  static const String _relaysKey = 'vpngate_relays_v1';
  static const String relayScript = 'hasan-vpngate';

  static List<String> _relays = const [];

  static List<VpnGateServer> _servers = const [];
  static String? error;
  static String source = '';
  static int fetchedAt = 0;
  static bool loading = false;

  static List<VpnGateServer> get servers => _servers;

  /// خواندن فهرست. با `force` شبکه امتحان می‌شود، وگرنه نسخهٔ روی گوشی.
  static Future<List<VpnGateServer>> refresh({bool force = false}) async {
    if (loading) return _servers;
    loading = true;
    error = null;
    try {
      await loadRelays();
      if (!force) {
        final offline = await _offline();
        if (offline.isNotEmpty) {
          _servers = offline;
          return _servers;
        }
      }

      String? lastError;
      for (final route in _routes()) {
        try {
          final csv = await _get(route, timeout: const Duration(seconds: 12));
          final parsed = VpnGateCsv.parse(csv);
          if (parsed.isEmpty) {
            lastError = '${route.label}: empty list';
            continue;
          }
          _servers = parsed;
          source = 'live';
          fetchedAt = DateTime.now().millisecondsSinceEpoch;
          await _cache(csv, fetchedAt);
          return _servers;
        } catch (e) {
          lastError = '${route.label}: $e';
          debugPrint('VPngate $lastError');
        }
      }

      final offline = await _offline();
      if (offline.isNotEmpty) {
        _servers = offline;
        error = lastError;
        return _servers;
      }
      error = lastError ?? 'no server list available';
      return _servers;
    } finally {
      loading = false;
    }
  }

  static ({String label, String url}) _route(String url) => (label: url, url: url);

  /// رله‌های ورکر خود کاربر (اگر ساخته باشند).
  static List<String> get relays => _relays;

  static Future<void> loadRelays() async {
    final prefs = await SharedPreferences.getInstance();
    _relays = prefs.getStringList(_relaysKey) ?? const [];
  }

  /// ورکر رله را روی حساب کلادفلر خود کاربر می‌گذارد و آدرسش را برمی‌گرداند.
  /// ورکر، همان `vpngate_relay_worker.js` پروژهٔ MLM است.
  static Future<String?> deployRelay(CfAccount account) async {
    try {
      final api = CfApi();
      final script = await rootBundle.loadString(_relayAsset);
      final sub = await api.subdomain(
        account,
        fallback: 'hasan-${account.name.toLowerCase()}',
      );
      await api.putWorker(
        account,
        relayScript,
        module: script,
        moduleName: 'worker.js',
      );
      await api.enableRoute(account, relayScript);
      final url = 'https://$relayScript.$sub.workers.dev/';
      await loadRelays();
      final next = [..._relays.where((r) => r != url), url];
      _relays = next;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_relaysKey, next);
      return url;
    } catch (e) {
      debugPrint('VPngate relay deploy failed: $e');
      return null;
    }
  }

  static List<({String label, String url})> _routes() {
    final encoded = Uri.encodeComponent(_api);
    return [
      _route(_api),
      for (var i = 0; i < _relays.length; i++)
        _route(_relays[i]),
      _route('https://api.allorigins.win/raw?url=$encoded'),
      _route('https://api.codetabs.com/v1/proxy?quest=$encoded'),
      _route('https://r.jina.ai/$_api'),
    ];
  }

  static Future<String> _get(
    ({String label, String url}) route, {
    required Duration timeout,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(Uri.parse(route.url));
      request.followRedirects = true;
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      if (body.length < 5000 || !body.contains('#HostName')) {
        throw const HttpException('not a server list');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<VpnGateServer>> _offline() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_csvKey);
    if (cached != null && cached.isNotEmpty) {
      final parsed = VpnGateCsv.parse(cached);
      if (parsed.isNotEmpty) {
        source = 'cache';
        fetchedAt = prefs.getInt(_fetchedKey) ?? 0;
        return parsed;
      }
    }
    try {
      final csv = await rootBundle.loadString(_asset);
      final parsed = VpnGateCsv.parse(csv);
      if (parsed.isNotEmpty) {
        source = 'bundled';
        fetchedAt = 0;
        return parsed;
      }
    } catch (e) {
      debugPrint('VPngate bundled list failed: $e');
    }
    return const [];
  }

  static Future<void> _cache(String csv, int at) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_csvKey, csv);
      await prefs.setInt(_fetchedKey, at);
    } catch (e) {
      debugPrint('VPngate cache failed: $e');
    }
  }

  /// زمان برقراری اتصال TCP به سرور، به میلی‌ثانیه؛ `null` اگر پاسخ نداد.
  static Future<int?> latency(VpnGateServer server) async {
    if (server.remotePort <= 0) return null;
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        server.remoteHost,
        server.remotePort,
        timeout: const Duration(seconds: 4),
      );
      socket.destroy();
      return watch.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }

  /// اتصال با هستهٔ OpenVPN روی همین دستگاه.
  static Future<bool> connect(VpnGateServer server) async {
    final text = server.ovpnText();
    final String? error = await OpenVpnEngine.add(text, name: server.hostName);
    if (error != null) {
      debugPrint('VPngate config refused: $error');
      return false;
    }
    final profile = OpenVpnProfile.parse(text, name: server.hostName);
    return OpenVpnEngine.connect(profile);
  }

  static Future<void> disconnect() => OpenVpnEngine.disconnect();
}
