import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/studio_plan.dart';
import '../models/studio_template.dart';
import '../services/studio_client.dart';
import '../services/studio_engine.dart';
import 'studio_plan_edit_screen.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

class StudioPlansScreen extends StatefulWidget {
  const StudioPlansScreen({
    super.key,
    required this.installation,
  });

  final StudioInstallation installation;

  @override
  State<StudioPlansScreen> createState() => _StudioPlansScreenState();
}

class _StudioPlansScreenState extends State<StudioPlansScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

  List<StudioPlan> _plans = const <StudioPlan>[];
  List<StudioTemplate> _templates = const <StudioTemplate>[];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final plans = await _client.listPlans(includeArchived: true);
    final templates = await _client.listTemplates();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (plans.isOk) {
        _plans = plans.value!;
      } else {
        _error = plans.code;
      }
      if (templates.isOk) _templates = templates.value!;
    });
  }

  void _say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(m, style: const TextStyle(color: Colors.white)),
    ));
  }

  String _errorText(String? code) {
    switch (code) {
      case 'network':
        return _t('به موتور نرسیدیم.', 'The engine was not reached.');
      case 'unauthorized':
        return _t('کلید باطل شده.', 'The key was revoked.');
      default:
        return _t('خطای موتور: ${code ?? 'ناشناس'}',
            'Engine error: ${code ?? 'unknown'}');
    }
  }

  Future<void> _open(StudioPlan plan) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: IosPal.of(context).card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                plan.name.isEmpty ? plan.id : plan.name,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600),
              ),
            ),
            SettingsActionRow(
              icon: Icons.edit,
              iconColor: IosPal.of(context).blue,
              title: _t('ویرایش', 'Edit'),
              onTap: () async {
                Navigator.pop(ctx);
                await _edit(plan);
              },
            ),
            SettingsActionRow(
              icon: Icons.people,
              iconColor: IosPal.of(context).teal,
              title: _t('چند کاربر دارد', 'How many users'),
              onTap: () async {
                Navigator.pop(ctx);
                final res = await _client.countPlanUsers(plan.id);
                if (!mounted) return;
                _say(res.isOk
                    ? _t('${res.value} کاربر', '${res.value} user(s)')
                    : _errorText(res.code));
              },
            ),
            SettingsActionRow(
              icon: Icons.publish,
              iconColor: IosPal.of(context).green,
              title: _t('اعمال روی کاربران', 'Apply to users'),
              onTap: () async {
                Navigator.pop(ctx);
                await _apply(plan);
              },
            ),
            SettingsActionRow(
              icon: Icons.archive_outlined,
              destructive: true,
              title: _t('بایگانی', 'Archive'),
              onTap: () async {
                Navigator.pop(ctx);
                await _archive(plan);
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(StudioPlan? plan) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => StudioPlanEditScreen(
        installation: widget.installation,
        plan: plan,
        templates: _templates,
      ),
    ));
    if (changed == true) await _load();
  }

  Future<void> _archive(StudioPlan plan) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('بایگانی این بسته؟', 'Archive this plan?'),
            style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('بایگانی', 'Archive'),
                style: TextStyle(color: IosPal.of(context).red)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final res = await _client.archivePlan(plan.id);
    if (!mounted) return;
    if (res.isOk) {
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _apply(StudioPlan plan) async {
    final fields = <String>[];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('اعمال بسته', 'Apply plan'),
            style: const TextStyle(color: Colors.white)),
        content: Text(
          _t('شرایط این بسته روی همهٔ کاربرانی که این بسته را دارند نوشته می‌شود. کدام فیلدها؟',
              'This plan\'s terms are written onto every user holding it. Which fields?'),
          style: TextStyle(color: IosPal.of(context).textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('همه', 'All')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    fields.addAll(<String>[
      'quota_bytes',
      'duration_days',
      'expiry_mode',
      'daily_quota_bytes',
      'reset_policy',
      'device_limit',
      'conn_limit',
      'ip_limit',
    ]);
    final res = await _client.applyPlan(plan.id, fields);
    if (!mounted) return;
    if (res.isOk) {
      _say(_t('${res.value} کاربر به‌روز شد',
          '${res.value} user(s) updated'));
    } else {
      _say(_errorText(res.code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return IosScreen(
      title: _t('بسته‌ها', 'Plans'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          SettingsActionRow(
            icon: Icons.add,
            iconColor: pal.green,
            title: _t('بستهٔ تازه', 'New plan'),
            onTap: () => _edit(null),
          ),
        ]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_errorText(_error),
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_plans.isNotEmpty)
          SettingsGroup(children: [
            for (final p in _plans)
              SettingsRow(
                title: p.name.isEmpty ? p.id : p.name,
                value: (p.isDefault ? '★ ' : '') +
                    (p.archived ? _t('بایگانی', 'archived') : '') +
                    (p.quotaBytes == null
                        ? ''
                        : ' · ${_formatBytes(p.quotaBytes!)}'),
                onTap: () => _open(p),
              ),
          ]),
        if (_plans.isEmpty && !_loading && _error == null)
          SettingsFooter(_t('هنوز بسته‌ای نیست.', 'No plans yet.')),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              ),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  String _formatBytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1024 * 1024 * 1024) {
      return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
