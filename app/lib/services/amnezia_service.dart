import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/amnezia_profile.dart';
import 'v2ray_engine.dart';

/// AmneziaWG روی کتابخانهٔ native.
///
/// تونل در پردازهٔ جدا (`:awg`) اجرا می‌شود، چون AmneziaWG و Xray هر دو یک
/// runtime گو دارند و در یک پردازه برنامه را می‌کشند. اینجا فقط پل Dart است.
class AmneziaEngine {
  AmneziaEngine._();

  static const MethodChannel _channel =
      MethodChannel('com.hasan.hasan_vpn/amnezia');
  static const String _profilesKey = 'amnezia_profiles_v1';

  static bool _connected = false;
  static AmneziaProfile? _current;
  static String? lastError;

  static bool get isConnected => _connected;
  static AmneziaProfile? get current => _current;

  // ------------------------------------------------------------- profiles

  static Future<List<AmneziaProfile>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_profilesKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      final out = <AmneziaProfile>[];
      for (final item in list) {
        if (item is! Map) continue;
        final profile = AmneziaProfile.fromJson(Map<String, dynamic>.from(item));
        if (profile != null) out.add(profile);
      }
      return out;
    } catch (error) {
      debugPrint('Amnezia load failed: $error');
      return const [];
    }
  }

  static Future<void> _save(List<AmneziaProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _profilesKey,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }

  /// پروفایل را اضافه می‌کند. اگر کانفیگ ناقص باشد، دلیل انگلیسی برمی‌گردد؛
  /// در موفقیت `null`.
  static Future<String?> add(String text, {String? name}) async {
    try {
      final profile = AmneziaProfile.parse(text, name: name);
      final profiles = await load();
      final next = [
        ...profiles.where((p) => p.config != profile.config),
        profile,
      ];
      await _save(next);
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  static Future<void> remove(AmneziaProfile profile) async {
    if (_current?.config == profile.config) await disconnect();
    final profiles = await load();
    await _save(profiles.where((p) => p.config != profile.config).toList());
  }

  // ------------------------------------------------------------ connection

  static Future<Map<String, dynamic>> _invoke(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    try {
      final result =
          await _channel.invokeMapMethod<String, dynamic>(method, args);
      return result ?? <String, dynamic>{};
    } on PlatformException catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.message ?? error.code};
    } on MissingPluginException {
      return <String, dynamic>{'ok': false, 'error': 'native bridge is missing'};
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }

  static Future<bool> connect(AmneziaProfile profile) async {
    lastError = null;
    _connected = false;

    final allowed = await V2RayEngine.requestPermission();
    if (!allowed) {
      lastError = 'VPN permission denied';
      return false;
    }
    // یک VPN در هر زمان: Xray باید اول بسته شود.
    if (V2RayEngine.isConnected) {
      await V2RayEngine.disconnect();
    }

    final result = await _invoke('start', {'config': profile.config});
    if (result['ok'] != true) {
      lastError = result['error']?.toString() ?? 'the tunnel did not start';
      return false;
    }
    _current = profile;
    _connected = true;
    return true;
  }

  static Future<void> disconnect() async {
    await _invoke('stop');
    _connected = false;
    _current = null;
  }

  /// وضعیت واقعی تونل از پردازهٔ `:awg`: `up`، `rx`، `tx`، `hs`.
  static Future<Map<String, dynamic>> status() => _invoke('status');
}
