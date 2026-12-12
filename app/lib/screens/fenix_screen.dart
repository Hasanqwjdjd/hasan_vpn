import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../services/fenix.dart';
import '../services/v2ray_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// FENIX — پورت `engines/fenix`: ورود با حساب فایرفاکس و پروکسی MASQUE موزیلا.
/// اتصال روی هستهٔ Xray با outbound نوع `http` انجام می‌شود.
class FenixScreen extends StatefulWidget {
  const FenixScreen({super.key});

  @override
  State<FenixScreen> createState() => _FenixScreenState();
}

class _FenixScreenState extends State<FenixScreen> {
  FenixStore? _store;
  FenixAuth? _auth;
  List<FenixServer> _servers = const [];
  final Map<String, int> _latency = <String, int>{};
  bool _busy = false;
  bool _testing = false;
  bool _connected = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = await FenixStore.load();
    if (!mounted) return;
    setState(() {
      _store = store;
      _auth = FenixAuth(store);
    });
    if (_auth!.signedIn) _loadServers();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(text, style: const TextStyle(color: Colors.white)),
    ));
  }

  Future<void> _loadServers({bool force = false}) async {
    final store = _store;
    if (store == null || _busy) return;
    setState(() => _busy = true);
    try {
      final servers = await FenixServers.list(store, force: force);
      if (!mounted) return;
      setState(() => _servers = servers);
      if (servers.isEmpty) {
        _toast(_t('فهرست سرورها نیامد', 'The server list did not load'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _message = _t('فهرست سرورها نیامد: $e',
            'The server list did not load: $e'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    final email = await showIosPrompt(
      context,
      title: _t('ورود با حساب فایرفاکس', 'Sign in with Firefox'),
      message: _t('ایمیل حساب فایرفاکس', 'Your Firefox account email'),
      confirmLabel: _t('بعدی', 'Next'),
      cancelLabel: _t('انصراف', 'Cancel'),
    );
    if (email == null || email.trim().isEmpty || !mounted) return;
    final password = await showIosPrompt(
      context,
      title: _t('رمز حساب', 'Account password'),
      message: _t('رمز در برنامه ذخیره نمی‌شود',
          'The password is not stored in the app'),
      confirmLabel: _t('ورود', 'Sign in'),
      cancelLabel: _t('انصراف', 'Cancel'),
    );
    if (password == null || password.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final needsCode = await _auth!.signIn(email, password);
      if (!mounted) return;
      if (needsCode) {
        final code = await showIosPrompt(
          context,
          title: _t('کد ایمیل', 'Email code'),
          message: _t('کدی که فایرفاکس ایمیل کرده است',
              'The code Firefox sent to your email'),
          confirmLabel: _t('تأیید', 'Confirm'),
          cancelLabel: _t('انصراف', 'Cancel'),
        );
        if (code == null || code.trim().isEmpty) return;
        await _auth!.verifyCode(code);
      }
      _toast(_t('وارد شدی', 'Signed in'));
      await _loadServers(force: true);
    } catch (e) {
      if (mounted) {
        setState(() => _message = _t('ورود انجام نشد: $e', 'Sign in failed: $e'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    await _store?.signOut();
    if (!mounted) return;
    setState(() {
      _servers = const [];
      _latency.clear();
      _message = null;
    });
  }

  Future<void> _testAll() async {
    if (_testing || _servers.isEmpty) return;
    setState(() => _testing = true);
    final queue = [..._servers];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        if (!mounted) return;
        final server = queue.removeAt(0);
        final ms = await FenixServers.handshakeMs(server);
        if (!mounted) return;
        setState(() => _latency[server.country] = ms ?? -1);
      }
    }

    await Future.wait(List.generate(6, (_) => worker()));
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _connect(FenixServer server) async {
    final auth = _auth;
    if (auth == null || _busy) return;
    lightHaptic();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final access = await auth.accessToken();
      final pass = await FenixGuardianClient().pass(access);
      final config = FenixConfig.build(server, pass.token);
      final started = await V2RayEngine.startConfig(
        remark: 'FENIX ${server.country}',
        config: config,
      );
      if (!started) {
        setState(() => _message = _t('اتصال برقرار نشد',
            'The connection did not start'));
        return;
      }
      if (!mounted) return;
      setState(() => _connected = true);
      _toast(_t('FENIX وصل شد', 'FENIX is up'));
    } catch (e) {
      if (mounted) {
        setState(() => _message = _t('اتصال انجام نشد: $e',
            'The connection failed: $e'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    await V2RayEngine.disconnect();
    if (!mounted) return;
    setState(() => _connected = false);
  }

  String? _value(FenixServer server) {
    if (!_latency.containsKey(server.country)) return null;
    final ms = _latency[server.country]!;
    return ms > 0 ? '$ms ms' : _t('بی‌پاسخ', 'no answer');
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final store = _store;
    final signedIn = _auth?.signedIn == true;
    final sorted = [..._servers]
      ..sort((a, b) => (_latency[a.country] ?? 1 << 30)
          .compareTo(_latency[b.country] ?? 1 << 30));

    return IosScreen(
      title: S.t('home_fenix'),
      onBack: () => Navigator.pop(context),
      trailing: _busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white)),
            )
          : null,
      children: [
        if (store == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          SettingsGroup(
            children: [
              if (!signedIn)
                SettingsActionRow(
                  icon: Icons.login,
                  iconColor: pal.blue,
                  title: _t('ورود با حساب فایرفاکس',
                      'Sign in with Firefox'),
                  busy: _busy,
                  onTap: _busy ? null : _signIn,
                )
              else ...[
                SettingsRow(
                  chevron: false,
                  title: store.account?.email ?? '',
                  value: _t('وارد شده', 'signed in'),
                  leading: Icon(Icons.verified_user,
                      color: pal.green, size: 20),
                ),
                SettingsActionRow(
                  icon: _connected ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                  iconColor: _connected ? pal.red : pal.green,
                  title: _connected
                      ? _t('قطع اتصال', 'Disconnect')
                      : _t('دریافت فهرست کشورها', 'Load the country list'),
                  busy: _busy,
                  onTap: _busy || _connected ? null : () => _loadServers(force: true),
                ),
                if (_connected)
                  SettingsActionRow(
                    icon: Icons.stop_circle_outlined,
                    iconColor: pal.red,
                    title: _t('قطع اتصال', 'Disconnect'),
                    onTap: _disconnect,
                  ),
                SettingsActionRow(
                  icon: Icons.refresh,
                  iconColor: pal.textMuted,
                  title: _t('خروج از حساب', 'Sign out'),
                  onTap: _busy ? null : _signOut,
                ),
              ],
            ],
          ),
          SettingsFooter(_t(
              'FENIX از سرورهای موزیلا (Fastly MASQUE) استفاده می‌کند. حساب فایرفاکس رایگان ماهانه ۵۰ گیگابایت دارد. رمز حساب ذخیره نمی‌شود.',
              'FENIX uses Mozilla servers (Fastly MASQUE). A free Firefox account has 50 GB a month. The account password is not stored.')),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_message!,
                  style: TextStyle(color: pal.red, fontSize: 13)),
            ),
          if (signedIn) ...[
            SettingsSectionHeader(_t(
                '${sorted.length} کشور', '${sorted.length} countries')),
            if (sorted.isNotEmpty)
              SettingsGroup(
                children: [
                  SettingsActionRow(
                    icon: Icons.speed,
                    iconColor: pal.green,
                    title: _t('تست همه', 'Test all'),
                    busy: _testing,
                    onTap: _testing || _connected ? null : _testAll,
                  ),
                ],
              ),
            if (sorted.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _t('فهرست کشورها نیامده. «دریافت فهرست کشورها» را بزن.',
                      'The country list is not here yet. Press «Load the country list».'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: pal.textMuted, fontSize: 13),
                ),
              )
            else
              SettingsGroup(
                children: [
                  for (final server in sorted)
                    SettingsRow(
                      title: server.name.isEmpty ? server.country : server.name,
                      leading: Text(server.country,
                          style: TextStyle(
                              color: pal.textMuted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                      value: _value(server),
                      onTap: _busy || _connected ? null : () => _connect(server),
                    ),
                ],
              ),
          ],
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}
