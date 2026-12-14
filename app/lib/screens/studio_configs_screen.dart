import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/s.dart';
import '../models/studio_config.dart';
import '../models/studio_draft.dart';
import '../models/studio_user.dart';
import '../services/studio_client.dart';
import '../services/studio_config_ops.dart';
import '../services/studio_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// کانفیگ‌های یک کاربر روی موتور، و لینکی که هر کدام می‌دهد.
///
/// الگو روی این گوشی ساخته می‌شود و ورکر فقط آن را نگه می‌دارد. پس لینکی که
/// اینجا کپی می‌شود و لینکی که موتور در اشتراک می‌دهد از یک سازنده می‌آیند.
class StudioConfigsScreen extends StatefulWidget {
  const StudioConfigsScreen({
    super.key,
    required this.installation,
    required this.user,
  });

  final StudioInstallation installation;
  final StudioUser user;

  @override
  State<StudioConfigsScreen> createState() => _StudioConfigsScreenState();
}

class _StudioConfigsScreenState extends State<StudioConfigsScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

  List<StudioConfigEntry> _configs = const <StudioConfigEntry>[];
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
    final res = await _client.listConfigs(widget.user.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isOk) {
        _configs = res.value!;
      } else {
        _error = res.code;
        _configs = const <StudioConfigEntry>[];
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
      case 'not_found':
        return _t('پیدا نشد.', 'Not found.');
      default:
        return _t('خطای موتور: ${code ?? 'ناشناس'}',
            'Engine error: ${code ?? 'unknown'}');
    }
  }

  String? _linkOf(StudioConfigEntry entry) => StudioConfigOps.render(
        entry,
        workerHost: StudioConfigOps.workerHost(widget.installation.workerUrl),
        username: widget.user.username,
      );

  Future<void> _copyLink(StudioConfigEntry entry) async {
    final link = _linkOf(entry);
    if (link == null) {
      _say(_t('این کانفیگ الگو یا اعتبارنامه ندارد.',
          'This config has no template or credential.'));
      return;
    }
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    _say(_t('لینک کپی شد', 'The link was copied'));
  }

  Future<void> _rotate(StudioConfigEntry entry) async {
    final template = entry.uriTemplate;
    if (template == null) {
      _say(_t('الگوی این کانفیگ نیست.', 'This config has no template.'));
      return;
    }
    final shape = _shapeOf(entry);
    if (shape == null) {
      _say(_t('شکل این کانفیگ شناخته نشد.', 'This config shape is unknown.'));
      return;
    }
    final credential = shape.supportsOwnCredential
        ? StudioConfigOps.newCredential(shape)
        : (widget.user.credential ??
            StudioConfigOps.newCredential(shape));
    setState(() => _busy = true);
    final res = await _client.rotateConfig(
      entry.id,
      credential: credential,
      uriTemplate: template,
      authHash: StudioConfigOps.authHash(shape.protocol, credential),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isOk) {
      _say(_t('اعتبارنامه عوض شد؛ از اتصال بعدی اثر می‌کند.',
          'The credential changed; it applies from the next connection.'));
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _delete(StudioConfigEntry entry) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(
            _t('حذف این کانفیگ؟', 'Delete this config?'),
            style: const TextStyle(color: Colors.white)),
        content: Text(
          _t('این لینک از اشتراک کاربر برداشته می‌شود. اگر روی مسیر ریشه باشد، مسیر آزاد می‌شود.',
              'This link leaves their subscription. If it is on the root path, the path is freed.'),
          style: TextStyle(color: IosPal.of(context).textMuted),
        ),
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
    final res = await _client.deleteConfig(entry.id);
    if (!mounted) return;
    if (res.isOk) {
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  ConfigShape? _shapeOf(StudioConfigEntry entry) {
    for (final shape in ConfigShape.values) {
      if (shape.protocol.wire == entry.protocol &&
          shape.transport.wire == entry.transportType) {
        return shape;
      }
    }
    return null;
  }

  Future<void> _add() async {
    var shape = ConfigShape.vlessWs;
    var fingerprint = ConfigFingerprint.chrome;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: IosPal.of(context).card,
          title: Text(_t('کانفیگ تازه', 'New config'),
              style: const TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<ConfigShape>(
                value: shape,
                dropdownColor: IosPal.of(context).card,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                items: [
                  for (final s in ConfigShape.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (v) => setLocal(() => shape = v ?? shape),
              ),
              const SizedBox(height: 6),
              DropdownButton<ConfigFingerprint>(
                value: fingerprint,
                dropdownColor: IosPal.of(context).card,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                items: [
                  for (final f in ConfigFingerprint.values)
                    DropdownMenuItem(value: f, child: Text(f.name)),
                ],
                onChanged: (v) =>
                    setLocal(() => fingerprint = v ?? fingerprint),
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
              child: Text(_t('بساز', 'Create')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    // کانفیگ نخست روی ریشه جواب می‌دهد؛ هر کانفیگ بعدی مسیر خودش را می‌گیرد
    // تا بدون دست زدن به اولی باطل شود.
    final useRoot = _configs.isEmpty;
    final credential = shape.supportsOwnCredential
        ? StudioConfigOps.newCredential(shape)
        : (widget.user.credential ??
            StudioConfigOps.newCredential(shape));
    final routeKey = useRoot || !shape.supportsRouteKey
        ? null
        : StudioConfigOps.routeKey(
            supportsRouteKey: true, typed: '');
    final template = StudioConfigOps.templateFor(
      shape: shape,
      fingerprint: fingerprint,
      useRootPath: useRoot,
    );

    setState(() => _busy = true);
    final res = await _client.createConfig(
      userId: widget.user.id,
      uriTemplate: template,
      label: shape.label,
      protocol: shape.protocol.wire,
      transportType: shape.transport.wire,
      credential: credential,
      routeKey: routeKey,
      authHash: StudioConfigOps.authHash(shape.protocol, credential),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isOk) {
      _say(_t('ساخته شد', 'Created'));
      await _load();
    } else {
      _say(_errorText(res.code));
    }
  }

  Future<void> _open(StudioConfigEntry entry) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: IosPal.of(context).card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.label ?? entry.protocol ?? '—',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    entry.routeKey == null ? '/' : '/${entry.routeKey}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                        color: IosPal.of(context).textMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            SettingsActionRow(
              icon: Icons.copy,
              iconColor: IosPal.of(context).blue,
              title: _t('کپی لینک', 'Copy the link'),
              onTap: () async {
                Navigator.pop(ctx);
                await _copyLink(entry);
              },
            ),
            if (_shapeOf(entry)?.supportsOwnCredential ?? false)
              SettingsActionRow(
                icon: Icons.autorenew,
                iconColor: IosPal.of(context).teal,
                title: _t('اعتبارنامهٔ تازه', 'A new credential'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _rotate(entry);
                },
              ),
            SettingsActionRow(
              icon: Icons.delete_outline,
              destructive: true,
              title: _t('حذف', 'Delete'),
              onTap: () async {
                Navigator.pop(ctx);
                await _delete(entry);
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
    final host = StudioConfigOps.workerHost(widget.installation.workerUrl);

    return IosScreen(
      title: widget.user.username,
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          SettingsRow(
            title: _t('میزبان', 'Host'),
            chevron: false,
            value: host.isEmpty ? '—' : host,
          ),
          SettingsActionRow(
            icon: Icons.add,
            iconColor: pal.green,
            busy: _busy,
            title: _t('کانفیگ تازه', 'New config'),
            onTap: _busy ? null : _add,
          ),
        ]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_errorText(_error),
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_configs.isNotEmpty)
          SettingsGroup(children: [
            for (final c in _configs)
              SettingsRow(
                title: c.label ?? c.protocol ?? '—',
                value:
                    '${c.protocol ?? '?'} · ${c.transportType ?? '?'} · '
                    '${c.routeKey == null ? '/' : '/${c.routeKey}'}',
                onTap: _busy ? null : () => _open(c),
              ),
          ]),
        if (_configs.isEmpty && !_loading && _error == null)
          SettingsFooter(_t(
              'این کاربر هنوز کانفیگی ندارد. اشتراک او تا آن زمان خالی است.',
              'This user has no config yet. Their subscription is empty until then.')),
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
        SettingsFooter(_t(
            'ALPN روی WebSocket کنار گذاشته می‌شود، چون Xray آن‌جا فقط HTTP/1.1 حرف می‌زند. الگو از همان سازندهٔ لینک می‌آید.',
            'ALPN is left out on WebSocket, because Xray speaks HTTP/1.1 only there. The template comes from the same link builder.')),
        const SizedBox(height: 24),
      ],
    );
  }
}
