import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/studio_exit.dart';
import '../services/studio_client.dart';
import '../services/studio_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// خروجی‌های یک نصب: سرورهایی که ترافیک از کشور دیگری بیرون می‌زند.
class StudioExitsScreen extends StatefulWidget {
  const StudioExitsScreen({super.key, required this.installation});

  final StudioInstallation installation;

  @override
  State<StudioExitsScreen> createState() => _StudioExitsScreenState();
}

class _StudioExitsScreenState extends State<StudioExitsScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

  List<StudioExit> _exits = const <StudioExit>[];
  bool _loading = false;
  bool _busy = false;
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
    final res = await _client.listExits();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isOk) {
        _exits = res.value!;
      } else {
        _error = res.code;
        _exits = const <StudioExit>[];
      }
    });
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(message, style: const TextStyle(color: Colors.white)),
    ));
  }

  String _errorText(String? code) {
    switch (code) {
      case 'network':
        return _t('به موتور نرسیدیم؛ اینترنت را بررسی کن.',
            'The engine was not reached; check the network.');
      case 'unauthorized':
        return _t('کلید این دستگاه باطل شده؛ موتور را تعمیر کن.',
            'This device key was revoked; repair the engine.');
      default:
        return _t('خطای موتور: ${code ?? 'ناشناس'}',
            'Engine error: ${code ?? 'unknown'}');
    }
  }

  Future<void> _add() async {
    final urlsCtrl = TextEditingController();
    final ccCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('افزودن خروجی', 'Add exits'),
            style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlsCtrl,
              minLines: 3,
              maxLines: 6,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: _t('یک نشانی در هر خط', 'one address per line'),
                hintStyle:
                    TextStyle(color: IosPal.of(context).textMuted, fontSize: 12),
                border: InputBorder.none,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ccCtrl,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: _t('کشور (اختیاری، دو حرف)', 'country (optional, two letters)'),
                hintStyle:
                    TextStyle(color: IosPal.of(context).textMuted, fontSize: 12),
                border: InputBorder.none,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('افزودن', 'Add')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final lines = urlsCtrl.text
        .split(RegExp(r'\r?\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    final cc = ccCtrl.text.trim().toUpperCase();
    final items = <Map<String, Object?>>[
      for (final u in lines) <String, Object?>{'url': u, 'cc': cc.isEmpty ? null : cc},
    ];
    setState(() => _busy = true);
    final res = await _client.addExits(items);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isOk) {
      final r = res.value!;
      _say(_t('${r.added.length} خروجی افزوده شد',
          '${r.added.length} exit(s) added'));
      if (r.rejected.isNotEmpty) {
        _say(r.rejected.entries
            .map((e) => '${e.key}: ${e.value}')
            .join('\\n'));
      }
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _import() async {
    final urlCtrl = TextEditingController();
    final ccCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('وارد کردن فهرست', 'Import a list'),
            style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: _t('نشانی فهرست', 'list address'),
                hintStyle:
                    TextStyle(color: IosPal.of(context).textMuted, fontSize: 12),
                border: InputBorder.none,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ccCtrl,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: _t('کشور (اختیاری)', 'country (optional)'),
                hintStyle:
                    TextStyle(color: IosPal.of(context).textMuted, fontSize: 12),
                border: InputBorder.none,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('وارد کن', 'Import')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final url = urlCtrl.text.trim();
    if (url.isEmpty) return;
    final cc = ccCtrl.text.trim().toUpperCase();
    setState(() => _busy = true);
    final res = await _client.importExits(url, cc.isEmpty ? null : cc);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isOk) {
      final r = res.value!;
      _say(_t('${r.added.length} خروجی وارد شد',
          '${r.added.length} exit(s) imported'));
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _test(StudioExit exit) async {
    setState(() => _busy = true);
    final res = await _client.testExit(exit.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isOk) {
      final e = res.value!;
      _say(_t(
          'پاسخ داد: ${e.exitIp ?? '—'} (${e.exitCc ?? '—'}) ${e.latencyMs ?? 0}ms',
          'Answered: ${e.exitIp ?? '—'} (${e.exitCc ?? '—'}) ${e.latencyMs ?? 0}ms'));
      await _load();
    } else {
      _say(_t('پاسخ نداد: ${res.code}', 'No answer: ${res.code}'));
    }
  }

  Future<void> _toggle(StudioExit exit) async {
    final res = await _client.patchExit(exit.id, enabled: !exit.enabled);
    if (!mounted) return;
    if (res.isOk) {
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _delete(StudioExit exit) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('حذف این خروجی؟', 'Delete this exit?'),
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
    final res = await _client.deleteExit(exit.id);
    if (!mounted) return;
    if (res.isOk) {
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _open(StudioExit exit) async {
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
                exit.label.isEmpty ? exit.cc : exit.label,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600),
              ),
            ),
            SettingsActionRow(
              icon: Icons.network_check,
              iconColor: IosPal.of(context).teal,
              busy: _busy,
              title: _t('آزمودن', 'Test'),
              onTap: () async {
                Navigator.pop(ctx);
                await _test(exit);
              },
            ),
            SettingsActionRow(
              icon: exit.enabled ? Icons.toggle_on : Icons.toggle_off,
              iconColor: IosPal.of(context).blue,
              title: exit.enabled
                  ? _t('خاموش کن', 'Disable')
                  : _t('روشن کن', 'Enable'),
              onTap: () async {
                Navigator.pop(ctx);
                await _toggle(exit);
              },
            ),
            SettingsActionRow(
              icon: Icons.delete_outline,
              destructive: true,
              title: _t('حذف', 'Delete'),
              onTap: () async {
                Navigator.pop(ctx);
                await _delete(exit);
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
      title: _t('خروجیها', 'Exits'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          SettingsActionRow(
            icon: Icons.add,
            iconColor: pal.green,
            busy: _busy,
            title: _t('افزودن خروجی', 'Add exits'),
            onTap: _busy ? null : _add,
          ),
          SettingsActionRow(
            icon: Icons.download,
            iconColor: pal.blue,
            busy: _busy,
            title: _t('وارد کردن فهرست', 'Import a list'),
            onTap: _busy ? null : _import,
          ),
        ]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_errorText(_error),
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_exits.isNotEmpty)
          SettingsGroup(children: [
            for (final e in _exits)
              SettingsRow(
                title: e.label.isEmpty ? e.cc : e.label,
                value: '${e.cc} · ${e.health}'
                    '${e.exitIp == null ? '' : ' · ${e.exitIp}'}'
                    '${e.latencyMs == null ? '' : ' · ${e.latencyMs}ms'}',
                onTap: _busy ? null : () => _open(e),
              ),
          ]),
        if (_exits.isEmpty && !_loading && _error == null)
          SettingsFooter(_t(
              'هنوز خروجی‌ای نیست. خروجی، سروری است که ترافیک از کشور دیگری بیرون می‌زند.',
              'No exits yet. An exit is a server that sends traffic out of another country.')),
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
