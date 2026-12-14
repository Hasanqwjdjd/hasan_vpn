import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/studio_template.dart';
import '../services/studio_client.dart';
import '../services/studio_engine.dart';
import 'studio_template_edit_screen.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

class StudioTemplatesScreen extends StatefulWidget {
  const StudioTemplatesScreen({super.key, required this.installation});

  final StudioInstallation installation;

  @override
  State<StudioTemplatesScreen> createState() => _StudioTemplatesScreenState();
}

class _StudioTemplatesScreenState extends State<StudioTemplatesScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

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
    final res = await _client.listTemplates(includeArchived: true);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isOk) {
        _templates = res.value!;
      } else {
        _error = res.code;
        _templates = const <StudioTemplate>[];
      }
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

  Future<void> _edit(StudioTemplate? t) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => StudioTemplateEditScreen(
        installation: widget.installation,
        template: t,
      ),
    ));
    if (changed == true) await _load();
  }

  Future<void> _delete(StudioTemplate t) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('حذف این قالب؟', 'Delete this template?'),
            style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('حذف', 'Delete'),
                style: TextStyle(color: IosPal.of(context).red)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final res = await _client.deleteTemplate(t.id);
    if (!mounted) return;
    if (res.isOk) {
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _open(StudioTemplate t) async {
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
                t.name.isEmpty ? t.id : t.name,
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
                await _edit(t);
              },
            ),
            SettingsActionRow(
              icon: Icons.delete_outline,
              destructive: true,
              title: _t('حذف', 'Delete'),
              onTap: () async {
                Navigator.pop(ctx);
                await _delete(t);
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return IosScreen(
      title: _t('قالب‌ها', 'Templates'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          SettingsActionRow(
            icon: Icons.add,
            iconColor: pal.green,
            title: _t('قالب تازه', 'New template'),
            onTap: () => _edit(null),
          ),
        ]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_errorText(_error),
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_templates.isNotEmpty)
          SettingsGroup(children: [
            for (final t in _templates)
              SettingsRow(
                title: t.name.isEmpty ? t.id : t.name,
                value: '${t.protocol ?? '?'} · ${t.transportType ?? '?'}'
                    '${t.isDefault ? ' · ★' : ''}'
                    '${t.archived ? ' · archived' : ''}',
                onTap: () => _open(t),
              ),
          ]),
        if (_templates.isEmpty && !_loading && _error == null)
          SettingsFooter(_t('هنوز قالبی نیست.', 'No templates yet.')),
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
}
