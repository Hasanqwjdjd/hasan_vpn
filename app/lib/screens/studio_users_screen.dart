import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/s.dart';
import '../models/studio_user.dart';
import '../services/studio_client.dart';
import '../services/studio_engine.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';
import 'studio_configs_screen.dart';

/// کاربران یک نصب Config Studio: حجم، زمان، وضعیت.
///
/// پورت بخش «کاربران» پنل MLM. هر کاری که اینجا انجام می‌شود با کد خطای
/// موتور گزارش می‌شود، نه با متن آزاد: `username_taken` می‌گوید نام تکراری
/// است، `unauthorized` می‌گوید کلید باطل شده.
class StudioUsersScreen extends StatefulWidget {
  const StudioUsersScreen({super.key, required this.installation});

  final StudioInstallation installation;

  @override
  State<StudioUsersScreen> createState() => _StudioUsersScreenState();
}

class _StudioUsersScreenState extends State<StudioUsersScreen> {
  late final StudioClient _client = StudioClient(widget.installation);

  final _search = TextEditingController();

  StudioDashboard? _dash;
  List<StudioUser> _users = const <StudioUser>[];
  String? _cursor;
  bool _loading = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _t(String fa, String en) => S.isFa ? fa : en;

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await _client.listUsers(
      cursor: more ? _cursor : null,
      query: _search.text,
    );
    final dash = await _client.dashboard();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.isOk) {
        final page = result.value!;
        _users = more ? <StudioUser>[..._users, ...page.items] : page.items;
        _cursor = page.nextCursor;
      } else {
        _error = result.code;
      }
      if (dash.isOk) _dash = dash.value;
    });
    if (!result.isOk && !more) _users = const <StudioUser>[];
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
      case 'not_configured':
        return _t('آدرس موتور یا کلیدش روی این نصب نیست.',
            'The engine address or its key is missing on this install.');
      case 'username_taken':
        return _t('این نام قبلاً گرفته شده.', 'That name is taken.');
      case 'quota_exceeded':
        return _t('حجم این کاربر تمام شده.', 'This user is out of volume.');
      case 'not_found':
        return _t('پیدا نشد.', 'Not found.');
      default:
        return code == null
            ? _t('خطای ناشناس.', 'Unknown error.')
            : _t('خطای موتور: $code', 'Engine error: $code');
    }
  }

  String _statusLabel(StudioUser u) {
    final stopped = u.stoppedReason();
    switch (stopped) {
      case StudioStoppedReason.disabled:
        return _t('خاموش', 'off');
      case StudioStoppedReason.expired:
        return _t('منقضی', 'expired');
      case StudioStoppedReason.outOfVolume:
        return _t('بی‌حجم', 'out of volume');
      case StudioStoppedReason.deleted:
        return _t('حذف‌شده', 'deleted');
      case null:
        return u.status == StudioUserStatus.active
            ? _t('فعال', 'active')
            : u.status.name;
    }
  }

  String _usageLine(StudioUser u) {
    final quota = u.policy.quotaBytes;
    final used = formatStudioBytes(u.usage.usedBytes, fa: S.isFa);
    if (quota == null || quota <= 0) {
      return _t('$used از بی‌نهایت', '$used of unlimited');
    }
    final total = formatStudioBytes(quota, fa: S.isFa);
    final days = u.daysLeft();
    final time = days == null
        ? _t('بی‌پایان', 'no end')
        : days <= 0
            ? _t('پایان یافته', 'ended')
            : _t('$days روز', '$days days');
    return _t('$used از $total · $time', '$used of $total · $time');
  }

  Future<void> _create() async {
    final name = TextEditingController();
    final days = TextEditingController(text: '30');
    final gb = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('کاربر تازه', 'New user'),
            style: const TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _DialogField(
                  label: _t('نام کاربری', 'Username'), controller: name),
              _DialogField(
                  label: _t('روز', 'Days'),
                  controller: days,
                  numeric: true),
              _DialogField(
                  label: _t('گیگابایت (خالی = بی‌نهایت)',
                      'Gigabytes (blank = unlimited)'),
                  controller: gb,
                  numeric: true),
              _DialogField(
                  label: _t('یادداشت (اختیاری)', 'Note (optional)'),
                  controller: note),
            ],
          ),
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
    );
    if (ok != true) return;
    final username = name.text.trim();
    final dayCount = int.tryParse(days.text.trim());
    final gbCount = int.tryParse(gb.text.trim());
    if (username.isEmpty || dayCount == null || dayCount < 1) {
      _say(_t('نام و روز لازم است.', 'A name and days are required.'));
      return;
    }
    final policy = StudioPolicy(
      expiresAt: DateTime.now().millisecondsSinceEpoch +
          dayCount * Duration.millisecondsPerDay,
      quotaBytes: gbCount == null || gbCount <= 0
          ? null
          : gbCount * 1024 * 1024 * 1024,
      enforcement: StudioEnforcement.strict,
    );
    setState(() => _busy = true);
    final result = await _client.createUser(
      username: username,
      policy: policy,
      note: note.text.trim().isEmpty ? null : note.text.trim(),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.isOk) {
      _say(_t('ساخته شد', 'Created'));
      await _load();
    } else {
      _say(_errorText(result.code));
    }
  }

  Future<void> _copyLink(StudioUser u) async {
    final result = await _client.subscription(u.id);
    if (!mounted) return;
    if (!result.isOk) {
      _say(_errorText(result.code));
      return;
    }
    await Clipboard.setData(ClipboardData(text: result.value!.url));
    if (!mounted) return;
    _say(_t('لینک کپی شد', 'The link was copied'));
  }

  Future<void> _renew(StudioUser u, {int? days, int? gb}) async {
    final result = await _client.renew(
      u.id,
      addDays: days,
      addBytes: gb == null ? null : gb * 1024 * 1024 * 1024,
    );
    if (!mounted) return;
    if (result.isOk) {
      _say(_t('تمدید شد', 'Renewed'));
      await _load();
    } else {
      _say(_errorText(result.code));
    }
  }

  Future<void> _toggle(StudioUser u) async {
    final enable = u.status != StudioUserStatus.active;
    final result = await _client.setEnabled(u.id, enable);
    if (!mounted) return;
    if (result.isOk) {
      await _load();
    } else {
      _say(_errorText(result.code));
    }
  }

  Future<void> _delete(StudioUser u) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: IosPal.of(context).card,
        title: Text(_t('حذف ${u.username}?', 'Delete ${u.username}?'),
            style: const TextStyle(color: Colors.white)),
        content: Text(
          _t('لینک این کاربر دیگر کار نمی‌کند. این کار برنمی‌گردد.',
              'Their link stops working. This cannot be undone.'),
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
    final result = await _client.deleteUser(u.id);
    if (!mounted) return;
    if (result.isOk) {
      await _load();
    } else {
      _say(_errorText(result.code));
    }
  }

  Future<void> _openUser(StudioUser u) async {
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
                      u.username,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(_statusLabel(u),
                      style: TextStyle(
                          color: IosPal.of(context).textMuted, fontSize: 12)),
                ],
              ),
            ),
            SettingsActionRow(
              icon: Icons.dns_outlined,
              iconColor: IosPal.of(context).teal,
              title: _t('کانفیگ‌ها', 'Configs'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => StudioConfigsScreen(
                    installation: widget.installation,
                    user: u,
                  ),
                ));
              },
            ),
            SettingsActionRow(
              icon: Icons.link,
              iconColor: IosPal.of(context).blue,
              title: _t('کپی لینک اشتراک', 'Copy the subscription link'),
              onTap: () async {
                Navigator.pop(ctx);
                await _copyLink(u);
              },
            ),
            SettingsActionRow(
              icon: Icons.calendar_month,
              iconColor: IosPal.of(context).green,
              title: _t('۳۰ روز تمدید', 'Add 30 days'),
              onTap: () async {
                Navigator.pop(ctx);
                await _renew(u, days: 30);
              },
            ),
            SettingsActionRow(
              icon: Icons.data_usage,
              iconColor: IosPal.of(context).teal,
              title: _t('۱۰ گیگابایت حجم', 'Add 10 GB'),
              onTap: () async {
                Navigator.pop(ctx);
                await _renew(u, gb: 10);
              },
            ),
            SettingsActionRow(
              icon: u.status == StudioUserStatus.active
                  ? Icons.pause_circle_outline
                  : Icons.play_circle_outline,
              title: u.status == StudioUserStatus.active
                  ? _t('خاموش کن', 'Switch off')
                  : _t('روشن کن', 'Switch on'),
              onTap: () async {
                Navigator.pop(ctx);
                await _toggle(u);
              },
            ),
            SettingsActionRow(
              icon: Icons.delete_outline,
              destructive: true,
              title: _t('حذف', 'Delete'),
              onTap: () async {
                Navigator.pop(ctx);
                await _delete(u);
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
    final dash = _dash;

    return IosScreen(
      title: _t('کاربران', 'Users'),
      onBack: () => Navigator.pop(context),
      children: [
        SettingsGroup(children: [
          SettingsRow(
            title: _t('کاربران', 'Users'),
            chevron: false,
            value: dash == null
                ? '—'
                : _t(
                    '${dash.total} · فعال ${dash.active} · نزدیک پایان ${dash.expiringSoon}',
                    '${dash.total} · active ${dash.active} · ending soon ${dash.expiringSoon}'),
          ),
          SettingsRow(
            title: _t('محدودیت دستگاه', 'Device limits'),
            chevron: false,
            value: dash == null
                ? '—'
                : dash.enforcement == StudioEnforcement.strict
                    ? _t('اعمال می‌شود', 'enforced')
                    : _t('فقط ثبت می‌شود', 'recorded only'),
          ),
        ]),
        if (dash?.online != null)
          SettingsFooter(_t(
              'همین حالا ${dash!.online} نفر وصل‌اند. این عدد را خود موتور شمرده است.',
              '${dash.online} people are connected right now. The engine counted them.')),
        SettingsGroup(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _search,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: InputDecoration(
                hintText: _t('جست‌وجوی نام...', 'Search a name...'),
                hintStyle: TextStyle(color: pal.textMuted, fontSize: 13),
                isDense: true,
                border: InputBorder.none,
              ),
              onSubmitted: (_) => _load(),
            ),
          ),
          SettingsActionRow(
            icon: Icons.search,
            iconColor: pal.blue,
            title: _t('جست‌وجو', 'Search'),
            onTap: _load,
          ),
          SettingsActionRow(
            icon: Icons.person_add_alt,
            iconColor: pal.green,
            busy: _busy,
            title: _t('کاربر تازه', 'New user'),
            onTap: _busy ? null : _create,
          ),
        ]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_errorText(_error),
                style: TextStyle(color: pal.red, fontSize: 12)),
          ),
        if (_users.isNotEmpty)
          SettingsGroup(children: [
            for (final u in _users)
              SettingsRow(
                title: u.username,
                value: '${_usageLine(u)} · ${_statusLabel(u)}',
                onTap: _busy ? null : () => _openUser(u),
              ),
          ]),
        if (_users.isEmpty && !_loading && _error == null)
          SettingsFooter(_t('هنوز کسی ساخته نشده.',
              'Nobody has been created yet.')),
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
        if (_cursor != null)
          SettingsGroup(children: [
            SettingsActionRow(
              icon: Icons.expand_more,
              title: _t('بیشتر', 'More'),
              onTap: _loading ? null : () => _load(more: true),
            ),
          ]),
        SettingsFooter(_t(
            'حجم و زمان را خود موتور نگه می‌دارد. تمدید لینک را عوض نمی‌کند، پس کاربر کاری لازم ندارد.',
            'The engine keeps the volume and the end date. A renewal does not change the link, so the user does nothing.')),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _DialogField extends StatelessWidget {
  const _DialogField({
    required this.label,
    required this.controller,
    this.numeric = false,
  });

  final String label;
  final TextEditingController controller;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: controller,
        keyboardType: numeric ? TextInputType.number : TextInputType.text,
        textDirection: TextDirection.ltr,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
              color: IosPal.of(context).textMuted, fontSize: 12),
          isDense: true,
        ),
      ),
    );
  }
}
