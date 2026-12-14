import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/amnezia_profile.dart';
import '../services/amnezia_service.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// AmneziaWG — پروفایل‌های کاربر روی کتابخانهٔ native.
///
/// تونل در پردازهٔ جدا اجرا می‌شود؛ این صفحه فقط کانفیگ می‌گیرد، وصل می‌کند و
/// شمارندهٔ داده را نشان می‌دهد.
class AmneziaScreen extends StatefulWidget {
  const AmneziaScreen({super.key});

  @override
  State<AmneziaScreen> createState() => _AmneziaScreenState();
}

class _AmneziaScreenState extends State<AmneziaScreen> {
  List<AmneziaProfile> _profiles = const [];
  AmneziaProfile? _active;
  bool _busy = false;
  String? _message;
  Timer? _timer;
  Map<String, dynamic> _stats = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _load() async {
    final profiles = await AmneziaEngine.load();
    if (!mounted) return;
    setState(() => _profiles = profiles);
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(text, style: const TextStyle(color: Colors.white)),
    ));
  }

  Future<void> _add() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('کانفیگ AmneziaWG', 'AmneziaWG config')),
        content: TextField(
          controller: controller,
          maxLines: 10,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          decoration: InputDecoration(
            hintText: _t('[Interface] … [Peer] …', '[Interface] … [Peer] …'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(_t('افزودن', 'Add')),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;

    setState(() => _busy = true);
    final error = await AmneziaEngine.add(text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = error == null
          ? null
          : _t('کانفیگ پذیرفته نشد: $error', 'The config was refused: $error');
    });
    if (error == null) {
      _toast(_t('کانفیگ اضافه شد', 'The config was added'));
      await _load();
    }
  }

  Future<void> _connect(AmneziaProfile profile) async {
    lightHaptic();
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await AmneziaEngine.connect(profile);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _active = ok ? profile : null;
      if (!ok) {
        _message = _t('اتصال انجام نشد: ${AmneziaEngine.lastError}',
            'The connection failed: ${AmneziaEngine.lastError}');
      }
    });
    if (ok) {
      _toast(_t('AmneziaWG وصل شد', 'AmneziaWG is up'));
      _startStats();
    }
  }

  Future<void> _disconnect() async {
    _timer?.cancel();
    await AmneziaEngine.disconnect();
    if (!mounted) return;
    setState(() {
      _active = null;
      _stats = const {};
    });
  }

  void _startStats() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final stats = await AmneziaEngine.status();
      if (!mounted) return;
      setState(() => _stats = stats);
      if (stats['up'] != true && _active != null) {
        setState(() {
          _active = null;
          _message = _t('تونل قطع شد', 'The tunnel went down');
        });
        _timer?.cancel();
      }
    });
  }

  Future<void> _remove(AmneziaProfile profile) async {
    await AmneziaEngine.remove(profile);
    if (!mounted) return;
    if (_active?.config == profile.config) {
      _timer?.cancel();
      setState(() {
        _active = null;
        _stats = const {};
      });
    }
    await _load();
  }

  String _bytes(int value) {
    if (value < 1024) return '$value B';
    if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KB';
    if (value < 1024 * 1024 * 1024) {
      return '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(value / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String? _statusLine() {
    if (_active == null) return null;
    final up = _stats['up'] == true;
    final rx = (_stats['rx'] as num?)?.toInt() ?? 0;
    final tx = (_stats['tx'] as num?)?.toInt() ?? 0;
    final hs = (_stats['hs'] as num?)?.toInt() ?? 0;
    if (!up) return _t('در انتظار تونل', 'Waiting for the tunnel');
    final when = hs > 0
        ? DateTime.fromMillisecondsSinceEpoch(hs)
            .toLocal()
            .toString()
            .substring(11, 19)
        : _t('نامعلوم', 'unknown');
    return _t('داده: ${_bytes(rx)} ↓ / ${_bytes(tx)} ↑ · آخرین دست‌دهی: $when',
        'Data: ${_bytes(rx)} ↓ / ${_bytes(tx)} ↑ · last handshake: $when');
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final status = _statusLine();

    return IosScreen(
      title: S.t('home_amnezia'),
      onBack: () => Navigator.pop(context),
      trailing: _busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 18,
                height: 18,
                child:
                    CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              ),
            )
          : null,
      children: [
        SettingsGroup(
          children: [
            if (_active == null)
              SettingsActionRow(
                icon: Icons.add_circle_outline,
                iconColor: pal.green,
                title: _t('افزودن کانفیگ AmneziaWG', 'Add an AmneziaWG config'),
                busy: _busy,
                onTap: _busy ? null : _add,
              )
            else
              SettingsActionRow(
                icon: Icons.stop_circle_outlined,
                iconColor: pal.red,
                title: _t('قطع اتصال', 'Disconnect'),
                onTap: _disconnect,
              ),
          ],
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(status,
                style: TextStyle(color: pal.textMuted, fontSize: 12)),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_message!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        SettingsFooter(_t(
            'AmneziaWG همان WireGuard است با پنهان‌سازی اضافه (Jc، Jmin، Jmax، S1، S2، H1..H4). تونل در پردازهٔ جدا از Xray اجرا می‌شود.',
            'AmneziaWG is WireGuard with extra hiding (Jc, Jmin, Jmax, S1, S2, H1..H4). The tunnel runs in a process apart from Xray.')),
        SettingsSectionHeader(_t(
            '${_profiles.length} کانفیگ', '${_profiles.length} configs')),
        if (_profiles.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _t('کانفیگی نیست. از دکمهٔ بالا یکی اضافه کن.',
                  'No config yet. Add one with the button above.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: pal.textMuted, fontSize: 13),
            ),
          )
        else
          SettingsGroup(
            children: [
              for (final profile in _profiles)
                SettingsRow(
                  title: profile.name,
                  value: profile.endpoint,
                  onTap: _busy || _active != null
                      ? null
                      : () => _connect(profile),
                  trailing: IconButton(
                    icon: Icon(Icons.delete_outline,
                        size: 20, color: pal.textMuted),
                    tooltip: _t('حذف', 'Delete'),
                    onPressed: _busy ? null : () => _remove(profile),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
