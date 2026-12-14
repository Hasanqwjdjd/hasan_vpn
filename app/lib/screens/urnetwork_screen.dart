import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/s.dart';
import '../services/urnetwork_service.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// URnetwork — دستگاه روی شبکهٔ ارائه‌دهنده‌های خود URnetwork.
class UrnetworkScreen extends StatefulWidget {
  const UrnetworkScreen({super.key});

  @override
  State<UrnetworkScreen> createState() => _UrnetworkScreenState();
}

class _UrnetworkScreenState extends State<UrnetworkScreen> {
  bool _busy = false;
  bool _connected = false;
  bool _hasAccount = false;
  bool _showSeed = false;
  String? _message;
  String _log = '';
  Timer? _timer;
  String? _seed;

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
    await UrnetworkEngine.loadSaved();
    final has = await UrnetworkEngine.hasAccount();
    if (!mounted) return;
    setState(() {
      _hasAccount = has;
      _seed = UrnetworkEngine.seed;
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(text, style: const TextStyle(color: Colors.white)),
    ));
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final seed = await UrnetworkEngine.createAccount();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _hasAccount = seed != null;
      _seed = seed;
      _showSeed = seed != null;
      if (seed == null) {
        _message = _t('حساب ساخته نشد: ${UrnetworkEngine.lastError}',
            'The account was not made: ${UrnetworkEngine.lastError}');
      }
    });
    if (seed != null) _toast(_t('حساب ساخته شد', 'The account is ready'));
  }

  Future<void> _connect() async {
    lightHaptic();
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await UrnetworkEngine.connect();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _connected = ok;
      if (!ok) {
        _message = _t('اتصال انجام نشد: ${UrnetworkEngine.lastError}',
            'The connection failed: ${UrnetworkEngine.lastError}');
      }
    });
    if (ok) {
      _toast(_t('URnetwork وصل شد', 'URnetwork is up'));
      _startPoll();
    }
  }

  Future<void> _disconnect() async {
    _timer?.cancel();
    await UrnetworkEngine.disconnect();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _log = '';
    });
  }

  void _startPoll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final status = await UrnetworkEngine.status();
      if (!mounted) return;
      setState(() => _log = status['log']?.toString() ?? '');
      if (status['running'] != true && _connected) {
        setState(() {
          _connected = false;
          _message = _t('هسته ایستاد: ${status['error']}',
              'The core stopped: ${status['error']}');
        });
        _timer?.cancel();
      }
    });
  }

  Future<void> _copySeed() async {
    final seed = _seed;
    if (seed == null || seed.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: seed));
    _toast(_t('کپی شد', 'Copied'));
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final seed = _seed;

    return IosScreen(
      title: S.t('home_urnetwork'),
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
            if (!_hasAccount)
              SettingsActionRow(
                icon: Icons.person_add_alt,
                iconColor: pal.green,
                title: _t('ساخت حساب فوری', 'Make an instant account'),
                busy: _busy,
                onTap: _busy ? null : _create,
              )
            else if (!_connected)
              SettingsActionRow(
                icon: Icons.play_circle_outline,
                iconColor: pal.green,
                title: _t('اتصال', 'Connect'),
                busy: _busy,
                onTap: _busy ? null : _connect,
              )
            else
              SettingsActionRow(
                icon: Icons.stop_circle_outlined,
                iconColor: pal.red,
                title: _t('قطع اتصال', 'Disconnect'),
                onTap: _disconnect,
              ),
            if (seed != null && seed.isNotEmpty)
              SettingsActionRow(
                icon: _showSeed ? Icons.visibility_off_outlined : Icons.key_outlined,
                iconColor: pal.orange,
                title: _showSeed
                    ? _t('پنهان‌کردن عبارت بازیابی', 'Hide the recovery phrase')
                    : _t('نمایش عبارت بازیابی', 'Show the recovery phrase'),
                onTap: () => setState(() => _showSeed = !_showSeed),
              ),
            if (seed != null && seed.isNotEmpty && _showSeed)
              SettingsActionRow(
                icon: Icons.copy,
                iconColor: pal.blue,
                title: _t('کپی عبارت', 'Copy the phrase'),
                onTap: _copySeed,
              ),
          ],
        ),
        if (seed != null && seed.isNotEmpty && _showSeed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              seed,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                height: 1.6,
                fontFamily: 'monospace',
              ),
            ),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child:
                Text(_message!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        SettingsFooter(_t(
            'URnetwork ترافیک را از دستگاه‌های خود کاربران می‌فرستد. عبارت بازیابی کلید حساب است؛ آن را جایی امن نگه دار. هزینهٔ مصرف از حساب URnetwork خودت کم می‌شود.',
            'URnetwork sends traffic through its users devices. The recovery phrase is the account key; keep it in a safe place. Usage is charged to your own URnetwork account.')),
        if (_connected && _log.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _log,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: pal.textMuted, fontSize: 10),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
