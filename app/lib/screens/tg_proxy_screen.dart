import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/s.dart';
import '../models/cf_account.dart';
import '../services/cf_accounts.dart';
import '../services/cf_api.dart';
import '../services/tg_proxy.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// پروکسی وب تلگرام روی ورکر کلادفلر خودِ کاربر.
/// کاربر توکن حسابش را یک بار وارد می‌کند؛ برنامه ورکر را می‌گذارد و
/// لینک `tg://webproxy` را می‌سازد. پروکسی داخل تلگرام کار می‌کند،
/// پس به هیچ اتصال VPN در این برنامه نیاز نیست.
class TgProxyScreen extends StatefulWidget {
  const TgProxyScreen({super.key});

  @override
  State<TgProxyScreen> createState() => _TgProxyScreenState();
}

class _TgProxyScreenState extends State<TgProxyScreen> {
  static const String _linkKey = 'tg_proxy_v1';

  final CfAccountStore _store = CfAccountStore.instance;
  final CfApi _api = CfApi();

  CfAccount? _account;
  TgProxyResult? _result;
  bool _busy = false;
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _load() async {
    await _store.load();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_linkKey);
    TgProxyResult? saved;
    if (raw != null && raw.isNotEmpty) {
      try {
        final m = (jsonDecode(raw) as Map).cast<String, Object?>();
        final host = (m['h'] ?? '').toString();
        final secret = (m['s'] ?? '').toString();
        if (host.isNotEmpty && TgProxy.isSecret(secret)) {
          saved = TgProxyResult(
            script: (m['n'] ?? TgProxy.script).toString(),
            host: host,
            secret: secret,
          );
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _result = saved;
      _account = _store.accounts.isEmpty ? null : _store.accounts.first;
    });
  }

  Future<void> _saveResult() async {
    final r = _result;
    final prefs = await SharedPreferences.getInstance();
    if (r == null) {
      await prefs.remove(_linkKey);
      return;
    }
    await prefs.setString(
      _linkKey,
      jsonEncode({'n': r.script, 'h': r.host, 's': r.secret}),
    );
  }

  Future<void> _addAccount() async {
    final token = await showIosPrompt(
      context,
      title: _t('افزودن حساب کلادفلر', 'Add a Cloudflare account'),
      message: _t(
          'توکن API با دسترسی Workers Scripts: Edit را وارد کن. توکن فقط روی همین گوشی می‌ماند.',
          'Enter an API token with the Workers Scripts: Edit right. The token stays on this phone.'),
      hint: 'API token',
      confirmLabel: _t('افزودن', 'Add'),
      cancelLabel: _t('انصراف', 'Cancel'),
    );
    final t = token?.trim() ?? '';
    if (t.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final list = await _api.accounts(t);
      await _store.add(list.first);
      if (!mounted) return;
      setState(() => _account = list.first);
      if (list.length > 1) {
        setState(() => _error = _t(
            'چند حساب پیدا شد؛ اولی انتخاب شد.',
            'Several accounts were found; the first one was picked.'));
      }
    } on CfError catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deploy() async {
    final a = _account;
    if (a == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await TgProxy.deploy(_api, a, existingSecret: _result?.secret);
      _result = r;
      await _saveResult();
      if (mounted) setState(() {});
    } on CfError catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } catch (e) {
      if (mounted) {
        setState(() => _error = _t('ساخت ورکر کامل نشد.', 'The worker was not deployed.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final a = _account;
    if (a == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await TgProxy.remove(_api, a);
      _result = null;
      await _saveResult();
      if (mounted) setState(() {});
    } on CfError catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLink() async {
    final r = _result;
    if (r == null) return;
    await Clipboard.setData(ClipboardData(text: r.link));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(_t('لینک کپی شد. در تلگرام بازش کن.',
          'Link copied. Open it in Telegram.')),
      duration: const Duration(seconds: 2),
    ));
  }

  String _errorText(CfError e) => switch (e.kind) {
        'auth' => _t('توکن پذیرفته نشد. توکن تازه بساز.',
            'The token was refused. Make a new token.'),
        'permission' => _t(
            'توکن این کار را اجازه نمی‌دهد. دسترسی Workers Scripts: Edit لازم است.',
            'The token may not do this. The Workers Scripts: Edit right is needed.'),
        'rate' => _t('کلادفلر موقتاً درخواست‌ها را بست. چند دقیقه بعد تلاش کن.',
            'Cloudflare blocked requests for now. Try again in a few minutes.'),
        'network' => _t('به کلادفلر نرسید. اینترنت را بررسی کن.',
            'Cloudflare was not reached. Check the network.'),
        'server' => _t('کلادفلر خطا داد. کمی بعد تلاش کن.',
            'Cloudflare returned an error. Try again later.'),
        _ => _t('درخواست رد شد.', 'The request was refused.'),
      };

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final r = _result;
    final a = _account;
    return IosScreen(
      title: S.t('home_tgproxy'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsSectionHeader(_t('حساب کلادفلر', 'Cloudflare account')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.person_add_alt,
              iconColor: pal.blue,
              title: _t('افزودن حساب', 'Add an account'),
              busy: _busy && a == null,
              onTap: _busy ? null : _addAccount,
            ),
            if (a != null)
              SettingsRow(
                chevron: false,
                title: a.name,
                value: _t('توکن ذخیره شد', 'token saved'),
              ),
          ],
        ),
        SettingsFooter(_t(
            'ورکر روی حساب خودت ساخته می‌شود. توکن فقط برای همین کار به کلادفلر فرستاده می‌شود و جایی دیگر نمی‌رود.',
            'The worker is made on your own account. The token goes to Cloudflare for this job only and nowhere else.')),
        SettingsSectionHeader(_t('پروکسی', 'Proxy')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.cloud_upload_outlined,
              iconColor: pal.green,
              title: r == null
                  ? _t('ساخت پروکسی', 'Deploy the proxy')
                  : _t('به‌روزرسانی پروکسی', 'Update the proxy'),
              busy: _busy && a != null,
              onTap: a == null || _busy ? null : _deploy,
            ),
            if (r != null)
              SettingsActionRow(
                icon: Icons.copy,
                iconColor: pal.blue,
                title: _t('کپی لینک تلگرام', 'Copy the Telegram link'),
                onTap: _copyLink,
              ),
            if (r != null)
              SettingsActionRow(
                icon: Icons.delete_outline,
                iconColor: pal.red,
                title: _t('حذف ورکر', 'Remove the worker'),
                onTap: _busy ? null : _remove,
              ),
          ],
        ),
        if (r != null)
          SettingsGroup(
            children: [
              SettingsRow(
                chevron: false,
                title: _t('میزبان', 'Host'),
                value: r.host,
              ),
            ],
          ),
        if (r != null)
          SettingsFooter(_t(
              'لینک را در تلگرام باز کن و «اتصال» را بزن. این پروکسی فقط ترافیک تلگرام را می‌برد، نه کل گوشی را.',
              'Open the link in Telegram and press Connect. This proxy carries Telegram traffic only, not the whole phone.')),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _error!,
              style: TextStyle(color: pal.red, fontSize: 13),
            ),
          ),
        if (!_loaded)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: pal.blue),
              ),
            ),
          ),
      ],
    );
  }
}
