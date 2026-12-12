import 'package:flutter/material.dart';

import '../l10n/s.dart';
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

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onChange);
    _engine.load();
  }

  @override
  void dispose() {
    _engine.removeListener(_onChange);
    super.dispose();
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
        const SizedBox(height: 24),
      ],
    );
  }
}
