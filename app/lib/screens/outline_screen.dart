import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/connection.dart';
import '../controllers/servers.dart';
import '../l10n/s.dart';
import '../models/server.dart';
import '../services/outline_key.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// Outline — کلیدهای Shadowsocks روی هستهٔ Xray.
/// ورودی: `ss://…` یا `ssconf://…` (کلید دسترسی Outline).
/// اتصال: outbound نوع shadowsocks هستهٔ Xray — همان مسیر V2Ray.
class OutlineScreen extends StatefulWidget {
  const OutlineScreen({super.key});

  @override
  State<OutlineScreen> createState() => _OutlineScreenState();
}

class _OutlineScreenState extends State<OutlineScreen> {
  final ServerRepository _repo = ServerRepository.instance;
  final ConnectionController _conn = ConnectionController.instance;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_onChange);
    _conn.addListener(_onChange);
  }

  @override
  void dispose() {
    _repo.removeListener(_onChange);
    _conn.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  List<VpnServer> get _keys =>
      _repo.servers.where((s) => s.protocol == VpnProtocol.shadowsocks).toList();

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(text, style: const TextStyle(color: Colors.white)),
    ));
  }

  Future<void> _import() async {
    String initial = '';
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text?.trim() ?? '';
      if (text.toLowerCase().startsWith('ss://') ||
          text.toLowerCase().startsWith('ssconf://')) {
        initial = text;
      }
    } catch (_) {}

    if (!mounted) return;
    final input = await showIosPrompt(
      context,
      title: _t('افزودن کلید Outline', 'Add Outline key'),
      message: _t('لینک ss:// یا آدرس ssconf:// را بچسبان',
          'Paste an ss:// link or an ssconf:// address'),
      initial: initial,
      multiline: true,
      confirmLabel: _t('افزودن', 'Add'),
      cancelLabel: _t('انصراف', 'Cancel'),
    );
    if (input == null || input.trim().isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final keys = await OutlineKey.load(input.trim());
      if (keys.isEmpty) {
        setState(() => _error = _t(
            'کلید خوانده نشد. لینک ss:// یا آدرس ssconf:// را بررسی کن.',
            'Could not read the key. Check the ss:// link or ssconf:// address.'));
        return;
      }

      final unsupported = keys.where((k) => !k.isSupportedMethod).toList();
      final usable = keys.where((k) => k.isSupportedMethod).toList();
      var added = 0;
      for (final k in usable) {
        final n = await _repo.addFromLink(k.toShareLink(), subTag: 'Outline');
        added += n;
      }

      final parts = <String>[];
      if (added > 0) {
        parts.add(_t('$added کلید اضافه شد', '$added key(s) added'));
      } else if (usable.isNotEmpty) {
        parts.add(_t('کلید تکراری بود', 'The key was already added'));
      }
      if (unsupported.isNotEmpty) {
        parts.add(_t(
            '${unsupported.length} کلید با رمزنگاری پشتیبانی‌نشده رد شد '
            '(${unsupported.first.method})',
            '${unsupported.length} key(s) skipped: unsupported cipher '
            '(${unsupported.first.method})'));
      }
      _toast(parts.join(' · '));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(VpnServer s) async {
    lightHaptic();
    await _repo.select(s);
    if (_conn.connected || _conn.connecting) {
      await _conn.disconnect();
      await Future.delayed(const Duration(milliseconds: 400));
    }
    await _conn.connectServer(s);
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final keys = _keys;
    final connectedId = _conn.connected ? _conn.activeServer?.id : null;

    return IosScreen(
      title: S.t('home_outline'),
      onBack: () => Navigator.pop(context),
      trailing: _busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white)),
            )
          : IconButton(
              icon: const Icon(Icons.add, color: Colors.white),
              onPressed: _import,
            ),
      children: [
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.add_link,
              iconColor: pal.blue,
              title: _t('افزودن کلید (ss:// یا ssconf://)',
                  'Add a key (ss:// or ssconf://)'),
              busy: _busy,
              onTap: _busy ? null : _import,
            ),
          ],
        ),
        SettingsFooter(_t(
            'Outline روی هستهٔ Xray اجرا می‌شود. کلیدهای ssconf// از آدرسشان با https خوانده می‌شوند. رمزنگاری‌های AEAD پشتیبانی می‌شوند؛ کلیدهایی که پلاگین SIP003 دارند ممکن است وصل نشوند.',
            'Outline runs on the Xray core. ssconf:// keys are fetched over https. AEAD ciphers are supported; keys that need a SIP003 plugin may not connect.')),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_error!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        SettingsSectionHeader(
            _t('${keys.length} کلید', '${keys.length} keys')),
        if (keys.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _t('هنوز کلیدی نیست — با + یک کلید Outline اضافه کن',
                  'No keys yet — add an Outline key with +'),
              textAlign: TextAlign.center,
              style: TextStyle(color: pal.textMuted, fontSize: 13),
            ),
          )
        else
          SettingsGroup(
            children: [
              for (final s in keys)
                SettingsRow(
                  title: s.displayName,
                  value: s.ping != null && s.status == ServerStatus.online
                      ? '${s.ping}ms'
                      : (s.status == ServerStatus.offline
                          ? _t('خاموش', 'down')
                          : null),
                  leading: Text(
                    s.flag.isEmpty ? '🔒' : s.flag,
                    style: const TextStyle(fontSize: 20),
                  ),
                  trailing: connectedId == s.id
                      ? Icon(Icons.circle, size: 10, color: pal.green)
                      : null,
                  onTap: () => _connect(s),
                  onLongPress: () {
                    showIosAlert(
                      context,
                      title: _t('حذف کلید؟', 'Delete key?'),
                      message: s.displayName,
                      confirmLabel: _t('حذف', 'Delete'),
                      destructive: true,
                      onConfirm: () => _repo.deleteServers({s.id}),
                    );
                  },
                ),
            ],
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
