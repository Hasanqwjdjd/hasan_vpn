import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/s.dart';
import '../services/github_tunnel.dart';
import '../services/v2ray_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// تونل روی حساب گیت‌هاب خود کاربر: یک جلسهٔ کوتاه (حدود ۵ ساعت)
/// روی runner گیت‌هاب اجرا می‌شود و ترافیک از تونل‌های کلادفلر عبور می‌کند.
class GhTunnelScreen extends StatefulWidget {
  const GhTunnelScreen({super.key});

  @override
  State<GhTunnelScreen> createState() => _GhTunnelScreenState();
}

class _GhTunnelScreenState extends State<GhTunnelScreen> {
  static const String _tokenKey = 'gt_token_v1';
  static const String _ownerKey = 'gt_owner_v1';
  static const String _sessionKey = 'gt_session_v1';

  String? _token;
  String? _owner;
  GhSession? _session;
  bool _busy = false;
  String _stage = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenKey);
    final owner = prefs.getString(_ownerKey);
    GhSession? session;
    final raw = prefs.getString(_sessionKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final m = (jsonDecode(raw) as Map).cast<String, Object?>();
        session = GhSession.fromJson(m, (m['sid'] ?? '').toString());
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _token = token;
      _owner = owner;
      _session = session;
    });
  }

  Future<void> _saveSession(GhSession s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, jsonEncode({
      'sid': s.sessionId,
      'hosts': s.hosts.map((h) => {'host': h}).toList(),
      'wsPath': s.wsPath,
      'uuid': s.uuid,
      'uuids': s.uuids,
      if (s.endsAt != null) 'endsAt': s.endsAt!.toIso8601String(),
    }));
  }

  Future<void> _addToken() async {
    final token = await showIosPrompt(
      context,
      title: _t('افزودن حساب گیت‌هاب', 'Add a GitHub account'),
      message: _t(
          'توکن با دسترسی repo و workflow را وارد کن. توکن فقط روی همین گوشی می‌ماند.',
          'Enter a token with the repo and workflow rights. The token stays on this phone.'),
      hint: 'ghp_…',
      confirmLabel: _t('افزودن', 'Add'),
      cancelLabel: _t('انصراف', 'Cancel'),
    );
    final t = token?.trim() ?? '';
    if (t.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _stage = _t('ورود…', 'Signing in…');
    });
    try {
      final owner = await GitHubTunnel.login(t);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, t);
      await prefs.setString(_ownerKey, owner);
      if (!mounted) return;
      setState(() {
        _token = t;
        _owner = owner;
        _stage = '';
      });
    } on GhError catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final token = _token;
    if (token == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _stage = _t('آماده‌سازی…', 'Preparing…');
    });
    try {
      final session = await GitHubTunnel.startSession(
        token,
        onStage: (s) {
          if (!mounted) return;
          setState(() => _stage = _stageText(s));
        },
      );
      final config = GitHubTunnel.buildConfig(session);
      final ok = await V2RayEngine.startConfig(
        remark: 'GitHub Tunnel',
        config: jsonEncode(config),
      );
      if (!ok) throw Exception(V2RayEngine.lastError ?? 'connect failed');
      _session = session;
      await _saveSession(session);
      if (mounted) setState(() => _stage = _t('وصل شد', 'Connected'));
    } on GhError catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } catch (e) {
      if (mounted) {
        setState(() => _error = _t('اتصال کامل نشد.', 'The connection did not finish.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    await V2RayEngine.disconnect();
    if (mounted) setState(() => _stage = _t('قطع شد', 'Disconnected'));
  }

  Future<void> _remove() async {
    final token = _token;
    final owner = _owner;
    if (token == null || owner == null || _busy) return;
    setState(() => _busy = true);
    try {
      await GitHubTunnel.cleanup(token, owner);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenKey);
      await prefs.remove(_ownerKey);
      await prefs.remove(_sessionKey);
      if (mounted) {
        setState(() {
          _token = null;
          _owner = null;
          _session = null;
          _stage = '';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _stageText(String s) => switch (s) {
        'login' => _t('ورود…', 'Signing in…'),
        'repo' => _t('ساخت مخزن…', 'Making the repo…'),
        'commit' => _t('گذاشتن فایل‌ها…', 'Putting the files…'),
        'key' => _t('ساخت کلید…', 'Making the key…'),
        'dispatch' => _t('راه‌اندازی runner…', 'Starting the runner…'),
        'wait' => _t('منتظر جلسه… (چند دقیقه)', 'Waiting for the session… (a few minutes)'),
        'open' => _t('باز کردن جلسه…', 'Opening the session…'),
        _ => s,
      };

  String _errorText(GhError e) => switch (e.kind) {
        'auth' => _t('توکن پذیرفته نشد.', 'The token was refused.'),
        'network' => _t('به گیت‌هاب نرسید.', 'GitHub was not reached.'),
        'notFound' => _t('چیزی پیدا نشد.', 'Nothing was found.'),
        'conflict' => _t('مخزن از قبل هست؛ دوباره تلاش کن.', 'The repo already exists; try again.'),
        'server' => _t('گیت‌هاب خطا داد.', 'GitHub returned an error.'),
        'timeout' => _t('جلسه به موقع نرسید.', 'The session did not arrive in time.'),
        _ => _t('درخواست رد شد.', 'The request was refused.'),
      };

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final s = _session;
    return IosScreen(
      title: S.t('home_ghtunnel'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsSectionHeader(_t('حساب گیت‌هاب', 'GitHub account')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.person_add_alt,
              iconColor: pal.blue,
              title: _t('افزودن حساب', 'Add an account'),
              busy: _busy && _token == null,
              onTap: _busy ? null : _addToken,
            ),
            if (_owner != null)
              SettingsRow(
                chevron: false,
                title: _owner!,
                value: _t('توکن ذخیره شد', 'token saved'),
              ),
          ],
        ),
        SettingsFooter(_t(
            'توکن فقط روی همین گوشی می‌ماند. runner روی حساب خودت اجرا می‌شود.',
            'The token stays on this phone. The runner runs on your own account.')),
        SettingsSectionHeader(_t('تونل', 'Tunnel')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.play_circle_outline,
              iconColor: pal.green,
              title: _t('راه‌اندازی تونل', 'Start the tunnel'),
              busy: _busy,
              onTap: _token == null || _busy ? null : _start,
            ),
            SettingsActionRow(
              icon: Icons.stop_circle_outlined,
              iconColor: pal.orange,
              title: _t('قطع', 'Disconnect'),
              onTap: _busy ? null : _stop,
            ),
            SettingsActionRow(
              icon: Icons.delete_outline,
              iconColor: pal.red,
              title: _t('حذف حساب و مخزن', 'Remove account and repo'),
              onTap: _token == null || _busy ? null : _remove,
            ),
          ],
        ),
        if (_stage.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_stage, style: TextStyle(color: pal.textMuted, fontSize: 13)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_error!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        if (s != null)
          SettingsGroup(
            children: [
              SettingsRow(
                chevron: false,
                title: _t('میزبان', 'Host'),
                value: s.hosts.isEmpty ? '—' : s.hosts.first,
              ),
              if (s.endsAt != null)
                SettingsRow(
                  chevron: false,
                  title: _t('پایان', 'Ends'),
                  value: s.endsAt!.toLocal().toString().substring(0, 16),
                ),
            ],
          ),
      ],
    );
  }
}
