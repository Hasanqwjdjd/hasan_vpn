import 'dart:async';
import 'connection_log_service.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_vless/flutter_vless.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/server.dart';
import 'failover_manager.dart';
import 'dns_advanced_settings.dart';
import 'dns_auto_retest_service.dart';
import 'game_booster_settings.dart';
import 'settings_service.dart';
import 'socks_probe.dart';
import 'telemetry_service.dart';
import 'xray_json.dart';
import 'xray_settings.dart';
import 'desync_service.dart';
import 'routing_service.dart';
import 'geo_assets_service.dart';
import 'mae_router.dart';

class V2RayEngine {
  V2RayEngine._();

  /// Matches v2rayNG AppConfig.DELAY_TEST_URL (https, not http).
  static const String _defaultDelayUrl = 'https://www.gstatic.com/generate_204';
  static String delayUrl = _defaultDelayUrl;

  static const MethodChannel _deviceChannel =
      MethodChannel('com.hasan.hasan_vpn/device');

  /// بخش ۳ — کانال کنترل flutter_vless برای فراخوانی مستقیم getServerDelay
  /// (پشتیبانی timeoutMs که wrapper پکیج ندارد).
  static const MethodChannel _vlessControlChannel =
      MethodChannel('flutter_vless');

  /// لیست پکیج‌هایی که باید از تونل VPN مستثنی شوند، بر اساس حالت
  /// «پراکسی هر برنامه» که کاربر انتخاب کرده:
  ///   - all       → فقط خود اپ (جلوگیری از loop)
  ///   - blacklist → خود اپ + اپ‌های انتخاب‌شده
  ///   - whitelist → خود اپ + (همه‌ی اپ‌های نصب‌شده منهای اپ‌های انتخاب‌شده)
  ///
  /// بخش ۶ — بازی‌های بوست‌شده (Game Hub) همیشه از لیست «بلاک‌شده» خارج
  /// می‌شوند تا ترافیک‌شان جداگانه از تونل رد شود.
  static Future<List<String>> resolveBlockedApps() async {
    const appPackage = 'com.hasan.hasan_vpn';
    final base = <String>{appPackage};
    String mode;
    Set<String> selected;
    try {
      mode = await SettingsService.getProxyMode();
      final sel = await SettingsService.getBlockedApps();
      selected = sel.toSet();
    } catch (_) {
      return base.toList();
    }

    if (mode == 'all') {
      return base.toList();
    }

    // بازی‌های بوست‌شده — در هیچ حالتی نباید بلاک شوند (از تونل رد شوند)
    Set<String> routedGames;
    try {
      routedGames = await GameBoosterSettings.routedPackages();
    } catch (_) {
      routedGames = <String>{};
    }
    if (routedGames.isNotEmpty) {
      selected = selected.difference(routedGames);
      debugPrint('[GameBooster] routing ${routedGames.length} game(s) '
          'through tunnel: ${routedGames.join(", ")}');
    }

    if (mode == 'blacklist') {
      base.addAll(selected);
      return base.toList();
    }

    if (mode == 'whitelist') {
      try {
        final raw =
            await _deviceChannel.invokeMethod<List<dynamic>>('listApps');
        final all = <String>{};
        if (raw != null) {
          for (final e in raw) {
            if (e is Map) {
              final pkg = e['package']?.toString() ?? '';
              if (pkg.isNotEmpty) all.add(pkg);
            }
          }
        }
        final blocked = all.difference(selected).difference(routedGames);
        base.addAll(blocked);
        return base.toList();
      } catch (_) {
        return base.toList();
      }
    }

    return base.toList();
  }

  static bool _initialized = false;
  static bool _connected = false;
  static bool _sawState = false;
  static DateTime? _startedAt;
  static Timer? _osRefreshTimer;
  static DateTime? _lastOsRefresh;
  static VpnServer? _current;
  static String _lastState = '';

  static String? lastError;

  static int localSocksPort = 10808;
  static bool blockedAppsSupported = true;

  static Future<void> loadDelayUrl() async {
    // بخش ۷ — مقادیر تست هاردکد شدند: صفحه تنظیمات تست حذف شده و آدرس
    // تست واقعی همیشه gstatic generate_204 است (تنظیمات کاربر نادیده گرفته
    // می‌شود تا رتبه‌بندی سرورها همیشه قابل مقایسه باشد).
    delayUrl = _defaultDelayUrl;
  }

  static String _stateOf(dynamic status) {
    try {
      final value = status.state;
      if (value != null) return value.toString();
    } catch (_) {}
    try {
      final value = status.connectionState;
      if (value != null) return value.toString();
    } catch (_) {}
    return status.toString();
  }

  static void _pushTelemetry(dynamic status) {
    try {
      final down = (status.downloadSpeed as num?)?.toInt() ?? 0;
      final up = (status.uploadSpeed as num?)?.toInt() ?? 0;
      TelemetryService.onSpeed(
          down: down, up: up, server: _current?.displayName);
    } catch (_) {}
  }

  static final FlutterVless _engine = FlutterVless(
    onStatusChanged: (dynamic status) {
      try {
        final state = _stateOf(status).toLowerCase();
        _lastState = state;
        _sawState = true;
        debugPrint('V2Ray status: $state');

        // FIX1: 'idle' can be a transient state right after connect;
        // 'disconnecting' contains 'disconnect' but means the user is
        // already leaving, so treat only full disconnect/stop/closed as down.
        // Also raise the grace window from 4s to 15s — flutter_vless can
        // report a stale 'disconnect' state just after a real connect.
        final down = (state.contains('disconnected') ||
            state.contains('disconnect') ||
            state.contains('stopped') ||
            state.contains('closed')) &&
            !state.contains('connected');
        if (down) {
          final started = _startedAt;
          final inGrace = started != null &&
              DateTime.now().difference(started) < const Duration(seconds: 15);
          if (!inGrace) {
            _connected = false;
            unawaited(TelemetryService.hide());
          }
        } else if (state.contains('connected')) {
          _connected = true;
          _ensureOsRefreshTimer();
          _pushTelemetry(status);
        }
      } catch (_) {}
    },
  );

  static bool get isConnected => _connected;

  /// FIX: آیا اتصال فعلی مربوط به یه session ابزاریه (Tor/Aether/Psiphon
  /// که Xray فقط برای routing استفاده می‌شه) نه یه سرور کاربر؟
  static bool get isUtilitySession {
    final c = _current;
    if (c == null) return false;
    final id = c.id;
    return id.startsWith('tor_fake_') ||
        id.startsWith('siphon_') ||
        id.startsWith('oblivion_') ||
        id.startsWith('aether_') ||
        c.name == 'Tor' ||
        c.name == 'Aether';
  }
  static VpnServer? get current => _current;

  static Future<void> init() async {
    if (_initialized) return;
    try {
      await TelemetryService.load();
      // بدون timeout، اگر این فراخوانی بومی هیچ‌وقت برنگردد، همهٔ اتصال‌ها
      // تا ابد منتظر می‌مانند و صفحه روی «در حال اتصال» قفل می‌شود.
      final dynamic initCall = _engine.initializeVless(
        notificationIconResourceType: 'mipmap',
        notificationIconResourceName: 'ic_launcher',
      );
      await Future<void>.value(initCall)
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      debugPrint('V2Ray init error: $e');
    }
    _initialized = true;
    // 0001: reconcile Dart flag with OS after cold start / process restart.
    await refreshOsConnectionState();
  }

  /// حلقهٔ هم‌ترازی با OS فقط بعد از یک اتصال واقعی روشن می‌شود؛ قبلاً با
  /// `init()` همیشه اجرا می‌شد و در حالت قطع هم هر ۱۰s بیدار می‌شد.
  static void _ensureOsRefreshTimer() {
    if (_osRefreshTimer != null) return;
    _osRefreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!_connected) return;
      unawaited(refreshOsConnectionState());
    });
  }

  /// Query native side for whether XrayVPNService is actually running.
  /// Keeps `_connected` in sync after process death / UI rebuild.
  /// Rate-limited to once per 2s. Skips utility sessions (Tor/...).
  static Future<void> refreshOsConnectionState() async {
    final now = DateTime.now();
    if (_lastOsRefresh != null &&
        now.difference(_lastOsRefresh!) < const Duration(seconds: 2)) {
      return;
    }
    _lastOsRefresh = now;
    if (isUtilitySession) return;
    try {
      final running = await _deviceChannel
          .invokeMethod<bool>('isXrayVpnServiceRunning')
          .timeout(const Duration(seconds: 2));
      if (running == true) {
        if (!_connected) {
          debugPrint(
              'V2Ray: OS says XrayVPNService running - marking connected');
        }
        _connected = true;
      } else if (running == false && _connected) {
        final started = _startedAt;
        final inGrace = started != null &&
            now.difference(started) < const Duration(seconds: 15);
        if (!inGrace) {
          debugPrint(
              'V2Ray: OS says XrayVPNService stopped - marking disconnected');
          _connected = false;
        }
      }
    } catch (e) {
      debugPrint('V2Ray refreshOsConnectionState: $e');
    }
  }

  static Future<bool> requestPermission() async {
    try {
      await init();
      // دیالوگ مجوز VPN می‌تواند هرگز جواب ندهد (مثلاً وقتی یک VPN دیگر
      // فعال است)؛ بدون timeout کل اتصال روی همین await گیر می‌کرد.
      final dynamic permCall = _engine.requestPermission();
      final allowed = await Future<bool>.value(permCall)
          .timeout(const Duration(seconds: 60), onTimeout: () => false);
      if (!allowed) lastError = 'VPN permission denied';
      return allowed;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  // ------------------------------------------------------- DNS injection

  static Future<String> _applyGameDns(String config) async {
    try {
      // قبلاً فقط در حالت proxy اعمال می‌شد → در VPN واقعی DNS بازی نادیده گرفته می‌شد
      final dns = await SettingsService.getGameDns();
      if (dns == null || dns.length < 2) return config;

      final pref = await SettingsService.getDnsIpPreference();
      final adv = await DnsAdvancedSettings.load();

      final dynamic json = jsonDecode(config);
      if (json is! Map) return config;

      final map = Map<String, dynamic>.from(json);

      // --- Goal 4.2: fallback order (primary/secondary/system/direct).
      // Xray's `servers` array is queried in order, so we lay it out to
      // match. 'system' maps to Xray's special "localhost" server
      // (asks the OS resolver). 'direct' has no DNS-server equivalent —
      // it's approximated below via routing.domainStrategy.
      final fallbackRaw = (adv['fallbackOrder'] as List?) ??
          DnsAdvancedSettings.defaults['fallbackOrder'] as List;
      final servers = <dynamic>[];
      for (final step in fallbackRaw) {
        switch (step) {
          case 'primary':
            if (dns[0].isNotEmpty) servers.add(dns[0]);
            break;
          case 'secondary':
            if (dns.length > 1 && dns[1].isNotEmpty && dns[1] != dns[0]) {
              servers.add(dns[1]);
            }
            break;
          case 'system':
            servers.add('localhost');
            break;
          case 'direct':
            break;
        }
      }
      if (servers.isEmpty) {
        // Fallback order config was somehow empty/invalid — never ship
        // a DNS block with zero servers.
        servers.add(dns[0]);
        if (dns.length > 1 && dns[1].isNotEmpty && dns[1] != dns[0]) {
          servers.add(dns[1]);
        }
      }

      // --- Goal 4.3: DoH override for the primary, only if the user
      // explicitly turned it on and picked/entered a URL. Prepended so
      // it's tried first, same as before — the plain-IP entries above
      // remain as the fallback chain if DoH itself is blocked/slow.
      final dohEnabled = adv['dohEnabled'] == true;
      final dohUrl = adv['dohUrl'] as String?;
      if (dohEnabled && dohUrl != null && dohUrl.isNotEmpty) {
        servers.insert(0, dohUrl);
      }

      // --- Goal 4.1: query strategy. The new advanced setting takes
      // priority when the user has actually changed it from the
      // default; otherwise fall back to the older ipPreference toggle
      // so behavior is unchanged for anyone who hasn't opened the new
      // settings screen yet.
      final queryStrategy = _resolveQueryStrategy(pref, adv['queryStrategy'] as String?);

      // --- Goal 4.4: DNS cache size (disabled/small/medium/large).
      final cacheSizeName = adv['cacheSize'] as String? ?? 'medium';
      final disableCache = cacheSizeName == 'disabled';
      final cacheEntries = DnsAdvancedSettings.xrayCacheEntries(
        DnsCacheSize.values.firstWhere(
          (c) => c.name == cacheSizeName,
          orElse: () => DnsCacheSize.medium,
        ),
      );

      map['dns'] = <String, dynamic>{
        'servers': servers,
        'queryStrategy': queryStrategy,
        'cacheSize': disableCache ? 0 : cacheEntries,
        'disableCache': disableCache,
      };

      // اگر routing وجود دارد، domainStrategy را برای سرعت بهتر تنظیم کن.
      // اگر 'direct' جزو ترتیب fallback باشد، AsIs انتخاب می‌شود تا
      // دامنه‌هایی که نیازی به DNS ندارند مستقیم بروند (نزدیک‌ترین معادل
      // Xray به "direct" در سطح resolver).
      final routing = map['routing'];
      if (routing is Map) {
        final r = Map<String, dynamic>.from(routing);
        r['domainStrategy'] = r['domainStrategy'] ?? 'AsIs';
        map['routing'] = r;
      }

      return jsonEncode(map);
    } catch (e) {
      debugPrint('applyGameDns error: $e');
      return config;
    }
  }

  static String _resolveQueryStrategy(String pref, String? advStrategyName) {
    if (advStrategyName != null && advStrategyName != 'useIPv4') {
      switch (advStrategyName) {
        case 'useIPv6':
          return 'UseIPv6';
        case 'useIP':
          return 'UseIP';
        case 'asIs':
          return 'AsIs';
      }
    }
    return pref == 'ipv6' ? 'UseIPv6' : (pref == 'both' ? 'UseIP' : 'UseIPv4');
  }

  /// حالت بازی: فایروال سبک + DNS روی کانفیگ Xray
  static Future<String> _applyGameBooster(String config) async {
    try {
      final s = await GameBoosterSettings.load();
      if (s['enabled'] != true) return config;

      final dynamic json = jsonDecode(config);
      if (json is! Map) return config;
      final map = Map<String, dynamic>.from(json);

      // --- DNS: اجبار IPv4 + کش کوچک ---
      final dns = Map<String, dynamic>.from(
        (map['dns'] is Map)
            ? Map<String, dynamic>.from(map['dns'] as Map)
            : <String, dynamic>{},
      );
      if (s['forceIpv4'] == true) {
        dns['queryStrategy'] = 'UseIPv4';
      }
      if (s['smallDnsCache'] == true) {
        dns['cacheSize'] = 32;
      }
      map['dns'] = dns;

      // --- blackhole outbound ---
      final outbounds = <dynamic>[];
      if (map['outbounds'] is List) {
        outbounds.addAll(map['outbounds'] as List);
      }
      final hasBlock = outbounds.any(
        (o) => o is Map && (o['tag'] == 'block' || o['tag'] == 'blackhole'),
      );
      if (!hasBlock) {
        outbounds.add({
          'tag': 'block',
          'protocol': 'blackhole',
          'settings': {
            'response': {'type': 'none'},
          },
        });
      }
      map['outbounds'] = outbounds;

      // --- routing rules ---
      final routing = Map<String, dynamic>.from(
        (map['routing'] is Map)
            ? Map<String, dynamic>.from(map['routing'] as Map)
            : <String, dynamic>{'domainStrategy': 'AsIs', 'rules': <dynamic>[]},
      );
      if (s['forceIpv4'] == true) {
        routing['domainStrategy'] = 'AsIs';
      }
      final rules = <dynamic>[];
      if (routing['rules'] is List) {
        rules.addAll(routing['rules'] as List);
      }

      // مسدودسازی QUIC (UDP/443) — ترافیک رقابتی کمتر
      if (s['blockQuic'] == true) {
        rules.insert(0, {
          'type': 'field',
          'network': 'udp',
          'port': '443',
          'outboundTag': 'block',
        });
      }

      // بلاک IPv6 در سطح مسیر (تقریبی)
      if (s['forceIpv4'] == true) {
        rules.insert(0, {
          'type': 'field',
          'ip': ['::/0'],
          'outboundTag': 'block',
        });
      }

      final blockDomains = <String>[];
      if (s['blockTelemetry'] == true) {
        blockDomains.addAll(GameBoosterSettings.telemetryDomains);
      }
      if (s['blockAds'] == true) {
        blockDomains.addAll(GameBoosterSettings.adDomains);
      }
      if (blockDomains.isNotEmpty) {
        rules.insert(0, {
          'type': 'field',
          'domain': blockDomains.map((d) => 'domain:$d').toList(),
          'outboundTag': 'block',
        });
      }

      routing['rules'] = rules;
      map['routing'] = routing;

      return jsonEncode(map);
    } catch (e) {
      debugPrint('applyGameBooster error: $e');
      return config;
    }
  }

  // ---------------------------------------------------------------- connect

  /// ساخت Xray config بدون اتصال — برای fast delay probe.
  ///
  /// از NativeDelayProbe استفاده می‌شه که config رو می‌ده به یه Xray
  /// موقت در پروسه جدا. این متد فقط config رو می‌سازه (بدون listener،
  /// بدون desync port، بدون device-specific settings).
  ///
  /// برمی‌گردونه: config JSON string یا '' در صورت خطا.
  static Future<String> buildConfigOnly(VpnServer server) async {
    try {
      String config;
      if (server.protocol == VpnProtocol.xrayJson) {
        final raw = XrayJson.extractJson(server.shareLink);
        if (raw == null || raw.trim().isEmpty) return '';
        config = _ensureLocalInbound(raw);
      } else if (server.protocol == VpnProtocol.chain) {
        config = _buildChainConfig(server);
      } else if (server.protocol == VpnProtocol.socks5) {
        config = _buildSocks5Config(server);
      } else if (server.protocol == VpnProtocol.amneziaWg) {
        config = _buildAmneziaWgConfig(server);
      } else {
        // FlutterVless.parse throws ArgumentError on schemes it does not
        // understand (warpmasque://, hasan-warp://, ...). Catch it here so
        // a single unparseable link shows a message instead of a UI crash.
        try {
          final parser = FlutterVless.parse(server.shareLink);
          config = parser.getFullConfiguration();
        } catch (e) {
          debugPrint('buildConfigOnly parse: $e');
          return '';
        }
      }
      if (config.trim().isEmpty) return '';

      // Lightweight post-processing (فقط TLS + DNS، بدون routing rules و game)
      try {
        config = await XraySettings.applyToConfig(config);
      } catch (_) {}
      if (!server.tls.isEmpty) {
        try {
          config = XraySettings.applyServerTls(
            config,
            server.tls.toJson(),
            sniOverride: server.sniOrHost,
          );
        } catch (_) {}
      }
      if (server.dns != null && server.dns!.isNotEmpty) {
        try {
          config = XraySettings.applyServerDns(config, server.dns);
        } catch (_) {}
      }
      try {
        config = await _applyGeoAssetPaths(config);
      } catch (_) {}
      return config;
    } catch (e) {
      debugPrint('buildConfigOnly error: $e');
      return '';
    }
  }

  /// Apply multi-address failover (BackPack-derived).
  ///
  /// When a server carries backup addresses, probe them all before
  /// connecting and swap host+port for the winner. The score is
  /// mean_rtt + 2*jitter + 20*loss% — a steady exit beats a faster
  /// stuttering one, because a stutter is a lost frame.
  ///
  /// On any failure the original server is returned unchanged, so the
  /// app never fails to connect because the probe failed.
  static Future<VpnServer> _applyFailover(VpnServer server) async {
    if (server.backupAddresses.isEmpty) return server;
    final pool = <String>[
      '${server.host}:${server.port}',
      ...server.backupAddresses,
    ];
    try {
      final best = await FailoverManager.pickBest(pool);
      if (best == null) return server;
      if (best.host == server.host && best.port == server.port) {
        return server;
      }
      debugPrint(
          'failover: ${server.host}:${server.port} -> ${best.address} '
          '(score ${best.score.toStringAsFixed(1)})');
      return server.copyWith(host: best.host, port: best.port);
    } catch (e) {
      debugPrint('failover: probe error $e');
      return server;
    }
  }

  /// بخش ۱.۲ — ساخت کانفیگ کامل یک سرور با *دقیقاً همان مسیر* connect
  /// (شامل XraySettings، TLS سرور، DNS سرور، قوانین روتینگ، geo و GameDNS).
  /// مصرف‌کننده: تونل موقت ابزارها (ToolsTunnelService) برای IP/سرعت/DNS-leak
  /// بدون وصل‌شدن VPN کامل. خروجی: (config, remark) یا null با lastError.
  static Future<(String, String)?> buildConfigFor(VpnServer server) async {
    String config;
    String remark = server.name;

    if (server.protocol == VpnProtocol.xrayJson) {
      final raw = XrayJson.extractJson(server.shareLink);
      if (raw == null || raw.trim().isEmpty) {
        lastError = 'invalid xray json config';
        return null;
      }
      config = _ensureLocalInbound(raw);
    } else if (server.protocol == VpnProtocol.chain) {
      config = _buildChainConfig(server);
      if (config.isEmpty) {
        lastError = 'invalid chain config';
        return null;
      }
    } else if (server.protocol == VpnProtocol.socks5) {
      config = _buildSocks5Config(server);
      if (config.isEmpty) {
        lastError = 'invalid socks5 config';
        return null;
      }
    } else if (server.protocol == VpnProtocol.amneziaWg) {
      // FIX: AmneziaWG → WireGuard outbound Xray (v1.8+).
      // نکته: obfuscation (Jc/Jmin/Jmax/S1/S2/H1..H4) توسط Xray
      // پشتیبانی نمی‌شه؛ فقط WireGuard استاندارد کار می‌کنه.
      config = _buildAmneziaWgConfig(server);
      if (config.isEmpty) {
        lastError = 'invalid amneziawg config';
        return null;
      }
    } else {
      try {
        final FlutterVlessURL parser = FlutterVless.parse(server.shareLink);
        config = parser.getFullConfiguration();
        if (parser.remark.isNotEmpty) remark = parser.remark;
      } catch (e) {
        lastError = 'این کانفیگ از پروتکل '
            '${server.protocol.name} پشتیبانی نمی‌شود (${e.toString().split(':').first})';
        return null;
      }
    }

    if (config.trim().isEmpty) {
      lastError = 'empty config';
      return null;
    }

    // A full Xray JSON profile (xrayjson://, or a raw JSON config pasted
    // into the manual field) is self-contained: it brings its own
    // inbounds, outbounds, DNS block and routing rules, and the whole
    // point of a config like Serverless-v51 is that those rules carry
    // the DPI evasion (finalmask on direct outbounds). Overwriting the
    // DNS block or the routing rules here would strip exactly the parts
    // that make the config work, which is why the server connected but
    // carried no traffic.
    //
    // For that protocol we only:
    //   - set the log level (harmless)
    //   - make sure a local SOCKS/HTTP inbound exists for the TUN to
    //     dial (XrayJson configs may bind 10808 themselves)
    //   - point the core at the extracted geo assets
    // Nothing else is touched.
    final isSelfContainedJson =
        server.protocol == VpnProtocol.xrayJson ||
        XrayJson.looksLike(server.shareLink);

    if (isSelfContainedJson) {
      // Leave the config's own inbounds exactly as written: configs like
      // Serverless-v51 already declare a mixed-in at 10808 with its own
      // sockopt tuning. Adding a second inbound collides with it and
      // breaks routing. We only adjust the log level and asset paths.
      config = _applyJsonLogLevelOnly(config);
      config = await _applyGeoAssetPaths(config);
    } else {
      // BLOCKER 1: every setting must land in the runtime config for ALL
      // protocols, including full Xray JSON profiles.
      config = await XraySettings.applyToConfig(config);

      // FIX: اعمال تنظیمات TLS مخصوص همون سرور (fingerprint, ALPN,
      // cipherSuites, finalMask, ...) روی کانفیگ نهایی.
      if (!server.tls.isEmpty) {
        config = XraySettings.applyServerTls(
          config,
          server.tls.toJson(),
          sniOverride: server.sniOrHost,
        );
      }
      // FIX: اعمال DNS مخصوص سرور (اگه تنظیم شده باشه).
      if (server.dns != null && server.dns!.isNotEmpty) {
        config = XraySettings.applyServerDns(config, server.dns);
      }
      config = await _applyRoutingRules(config);
      config = await _applyGeoAssetPaths(config);

      config = await _applyGameDns(config);
      config = await _applyGameBooster(config);
    }

    return (config, remark);
  }

  static Future<bool> connect(VpnServer server) async {
    lastError = null;
    try {
      await init();

      // Multi-address failover (BackPack-derived).
      server = await _applyFailover(server);

      String remark = server.name;
      final built = await buildConfigFor(server);
      if (built == null) return false;
      final config = built.$1;
      remark = built.$2;

      await _pushVpnTunParams();

      // Per-app proxy: resolve blocked apps based on user's mode
      // (all / blacklist / whitelist) and pass to startConfig.
      List<String>? blockedApps;
      try {
        blockedApps = await resolveBlockedApps();
      } catch (_) {}

      final ok = await startConfig(
        remark: remark,
        config: config,
        server: server,
        blockedApps: blockedApps,
      );
      // FIX_VPN_FLAG
      if (ok) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('vpn_active', true);
        } catch (_) {}
        // Goal 2.6: no-op unless the user opted into a retest interval.
        unawaited(DnsAutoRetestService.instance.start());
      }
      return ok;
    } catch (e) {
      lastError = e.toString();
      debugPrint('V2Ray connect error: $e');
      _connected = false;
      _current = null;
      return false;
    }
  }

  /// ساخت Xray config برای یه پروکسی SOCKS5 از راه دور.
  /// از shareLink فرمت `socks5://config?host=...&port=...&user=...&pass=...`
  /// یا فرمت استاندارد `socks5://user:pass@host:port` پشتیبانی می‌کند.
  /// ساخت Xray config برای زنجیره دو سرور (multi-hop).
  ///
  /// ساختار:
  ///   inbounds: socks-in
  ///   outbounds:
  ///     - proxy (server2) با dialerProxy=relay
  ///     - relay (server1)
  ///     - direct, block
  /// FIX: تبدیل `vpn://` (AmneziaWG/WireGuard) به Xray config با
  /// wireguard outbound. ساختار Amnezia JSON:
  ///   { hostName, description, containers[].awg.{port, last_config} }
  /// و last_config یه JSON string با interface + peer هست.
  ///
  /// نکته: Xray-core obfuscation AmneziaWG (Jc, Jmin, Jmax, S1, S2,
  /// H1..H4) رو پشتیبانی نمی‌کنه. اگه اینا توی کانفیگ باشه، ما فقط
  /// بخش WireGuard استاندارد رو استخراج می‌کنیم.
  static String _buildAmneziaWgConfig(VpnServer server) {
    try {
      final link = server.shareLink;
      if (!link.startsWith('vpn://')) return '';
      final b64 = link.substring('vpn://'.length).trim();
      final raw = utf8.decode(base64.decode(base64.normalize(b64)),
          allowMalformed: true);
      final outer = jsonDecode(raw);
      if (outer is! Map) return '';

      // پیدا کردن اولین container با awg
      Map? awg;
      final containers = outer['containers'];
      if (containers is List) {
        for (final c in containers) {
          if (c is Map && c['awg'] is Map) {
            awg = Map<String, dynamic>.from(c['awg'] as Map);
            break;
          }
        }
      }
      if (awg == null) return '';

      final lastCfg = (awg['last_config'] ?? '').toString();
      if (lastCfg.isEmpty) return '';
      final inner = jsonDecode(lastCfg);
      if (inner is! Map) return '';

      final iface = inner['interface'];
      final peer = inner['peer'];
      if (iface is! Map || peer is! Map) return '';

      String s(dynamic v) => v?.toString().trim() ?? '';

      final privateKey = s(iface['private_key'] ?? iface['privateKey']);
      final publicKey = s(peer['public_key'] ?? peer['publicKey']);
      final endpoint = s(peer['endpoint']);
      final address = s(iface['address']);
      final dns = s(iface['dns']);
      final mtu = int.tryParse(s(iface['mtu'] ?? awg['mtu'] ?? '1420')) ?? 1420;
      final psk = s(peer['preshared_key'] ?? peer['presharedKey']);

      // allowed_ips یا allowedIps
      List<String> allowedIPs = ['0.0.0.0/0', '::/0'];
      final rawAllowed =
          peer['allowed_ips'] ?? peer['allowedIps'];
      if (rawAllowed is List) {
        allowedIPs = rawAllowed
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (allowedIPs.isEmpty) allowedIPs = ['0.0.0.0/0', '::/0'];
      } else if (rawAllowed is String && rawAllowed.isNotEmpty) {
        allowedIPs = rawAllowed
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }

      if (privateKey.isEmpty || publicKey.isEmpty || endpoint.isEmpty) {
        return '';
      }

      // اگه آدرس به‌شکل "10.0.0.2/32" یا "10.0.0.2" باشه
      final addr = address.isEmpty ? '10.0.0.2/32' : address;

      // هشدار اگه obfuscation AmneziaWG تنظیم شده (پشتیبانی نمی‌شه)
      final jc = awg['Jc'] ?? awg['jc'];
      if (jc != null && jc.toString() != '0' && jc.toString().isNotEmpty) {
        debugPrint(
            'AmneziaWG: obfuscation params detected (Jc=$jc) but Xray '
            'does not support them — falling back to plain WireGuard.');
      }

      final wgPeer = <String, dynamic>{
        'publicKey': publicKey,
        'endpoint': endpoint,
        'allowedIPs': allowedIPs,
        if (psk.isNotEmpty) 'preSharedKey': psk,
      };

      final wgSettings = <String, dynamic>{
        'secretKey': privateKey,
        'address': [addr],
        'peers': [wgPeer],
        'mtu': mtu,
        'kernelMode': false,
      };

      final cfg = <String, dynamic>{
        'log': {'loglevel': 'warning'},
        'inbounds': [
          {
            'tag': 'socks-in',
            'port': 10808,
            'listen': '127.0.0.1',
            'protocol': 'socks',
            'settings': {'auth': 'noauth', 'udp': true},
            'sniffing': {
              'enabled': true,
              'destOverride': ['http', 'tls', 'quic'],
            },
          },
        ],
        'outbounds': [
          {
            'tag': 'wg-out',
            'protocol': 'wireguard',
            'settings': wgSettings,
          },
          {'tag': 'direct', 'protocol': 'freedom'},
          {
            'tag': 'block',
            'protocol': 'blackhole',
            'settings': {
              'response': {'type': 'http'},
            },
          },
        ],
        if (dns.isNotEmpty)
          'dns': {
            'servers': dns
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList(),
          },
      };
      return jsonEncode(cfg);
    } catch (e) {
      debugPrint('buildAmneziaWgConfig error: $e');
      return '';
    }
  }

  /// یک لینک پایه (vpn:// یا استاندارد) را به outbound Map تبدیل می‌کند.
  /// برای زنجیره‌سازی استفاده می‌شود تا WARP/WARP Plus هم بتواند در
  /// chain قرار بگیرد. خروجی بدون tag است؛ caller tag را می‌دهد.
  static Map<String, dynamic>? _chainOutboundFromLink(String link) {
    try {
      if (link.startsWith('vpn://')) {
        return _vpnLinkToOutboundMap(link);
      }
      FlutterVlessURL p;
      try {
        p = FlutterVless.parse(link);
      } catch (_) {
        return null;
      }
      final raw = jsonDecode(p.getFullConfiguration());
      if (raw is! Map) return null;
      final obs = raw['outbounds'] as List?;
      if (obs == null || obs.isEmpty) return null;
      return Map<String, dynamic>.from(obs.first as Map);
    } catch (e) {
      debugPrint('chainOutboundFromLink error: $e');
      return null;
    }
  }

  /// AmneziaWG / WARP / WARP Plus → outbound Map (بدون tag).
  /// نکته: برعکس _buildAmneziaWgConfig، این نسخه reserved را هم
  /// داخل settings قرار می‌دهد چون برای WARP لازم است.
  static Map<String, dynamic>? _vpnLinkToOutboundMap(String link) {
    try {
      if (!link.startsWith('vpn://')) return null;
      final b64 = link.substring('vpn://'.length).trim();
      final raw = utf8.decode(base64.decode(base64.normalize(b64)),
          allowMalformed: true);
      final outer = jsonDecode(raw);
      if (outer is! Map) return null;

      Map? awg;
      final containers = outer['containers'];
      if (containers is List) {
        for (final c in containers) {
          if (c is Map && c['awg'] is Map) {
            awg = Map<String, dynamic>.from(c['awg'] as Map);
            break;
          }
        }
      }
      if (awg == null) return null;

      final lastCfg = (awg['last_config'] ?? '').toString();
      if (lastCfg.isEmpty) return null;
      final inner = jsonDecode(lastCfg);
      if (inner is! Map) return null;

      final iface = inner['interface'];
      final peer = inner['peer'];
      if (iface is! Map || peer is! Map) return null;

      String s(dynamic v) => v?.toString().trim() ?? '';

      final privateKey = s(iface['private_key'] ?? iface['privateKey']);
      final publicKey = s(peer['public_key'] ?? peer['publicKey']);
      final endpoint = s(peer['endpoint']);
      final address = s(iface['address']);
      final mtu = int.tryParse(s(iface['mtu'] ?? awg['mtu'] ?? '1280')) ?? 1280;
      final psk = s(peer['preshared_key'] ?? peer['presharedKey']);
      final reservedRaw = s(peer['reserved'] ?? iface['reserved']);
      final reservedList = reservedRaw.isEmpty
          ? null
          : reservedRaw
              .split(',')
              .map((e) => int.tryParse(e.trim()) ?? 0)
              .toList();

      if (privateKey.isEmpty || publicKey.isEmpty || endpoint.isEmpty) {
        return null;
      }
      final addr = address.isEmpty ? '172.16.0.2/32' : address;

      final wgPeer = <String, dynamic>{
        'publicKey': publicKey,
        'endpoint': endpoint,
        'allowedIPs': <String>['0.0.0.0/0', '::/0'],
        if (psk.isNotEmpty) 'preSharedKey': psk,
      };
      final wgSettings = <String, dynamic>{
        'secretKey': privateKey,
        'address': <String>[addr],
        'peers': <dynamic>[wgPeer],
        'mtu': mtu,
        'kernelMode': false,
        if (reservedList != null && reservedList.isNotEmpty)
          'reserved': reservedList,
      };
      return <String, dynamic>{
        'protocol': 'wireguard',
        'settings': wgSettings,
      };
    } catch (e) {
      debugPrint('vpnLinkToOutboundMap error: $e');
      return null;
    }
  }

  static String _buildChainConfig(VpnServer server) {
    try {
      final link = server.shareLink;
      if (!link.startsWith('chain://')) return '';
      final q = Uri.parse(link).queryParameters;
      // پشتیبانی از 2-hop (`first`+`second`) و N-hop (`hops` با کاما)
      final rawHops = q['hops'] ?? '';
      final List<String> hopLinks;
      if (rawHops.isNotEmpty) {
        hopLinks = rawHops
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
      } else {
        final first = q['first'] ?? '';
        final second = q['second'] ?? '';
        if (first.isEmpty || second.isEmpty) return '';
        hopLinks = [first, second];
      }
      if (hopLinks.length < 2) return '';


      // ساخت outbound برای هر hop
      final hopOutbounds = <Map<String, dynamic>>[];
      for (var i = 0; i < hopLinks.length; i++) {
        final ob = _chainOutboundFromLink(hopLinks[i]);
        if (ob == null) return '';
        hopOutbounds.add(ob);
      }

      // chain: proxy(exit) → middle... → relay(outer, dialer)
      // هر hop به hop بعدی به سمت exit وصل می‌شه (dialerProxy)
      final proxy = Map<String, dynamic>.from(hopOutbounds.last);
      proxy['tag'] = 'proxy';

      final middleHops = <Map<String, dynamic>>[];
      for (var i = 1; i < hopOutbounds.length - 1; i++) {
        final hop = Map<String, dynamic>.from(hopOutbounds[i]);
        hop['tag'] = 'relay-$i';
        middleHops.add(hop);
      }
      final relay = Map<String, dynamic>.from(hopOutbounds[0]);
      relay['tag'] = 'relay';

      // ۱) proxy → آخرین middle یا relay
      final dialerTagForProxy = middleHops.isNotEmpty
          ? (middleHops.last['tag'] as String)
          : 'relay';
      {
        final stream = Map<String, dynamic>.from(
            proxy['streamSettings'] as Map? ?? {});
        final sockopt = Map<String, dynamic>.from(
            stream['sockopt'] as Map? ?? {});
        sockopt['dialerProxy'] = dialerTagForProxy;
        stream['sockopt'] = sockopt;
        if (proxy['protocol'] == 'wireguard') {
          stream['network'] = null;
        }
        proxy['streamSettings'] = stream;
      }

      // ۲) middle hops: هر کدوم به hop *قبل* از خودش (به سمت relay/outer)
      // chain: proxy → middle_last → ... → middle_0 → relay → net
      for (var i = 0; i < middleHops.length; i++) {
        final hop = middleHops[i];
        final prevTag = i == 0
            ? 'relay'
            : (middleHops[i - 1]['tag'] as String);
        final stream = Map<String, dynamic>.from(
            hop['streamSettings'] as Map? ?? {});
        final sockopt = Map<String, dynamic>.from(
            stream['sockopt'] as Map? ?? {});
        sockopt['dialerProxy'] = prevTag;
        stream['sockopt'] = sockopt;
        if (hop['protocol'] == 'wireguard') {
          stream['network'] = null;
        }
        hop['streamSettings'] = stream;
      }

      // ۳) relay (outer) — خودش هیچ dialerProxy نداره
      // (برای wireguard، streamSettings رو کلاً حذف کن چون network=tcp
      // باعث گیر کردن UDP می‌شه)
      if (relay['protocol'] == 'wireguard') {
        relay.remove('streamSettings');
      }

      final allHops = <Map<String, dynamic>>[
        relay,
        ...middleHops,
        proxy,
      ];

      final cfg = <String, dynamic>{
        'log': {'loglevel': 'warning'},
        'inbounds': [
          {
            'tag': 'socks-in',
            'port': 10808,
            'listen': '127.0.0.1',
            'protocol': 'socks',
            'settings': {'auth': 'noauth', 'udp': true},
            'sniffing': {
              'enabled': true,
              'destOverride': ['http', 'tls', 'quic'],
            },
          },
        ],
        'outbounds': [
          ...allHops,
          {'tag': 'direct', 'protocol': 'freedom'},
          {
            'tag': 'block',
            'protocol': 'blackhole',
            'settings': {
              'response': {'type': 'http'},
            },
          },
        ],
      };
      return jsonEncode(cfg);
    } catch (e) {
      debugPrint('buildChainConfig error: $e');
      return '';
    }
  }

  static String _buildSocks5Config(VpnServer server) {
    try {
      String host = server.host;
      int port = server.port;
      String user = '';
      String pass = '';

      final link = server.shareLink;
      if (link.startsWith('socks5://config?')) {
        final q = Uri.parse(link).queryParameters;
        host = q['host'] ?? host;
        port = int.tryParse(q['port'] ?? '') ?? port;
        user = q['user'] ?? '';
        pass = q['pass'] ?? '';
      } else if (link.startsWith('socks5://')) {
        final uri = Uri.parse(link);
        host = uri.host.isNotEmpty ? uri.host : host;
        port = uri.hasPort ? uri.port : port;
        if (uri.userInfo.contains(':')) {
          final parts = uri.userInfo.split(':');
          user = parts[0];
          pass = parts.sublist(1).join(':');
        } else if (uri.userInfo.isNotEmpty) {
          user = uri.userInfo;
        }
      }

      if (host.isEmpty || port <= 0) return '';

      final serverEntry = <String, dynamic>{
        'address': host,
        'port': port,
      };
      if (user.isNotEmpty) {
        serverEntry['users'] = [
          {'user': user, 'pass': pass},
        ];
      }

      final cfg = <String, dynamic>{
        'log': {'loglevel': 'warning'},
        'inbounds': [
          {
            'tag': 'socks-in',
            'port': 10808,
            'listen': '127.0.0.1',
            'protocol': 'socks',
            'settings': {'auth': 'noauth', 'udp': true},
            'sniffing': {
              'enabled': true,
              'destOverride': ['http', 'tls', 'quic'],
            },
          },
        ],
        'outbounds': [
          {
            'tag': 'proxy',
            'protocol': 'socks',
            'settings': {
              'servers': [serverEntry],
            },
          },
          {'tag': 'direct', 'protocol': 'freedom'},
          {
            'tag': 'block',
            'protocol': 'blackhole',
            'settings': {
              'response': {'type': 'http'},
            },
          },
        ],
      };
      return jsonEncode(cfg);
    } catch (e) {
      debugPrint('buildSocks5Config error: $e');
      return '';
    }
  }

  /// For a self-contained Xray JSON config, only touch the log level.
  /// Everything else — DNS, routing, outbound masks — belongs to the
  /// author of the config and must be left exactly as written.
  static String _applyJsonLogLevelOnly(String config) {
    try {
      final obj = jsonDecode(config);
      if (obj is! Map) return config;
      final map = Map<String, dynamic>.from(obj);
      final log = Map<String, dynamic>.from(map['log'] as Map? ?? {});
      log['loglevel'] ??= 'warning';
      map['log'] = log;
      return jsonEncode(map);
    } catch (_) {
      return config;
    }
  }

  static String _ensureLocalInbound(String config) {
    try {
      final dynamic decoded = jsonDecode(config);
      if (decoded is! Map) return config;
      final map = Map<String, dynamic>.from(decoded);

      final inbounds = map['inbounds'];
      if (inbounds is List && inbounds.isNotEmpty) {
        return config;
      }

      map['inbounds'] = <Map<String, dynamic>>[
        <String, dynamic>{
          'tag': 'socks-in',
          'port': 10808,
          'listen': '127.0.0.1',
          'protocol': 'socks',
          'settings': <String, dynamic>{
            'auth': 'noauth',
            'udp': true,
          },
          'sniffing': <String, dynamic>{
            'enabled': true,
            'destOverride': <String>['http', 'tls', 'quic'],
          },
        },
      ];
      return jsonEncode(map);
    } catch (_) {
      return config;
    }
  }

  /// نسخه‌های جدید پلاگین در حالت VPN خودشان SOCKS را مدیریت می‌کنند و
  /// listener اضافه را رد می‌کنند؛ این تابع آن‌ها را برمی‌دارد.
  static String _stripProxyInbounds(String config) {
    try {
      final dynamic decoded = jsonDecode(config);
      if (decoded is! Map) return config;
      final map = Map<String, dynamic>.from(decoded);
      final inbounds = map['inbounds'];
      if (inbounds is List) {
        map['inbounds'] = inbounds.where((e) {
          if (e is! Map) return true;
          final p = e['protocol']?.toString().toLowerCase() ?? '';
          return p != 'socks' && p != 'http' && p != 'mixed';
        }).toList();
      }
      return jsonEncode(map);
    } catch (_) {
      return config;
    }
  }

  static bool _looksLikeInboundError(String? e) {
    if (e == null) return false;
    final t = e.toLowerCase();
    return t.contains('inbound') || t.contains('listener');
  }

  static Future<bool> _startOnce({
    required String remark,
    required String config,
    required bool proxyOnly,
    List<String>? blockedApps,
    required bool requireBlockedApps,
  }) async {
    try {
      if (blockedApps != null && blockedApps.isNotEmpty) {
        try {
          final dynamic engine = _engine;
          final dynamic call = engine.startVless(
            remark: remark,
            config: config,
            proxyOnly: proxyOnly,
            blockedApps: blockedApps,
          );
          await Future<void>.value(call)
              .timeout(const Duration(seconds: 30));
        } on NoSuchMethodError {
          debugPrint('flutter_vless: blockedApps is not supported');
          blockedAppsSupported = false;
          if (requireBlockedApps) {
            lastError = 'This flutter_vless version does not support '
                'blockedApps to avoid a routing loop.';
            return false;
          }
          final dynamic call = _engine.startVless(
            remark: remark,
            config: config,
            proxyOnly: proxyOnly,
          );
          await Future<void>.value(call)
              .timeout(const Duration(seconds: 30));
        }
      } else {
        final dynamic call = _engine.startVless(
          remark: remark,
          config: config,
          proxyOnly: proxyOnly,
        );
        await Future<void>.value(call).timeout(const Duration(seconds: 30));
      }
      return true;
    } on TimeoutException {
      // هستهٔ بومی جواب نداد — به‌جای گیر کردن همیشگی روی «در حال اتصال»،
      // پیام روشن به کاربر نشان می‌دهیم.
      lastError = 'VPN service did not respond (timeout)';
      debugPrint('V2Ray start timeout');
      // ignore: unawaited_futures
      ConnectionLogService.logError('TRACE', 'V2Ray._startOnce TIMEOUT');
      return false;
    } catch (e) {
      lastError = e.toString();
      debugPrint('V2Ray start error: $e');
      // ignore: unawaited_futures
      ConnectionLogService.logError('TRACE', 'V2Ray._startOnce THREW: $e');
      return false;
    }
  }

  static Future<bool> startConfig({
    required String remark,
    required String config,
    VpnServer? server,
    List<String>? blockedApps,
    bool requireBlockedApps = false,
    bool? forceProxyOnly,
  }) async {
    lastError = null;
    try {
      await init();

      // MAE: قاعده‌های مسیریابی سرویس‌ها، فقط اگر کاربر خواسته باشد. خطای
      // MAE هرگز جلوی اتصال را نمی‌گیرد.
      if (server != null) {
        try {
          config = await MaeRouter.applyTo(config);
        } catch (_) {}
      }

      // تونل قبلی (اگر مانده) یک‌بار بسته می‌شود.
      try {
        final dynamic stopCall = _engine.stopVless();
        await Future<void>.value(stopCall)
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 700));

      bool proxyOnly = forceProxyOnly ?? false;
      if (forceProxyOnly == null) {
        try {
          final vpnMode = await SettingsService.getVpnMode();
          proxyOnly = vpnMode == 'proxy';
        } catch (_) {}
      }

      if (!proxyOnly) {
        final dynamic permCall = _engine.requestPermission();
        final bool allowed = await Future<bool>.value(permCall)
            .timeout(const Duration(seconds: 60), onTimeout: () => false);
        if (!allowed) {
          lastError = 'VPN permission denied';
          return false;
        }
      }

      localSocksPort = _socksPortOf(config);
      _lastState = '';
      _sawState = false;
      _connected = false;
      _startedAt = DateTime.now();
      _current = server;

      var started = await _startOnce(
        remark: remark,
        config: config,
        proxyOnly: proxyOnly,
        blockedApps: blockedApps,
        requireBlockedApps: requireBlockedApps,
      );

      if (!started && _looksLikeInboundError(lastError)) {
        debugPrint('retrying without extra proxy inbounds');
        lastError = null;
        started = await _startOnce(
          remark: remark,
          config: _stripProxyInbounds(config),
          proxyOnly: proxyOnly,
          blockedApps: blockedApps,
          requireBlockedApps: requireBlockedApps,
        );
      }

      if (!started) {
        _connected = false;
        _current = null;
        return false;
      }

      final ok = await _waitConnected(const Duration(seconds: 30));
      if (!ok) {
        try {
          await _engine.stopVless();
        } catch (_) {}
        _connected = false;
        _current = null;
        return false;
      }

      _connected = true;
      _current = server;
      _ensureOsRefreshTimer();
      _notifyWidgetsStateChanged();
      return true;
    } catch (e) {
      lastError = e.toString();
      debugPrint('V2Ray start error: $e');
      _connected = false;
      _current = null;
      return false;
    }
  }

  static Future<bool> _waitConnected(Duration timeout) async {
    final started = DateTime.now();
    final deadline = started.add(timeout);
    // FIX FINAL: به‌جای اعتماد به state stream پلاگین (که گاهی 'disconnected'
    // اولیه می‌ده حتی وقتی Xray درست بالاست)، هر ۴ ثانیه SOCKS محلی رو
    // probe کن. اگه probe جواب داد → تونل واقعاً کار می‌کنه.
    var nextProbe = started.add(const Duration(seconds: 2));

    while (DateTime.now().isBefore(deadline)) {
      final s = _lastState;
      if (s.contains('connected') && !s.contains('disconnect')) {
        return true;
      }

      if (DateTime.now().isAfter(nextProbe)) {
        nextProbe = DateTime.now().add(const Duration(seconds: 4));
        try {
          final probe = await probeConnected();
          if (probe.ok) {
            debugPrint(
                'V2Ray _waitConnected: SOCKS probe OK at '
                '${DateTime.now().difference(started).inSeconds}s '
                '(plugin state="$s" — overriding)');
            return true;
          }
        } catch (_) {}
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    try {
      final probe = await probeConnected();
      if (probe.ok) return true;
    } catch (_) {}

    lastError ??= _sawState
        ? 'connect timeout (state: $_lastState)'
        : 'no status from VPN service';
    return false;
  }

  static void _notifyWidgetsStateChanged() {
    // FIX: بعد از هر connect/disconnect به ویجت بگو رنگش رو عوض کنه.
    try {
      const ch = MethodChannel('com.hasan.hasan_vpn/widget');
      ch.invokeMethod('updateAllWidgets');
    } catch (_) {}
  }

  static Future<void> disconnect() async {
    try {
      await DesyncService.stop();
    } catch (_) {}

    try {
      final dynamic stopCall = _engine.stopVless();
      await Future<void>.value(stopCall).timeout(const Duration(seconds: 6));
    } catch (_) {}
    unawaited(DnsAutoRetestService.instance.stop());
    _connected = false;
    _current = null;
    // FIX_VPN_FLAG: ذخیره flag برای WidgetConnectService (که در isolate جدا اجرا می‌شه
    // و به state داخلی Dart دسترسی نداره)
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('vpn_active', false);
    } catch (_) {}
    unawaited(TelemetryService.hide());
    _notifyWidgetsStateChanged();
  }

  // ------------------------------------------------------------------- ping

  /// تأخیر واقعی از داخل تونل فعلی (از خود پلاگین).
  static Future<int> connectedDelay(
      {Duration timeout = const Duration(seconds: 8)}) async {
    try {
      final dynamic engine = _engine;
      final dynamic raw = await Future<dynamic>.value(
        engine.getConnectedServerDelay(url: delayUrl),
      ).timeout(timeout);
      final int? v = raw is int ? raw : int.tryParse(raw.toString());
      if (v == null || v <= 0) return -1;
      return v;
    } catch (_) {
      return -1;
    }
  }

  /// MarbleNG DelayTest candidates (Models.kt): three operators, never two Google spellings.
  /// Primary = DelayTest.URL, secondary = Cloudflare, tertiary = Firefox captive portal.
  /// http mirrors kept last for cores that reject https-only measure paths.
  static const List<String> _delayUrls = <String>[
    'https://www.gstatic.com/generate_204',
    'https://cp.cloudflare.com/generate_204',
    'https://detectportal.firefox.com/success.txt',
    'http://www.gstatic.com/generate_204',
    'http://cp.cloudflare.com/generate_204',
  ];

  /// Per-sample budget. MarbleNG AppSettings.pingTimeoutSec default = 5.
  ///
  /// بخش ۳ — تایم‌اوت Kotlin (HEAD از داخل Xray موقت) با بودجه‌ی Dart
  /// هم‌راستا شده: Kotlin خودش connect/read را با timeoutMs محدود می‌کند و
  /// Dart فقط حاشیه‌ی راه‌اندازی (sleep 1s + over-head) اضافه می‌گذارد.
  /// قبل از این فیکس، Kotlin تا ۵ ثانیه صبر می‌کرد ولی Dart بعد از ۴ ثانیه
  /// TimeoutException می‌داد → Real Delay هیچ‌وقت برنمی‌گشت.
  static Future<int> realDelay(
    VpnServer server, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    String? config = _fullConfigOf(server);
    if (config == null || config.trim().isEmpty) return -2;

    try {
      config = await XraySettings.applyToConfig(config);
      config = await _applyRoutingRules(config);
      config = await _applyGeoAssetPaths(config);
      config = await _applyGameDns(config);
    } catch (_) {}

    try {
      await init();
      // اول URL تنظیم‌شده کاربر، بعد لیست پشتیبان
      final urls = <String>{
        if (delayUrl.isNotEmpty) delayUrl,
        ..._delayUrls,
      };
      final timeoutMs = timeout.inMilliseconds;
      // حاشیه: sleep(1000) بوت Xray + over-head پروسه.
      final futureBudget =
          Duration(milliseconds: timeoutMs + 2000);
      for (final url in urls) {
        try {
          // بخش ۳ — فراخوانی مستقیم کانال flutter_vless (نه wrapper پکیج)
          // تا timeoutMs واقعاً به Kotlin برسد و connect/read داخل هسته
          // با بودجه‌ی Dart هم‌راستا شود.
          final dynamic raw = await Future<dynamic>.value(
            _vlessControlChannel.invokeMethod<dynamic>(
              'getServerDelay',
              <String, dynamic>{
                'config': config,
                'url': url,
                'timeoutMs': timeoutMs,
              },
            ),
          ).timeout(futureBudget);
          final int? value = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
          // بعضی پلاگین‌ها کد خطای منفی برمی‌گردانند — فقط مثبت قبول
          if (value != null && value > 0 && value < 120000) {
            debugPrint('[RealDelay] ${server.displayName} $url → ${value}ms');
            return value;
          }
          debugPrint('[RealDelay] ${server.displayName} $url → '
              'invalid result: $value');
        } on TimeoutException {
          debugPrint('[RealDelay] ${server.displayName} $url → dart timeout '
              '(budget ${futureBudget.inMilliseconds}ms)');
          continue;
        } catch (e) {
          debugPrint('[RealDelay] ${server.displayName} $url → error: $e');
          continue;
        }
      }
      debugPrint('[RealDelay] ${server.displayName} → all urls failed');
      return -1;
    } on NoSuchMethodError {
      return -2;
    } catch (e) {
      final text = e.toString();
      if (text.contains('MissingPluginException') ||
          text.contains('not implemented')) {
        return -2;
      }
      return -1;
    }
  }

  static String? _fullConfigOf(VpnServer server) {
    try {
      if (server.protocol == VpnProtocol.xrayJson) {
        final raw = XrayJson.extractJson(server.shareLink);
        if (raw == null || raw.trim().isEmpty) return null;
        return _ensureLocalInbound(raw);
      }
      final FlutterVlessURL parser = FlutterVless.parse(server.shareLink);
      return parser.getFullConfiguration();
    } catch (_) {
      return null;
    }
  }

  static Future<ProbeResult> probeConnected() async {
    final viaSocks = await SocksProbe.measure(
      port: localSocksPort,
      samples: 2,
      timeout: const Duration(seconds: 6),
    );
    if (viaSocks.ok) {
      TelemetryService.livePing = viaSocks.ms;
      return viaSocks;
    }
    // نسخه‌های جدید پلاگین SOCKS را رمزدار می‌کنند؛ از خود پلاگین بپرس.
    final ms = await connectedDelay();
    if (ms > 0) {
      TelemetryService.livePing = ms;
      return ProbeResult(ms: ms);
    }
    return viaSocks;
  }

  static int _socksPortOf(String config) {
    try {
      final json = jsonDecode(config);
      final inbounds = json is Map ? json['inbounds'] : null;
      if (inbounds is List) {
        for (final inbound in inbounds) {
          if (inbound is Map) {
            final proto = inbound['protocol']?.toString().toLowerCase() ?? '';
            if (proto == 'socks' || proto == 'mixed' || proto == 'http') {
              final raw = inbound['port'];
              final port = raw is int ? raw : int.tryParse(raw.toString());
              if (port != null && port > 0 && port <= 65535) return port;
            }
          }
        }
      }
    } catch (_) {}
    return 10808;
  }

  // ------------------------------------------------------------------ settings injection (BLOCKER 1/4)

  /// Merge RoutingService rules into config.routing.rules (prepend).
  static Future<String> _applyRoutingRules(String config) async {
    try {
      final rules = await RoutingService.buildConfigRules();
      if (rules.isEmpty) return config;
      final dynamic decoded = jsonDecode(config);
      if (decoded is! Map) return config;
      final map = Map<String, dynamic>.from(decoded);
      final routing = Map<String, dynamic>.from(
        (map['routing'] is Map)
            ? Map<String, dynamic>.from(map['routing'] as Map)
            : <String, dynamic>{'domainStrategy': 'AsIs'},
      );
      final existing = <dynamic>[];
      if (routing['rules'] is List) {
        existing.addAll(List<dynamic>.from(routing['rules'] as List));
      }
      // Prepend user/default rules so they take priority over core defaults.
      routing['rules'] = <dynamic>[...rules, ...existing];
      final strategy = await RoutingService.getDomainStrategy();
      routing['domainStrategy'] = strategy;
      map['routing'] = routing;
      return jsonEncode(map);
    } catch (e) {
      debugPrint('applyRoutingRules error: $e');
      return config;
    }
  }

  /// Geo assets: do NOT inject unknown top-level keys into the Xray JSON
  /// (core rejects them). Instead, tell native to copy downloaded .dat
  /// files into context.filesDir, which is XRAY_LOCATION_ASSET
  /// (see forked XrayCoreManager + Utilities.getUserAssetsPath).
  static Future<String> _applyGeoAssetPaths(String config) async {
    try {
      final geoip = await GeoAssetsService.pathFor('geoip.dat');
      final dir = geoip.contains('/')
          ? geoip.substring(0, geoip.lastIndexOf('/'))
          : '';
      if (dir.isNotEmpty) {
        await _deviceChannel.invokeMethod('setAssetDir', dir);
      }
    } catch (e) {
      debugPrint('applyGeoAssetPaths error: $e');
    }
    // Config JSON is returned unchanged — no _hasan* keys.
    return config;
  }

  /// Push MTU / IPv6 / VPN DNS to Kotlin VpnTuner via device MethodChannel.
  static Future<void> _pushVpnTunParams() async {
    try {
      final s = await XraySettings.load();
      final mtu = (s['mtu'] as num?)?.toInt() ?? 1500;
      final enableIpv6 = s['enableIpv6'] == true;
      final dns = (s['vpnDns']?.toString() ?? '1.1.1.1,8.8.8.8')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final dns6 = (s['vpnDns6']?.toString() ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      await _deviceChannel.invokeMethod('setVpnTunParams', <String, dynamic>{
        'mtu': mtu,
        'enableIpv6': enableIpv6,
        'dns': dns,
        'dns6': dns6,
      });
      // Geo asset dir for core
      final assetDir = await GeoAssetsService.pathFor('geoip.dat');
      final dir = assetDir.contains('/')
          ? assetDir.substring(0, assetDir.lastIndexOf('/'))
          : '';
      if (dir.isNotEmpty) {
        await _deviceChannel.invokeMethod('setAssetDir', dir);
      }
    } catch (e) {
      debugPrint('pushVpnTunParams error: $e');
    }
  }
}
