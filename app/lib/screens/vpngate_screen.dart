import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../services/cf_accounts.dart';
import '../services/vpngate.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// VPN Gate — فهرست سرورهای عمومی و اتصال با هستهٔ OpenVPN.
class VpnGateScreen extends StatefulWidget {
  const VpnGateScreen({super.key});

  @override
  State<VpnGateScreen> createState() => _VpnGateScreenState();
}

class _VpnGateScreenState extends State<VpnGateScreen> {
  List<VpnGateServer> _servers = const [];
  final Map<String, int?> _latency = <String, int?>{};
  bool _busy = false;
  bool _testing = false;
  String? _message;
  String _query = '';
  VpnGateServer? _active;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _load({bool force = false}) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final servers = await VpnGateService.refresh(force: force);
    if (!mounted) return;
    setState(() {
      _servers = servers;
      _busy = false;
      if (servers.isEmpty) {
        _message = _t('فهرست سرورها نیامد: ${VpnGateService.error}',
            'The server list did not load: ${VpnGateService.error}');
      }
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(text, style: const TextStyle(color: Colors.white)),
    ));
  }

  Future<void> _testAll() async {
    if (_testing || _servers.isEmpty) return;
    setState(() => _testing = true);
    final queue = [..._servers];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        if (!mounted) return;
        final server = queue.removeAt(0);
        final ms = await VpnGateService.latency(server);
        if (!mounted) return;
        setState(() => _latency[server.id] = ms);
      }
    }

    await Future.wait(List.generate(12, (_) => worker()));
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _connect(VpnGateServer server) async {
    lightHaptic();
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await VpnGateService.connect(server);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _active = ok ? server : null;
      if (!ok) {
        _message = _t('اتصال انجام نشد', 'The connection failed');
      }
    });
    if (ok) _toast(_t('VPN Gate وصل شد', 'VPN Gate is up'));
  }

  /// رله را روی حساب کلادفلر کاربر می‌گذارد تا فهرست از ایران هم بیاید.
  Future<void> _deployRelay() async {
    await CfAccountStore.instance.load();
    final accounts = CfAccountStore.instance.accounts;
    if (accounts.isEmpty) {
      setState(() => _message = _t(
          'حساب کلادفلری در برنامه نیست. اول در بخش ابر یکی اضافه کن.',
          'No Cloudflare account in the app. Add one in the Cloud section first.'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final url = await VpnGateService.deployRelay(accounts.first);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (url == null) {
        _message = _t('رله ساخته نشد. توکن و دسترسی Workers را ببین.',
            'The relay was not built. Check the token and the Workers access.');
      }
    });
    if (url != null) {
      _toast(_t('رله ساخته شد', 'The relay is ready'));
      await _load(force: true);
    }
  }

  Future<void> _disconnect() async {
    await VpnGateService.disconnect();
    if (!mounted) return;
    setState(() => _active = null);
  }

  String _source() {
    switch (VpnGateService.source) {
      case 'live':
        return _t('از شبکه', 'from the network');
      case 'cache':
        final at = VpnGateService.fetchedAt;
        if (at == 0) return _t('ذخیره‌شده', 'saved copy');
        final date = DateTime.fromMillisecondsSinceEpoch(at).toLocal();
        return _t('ذخیره‌شده در ${date.toString().substring(0, 16)}',
            'saved on ${date.toString().substring(0, 16)}');
      case 'bundled':
        return _t('فهرست داخل برنامه', 'list inside the app');
      default:
        return '';
    }
  }

  String _speed(VpnGateServer server) {
    final mbps = server.speedMbps();
    return mbps >= 1 ? '${mbps.toStringAsFixed(1)} Mbps' : '${mbps.toStringAsFixed(2)} Mbps';
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty
        ? _servers
        : _servers
            .where((s) =>
                s.countryLong.toLowerCase().contains(q) ||
                s.countryShort.toLowerCase() == q ||
                s.hostName.toLowerCase().contains(q))
            .toList();
    final sorted = [...visible]
      ..sort((a, b) =>
          (_latency[a.id] ?? 1 << 30).compareTo(_latency[b.id] ?? 1 << 30));

    return IosScreen(
      title: S.t('home_vpngate'),
      onBack: () => Navigator.pop(context),
      trailing: _busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 18,
                height: 18,
                child:
                    CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              ),
            )
          : null,
      children: [
        SettingsGroup(
          children: [
            if (_active == null)
              SettingsActionRow(
                icon: Icons.refresh,
                iconColor: pal.blue,
                title: _t('دریافت فهرست از شبکه', 'Load the list from the network'),
                busy: _busy,
                onTap: _busy ? null : () => _load(force: true),
              )
            else
              SettingsActionRow(
                icon: Icons.stop_circle_outlined,
                iconColor: pal.red,
                title: _t('قطع اتصال', 'Disconnect'),
                onTap: _disconnect,
              ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.cloud_upload_outlined,
              iconColor: pal.teal,
              title: _t('ساخت رله روی حساب کلادفلر من',
                  'Build the relay on my Cloudflare account'),
              busy: _busy,
              onTap: _busy || _active != null ? null : _deployRelay,
            ),
          ],
        ),
        SettingsFooter(_t(
            'VPN Gate فهرست سرورهای عمومی ژاپن است. اتصال با هستهٔ OpenVPN انجام می‌شود. تارنمای vpngate.net در ایران مسدود است؛ برنامه از رله‌های متنی و نسخهٔ ذخیره‌شده استفاده می‌کند.',
            'VPN Gate is a public server list from Japan. The connection uses the OpenVPN core. vpngate.net is blocked in Iran, so the app tries text relays and the saved copy.')),
        if (_servers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _t('${sorted.length} سرور · ${_source()}',
                  '${sorted.length} servers · ${_source()}'),
              style: TextStyle(color: pal.textMuted, fontSize: 12),
            ),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child:
                Text(_message!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        if (_active != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _t('وصل: ${_active!.countryLong} · ${_active!.hostName}',
                  'Up: ${_active!.countryLong} · ${_active!.hostName}'),
              style: TextStyle(color: pal.green, fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            onChanged: (value) => setState(() => _query = value),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              hintText: _t('کشور یا نام سرور', 'Country or server name'),
              hintStyle: TextStyle(color: pal.textMuted, fontSize: 13),
              prefixIcon: Icon(Icons.search, size: 18, color: pal.textMuted),
            ),
          ),
        ),
        SettingsSectionHeader(_t('سرورها', 'Servers')),
        if (_servers.isEmpty && !_busy)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _t('فهرستی نیست. «دریافت فهرست از شبکه» را بزن.',
                  'No list. Press «Load the list from the network».'),
              textAlign: TextAlign.center,
              style: TextStyle(color: pal.textMuted, fontSize: 13),
            ),
          )
        else
          SettingsGroup(
            children: [
              if (sorted.isNotEmpty)
                SettingsActionRow(
                  icon: Icons.speed,
                  iconColor: pal.green,
                  title: _t('تست تأخیر همه', 'Test the delay of all'),
                  busy: _testing,
                  onTap: _testing || _active != null ? null : _testAll,
                ),
              for (final server in sorted)
                SettingsRow(
                  title: '${server.countryLong} · ${server.hostName}',
                  value: [
                    if (_latency.containsKey(server.id))
                      _latency[server.id] == null
                          ? _t('بی‌پاسخ', 'no answer')
                          : '${_latency[server.id]} ms',
                    _speed(server),
                    if (server.isOfficialRelay) _t('رله رسمی', 'official relay'),
                  ].join(' · '),
                  onTap: _busy || _active != null
                      ? null
                      : () => _connect(server),
                ),
            ],
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
