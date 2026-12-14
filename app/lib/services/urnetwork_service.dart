import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'aether_service.dart';
import 'socks_probe.dart';
import 'v2ray_engine.dart';

/// URnetwork روی هستهٔ native `liburnetwork.so`.
///
/// زنجیره: برنامه → VPN/Xray → `socks://127.0.0.1:<port>` → هستهٔ URnetwork →
/// ارائه‌دهنده‌های شبکه. هسته یک پردازهٔ فرزند است، پس کرش آن برنامه را نمی‌بندد.
class UrnetworkEngine {
  UrnetworkEngine._();

  static const MethodChannel _channel =
      MethodChannel('com.hasan.hasan_vpn/urnetwork');
  static const String _seedKey = 'urnetwork_seed_v1';
  static const String _nameKey = 'urnetwork_account_v1';

  static bool _connected = false;
  static int _port = 0;
  static String? lastError;
  static String? _seed;
  static String _account = '';

  static bool get isConnected => _connected;
  static int get socksPort => _port;
  static String? get seed => _seed;
  static String get account => _account;

  // ---------------------------------------------------------------- account

  static Future<void> loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    _seed = prefs.getString(_seedKey);
    _account = prefs.getString(_nameKey) ?? '';
  }

  static Future<bool> hasAccount() async {
    try {
      return await _channel.invokeMethod<bool>('hasAccount') ?? false;
    } on MissingPluginException {
      return false;
    } catch (error) {
      debugPrint('URnetwork hasAccount: $error');
      return false;
    }
  }

  /// حساب تازه می‌سازد و عبارت بازیابی را نگه می‌دارد.
  /// در خطا `null`؛ دلیل در [lastError].
  static Future<String?> createAccount() async {
    lastError = null;
    try {
      final result =
          await _channel.invokeMapMethod<String, dynamic>('create');
      if (result == null || result['ok'] != true) {
        lastError = result?['error']?.toString() ?? 'the core made no account';
        return null;
      }
      final phrase = result['seed']?.toString() ?? '';
      final name = result['name']?.toString() ?? '';
      if (phrase.isEmpty) {
        lastError = 'the core gave no recovery phrase';
        return null;
      }
      _seed = phrase;
      _account = name;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_seedKey, phrase);
      await prefs.setString(_nameKey, name);
      return phrase;
    } on PlatformException catch (error) {
      lastError = error.message ?? error.code;
      return null;
    } on MissingPluginException {
      lastError = 'native bridge is missing';
      return null;
    }
  }

  /// عبارت بازیابی را به واژه‌ها می‌شکند (برای نمایش گروهی).
  static List<String> words(String phrase) =>
      phrase.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// فقط چند واژهٔ اول و آخر؛ برای نمایش در فهرست.
  static String mask(String phrase) {
    final list = words(phrase);
    if (list.length <= 3) return '••••';
    return '${list.take(2).join(' ')} … ${list.last}';
  }

  // ------------------------------------------------------------ connection

  static Future<Map<String, dynamic>> _status() async {
    try {
      final result =
          await _channel.invokeMapMethod<String, dynamic>('status');
      return result ?? <String, dynamic>{};
    } on MissingPluginException {
      return <String, dynamic>{'error': 'native bridge is missing'};
    } catch (error) {
      return <String, dynamic>{'error': error.toString()};
    }
  }

  static Future<bool> connect() async {
    lastError = null;
    _connected = false;

    if (!await hasAccount()) {
      lastError = 'No URnetwork account yet';
      return false;
    }
    final allowed = await V2RayEngine.requestPermission();
    if (!allowed) {
      lastError = 'VPN permission denied';
      return false;
    }
    if (V2RayEngine.isConnected) await V2RayEngine.disconnect();

    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();

    final started = await _channel.invokeMethod<bool>('start', {'port': port});
    if (started != true) {
      lastError = 'the core did not start';
      return false;
    }

    // هسته تا وقتی ارائه‌دهنده پیدا نکند SOCKS باز نمی‌کند؛ صبر می‌کنیم و
    // با یک درخواست واقعی از همان پورت مطمئن می‌شویم.
    final ready = await _waitForSocks(port);
    if (!ready) {
      await _channel.invokeMethod('stop');
      lastError ??= 'the core found no provider';
      return false;
    }

    final started2 = await V2RayEngine.startConfig(
      remark: 'URnetwork',
      config: AetherService.buildXrayConfig(socksPort: port),
    );
    if (!started2) {
      lastError = V2RayEngine.lastError ?? 'the VPN service did not start';
      await _channel.invokeMethod('stop');
      return false;
    }

    _port = port;
    _connected = true;
    return true;
  }

  static Future<bool> _waitForSocks(int port) async {
    for (var i = 0; i < 60; i++) {
      final status = await _status();
      final error = status['error']?.toString() ?? '';
      if (error.isNotEmpty && status['running'] != true) {
        lastError = error;
        return false;
      }
      if (await SocksProbe.isPortOpen(port)) {
        final probe = await SocksProbe.measure(
          port: port,
          samples: 1,
          timeout: const Duration(seconds: 6),
        );
        if (probe.ok) return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  static Future<void> disconnect() async {
    await _channel.invokeMethod('stop');
    if (_connected) await V2RayEngine.disconnect();
    _connected = false;
    _port = 0;
  }

  /// وضعیت هسته از پردازهٔ فرزند.
  static Future<Map<String, dynamic>> status() => _status();
}
