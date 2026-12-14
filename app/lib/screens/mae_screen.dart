import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/s.dart';
import '../models/mae_service.dart';
import '../services/mae_probe.dart';
import '../services/mae_registry.dart';
import '../services/mae_router.dart';
import '../services/mae_rules.dart';
import '../services/mae_store.dart';
import '../services/v2ray_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// MAE — سرویس‌های شناخته‌شده، سنجش واقعی هر کدام، و مسیری که برایش انتخاب شد.
class MaeScreen extends StatefulWidget {
  const MaeScreen({super.key});

  @override
  State<MaeScreen> createState() => _MaeScreenState();
}

class _MaeScreenState extends State<MaeScreen> {
  MaeRegistry? _registry;
  String? _loadError;
  String _query = '';
  String _hostCheck = '';
  String? _rulesJson;

  Map<String, MaeProbeResult> _results = <String, MaeProbeResult>{};
  bool _testing = false;
  int _done = 0;
  int _total = 0;
  bool _apply = false;

  @override
  void initState() {
    super.initState();
    MaeRegistry.load().then((registry) {
      if (mounted) setState(() => _registry = registry);
    }).catchError((Object error) {
      if (mounted) setState(() => _loadError = error.toString());
    });
    MaeStore.load().then((results) {
      if (mounted) setState(() => _results = results);
    });
    MaeStore.applyEnabled().then((value) {
      if (mounted) setState(() => _apply = value);
    });
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  String _serviceName(MaeService s) {
    final key = 'mae_service_${s.nameKey}';
    final label = S.t(key);
    if (label != key) return label;
    final name = s.displayName;
    return name.isEmpty ? s.id : name[0].toUpperCase() + name.substring(1);
  }

  Future<void> _runTests() async {
    final registry = _registry;
    if (registry == null || _testing) return;
    final socksPort =
        V2RayEngine.isConnected ? V2RayEngine.localSocksPort : 0;
    setState(() {
      _testing = true;
      _done = 0;
      _total = registry.all.length;
    });
    final fresh = await MaeProbe.runAll(
      registry.all,
      socksPort: socksPort,
      parallel: 4,
      onResult: (result) {
        if (!mounted) return;
        setState(() => _results = <String, MaeProbeResult>{
              ..._results,
              MaeStore.key(result.serviceId, result.route): result,
            });
      },
    );
    final merged = await MaeStore.save(fresh);
    if (!mounted) return;
    setState(() {
      _results = merged;
      _testing = false;
      _done = _total;
    });
  }

  void _buildRules() {
    final registry = _registry;
    if (registry == null) return;
    final rules = MaeRouter.rulesFor(registry, _results);
    setState(() => _rulesJson = rules.isEmpty
        ? _t('هنوز چیزی سنجیده نشده است.', 'Nothing is measured yet.')
        : MaeRules.asJson(rules));
  }

  Future<void> _copyRules() async {
    final rules = _rulesJson;
    if (rules == null) return;
    await Clipboard.setData(ClipboardData(text: rules));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(_t('کپی شد', 'Copied'),
          style: const TextStyle(color: Colors.white)),
    ));
  }

  Future<void> _setApply(bool value) async {
    setState(() => _apply = value);
    await MaeStore.setApplyEnabled(value);
  }

  String _summary(MaeService s) {
    final parts = <String>[];
    if (s.hints.requiresForeign) {
      parts.add(_t('خروجی خارج', 'foreign exit'));
    } else if (s.hints.likelyGeoRestricted) {
      parts.add(_t('محدودیت کشوری', 'country limit'));
    }
    if (s.hints.likelyCensored) parts.add(_t('فیلترشده', 'filtered'));
    if (s.hints.usesUdp) parts.add('UDP');
    if (s.hints.heavy) parts.add(_t('سنگین', 'heavy'));
    if (s.hints.failMode == FailMode.closed) {
      parts.add(_t('بدون نشتی', 'no leak'));
    }
    return parts.join(' · ');
  }

  MaeProbeResult? _resultFor(MaeService s, String route) =>
      _results[MaeStore.key(s.id, route)];

  String _verdictShort(MaeProbeResult? r) {
    if (r == null) return '—';
    switch (r.verdict) {
      case MaeVerdict.ok:
        return r.ms == null ? _t('جواب داد', 'ok') : '${r.ms} ms';
      case MaeVerdict.geoBlocked:
        return _t('کشور', 'country');
      case MaeVerdict.unreachable:
        return _t('بی‌جواب', 'no answer');
      case MaeVerdict.error:
        return _t('ناشناس', 'unexpected');
    }
  }

  String _routeText(MaeService s) {
    final direct = _verdictShort(_resultFor(s, MaeProbe.directRoute));
    final tunnel = _verdictShort(_resultFor(s, MaeProbe.tunnelRoute));
    if (direct == '—' && tunnel == '—') return _summary(s);
    return '${_t('مستقیم', 'direct')} $direct · ${_t('تونل', 'tunnel')} $tunnel';
  }

  Color _colorFor(MaeService s, IosPal pal) {
    final tunnel = _resultFor(s, MaeProbe.tunnelRoute);
    final direct = _resultFor(s, MaeProbe.directRoute);
    if (tunnel?.ok == true) return pal.green;
    if (direct?.verdict == MaeVerdict.geoBlocked) return pal.orange;
    if (direct?.ok == true) return pal.green;
    if (direct != null || tunnel != null) return pal.red;
    if (s.hints.requiresForeign || s.hints.likelyGeoRestricted) return pal.orange;
    if (s.hints.likelyCensored) return pal.red;
    return pal.green;
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final registry = _registry;
    final services = registry?.all ?? const <MaeService>[];
    final q = _query.trim().toLowerCase();
    final shown = services.where((s) {
      if (q.isEmpty) return true;
      if (s.id.toLowerCase().contains(q)) return true;
      if (_serviceName(s).toLowerCase().contains(q)) return true;
      return s.domains.any((d) => d.contains(q));
    }).toList();
    final match = _hostCheck.trim().isEmpty
        ? null
        : registry?.lookup(_hostCheck.trim());

    return IosScreen(
      title: 'MAE',
      onBack: () => Navigator.pop(context),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
          child: _SearchField(
            hint: _t('جست‌وجوی سرویس', 'Search a service'),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t('بررسی یک دامنه', 'Check a domain'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'chatgpt.com',
                      hintStyle: TextStyle(color: pal.textMuted, fontSize: 13),
                      isDense: true,
                      border: InputBorder.none,
                    ),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    textDirection: TextDirection.ltr,
                    onChanged: (value) => setState(() => _hostCheck = value),
                  ),
                  if (match != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${_serviceName(match)} — ${_summary(match)}',
                        style: TextStyle(color: pal.green, fontSize: 12),
                      ),
                    )
                  else if (_hostCheck.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _t('در فهرست نیست', 'Not in the list'),
                        style: TextStyle(color: pal.textMuted, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_loadError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_loadError!,
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        SettingsGroup(
          children: [
            for (final s in shown)
              SettingsRow(
                leading: _Dot(color: _colorFor(s, pal)),
                title: _serviceName(s),
                value: _routeText(s),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _MaeServiceScreen(
                      service: s,
                      name: _serviceName(s),
                      direct: _resultFor(s, MaeProbe.directRoute),
                      tunnel: _resultFor(s, MaeProbe.tunnelRoute),
                    ),
                  ),
                ),
              ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _t('چیزی پیدا نشد', 'Nothing found'),
                  style: TextStyle(color: pal.textMuted, fontSize: 13),
                ),
              ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.speed,
              iconColor: pal.teal,
              title: _testing
                  ? _t('در حال سنجش… $_done از $_total', 'Testing… $_done of $_total')
                  : _t('سنجش همهٔ سرویس‌ها', 'Test all services'),
              busy: _testing,
              onTap: _testing ? null : _runTests,
            ),
            SettingsRow(
              title: _t('اعمال قاعده‌ها هنگام اتصال',
                  'Apply the rules when connecting'),
              chevron: false,
              trailing: Switch(
                value: _apply,
                activeColor: pal.green,
                onChanged: _setApply,
              ),
            ),
            SettingsActionRow(
              icon: Icons.route_outlined,
              iconColor: pal.teal,
              title: _t('ساخت قاعده‌ها از نتیجهٔ سنجش',
                  'Build the rules from the results'),
              onTap: _buildRules,
            ),
            if (_rulesJson != null)
              SettingsActionRow(
                icon: Icons.copy,
                iconColor: pal.blue,
                title: _t('کپی قاعده‌ها', 'Copy the rules'),
                onTap: _copyRules,
              ),
          ],
        ),
        if (_rulesJson != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _rulesJson!,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: pal.textMuted, fontSize: 9, height: 1.4),
            ),
          ),
        SettingsFooter(_t(
            'MAE هر سرویس را از دو مسیر می‌سنجد: مستقیم از این گوشی، و از تونل اگر وصل باشد. نتیجه روی گوشی می‌ماند و قاعدهٔ مسیریابی از آن ساخته می‌شود. سنجش تونل فقط می‌گوید مسیر تا سرویس باز می‌شود؛ محتوای صفحه از تونل خوانده نمی‌شود.',
            'MAE tests each service on two routes: directly from this phone, and through the tunnel when it is connected. The result stays on the phone and the routing rules come from it. The tunnel test only shows that the path to the service opens; page content is not read through the tunnel.')),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _MaeServiceScreen extends StatelessWidget {
  const _MaeServiceScreen({
    required this.service,
    required this.name,
    this.direct,
    this.tunnel,
  });

  final MaeService service;
  final String name;
  final MaeProbeResult? direct;
  final MaeProbeResult? tunnel;

  String _t(String fa, String en) => S.isFa ? fa : en;

  String _line(MaeProbeResult? r) {
    if (r == null) return _t('سنجیده نشده', 'not tested');
    final verdict = switch (r.verdict) {
      MaeVerdict.ok => _t('جواب داد', 'answered'),
      MaeVerdict.geoBlocked => _t('محدودیت کشوری', 'country limited'),
      MaeVerdict.unreachable => _t('بی‌جواب', 'no answer'),
      MaeVerdict.error => _t('پاسخ ناشناس', 'unexpected reply'),
    };
    final parts = <String>[verdict];
    if (r.ms != null) parts.add('${r.ms} ms');
    if (r.status != null && r.status! > 0) parts.add('HTTP ${r.status}');
    if (r.note != null && !r.ok) parts.add(r.note!);
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final hints = service.hints;
    final flags = <String>[
      if (hints.likelyCensored) _t('احتمالاً فیلتر است', 'Probably filtered'),
      if (hints.likelyGeoRestricted)
        _t('احتمالاً محدودیت کشوری دارد', 'Probably country limited'),
      if (hints.requiresForeign)
        _t('همیشه خروجی خارج می‌خواهد', 'Always needs a foreign exit'),
      if (hints.usesUdp) _t('UDP هم لازم دارد', 'Needs UDP too'),
      if (hints.prefersQuic) 'QUIC',
      if (hints.affinitySensitive)
        _t('حساس به ثابت‌ماندن خروجی', 'Sensitive to a changing exit'),
      if (hints.heavy) _t('مصرف زیاد', 'Heavy'),
      if (hints.usExit) _t('خروجی آمریکا', 'US exit'),
      if (hints.failMode == FailMode.closed)
        _t('اگر مسیر نبود، قطع کن', 'Block when no route fits'),
    ];

    return IosScreen(
      title: name,
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(
          children: [
            SettingsRow(
              title: _t('مستقیم', 'Direct'),
              chevron: false,
              value: _line(direct),
            ),
            SettingsRow(
              title: _t('تونل', 'Tunnel'),
              chevron: false,
              value: _line(tunnel),
            ),
          ],
        ),
        if (flags.isNotEmpty)
          SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in flags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: pal.card,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(f,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        if (service.domains.isNotEmpty)
          SettingsGroup(
            children: [
              for (final d in service.domains)
                SettingsRow(
                  title: d,
                  chevron: false,
                  trailing: const Icon(Icons.public,
                      size: 15, color: Colors.white38),
                ),
            ],
          ),
        if (service.ipRanges.isNotEmpty)
          SettingsGroup(
            children: [
              for (final ip in service.ipRanges)
                SettingsRow(title: ip, chevron: false),
            ],
          ),
        if (service.probes.isNotEmpty)
          SettingsGroup(
            children: [
              for (final p in service.probes)
                SettingsRow(
                  title: p.url,
                  chevron: false,
                  trailing: p.okSignatures.isEmpty
                      ? null
                      : Text(p.okSignatures.join(', '),
                          style: TextStyle(color: pal.textMuted, fontSize: 10)),
                ),
            ],
          ),
        if (service.bundle.isNotEmpty)
          SettingsGroup(
            children: [
              for (final d in service.bundle)
                SettingsRow(
                  title: d,
                  chevron: false,
                  trailing: Text(_t('همراه', 'with it'),
                      style: TextStyle(color: pal.textMuted, fontSize: 11)),
                ),
            ],
          ),
        SettingsFooter(_t(
            'این سطرها نتیجهٔ آخرین سنجش روی گوشی هستند؛ سطرهای بالا از فهرست MAE می‌آیند.',
            'These lines are the last measured result on this phone; the rows above come from the MAE registry.')),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.hint, required this.onChanged});
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return Container(
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Icon(Icons.search, size: 17, color: pal.textMuted),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: pal.textMuted, fontSize: 13),
                isDense: true,
                border: InputBorder.none,
              ),
              style: const TextStyle(color: Colors.white, fontSize: 14),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
