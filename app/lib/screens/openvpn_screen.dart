import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/s.dart';
import '../models/openvpn_profile.dart';
import '../services/openvpn_service.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// OpenVPN — پروفایل‌های `.ovpn` کاربر روی کتابخانهٔ native.
class OpenVpnScreen extends StatefulWidget {
  const OpenVpnScreen({super.key});

  @override
  State<OpenVpnScreen> createState() => _OpenVpnScreenState();
}

class _OpenVpnScreenState extends State<OpenVpnScreen> {
  List<OpenVpnProfile> _profiles = const [];
  OpenVpnProfile? _active;
  bool _busy = false;
  String? _message;
  String _state = '';
  Timer? _timer;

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
    final profiles = await OpenVpnEngine.load();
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
        title: Text(_t('فایل .ovpn', 'The .ovpn file')),
        content: TextField(
          controller: controller,
          maxLines: 10,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          decoration: InputDecoration(
            hintText: _t('متن کامل کانفیگ را بچسبان',
                'Paste the whole config text'),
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
    final error = await OpenVpnEngine.add(text);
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

  Future<void> _connect(OpenVpnProfile profile) async {
    lightHaptic();
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await OpenVpnEngine.connect(profile);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _active = ok ? profile : null;
      _state = OpenVpnEngine.lastState;
      if (!ok) {
        _message = _t('اتصال انجام نشد: ${OpenVpnEngine.lastError}',
            'The connection failed: ${OpenVpnEngine.lastError}');
      }
    });
    if (ok) {
      _toast(_t('OpenVPN شروع شد', 'OpenVPN started'));
      _startPoll();
    }
  }

  Future<void> _disconnect() async {
    _timer?.cancel();
    await OpenVpnEngine.disconnect();
    if (!mounted) return;
    setState(() {
      _active = null;
      _state = 'DISCONNECTED';
    });
  }

  void _startPoll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final status = await OpenVpnEngine.status();
      if (!mounted) return;
      setState(() => _state = status['state']?.toString() ?? '');
      if (status['up'] != true && _active != null) {
        setState(() {
          _active = null;
          _message = _t('تونل قطع شد', 'The tunnel went down');
        });
        _timer?.cancel();
      }
    });
  }

  Future<void> _remove(OpenVpnProfile profile) async {
    await OpenVpnEngine.remove(profile);
    if (!mounted) return;
    if (_active?.config == profile.config) {
      _timer?.cancel();
      setState(() => _active = null);
    }
    await _load();
  }

  String _stateFa(String state) {
    switch (state) {
      case 'CONNECTED':
        return _t('وصل', 'connected');
      case 'CONNECTING':
      case 'READYFORCONNECT':
        return _t('در حال اتصال', 'connecting');
      case 'DISCONNECTING':
        return _t('در حال قطع', 'disconnecting');
      case 'PERMISSION_NOT_GRANTED':
        return _t('مجوز VPN داده نشده', 'VPN permission is not granted');
      default:
        return _t('قطع', 'disconnected');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);

    return IosScreen(
      title: S.t('home_openvpn'),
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
                title: _t('افزودن .ovpn', 'Add a .ovpn'),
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
        if (_active != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _t('وضعیت: ${_stateFa(_state)}', 'State: ${_stateFa(_state)}'),
              style: TextStyle(color: pal.textMuted, fontSize: 12),
            ),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child:
                Text(_message!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        SettingsFooter(_t(
            'هستهٔ OpenVPN 3 کانفیگ تو را می‌خواند. پروفایل با نام کاربری و رمز کار نمی‌کند؛ کانفیگ با کلید و گواهی لازم است.',
            'The OpenVPN 3 core reads your config. Username and password profiles do not work; the config needs a key and a certificate.')),
        SettingsSectionHeader(
            _t('${_profiles.length} کانفیگ', '${_profiles.length} configs')),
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
                  value: '${profile.host}:${profile.port}'
                      '${profile.proto.isEmpty ? '' : ' · ${profile.proto}'}',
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
