import 'dart:math';

import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/studio_template.dart';
import '../services/studio_client.dart';
import '../services/studio_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

class StudioTemplateEditScreen extends StatefulWidget {
  const StudioTemplateEditScreen({
    super.key,
    required this.installation,
    this.template,
  });

  final StudioInstallation installation;
  final StudioTemplate? template;

  @override
  State<StudioTemplateEditScreen> createState() =>
      _StudioTemplateEditScreenState();
}

class _StudioTemplateEditScreenState extends State<StudioTemplateEditScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

  late final TextEditingController _name;
  late final TextEditingController _fingerprint;
  late final TextEditingController _nodes;
  String _protocol = 'v';
  String _transport = 'ws';
  bool _ownPath = false;
  bool _isDefault = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final t = widget.template;
    _name = TextEditingController(text: t?.name ?? '');
    _fingerprint = TextEditingController(text: t?.fingerprint ?? '');
    _nodes = TextEditingController(text: t?.nodeIds.join(',') ?? '');
    _protocol = t?.protocol ?? 'v';
    _transport = t?.transportType ?? 'ws';
    _ownPath = t?.ownPath ?? false;
    _isDefault = t?.isDefault ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _fingerprint.dispose();
    _nodes.dispose();
    super.dispose();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _say(_t('نام را بنویس.', 'Enter a name.'));
      return;
    }
    final id = widget.template?.id ?? 't-${_hex(8)}';
    final nodes = _nodes.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final template = StudioTemplate(
      id: id,
      name: name,
      protocol: _protocol,
      transportType: _transport,
      fingerprint: _fingerprint.text.trim().isEmpty
          ? null
          : _fingerprint.text.trim(),
      ownPath: _ownPath,
      nodeIds: nodes,
      isDefault: _isDefault,
      archived: widget.template?.archived ?? false,
    );
    setState(() => _busy = true);
    final res = await _client.putTemplate(template);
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
      title: widget.template == null
          ? _t('قالب تازه', 'New template')
          : _t('ویرایش قالب', 'Edit template'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_t('نام', 'Name'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const SizedBox(height: 4),
                TextField(
                  controller: _name,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Text(_t('پروتکل', 'Protocol'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const Spacer(),
                DropdownButton<String>(
                  value: _protocol,
                  dropdownColor: pal.card,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  items: const [
                    DropdownMenuItem(value: 'v', child: Text('v (VLESS)')),
                    DropdownMenuItem(value: 't', child: Text('t (Trojan)')),
                  ],
                  onChanged: (v) => setState(() => _protocol = v ?? _protocol),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Text(_t('ترابری', 'Transport'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const Spacer(),
                DropdownButton<String>(
                  value: _transport,
                  dropdownColor: pal.card,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  items: const [
                    DropdownMenuItem(value: 'ws', child: Text('ws')),
                    DropdownMenuItem(value: 'grpc', child: Text('grpc')),
                    DropdownMenuItem(value: 'xhttp', child: Text('xhttp')),
                    DropdownMenuItem(value: 'h2', child: Text('h2')),
                  ],
                  onChanged: (v) => setState(() => _transport = v ?? _transport),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_t('اثر انگشت TLS', 'TLS fingerprint'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const SizedBox(height: 4),
                TextField(
                  controller: _fingerprint,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Text(_t('مسیر خودش', 'Own path'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const Spacer(),
                Switch(
                  value: _ownPath,
                  onChanged: (v) => setState(() => _ownPath = v),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_t('شناسهٔ نقاط (با ویرگول)', 'Node ids (comma separated)'),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                const SizedBox(height: 4),
                TextField(
                  controller: _nodes,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ],
            ),
          ),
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
