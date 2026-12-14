import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/s.dart';
import '../models/mae_service.dart';
import '../services/mae_registry.dart';
import '../services/mae_rules.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// MAE — سرویس‌های شناخته‌شده و اینکه هر کدام روی این شبکه به چه مسیری نیاز دارد.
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

  @override
  void initState() {
    super.initState();
    MaeRegistry.load().then((registry) {
      if (mounted) setState(() => _registry = registry);
    }).catchError((Object error) {
      if (mounted) setState(() => _loadError = error.toString());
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

  void _buildRules() {
    final services = _registry?.all ?? const <MaeService>[];
    // سرویسی که نباید نشتی داشته باشد مسدود می‌شود؛ سرویس ساده‌ای که
    // فیلتر هم نیست از مسیر عادی می‌رود و بقیه روی تونل می‌مانند.
    final rules = MaeRules.build(
      blocked: services.where((s) => s.hints.failMode == FailMode.closed),
      direct: services.where((s) =>
          !s.hints.likelyCensored &&
          !s.hints.wantsForeign &&
          s.hints.failMode != FailMode.closed),
    );
    setState(() => _rulesJson = MaeRules.asJson(rules));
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
                value: _summary(s),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _MaeServiceScreen(
                      service: s,
                      name: _serviceName(s),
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
              icon: Icons.route_outlined,
              iconColor: pal.teal,
              title: _t('ساخت قاعده‌های مسیریابی', 'Build the routing rules'),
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
            'MAE هر سرویس را جدا می‌سنجد و برایش مسیر انتخاب می‌کند: مستقیم، از تونل، یا از خروجی خارج. این فهرست فقط دانش اولیه است؛ نتیجهٔ سنجش روی شبکهٔ تو جای آن را می‌گیرد.',
            'MAE tests each service on its own and picks a route: direct, through the tunnel, or through a foreign exit. This list is only the starting knowledge; what it learns on your network replaces it.')),
        const SizedBox(height: 24),
      ],
    );
  }

  Color _colorFor(MaeService s, IosPal pal) {
    if (s.hints.requiresForeign || s.hints.likelyGeoRestricted) return pal.orange;
    if (s.hints.likelyCensored) return pal.red;
    return pal.green;
  }
}

class _MaeServiceScreen extends StatelessWidget {
  const _MaeServiceScreen({required this.service, required this.name});

  final MaeService service;
  final String name;

  String _t(String fa, String en) => S.isFa ? fa : en;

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
            'این اطلاعات از فهرست MAE می‌آید و روی گوشی سنجیده نشده است.',
            'These details come from the MAE registry and were not tested on this phone.')),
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
