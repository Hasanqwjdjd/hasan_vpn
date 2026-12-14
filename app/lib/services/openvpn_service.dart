import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/openvpn_profile.dart';
import 'v2ray_engine.dart';

/// OpenVPN روی کتابخانهٔ native `io.github.tim06:openvpn`.
///
/// تونل در پردازهٔ `:openvpn` اجرا می‌شود (Manifest خود کتابخانه). اینجا فقط
/// پل Dart و ذخیرهٔ پروفایل‌ها است.
class OpenVpnEngine {
  OpenVpnEngine._();

  static const MethodChannel _channel =
      MethodChannel('com.hasan.hasan_vpn/openvpn');
  static const String _profilesKey = 'openvpn_profiles_v1';

  static bool _connected = false;
  static OpenVpnProfile? _current;
  static String? lastError;
  static String lastState = '';

  static bool get isConnected => _connected;
  static OpenVpnProfile? get current => _current;

  // ------------------------------------------------------------- profiles

  static Future<List<OpenVpnProfile>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_profilesKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      final out = <OpenVpnProfile>[];
      for (final item in list) {
        if (item is! Map) continue;
        final profile = OpenVpnProfile.fromJson(Map<String, dynamic>.from(item));
        if (profile != null) out.add(profile);
      }
      return out;
    } catch (error) {
      debugPrint('OpenVpn load failed: $error');
      return const [];
    }
  }

  static Future<void> _save(List<OpenVpnProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _profilesKey,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }

  /// پروفایل را اضافه می‌کند. در خطا دلیل انگلیسی برمی‌گردد؛ در موفقیت `null`.
  static Future<String?> add(String text, {String? name}) async {
    try {
      final profile = OpenVpnProfile.parse(text, name: name);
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

  static Future<void> remove(OpenVpnProfile profile) async {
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

  static Future<bool> connect(OpenVpnProfile profile) async {
    lastError = null;
    _connected = false;

    final allowed = await V2RayEngine.requestPermission();
    if (!allowed) {
      lastError = 'VPN permission denied';
      return false;
    }
    // یک VPN در هر زمان.
    if (V2RayEngine.isConnected) {
      await V2RayEngine.disconnect();
    }

    final result = await _invoke('start', {'config': profile.config});
    if (result['ok'] != true) {
      lastError = result['error']?.toString() ?? 'the tunnel did not start';
      return false;
    }
    lastState = result['state']?.toString() ?? '';
    _current = profile;
    _connected = true;
    return true;
  }

  static Future<void> disconnect() async {
    await _invoke('stop');
    _connected = false;
    _current = null;
    lastState = 'DISCONNECTED';
  }

  /// وضعیت واقعی از پردازهٔ `:openvpn`: `state` و `up`.
  static Future<Map<String, dynamic>> status() async {
    final result = await _invoke('status');
    lastState = result['state']?.toString() ?? lastState;
    if (result['up'] != true && _connected) {
      _connected = false;
      _current = null;
    }
    return result;
  }
}
