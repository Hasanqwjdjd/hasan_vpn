import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'scout_line.dart';
import 'scout_rules.dart';

/// اجرا و نگهداری نتیجهٔ Scout — پورت `ScoutEngine` (بخش سنجش خط) و `ScoutStore`.
/// یک نتیجه برای هر خط ذخیره می‌شود تا صفحه پس از باز شدن برنامه هم پر باشد.
class ScoutRun extends ChangeNotifier {
  static const String storeKey = 'scout_line_v1';
  static const String storedAtKey = 'scout_line_at_v1';

  static final ScoutRun instance = ScoutRun._();
  ScoutRun._();

  bool _running = false;
  String? _error;
  ScoutLineFacts _facts = const ScoutLineFacts();
  int _storedAt = 0;

  bool get running => _running;
  String? get error => _error;
  ScoutLineFacts get facts => _facts;
  int get storedAt => _storedAt;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storeKey);
    _storedAt = prefs.getInt(storedAtKey) ?? 0;
    if (raw != null && raw.isNotEmpty) {
      try {
        _facts = ScoutLineFacts.from(
            jsonDecode(raw) as Map<String, Object?>);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> start({bool speed = true}) async {
    if (_running) return;
    _running = true;
    _error = null;
    _facts = const ScoutLineFacts();
    notifyListeners();
    final meter = ScoutLineMeter(onPartial: (partial) {
      _facts = partial;
      notifyListeners();
    });
    try {
      _facts = await meter.measure(speed: speed);
      _storedAt = DateTime.now().millisecondsSinceEpoch;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storeKey, jsonEncode(_facts.toJson()));
      await prefs.setInt(storedAtKey, _storedAt);
    } catch (e) {
      _error = e.runtimeType.toString();
    } finally {
      _running = false;
      notifyListeners();
    }
  }
}
