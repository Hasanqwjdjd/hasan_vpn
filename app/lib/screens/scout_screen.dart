import 'package:flutter/material.dart';

import '../controllers/connection.dart';
import '../controllers/servers.dart';
import '../l10n/s.dart';
import '../models/server.dart';
import '../services/scout_engines.dart';
import '../services/scout_methods.dart';
import '../services/scout_rules.dart';
import '../services/scout_run.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// Scout — پورت `engines/scout` (گام نخست: سنجش خط).
/// یک اجرا می‌گوید این خط چه می‌تواند: DNS، IPv4/IPv6، UDP، TLS، سرعت و تأخیر.
class ScoutScreen extends StatefulWidget {
  const ScoutScreen({super.key});

  @override
  State<ScoutScreen> createState() => _ScoutScreenState();
}

class _ScoutScreenState extends State<ScoutScreen> {
  final ScoutRun _engine = ScoutRun.instance;
  final ServerRepository _repo = ServerRepository.instance;
  List<ScoutConfigRow> _rows = const [];
  List<ScoutScoreResult> _scores = const [];
  bool _testing = false;
  bool _measuring = false;
  bool _engineBusy = false;
  ScoutVariant? _active;
  final Map<String, ScoutVariant> _engines = {};

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onChange);
    _repo.addListener(_onChange);
    _engine.load();
    _rows = scoutRowsFromServers(_repo.servers);
  }

  @override
  void dispose() {
    _engine.removeListener(_onChange);
    _repo.removeListener(_onChange);
    super.dispose();
  }

  Future<void> _testConfigs() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final servers = _repo.servers.take(30).toList();
      final rows = <ScoutConfigRow>[];
      for (final server in servers) {
        if (!mounted) return;
        await _repo.testOne(server);
        rows.add(ScoutConfigRow(
          id: server.id,
          label: server.displayName,
          protocol: server.protocol.name,
          ping: server.ping,
        ));
        if (!mounted) return;
        setState(() => _rows = [...rows]);
      }
      setState(() {
        _rows = rows;
        _scores = scoutScoreConfigs(scoutVariantsFromPings(rows));
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _measureActive() async {
    if (_measuring) return;
    setState(() => _measuring = true);
    try {
      final variant = await scoutMeasureActive();
      if (mounted) setState(() => _active = variant);
    } finally {
      if (mounted) setState(() => _measuring = false);
    }
  }

  Future<void> _testEngines() async {
    if (_engineBusy) return;
    setState(() {
      _engineBusy = true;
      _engines.clear();
    });
    try {
      VpnServer? psiphon;
      for (final s in _repo.servers) {
        if (s.isPsiphon) {
          psiphon = s;
          break;
        }
      }
      await for (final v in scoutTestEngines(psiphonServer: psiphon)) {
        if (!mounted) return;
        setState(() => _engines[v.id] = v);
      }
    } finally {
      if (mounted) setState(() => _engineBusy = false);
    }
  }

  String _engineValue(ScoutEngine e) {
    final v = _engines[e.name];
    if (v == null) return _engineBusy ? '…' : '—';
    if (v.status.healthy) return '${v.numbers.latencyMs ?? 0} ms';
    return _t('داده رد نکرد', 'no data');
  }

  double? _scoreOf(String id) {
    for (final score in _scores) {
      if (score.id == id) return score.total;
    }
    return null;
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  String _tri(ScoutTri? value) => switch (value) {
        null => '—',
        ScoutTri.yes => _t('بله', 'yes'),
        ScoutTri.no => _t('نه', 'no'),
        ScoutTri.unknown => _t('معلوم نیست', 'unknown'),
      };

  String _fam(ScoutFamState? value) => switch (value) {
        null => '—',
        ScoutFamState.works => _t('کار می‌کند', 'works'),
        ScoutFamState.broken => _t('بسته', 'blocked'),
        ScoutFamState.none => _t('ندارد', 'none'),
      };

  String _ms(int? value) => value == null ? '—' : '$value ms';

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final f = _engine.facts;
    final running = _engine.running;

    return IosScreen(
      title: S.t('home_scout'),
      onBack: () => Navigator.pop(context),
      trailing: IconButton(
        icon: Icon(running ? Icons.hourglass_top : Icons.play_circle_outline,
            color: Colors.white),
        onPressed: running ? null : () => _engine.start(),
      ),
      children: [
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.play_circle_outline,
              iconColor: pal.blue,
              title: running
                  ? _t('سنجش در جریان است…', 'Measuring…')
                  : _t('سنجش این خط', 'Measure this line'),
              busy: running,
              onTap: running ? null : () => _engine.start(),
            ),
          ],
        ),
        SettingsFooter(_t(
            'Scout خط اینترنت را می‌خواند و اندازه می‌گیرد. هیچ چیزی را تغییر نمی‌دهد و نام شبکه یا نشانی جایی ذخیره نمی‌شود.',
            'Scout reads and measures your line. It changes nothing and stores no network name or address.')),
        if (running || _engine.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _engine.error != null
                  ? _t('سنجش کامل نشد. دوباره تلاش کن.',
                      'The run did not finish. Try again.')
                  : _t('اندازه‌گیری…', 'Measuring…'),
              style: TextStyle(
                  color: _engine.error != null ? pal.red : pal.textMuted,
                  fontSize: 13),
            ),
          ),
        SettingsSectionHeader(_t('خط', 'Line')),
        SettingsGroup(
          children: [
            SettingsRow(
              chevron: false,
              title: _t('DNS پیش‌فرض', 'System DNS'),
              value: _ms(f.dnsMs),
            ),
            SettingsRow(
              chevron: false,
              title: _t('DNS دستکاری‌شده', 'DNS tampered'),
              value: _tri(f.dnsTampered),
            ),
            SettingsRow(
              chevron: false,
              title: _t('DNS رمزنگاری‌شده (DoH)', 'Encrypted DNS (DoH)'),
              value: _tri(f.doh),
            ),
            SettingsRow(
              chevron: false,
              title: _t('آدرس‌های IPv4', 'IPv4 addresses'),
              value: _fam(f.v4),
            ),
            SettingsRow(
              chevron: false,
              title: _t('آدرس‌های IPv6', 'IPv6 addresses'),
              value: _fam(f.v6),
            ),
            SettingsRow(
              chevron: false,
              title: _t('اتصال TCP', 'TCP'),
              value: f.tcpTotal == null
                  ? '—'
                  : '${f.tcpOk ?? 0}/${f.tcpTotal}',
            ),
            SettingsRow(
              chevron: false,
              title: _t('دست‌دادن TLS', 'TLS handshake'),
              value: _ms(f.tlsMs),
            ),
            SettingsRow(
              chevron: false,
              title: _t('UDP', 'UDP'),
              value: _tri(f.udp),
            ),
            SettingsRow(
              chevron: false,
              title: _t('QUIC', 'QUIC'),
              value: _tri(f.quic),
            ),
            SettingsRow(
              chevron: false,
              title: _t('تأخیر تا کلادفلر', 'Delay to Cloudflare'),
              value: _ms(f.rttMs),
            ),
            SettingsRow(
              chevron: false,
              title: _t('نوسان تأخیر', 'Delay jitter'),
              value: f.jitterMs == null
                  ? '—'
                  : '${f.jitterMs!.round()} ms',
            ),
            SettingsRow(
              chevron: false,
              title: _t('بستهٔ گم‌شده', 'Lost connections'),
              value: f.lossPct == null ? '—' : '${f.lossPct!.round()}%',
            ),
            SettingsRow(
              chevron: false,
              title: _t('سرعت نمونه', 'Sample speed'),
              value: f.mbps == null ? '—' : '${f.mbps!.toStringAsFixed(1)} Mbps',
            ),
          ],
        ),
        SettingsSectionHeader(_t('موتورها', 'Engines')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.memory,
              iconColor: pal.orange,
              title: _t('تست موتورها', 'Test the engines'),
              busy: _engineBusy,
              onTap: _engineBusy ? null : _testEngines,
            ),
            for (final e in kScoutEngines)
              SettingsRow(
                chevron: false,
                title: scoutEngineLabel(e),
                value: _engineValue(e),
              ),
          ],
        ),
        SettingsFooter(_t(
            'هر موتور خودش تونل را بالا می‌آورد و بعد خاموش می‌شود. برای چند ثانیه اتصال فعلی را قطع می‌کند.',
            'Each engine starts its own tunnel, then stops it. The current connection drops for a few seconds.')),
        SettingsSectionHeader(_t('روش وصل‌شده', 'The connected way')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.speed,
              iconColor: pal.blue,
              title: _t('سنجش روش فعال', 'Measure the active way'),
              busy: _measuring,
              onTap: _measuring ||
                      !ConnectionController.instance.connected
                  ? null
                  : _measureActive,
            ),
            if (_active != null)
              SettingsRow(
                chevron: false,
                title: _active!.label,
                value: _active!.status.healthy
                    ? '${_active!.numbers.latencyMs ?? 0} ms'
                    : _t('داده رد نکرد', 'carried no data'),
              ),
          ],
        ),
        SettingsFooter(_t(
            'برای سنجش روش فعال، اول یک روش را وصل کن. اعداد از یک درخواست واقعی داخل تونل می‌آید.',
            'Connect a way first to measure it. The numbers come from a real request inside the tunnel.')),
        SettingsSectionHeader(_t(
            '${_repo.servers.length} کانفیگ', '${_repo.servers.length} configs')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.network_check,
              iconColor: pal.green,
              title: _t('تست کانفیگ‌ها', 'Test the configs'),
              busy: _testing,
              onTap: _testing || _repo.servers.isEmpty ? null : _testConfigs,
            ),
          ],
        ),
        if (_repo.servers.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _t('هنوز کانفیگی ذخیره نشده است.',
                  'No config is saved yet.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: pal.textMuted, fontSize: 13),
            ),
          )
        else
          SettingsGroup(
            children: [
              for (final row in [..._rows]..sort((a, b) => (a.ping ?? 1 << 30)
                  .compareTo(b.ping ?? 1 << 30)))
                SettingsRow(
                  chevron: false,
                  title: row.label,
                  value: row.ping == null
                      ? _t('تست نشده', 'not tested')
                      : (row.ping! > 0
                          ? '${row.ping} ms · ${(_scoreOf(row.id) ?? 0).round()}'
                          : _t('بی‌پاسخ', 'no answer')),
                ),
            ],
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
