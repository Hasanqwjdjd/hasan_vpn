import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/connection.dart';
import '../controllers/servers.dart';
import '../l10n/s.dart';
import '../models/server.dart';
import '../services/npv_library.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// NPV — لینک‌های استاندارد روی هستهٔ Xray (پورت `engines/npv`).
/// ورودی: هر متن با لینک vless/vmess/trojan/ss/hysteria2.
/// اتصال: همان مسیر V2Ray؛ پس مسیریابی و تونل هر برنامه هم کار می‌کند.
class NpvScreen extends StatefulWidget {
  const NpvScreen({super.key});

  @override
  State<NpvScreen> createState() => _NpvScreenState();
}

class _NpvScreenState extends State<NpvScreen> {
  final ServerRepository _repo = ServerRepository.instance;
  final ConnectionController _conn = ConnectionController.instance;

  List<NpvEntry> _entries = <NpvEntry>[];
  final Map<String, int> _live = <String, int>{};
  bool _busy = false;
  bool _testing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_onChange);
    _conn.addListener(_onChange);
    _load();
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

  Future<void> _load() async {
    final entries = await NpvLibrary.load();
    if (!mounted) return;
    setState(() => _entries = entries);
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(text, style: const TextStyle(color: Colors.white)),
    ));
  }

  VpnServer? _serverOf(NpvEntry e) {
    for (final s in _repo.servers) {
      if (s.id == e.id) return s;
    }
    return null;
  }

  Future<void> _import() async {
    var initial = '';
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text ?? '';
      if (NpvLibrary.extractLinks(text).isNotEmpty) initial = text.trim();
    } catch (_) {}

    if (!mounted) return;
    final input = await showIosPrompt(
      context,
      title: _t('افزودن لینک NPV', 'Add NPV links'),
      message: _t(
          'یک یا چند لینک را بچسبان (vless، vmess، trojan، ss، hysteria2)',
          'Paste one or more links (vless, vmess, trojan, ss, hysteria2)'),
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
      final fresh = NpvLibrary.entriesFrom(
        input,
        known: _entries.map((e) => e.id),
      );
      if (fresh.isEmpty) {
        setState(() => _error = _t(
            'لینک تازه‌ای پیدا نشد. لینک تکراری بود یا هسته آن را نمی‌خواند.',
            'No new link found. It was a duplicate, or the core cannot read it.'));
        return;
      }
      for (final e in fresh) {
        await _repo.addFromLink(e.uri, subTag: 'NPV');
      }
      final next = NpvLibrary.merge(_entries, fresh);
      await NpvLibrary.save(next);
      if (!mounted) return;
      setState(() => _entries = next);
      _toast(_t('${fresh.length} لینک اضافه شد', '${fresh.length} link(s) added'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(NpvEntry e) async {
    lightHaptic();
    await _repo.addFromLink(e.uri, subTag: 'NPV');
    final server = _serverOf(e);
    if (server == null) {
      _toast(_t('این لینک خوانده نشد', 'The core cannot read this link'));
      return;
    }
    await _repo.select(server);
    if (_conn.connected || _conn.connecting) {
      await _conn.disconnect();
      await Future.delayed(const Duration(milliseconds: 400));
    }
    await _conn.connectServer(server);
  }

  Future<void> _testAll() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      for (final e in _entries) {
        final server = _serverOf(e);
        if (server == null) {
          await _repo.addFromLink(e.uri, subTag: 'NPV');
        }
        final s = _serverOf(e);
        if (s == null) {
          _live[e.id] = -1;
          continue;
        }
        await _repo.testOne(s);
        _live[e.id] = s.ping ?? -1;
        if (mounted) setState(() {});
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _delete(NpvEntry e) async {
    final next = _entries.where((x) => x.id != e.id).toList();
    await NpvLibrary.save(next);
    await _repo.deleteServers(<String>{e.id});
    if (!mounted) return;
    setState(() {
      _entries = next;
      _live.remove(e.id);
    });
  }

  String? _value(NpvEntry e) {
    final server = _serverOf(e);
    if (server == null) return null;
    final ping = _live[e.id] ?? server.ping;
    if (ping == null) return null;
    if (ping > 0) return '${ping}ms';
    if (ping < 0 || server.status == ServerStatus.offline) {
      return _t('خاموش', 'down');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final list = NpvLibrary.rank(_entries, live: _live);
    final connectedId = _conn.connected ? _conn.activeServer?.id : null;

    return IosScreen(
      title: S.t('home_npv'),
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
              title: _t('افزودن لینک', 'Add links'),
              busy: _busy,
              onTap: _busy ? null : _import,
            ),
            SettingsActionRow(
              icon: Icons.speed,
              iconColor: pal.green,
              title: _t('تست همه', 'Test all'),
              busy: _testing,
              onTap: _testing || _entries.isEmpty ? null : _testAll,
            ),
          ],
        ),
        SettingsFooter(_t(
            'NPV روی هستهٔ Xray اجرا می‌شود. لینک‌های vless، vmess، trojan، ss و hysteria2 پذیرفته می‌شوند. فایل .npvt مخصوص برنامهٔ NPV Tunnel است و این‌جا اجرا نمی‌شود.',
            'NPV runs on the Xray core. It accepts vless, vmess, trojan, ss and hysteria2 links. A .npvt file belongs to NPV Tunnel and does not run here.')),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_error!, style: TextStyle(color: pal.red, fontSize: 13)),
          ),
        SettingsSectionHeader(
            _t('${list.length} لینک', '${list.length} link(s)')),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _t('هنوز لینکی نیست — با + یک لینک اضافه کن',
                  'No links yet — add one with +'),
              textAlign: TextAlign.center,
              style: TextStyle(color: pal.textMuted, fontSize: 13),
            ),
          )
        else
          SettingsGroup(
            children: [
              for (final e in list)
                SettingsRow(
                  title: e.name,
                  value: _value(e),
                  leading: Text(
                    e.uri.toLowerCase().startsWith('ss://') ? '🔒' : '⚡',
                    style: const TextStyle(fontSize: 20),
                  ),
                  trailing: connectedId == e.id
                      ? Icon(Icons.circle, size: 10, color: pal.green)
                      : null,
                  onTap: () => _connect(e),
                  onLongPress: () {
                    showIosAlert(
                      context,
                      title: _t('حذف لینک؟', 'Delete link?'),
                      message: e.name,
                      confirmLabel: _t('حذف', 'Delete'),
                      destructive: true,
                      onConfirm: () => _delete(e),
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
