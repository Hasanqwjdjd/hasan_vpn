import 'dart:math';

import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/studio_plan.dart';
import '../models/studio_template.dart';
import '../services/studio_client.dart';
import '../services/studio_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

class StudioPlanEditScreen extends StatefulWidget {
  const StudioPlanEditScreen({
    super.key,
    required this.installation,
    this.plan,
    this.templates = const <StudioTemplate>[],
  });

  final StudioInstallation installation;
  final StudioPlan? plan;
  final List<StudioTemplate> templates;

  @override
  State<StudioPlanEditScreen> createState() => _StudioPlanEditScreenState();
}

class _StudioPlanEditScreenState extends State<StudioPlanEditScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

  late final TextEditingController _name;
  late final TextEditingController _quota;
  late final TextEditingController _days;
  late final TextEditingController _daily;
  late final TextEditingController _device;
  late final TextEditingController _conn;
  late final TextEditingController _ip;
  late final TextEditingController _templateId;

  late StudioExpiryMode _expiry;
  late StudioResetPolicy _reset;
  bool _isDefault = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.plan;
    _name = TextEditingController(text: p?.name ?? '');
    _quota = TextEditingController(text: p?.quotaBytes?.toString() ?? '');
    _days = TextEditingController(text: p?.durationDays?.toString() ?? '');
    _daily = TextEditingController(text: p?.dailyQuotaBytes?.toString() ?? '');
    _device = TextEditingController(text: p?.deviceLimit?.toString() ?? '');
    _conn = TextEditingController(text: p?.connLimit?.toString() ?? '');
    _ip = TextEditingController(text: p?.ipLimit?.toString() ?? '');
    _templateId = TextEditingController(text: p?.templateId ?? '');
    _expiry = p?.expiryMode ?? StudioExpiryMode.absolute;
    _reset = p?.reset ?? StudioResetPolicy.none;
    _isDefault = p?.isDefault ?? false;
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _name,
      _quota,
      _days,
      _daily,
      _device,
      _conn,
      _ip,
      _templateId,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  int? _num(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    return int.tryParse(t);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _say(_t('نام را بنویس.', 'Enter a name.'));
      return;
    }
    final id = widget.plan?.id ??
        'p-${_hex(8)}';
    final plan = StudioPlan(
      id: id,
      name: name,
      quotaBytes: _num(_quota),
      durationDays: _num(_days),
      expiryMode: _expiry,
      dailyQuotaBytes: _num(_daily),
      reset: _reset,
      deviceLimit: _num(_device),
      connLimit: _num(_conn),
      ipLimit: _num(_ip),
      templateId: _templateId.text.trim().isEmpty
          ? null
          : _templateId.text.trim(),
      isDefault: _isDefault,
      archived: widget.plan?.archived ?? false,
    );
    setState(() => _busy = true);
    final res = await _client.putPlan(plan);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isOk) {
      Navigator.pop(context, true);
    } else {
      _say(_t('خطای موتور: ${res.code}', 'Engine error: ${res.code}'));
    }
  }

  void _say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(m, style: const TextStyle(color: Colors.white)),
    ));
  }

  static String _hex(int bytes) {
    final r = Random.secure();
    return List<int>.generate(bytes, (_) => r.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return IosScreen(
      title: widget.plan == null
          ? _t('بستهٔ تازه', 'New plan')
          : _t('ویرایش بسته', 'Edit plan'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          _Field(label: _t('نام', 'Name'), controller: _name),
          _Field(
              label: _t('حجم (بایت)', 'Volume (bytes)'),
              controller: _quota,
              numeric: true),
          _Field(
              label: _t('مدت (روز)', 'Duration (days)'),
              controller: _days,
              numeric: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Text(_t('انقضا', 'Expiry'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const Spacer(),
                DropdownButton<StudioExpiryMode>(
                  value: _expiry,
                  dropdownColor: pal.card,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  items: const [
                    DropdownMenuItem(
                        value: StudioExpiryMode.absolute,
                        child: Text('absolute')),
                    DropdownMenuItem(
                        value: StudioExpiryMode.onFirstConnect,
                        child: Text('on first connect')),
                  ],
                  onChanged: (v) =>
                      setState(() => _expiry = v ?? _expiry),
                ),
              ],
            ),
          ),
          _Field(
              label: _t('حجم روزانه (بایت)', 'Daily volume (bytes)'),
              controller: _daily,
              numeric: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Text(_t('بازنشانی', 'Reset'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const Spacer(),
                DropdownButton<StudioResetPolicy>(
                  value: _reset,
                  dropdownColor: pal.card,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  items: const [
                    DropdownMenuItem(
                        value: StudioResetPolicy.none, child: Text('none')),
                    DropdownMenuItem(
                        value: StudioResetPolicy.daily, child: Text('daily')),
                    DropdownMenuItem(
                        value: StudioResetPolicy.weekly, child: Text('weekly')),
                    DropdownMenuItem(
                        value: StudioResetPolicy.monthly,
                        child: Text('monthly')),
                  ],
                  onChanged: (v) => setState(() => _reset = v ?? _reset),
                ),
              ],
            ),
          ),
          _Field(
              label: _t('محدودیت دستگاه', 'Device limit'),
              controller: _device,
              numeric: true),
          _Field(
              label: _t('محدودیت اتصال همزمان', 'Concurrent connections'),
              controller: _conn,
              numeric: true),
          _Field(
              label: _t('محدودیت IP', 'IP limit'),
              controller: _ip,
              numeric: true),
          _Field(
              label: _t('شناسهٔ قالب', 'Template id'),
              controller: _templateId),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Text(_t('پیش‌فرض', 'Default'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const Spacer(),
                Switch(
                  value: _isDefault,
                  onChanged: (v) => setState(() => _isDefault = v),
                ),
              ],
            ),
          ),
        ]),
        SettingsGroup(children: [
          SettingsActionRow(
            icon: Icons.save,
            iconColor: pal.green,
            busy: _busy,
            title: _t('ذخیره', 'Save'),
            onTap: _busy ? null : _save,
          ),
        ]),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.numeric = false,
  });

  final String label;
  final TextEditingController controller;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: pal.textMuted, fontSize: 12)),
          const SizedBox(height: 4),
          TextField(
            controller: controller,
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
            ),
          ),
        ],
      ),
    );
  }
}
