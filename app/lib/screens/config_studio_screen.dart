import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/servers.dart';
import '../l10n/s.dart';
import '../models/cf_account.dart';
import '../models/studio_draft.dart';
import '../models/studio_spec.dart';
import '../services/cf_accounts.dart';
import '../services/link_parser.dart';
import '../services/studio_builder.dart';
import '../services/studio_engine.dart';
import '../services/studio_templates.dart';
import 'studio_users_screen.dart';
import 'studio_exits_screen.dart';
import 'studio_plans_screen.dart';
import 'studio_templates_screen.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

/// Config Studio — ساخت کانفیگ از روی انتخاب‌ها، به‌جای تایپ دستی لینک.
class ConfigStudioScreen extends StatefulWidget {
  const ConfigStudioScreen({super.key});

  @override
  State<ConfigStudioScreen> createState() => _ConfigStudioScreenState();
}

class _ConfigStudioScreenState extends State<ConfigStudioScreen> {
  ConfigShape _shape = ConfigShape.vlessWs;
  ConfigFingerprint _fingerprint = ConfigFingerprint.chrome;
  ConfigAlpn _alpn = ConfigAlpn.h2AndHttp1;

  final _host = TextEditingController();
  final _port = TextEditingController(text: '443');
  final _sni = TextEditingController();
  final _path = TextEditingController();
  final _credential = TextEditingController();
  final _remark = TextEditingController();

  String? _link;

  // موتور روی کلادفلر
  List<CfAccount> _accounts = const <CfAccount>[];
  CfAccount? _account;
  StudioInstallation? _install;
  bool _busy = false;
  String _step = '';
  String? _engineError;

  @override
  void initState() {
    super.initState();
    _loadEngine();
  }

  Future<void> _loadEngine() async {
    await CfAccountStore.instance.load();
    await StudioEngineStore.instance.load();
    if (!mounted) return;
    final accounts = CfAccountStore.instance.accounts;
    final account = accounts.isEmpty ? null : accounts.first;
    setState(() {
      _accounts = accounts;
      _account = account;
      _install = account == null
          ? null
          : StudioEngineStore.instance.get(account.accountId);
    });
  }

  Future<void> _installEngine() async {
    final account = _account;
    if (account == null || _busy) return;
    setState(() {
      _busy = true;
      _engineError = null;
      _step = '';
    });
    final result = await StudioEngine().install(
      account,
      onProgress: (percent, step) {
        if (!mounted) return;
        setState(() => _step = '$step · $percent%');
      },
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _step = '';
      if (result.isReady) {
        _install = result.installation;
      } else if (result.wouldDowngrade) {
        _engineError = _t(
            'موتور تازه‌تری نصب است (ساخت ${result.installedBuild}) از نسخهٔ این برنامه (ساخت ${result.shippingBuild}). برنامه را به‌روز کن.',
            'A newer engine is installed (build ${result.installedBuild}) than this app ships (build ${result.shippingBuild}). Update the app.');
      } else {
        _engineError = result.error;
      }
    });
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _host,
      _port,
      _sni,
      _path,
      _credential,
      _remark,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  ConfigDraft get _draft => ConfigDraft(
        shape: _shape,
        label: _remark.text.trim(),
        fingerprint: _fingerprint,
        alpn: _alpn,
        customCredential: _credential.text,
        customPath: _shape.supportsRouteKey ? _path.text : '',
      );

  String? get _problem {
    final draft = _draft;
    switch (draft.credentialProblem()) {
      case CredentialProblem.badCharacters:
        return _t('اعتبارنامه نویسهٔ نامجاز دارد.',
            'The credential has a character a link cannot carry.');
      case CredentialProblem.notAUuid:
        return _t('VLESS به UUID نیاز دارد.', 'VLESS needs a UUID.');
      case CredentialProblem.tooShort:
        return _t('رمز Trojan باید دست‌کم ۸ نویسه باشد.',
            'A Trojan password needs at least 8 characters.');
      case null:
        break;
    }
    switch (draft.pathProblem()) {
      case PathProblem.badCharacters:
        return _t('مسیر نویسهٔ نامجاز دارد یا بیش از ۶۴ نویسه است.',
            'The path has a bad character or is longer than 64.');
      case PathProblem.reserved:
        return _t('این مسیر برای خود پنل است؛ مسیر دیگری بردار.',
            'That path belongs to the panel; pick another one.');
      case null:
        break;
    }
    final host = _host.text.trim();
    if (host.isEmpty) return _t('نشانی سرور را بنویس.', 'Enter the server address.');
    if (Uri.tryParse('https://$host')?.host.isEmpty ?? true) {
      return _t('نشانی سرور درست نیست.', 'The server address is not valid.');
    }
    final port = int.tryParse(_port.text.trim());
    if (port == null || port < 1 || port > 65535) {
      return _t('پورت باید بین ۱ و ۶۵۵۳۵ باشد.', 'The port must be 1 to 65535.');
    }
    if (_credential.text.trim().isEmpty) {
      return _t('اعتبارنامه را بنویس.', 'Enter the credential.');
    }
    return null;
  }

  void _build() {
    final problem = _problem;
    if (problem != null) {
      setState(() {
        _link = null;
        _error = problem;
      });
      return;
    }
    final draft = _draft;
    final host = _host.text.trim();
    final sniText = _sni.text.trim();
    final path = _shape.supportsRouteKey && _path.text.trim().isNotEmpty
        ? '/${_trimSlashes(_path.text.trim())}'
        : '/';
    final settings = <String, String>{
      'path': path,
      'host': sniText.isEmpty ? host : sniText,
      if (_shape.transport == TransportType.xhttp) 'mode': 'packet-up',
    };
    final spec = ConfigSpec(
      protocol: ProtocolProfile(_shape.protocol, _credential.text.trim()),
      transport: TransportProfile(_shape.transport, settings: settings),
      security: SecurityProfile(
        SecurityType.tls,
        sni: sniText.isEmpty ? host : sniText,
        fingerprint: _fingerprint.wire,
        alpn: _shape.alpnIsAChoice ? _alpn.alpns : const <String>[],
      ),
      host: host,
      port: int.parse(_port.text.trim()),
      remark: _remark.text.trim().isEmpty
          ? '${_shape.protocol.wire}-${_shape.transport.wire}'
          : _remark.text.trim(),
    );
    setState(() {
      _error = null;
      _link = StudioBuilder.buildUri(spec);
      _template = StudioTemplates.templateFor(draft);
    });
  }

  String? _error;
  String? _template;

  static String _trimSlashes(String s) {
    var out = s;
    while (out.startsWith('/')) {
      out = out.substring(1);
    }
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  /// لینک ساخته‌شده از همان مسیر افزودن لینک دستی رد می‌شود.
  ///
  /// `addFromLink` لینک را با `LinkParser` می‌خواند و شناسهٔ پایدار می‌سازد، پس
  /// ساختن دوباره همان کانفیگ سرور تکراری نمی‌سازد و «۰ افزوده شد» یعنی
  /// از قبل در فهرست است.
  Future<void> _saveLink() async {
    final link = _link;
    if (link == null) return;
    // «۰ افزوده شد» دو معنا دارد: تکراری، یا لینکی که خوانده نمی‌شود. پیش از
    // افزودن خوانده می‌شود تا پیام درست باشد.
    if (LinkParser.parse(link, id: 'studio_check') == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: IosPal.of(context).card,
        content: Text(_t('این لینک خوانده نشد؛ چیزی اضافه نشد',
            'The app could not read this link; nothing was added'),
            style: const TextStyle(color: Colors.white)),
      ));
      return;
    }
    final added = await ServerRepository.instance.addFromLink(link);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(
        added > 0
            ? _t('به فهرست سرورها اضافه شد', 'Added to the server list')
            : _t('این لینک از قبل در فهرست هست',
                'This link is already in the list'),
        style: const TextStyle(color: Colors.white),
      ),
    ));
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: IosPal.of(context).card,
      content: Text(_t('کپی شد', 'Copied'),
          style: const TextStyle(color: Colors.white)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final problem = _problem;

    return IosScreen(
      title: 'Config Studio',
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(
          children: [
            if (_account != null)
              SettingsRow(
                title: _t('حساب کلادفلر', 'Cloudflare account'),
                chevron: false,
                trailing: _Dropdown<CfAccount>(
                  value: _account!,
                  items: _accounts,
                  label: (a) => a.name.isEmpty ? a.accountId : a.name,
                  onChanged: (a) => setState(() {
                    if (a == null) return;
                    _account = a;
                    _install = StudioEngineStore.instance.get(a.accountId);
                    _engineError = null;
                  }),
                ),
              ),
            SettingsActionRow(
              icon: Icons.cloud_upload,
              iconColor: pal.teal,
              busy: _busy,
              title: _install == null
                  ? _t('نصب موتور روی کلادفلر', 'Install the engine on Cloudflare')
                  : _t('تعمیر یا به‌روزرسانی موتور',
                      'Repair or update the engine'),
              onTap: _account == null || _busy ? null : _installEngine,
            ),
          ],
        ),
        if (_accounts.isEmpty)
          SettingsFooter(_t(
              'برای نصب موتور، اول یک حساب کلادفلر در تب «ابری» وصل کن.',
              'To install the engine, first connect a Cloudflare account in the Cloud tab.')),
        if (_step.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_step,
                textDirection: TextDirection.ltr,
                style: TextStyle(color: pal.textMuted, fontSize: 12)),
          ),
        if (_engineError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_engineError!,
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_install != null)
          SettingsGroup(children: [
            SettingsActionRow(
              icon: Icons.people_alt_outlined,
              iconColor: pal.blue,
              title: _t('کاربران این نصب', 'Users on this install'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) =>
                    StudioUsersScreen(installation: _install!),
              )),
            ),
            SettingsActionRow(
              icon: Icons.exit_to_app,
              iconColor: pal.teal,
              title: _t('خروجیها', 'Exits'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => StudioExitsScreen(installation: _install!),
              )),
            ),
            SettingsActionRow(
              icon: Icons.inventory_2_outlined,
              iconColor: pal.blue,
              title: _t('بسته‌ها', 'Plans'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => StudioPlansScreen(installation: _install!),
              )),
            ),
            SettingsActionRow(
              icon: Icons.description_outlined,
              iconColor: pal.teal,
              title: _t('قالب‌ها', 'Templates'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => StudioTemplatesScreen(installation: _install!),
              )),
            ),
          ]),
        if (_install != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SelectableText(
              '${_install!.workerUrl}\n'
              'build ${_install!.build} · '
              '${_install!.deviceLimits ? _t('محدودیت دستگاه: اعمال می‌شود', 'device limits: enforced') : _t('محدودیت دستگاه: فقط ثبت می‌شود', 'device limits: recorded only')}'
              '${_install!.adopted ? ' · ${_t('نصب موجود پذیرفته شد', 'adopted an existing install')}' : ''}',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: pal.textMuted, fontSize: 11, height: 1.5),
            ),
          ),
        SettingsGroup(
          children: [
            SettingsRow(
              title: _t('نوع کانفیگ', 'Config type'),
              chevron: false,
              trailing: _Dropdown<ConfigShape>(
                value: _shape,
                items: ConfigShape.values,
                label: (s) => s.label,
                onChanged: (s) => setState(() {
                  _shape = s ?? _shape;
                  _link = null;
                }),
              ),
            ),
            _Field(
              label: _t('نشانی سرور', 'Server address'),
              hint: 'sub.example.com',
              controller: _host,
              onChanged: (_) => setState(() => _link = null),
            ),
            _Field(
              label: _t('پورت', 'Port'),
              hint: '443',
              controller: _port,
              numeric: true,
              onChanged: (_) => setState(() => _link = null),
            ),
            _Field(
              label: _t('نام سرور در TLS (SNI)', 'Server name in TLS (SNI)'),
              hint: _t('خالی یعنی همان نشانی', 'blank means the address'),
              controller: _sni,
              onChanged: (_) => setState(() => _link = null),
            ),
            if (_shape.supportsRouteKey)
              _Field(
                label: _t('مسیر', 'Path'),
                hint: 'sub',
                controller: _path,
                onChanged: (_) => setState(() => _link = null),
              ),
            _Field(
              label: _shape.protocol == ProtocolType.vless
                  ? 'UUID'
                  : _t('رمز Trojan', 'Trojan password'),
              hint: _shape.protocol == ProtocolType.vless
                  ? '00000000-0000-0000-0000-000000000000'
                  : '',
              controller: _credential,
              onChanged: (_) => setState(() => _link = null),
            ),
            _Field(
              label: _t('نام نمایشی', 'Display name'),
              hint: _t('اختیاری', 'optional'),
              controller: _remark,
              onChanged: (_) => setState(() => _link = null),
            ),
            SettingsRow(
              title: _t('اثر انگشت TLS', 'TLS fingerprint'),
              chevron: false,
              trailing: _Dropdown<ConfigFingerprint>(
                value: _fingerprint,
                items: ConfigFingerprint.values,
                label: (f) => f.name,
                onChanged: (f) => setState(() {
                  _fingerprint = f ?? _fingerprint;
                  _link = null;
                }),
              ),
            ),
            if (_shape.alpnIsAChoice)
              SettingsRow(
                title: 'ALPN',
                chevron: false,
                trailing: _Dropdown<ConfigAlpn>(
                  value: _alpn,
                  items: ConfigAlpn.values,
                  label: (a) => a.label,
                  onChanged: (a) => setState(() {
                    _alpn = a ?? _alpn;
                    _link = null;
                  }),
                ),
              ),
          ],
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(problem,
                style: TextStyle(color: pal.textMuted, fontSize: 12)),
          ),
        if (_shape.isRequestHungry)
          SettingsFooter(_t(
              'XHTTP هر تکهٔ آپلود را یک درخواست Worker می‌شمارد. روی حساب رایگان، روزی صدهزار درخواست یعنی چند ده کاربر، نه چند صد. وقتی ارتقای WebSocket بسته باشد، این تنها راه است.',
              'XHTTP counts one Worker request per upload chunk. On a free account, a hundred thousand requests a day is a few dozen users, not a few hundred. It is the only way when the WebSocket upgrade is blocked.')),
        SettingsGroup(
          children: [
            SettingsActionRow(
              icon: Icons.link,
              iconColor: pal.teal,
              title: _t('ساخت لینک', 'Build the link'),
              onTap: _build,
            ),
            if (_link != null)
              SettingsActionRow(
                icon: Icons.copy,
                iconColor: pal.blue,
                title: _t('کپی لینک', 'Copy the link'),
                onTap: () => _copy(_link!),
              ),
            if (_link != null)
              SettingsActionRow(
                icon: Icons.playlist_add,
                iconColor: pal.green,
                title: _t('افزودن به فهرست سرورها', 'Add to the server list'),
                onTap: _saveLink,
              ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_error!, style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_link != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SelectableText(
              _link!,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: pal.textMuted, fontSize: 10, height: 1.5),
            ),
          ),
        if (_template != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SelectableText(
              _template!,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: pal.textMuted, fontSize: 9, height: 1.5),
            ),
          ),
        SettingsFooter(_t(
            'لینک از همان سازنده‌ای می‌آید که برنامه با آن وصل می‌شود. ALPN روی WebSocket کنار گذاشته می‌شود، چون Xray آن‌جا فقط HTTP/1.1 حرف می‌زند.',
            'The link comes from the same builder the app dials with. ALPN is left out on WebSocket, because Xray speaks HTTP/1.1 only there.')),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.hint = '',
    this.numeric = false,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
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
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: pal.textMuted, fontSize: 12),
              isDense: true,
              border: InputBorder.none,
            ),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.value,
    required this.items,
    required this.label,
    required this.onChanged,
  });

  final T value;
  final List<T> items;
  final String Function(T item) label;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return DropdownButton<T>(
      value: value,
      underline: const SizedBox.shrink(),
      dropdownColor: pal.card,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      items: <DropdownMenuItem<T>>[
        for (final item in items)
          DropdownMenuItem<T>(value: item, child: Text(label(item))),
      ],
      onChanged: onChanged,
    );
  }
}
