import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/cf_account.dart';

/// حساب‌های کلادفلر را روی همین گوشی نگه می‌دارد.
/// توکن حساب بیرون از این فایل چاپ نمی‌شود و به جایی فرستاده نمی‌شود.
class CfAccountStore {
  CfAccountStore._();

  static const String _key = 'cf_accounts_v1';
  static final CfAccountStore instance = CfAccountStore._();

  List<CfAccount> _accounts = const [];

  List<CfAccount> get accounts => _accounts;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.trim().isEmpty) {
      _accounts = const [];
      return;
    }
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        _accounts = [
          for (final e in list)
            if (e is Map) CfAccount.fromJson(e.cast<String, Object?>()),
        ];
      }
    } catch (_) {
      _accounts = const [];
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([for (final a in _accounts) a.toJson()]),
    );
  }

  Future<void> add(CfAccount account) async {
    _accounts = [
      for (final a in _accounts)
        if (a.accountId != account.accountId) a,
      account,
    ];
    await _save();
  }

  Future<void> update(CfAccount account) async {
    _accounts = [
      for (final a in _accounts)
        if (a.accountId == account.accountId) account else a,
    ];
    await _save();
  }

  Future<void> remove(String accountId) async {
    _accounts = [
      for (final a in _accounts)
        if (a.accountId != accountId) a,
    ];
    await _save();
  }
}
