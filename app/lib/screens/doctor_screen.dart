import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/s.dart';
import '../services/cf_doctor.dart';
import '../services/cf_doctor_run.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// Cloudflare Doctor — پورت `engines/cfdoctor`.
/// یک اجرا می‌گوید این خط در کدام لایه به کلادفلر نمی‌رسد: DNS، آدرس، نام، TLS یا UDP.
class DoctorScreen extends StatefulWidget {
  const DoctorScreen({super.key});

  @override
  State<DoctorScreen> createState() => _DoctorScreenState();
}

class _DoctorScreenState extends State<DoctorScreen> {
  final CfDoctorRun _engine = CfDoctorRun.instance;
  bool _showReport = false;

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onChange);
    _engine.loadReport();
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

  Future<void> _run() async {
    lightHaptic();
    await _engine.start();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _engine.report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(_t('گزارش کپی شد', 'Report copied'),
          style: const TextStyle(color: Colors.white)),
    ));
  }

  String _overallText(CfOverall overall) => switch (overall) {
        CfOverall.noInternet => _t('این خط به بیرون وصل نیست.',
            'This line has no connection to the internet.'),
        CfOverall.noInternational => _t(
            'اینترنت داخلی کار می‌کند، ولی به بیرون نمی‌رسد.',
            'Domestic sites work, but international ones do not.'),
        CfOverall.allGood => _t('هیچ مانعی پیدا نشد.',
            'No block was found on this line.'),
        CfOverall.problems =>
          _t('مانع پیدا شد. جزئیات پایین است.', 'A block was found. See below.'),
        CfOverall.partial => _t('آزمون کامل نشد؛ نتیجه ناقص است.',
            'The run did not finish; the result is partial.'),
      };

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final advice = _engine.advice;
    final running = _engine.running;

    return IosScreen(
      title: S.t('home_doctor'),
      onBack: () => Navigator.pop(context),
      trailing: IconButton(
        icon: Icon(running ? Icons.stop_circle_outlined : Icons.play_circle_outline,
            color: Colors.white),
        onPressed: running ? _engine.stop : _run,
      ),
      children: [
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: running ? Icons.hourglass_top : Icons.medical_services_outlined,
              iconColor: pal.red,
              title: running
                  ? _t('آزمون در جریان است…', 'Run in progress…')
                  : _t('شروع آزمون', 'Start run'),
              busy: running,
              onTap: running ? _engine.stop : _run,
            ),
            if (running)
              SettingsActionRow(
                icon: Icons.close,
                iconColor: pal.textMuted,
                title: _t('توقف', 'Stop'),
                onTap: _engine.stop,
              ),
          ],
        ),
        if (running)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _engine.fraction,
                    minHeight: 6,
                    backgroundColor: pal.card,
                    color: pal.blue,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_engine.rows.length} ${_t('آزمون', 'checks')} · ${CfDoctorRun.stepNames[_engine.step]}',
                  style: TextStyle(color: pal.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        SettingsFooter(_t(
            'این آزمون فقط می‌خواند و چیزی را تغییر نمی‌دهد. متن پاسخ سرورها و کلیدها در گزارش نمی‌آید. اجرا چند دقیقه طول می‌کشد.',
            'This run only reads. It changes nothing. Addresses and response content are not written in the report. A run takes a few minutes.')),
        if (advice != null) ...[
          SettingsSectionHeader(_t('نتیجه', 'Result')),
          SettingsGroup(
            children: [
              SettingsRow(
                chevron: false,
                title: _overallText(advice.overall),
                leading: Icon(
                  advice.allGood ? Icons.check_circle : Icons.warning_amber,
                  color: advice.allGood ? pal.green : pal.orange,
                ),
              ),
              for (final f in advice.findings)
                SettingsRow(
                  chevron: false,
                  title: CfAdvice.findingText(f, S.isFa),
                  leading: Icon(Icons.error_outline, color: pal.red, size: 20),
                ),
              for (final f in advice.notes)
                SettingsRow(
                  chevron: false,
                  title: CfAdvice.findingText(f, S.isFa),
                  leading: Icon(Icons.info_outline, color: pal.orange, size: 20),
                ),
            ],
          ),
          if (advice.works.isNotEmpty) ...[
            SettingsSectionHeader(_t('چیزهایی که کار می‌کند', 'What works')),
            SettingsGroup(
              children: [
                for (final w in advice.works)
                  SettingsRow(
                    chevron: false,
                    title: CfAdvice.worksText(w, S.isFa),
                    leading: Icon(Icons.check, color: pal.green, size: 20),
                  ),
              ],
            ),
          ],
          SettingsSectionHeader(_t('گزارش', 'Report')),
          SettingsGroup(
            children: [
              SettingsActionRow(
                icon: Icons.copy,
                iconColor: pal.blue,
                title: _t('کپی گزارش', 'Copy report'),
                onTap: _engine.report.isEmpty ? null : _copy,
              ),
              SettingsActionRow(
                icon: _showReport ? Icons.visibility_off : Icons.visibility,
                iconColor: pal.textMuted,
                title: _showReport
                    ? _t('پنهان کردن متن', 'Hide text')
                    : _t('نمایش متن', 'Show text'),
                onTap: () => setState(() => _showReport = !_showReport),
              ),
            ],
          ),
          if (_showReport && _engine.report.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.card,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  _engine.report,
                  style: const TextStyle(
                      fontSize: 11, fontFamily: 'monospace', height: 1.4),
                ),
              ),
            ),
        ],
        if (_engine.failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              _t('آزمون نیمه‌کاره ماند. گزارش همان بخش را دارد.',
                  'The run stopped early. The report has what ran.'),
              style: TextStyle(color: pal.red, fontSize: 13),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
