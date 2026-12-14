import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/studio_config.dart';
import '../models/studio_exit.dart';
import '../models/studio_plan.dart';
import '../models/studio_template.dart';
import '../models/studio_user.dart';
import 'studio_engine.dart';

/// پاسخ خام یک درخواست، تا آزمون بتواند شبکه را کنار بگذارد.
class StudioHttpReply {
  const StudioHttpReply(this.status, this.body);
  final int status;
  final String body;
}

typedef StudioTransport = Future<StudioHttpReply> Function(
  String method,
  Uri url,
  Map<String, String> headers,
  Object? body,
);

class StudioResult<T> {
  const StudioResult.ok(this.value)
      : code = null,
        httpStatus = 0,
        detail = null;

  const StudioResult.err(this.code, {this.httpStatus = 0, this.detail})
      : value = null;

  final T? value;

  /// کد پایدار موتور (`username_taken`، `unauthorized`، ...) یا `network`.
  final String? code;
  final int httpStatus;
  final String? detail;

  bool get isOk => code == null;

  StudioResult<R> map<R>(R Function(T value) f) =>
      isOk ? StudioResult<R>.ok(f(value as T)) : StudioResult<R>.err(code!);
}

/// گفت‌وگو با موتور یک نصب Config Studio.
///
/// پورت `StudioHttpApi.kt`. تنها جایی که می‌داند سیم چه شکلی است؛ صفحه‌ها فقط
/// مدل [StudioUser] و کد خطا می‌بینند.
class StudioClient {
  StudioClient(this.installation, {StudioTransport? transport})
      : _transport = transport ?? _httpTransport;

  final StudioInstallation installation;
  final StudioTransport _transport;

  static const Duration _timeout = Duration(seconds: 40);

  String? get baseUrl {
    final url = installation.workerUrl.trim();
    final route = installation.apiRoute.trim();
    if (url.isEmpty || route.isEmpty) return null;
    return '${url.replaceFirst(RegExp(r'/+$'), '')}/$route/v1';
  }

  /// کد را از پاکت خطا می‌خواند؛ کد HTTP تنها `username_taken` و
  /// `bootstrap_used` را در «409» یکی می‌کند.
  static String? errorCode(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          final code = (err['code'] ?? '').toString();
          if (code.isNotEmpty) return code;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<StudioResult<Map<String, Object?>>> _call(
    String method,
    String path, {
    Object? body,
    bool auth = true,
  }) async {
    final root = baseUrl;
    if (root == null) {
      return const StudioResult.err('not_configured',
          detail: 'no worker url or api route on this installation');
    }
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json; charset=utf-8',
      if (auth) 'Authorization': 'Bearer ${installation.bearer}',
    };
    try {
      final reply = await _transport(method, Uri.parse('$root$path'),
          headers, body);
      if (reply.status < 200 || reply.status >= 300) {
        return StudioResult.err(
          errorCode(reply.body) ?? 'http_${reply.status}',
          httpStatus: reply.status,
          detail: reply.body.length > 400
              ? reply.body.substring(0, 400)
              : reply.body,
        );
      }
      if (reply.body.trim().isEmpty) {
        return const StudioResult.ok(<String, Object?>{});
      }
      final decoded = jsonDecode(reply.body);
      if (decoded is! Map) {
        return StudioResult.err('malformed_response',
            httpStatus: reply.status);
      }
      return StudioResult.ok(decoded.cast<String, Object?>());
    } catch (_) {
      // نرسیدن به موتور با «موتور رد کرد» یکی نیست: یکی دوباره کوشیده
      // می‌شود، دیگری دستور می‌خواهد.
      return const StudioResult.err('network');
    }
  }

  Future<StudioResult<StudioDashboard>> dashboard() =>
      _call('GET', '/dashboard').then((r) => r.isOk
          ? StudioResult<StudioDashboard>.ok(
              StudioDashboard.fromWire(r.value!))
          : StudioResult<StudioDashboard>.err(r.code!));

  Future<StudioResult<StudioUserPage>> listUsers({
    String? cursor,
    int limit = 50,
    String? query,
    String? status,
  }) {
    final q = StringBuffer('?limit=$limit');
    if (cursor != null && cursor.isNotEmpty) {
      q.write('&cursor=${Uri.encodeQueryComponent(cursor)}');
    }
    if (query != null && query.trim().isNotEmpty) {
      q.write('&q=${Uri.encodeQueryComponent(query.trim())}');
    }
    if (status != null && status.isNotEmpty) {
      q.write('&status=${Uri.encodeQueryComponent(status)}');
    }
    return _call('GET', '/users$q').then((r) {
      if (!r.isOk) return StudioResult<StudioUserPage>.err(r.code!);
      final raw = (r.value!['items'] as List?) ?? const [];
      return StudioResult<StudioUserPage>.ok(StudioUserPage(
        items: <StudioUser>[
          for (final e in raw)
            if (e is Map)
              if (StudioUser.fromWire(
                      e.cast<String, Object?>(), installation.accountId) !=
                  null)
                StudioUser.fromWire(
                    e.cast<String, Object?>(), installation.accountId)!,
        ],
        nextCursor: r.value!['next_cursor']?.toString(),
      ));
    });
  }

  Future<StudioResult<StudioUser>> createUser({
    required String username,
    required StudioPolicy policy,
    String? note,
    List<String> tags = const <String>[],
    String? planId,
  }) {
    final body = <String, Object?>{
      'username': username,
      if (note != null && note.isNotEmpty) 'note': note,
      if (tags.isNotEmpty) 'tags': tags,
      if (planId != null && planId.isNotEmpty) 'plan_id': planId,
      'policy': policy.toBody(),
    };
    return _call('POST', '/users', body: body)
        .then(_userResult);
  }

  Future<StudioResult<StudioUser>> getUser(String id) =>
      _call('GET', '/users/${Uri.encodeComponent(id)}').then(_userResult);

  Future<StudioResult<StudioUser>> setEnabled(String id, bool enabled) =>
      _call('POST',
              '/users/${Uri.encodeComponent(id)}:${enabled ? 'enable' : 'disable'}')
          .then(_userResult);

  /// تمدید. `addDays` می‌تواند منفی باشد و هدیهٔ اشتباه را پس بگیرد، بدون
  /// حذف کردن کاربر — که لینکش را از بین می‌برد.
  Future<StudioResult<StudioUser>> renew(
    String id, {
    int? addDays,
    int? addBytes,
    String mode = 'extend',
    String? planId,
  }) {
    final body = <String, Object?>{
      if (planId != null && planId.isNotEmpty) 'plan_id': planId,
      if (addDays != null) 'add_days': addDays,
      if (addBytes != null) 'add_bytes': addBytes,
      'mode': mode,
    };
    return _call('POST', '/users/${Uri.encodeComponent(id)}:renew',
            body: body)
        .then(_userResult);
  }

  /// تغییر سیاست. فقط همان چیزی فرستاده می‌شود که عوض می‌شود.
  Future<StudioResult<StudioUser>> patchPolicy(
    String id,
    StudioPolicy policy, {
    Set<String> clear = const <String>{},
  }) =>
      _call('PATCH', '/users/${Uri.encodeComponent(id)}',
              body: {'policy': policy.toBody(clear: clear)})
          .then(_userResult);

  /// حذف. سنگ‌قبر می‌ماند تا گرفتن همگام‌سازی پاک شدنی را از دست ندهد.
  Future<StudioResult<bool>> deleteUser(String id) =>
      _call('DELETE', '/users/${Uri.encodeComponent(id)}')
          .then((r) => r.isOk
              ? const StudioResult<bool>.ok(true)
              : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));

  Future<StudioResult<StudioSubscription>> subscription(String id) =>
      _call('GET', '/users/${Uri.encodeComponent(id)}/subscription').then((r) {
        if (!r.isOk) {
          return StudioResult<StudioSubscription>.err(r.code!);
        }
        final sub = StudioSubscription.fromWire(r.value!);
        return sub == null
            ? const StudioResult<StudioSubscription>.err('not_found')
            : StudioResult<StudioSubscription>.ok(sub);
      });

  Future<StudioResult<StudioSubscription>> rotateSubscription(String id) =>
      _call('POST', '/users/${Uri.encodeComponent(id)}:rotate-subscription')
          .then((r) {
        if (!r.isOk) {
          return StudioResult<StudioSubscription>.err(r.code!);
        }
        final sub = StudioSubscription.fromWire(r.value!);
        return sub == null
            ? const StudioResult<StudioSubscription>.err('not_found')
            : StudioResult<StudioSubscription>.ok(sub);
      });

  // ── کانفیگ‌ها ──

  Future<StudioResult<List<StudioConfigEntry>>> listConfigs(String userId) =>
      _call('GET', '/users/${Uri.encodeComponent(userId)}/configs')
          .then((r) {
        if (!r.isOk) {
          return StudioResult<List<StudioConfigEntry>>.err(r.code!);
        }
        final raw = (r.value!['items'] as List?) ?? const [];
        return StudioResult<List<StudioConfigEntry>>.ok(<StudioConfigEntry>[
          for (final e in raw)
            if (e is Map)
              if (StudioConfigEntry.fromWire(e.cast<String, Object?>()) != null)
                StudioConfigEntry.fromWire(e.cast<String, Object?>())!,
        ]);
      });

  /// ساخت کانفیگ. [uriTemplate] روی این گوشی ساخته می‌شود: ورکر هیچ لینکی
  /// نمی‌سازد و کانفیگ بدون الگو را رد می‌کند — همان چیزی که نمی‌گذارد لینک
  /// کاربر و خروجی برنامه از دو جای مختلف ساخته شوند.
  Future<StudioResult<StudioConfigEntry>> createConfig({
    required String userId,
    required String uriTemplate,
    String? label,
    String? protocol,
    String? transportType,
    String? credential,
    String? routeKey,
    String? authHash,
  }) {
    final body = <String, Object?>{
      'user_id': userId,
      'uri_template': uriTemplate,
      if (label != null && label.isNotEmpty) 'label': label,
      if (protocol != null && protocol.isNotEmpty) 'protocol': protocol,
      if (transportType != null && transportType.isNotEmpty)
        'transport_type': transportType,
      if (credential != null && credential.isNotEmpty)
        'credential': credential,
      if (routeKey != null && routeKey.isNotEmpty) 'route_key': routeKey,
      if (authHash != null && authHash.isNotEmpty) 'auth_hash': authHash,
    };
    return _call('POST', '/configs', body: body).then((r) {
      if (!r.isOk) return StudioResult<StudioConfigEntry>.err(r.code!);
      final entry = StudioConfigEntry.fromWire(r.value!);
      return entry == null
          ? const StudioResult<StudioConfigEntry>.err('malformed_response')
          : StudioResult<StudioConfigEntry>.ok(entry);
    });
  }

  /// اعتبارنامهٔ تازه برای یک کانفیگ. تا اتصال بعدی اثر می‌گذارد:
  /// تونلی که باز است یک بار در آغاز احراز شده و دوباره بررسی نمی‌شود.
  Future<StudioResult<bool>> rotateConfig(
    String id, {
    required String credential,
    required String uriTemplate,
    String? authHash,
  }) =>
      _call('POST', '/configs/${Uri.encodeComponent(id)}:rotate',
              body: <String, Object?>{
            'credential': credential,
            'uri_template': uriTemplate,
            'auth_hash': authHash,
          })
          .then((r) => r.isOk
              ? const StudioResult<bool>.ok(true)
              : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));

  Future<StudioResult<bool>> deleteConfig(String id) =>
      _call('DELETE', '/configs/${Uri.encodeComponent(id)}')
          .then((r) => r.isOk
              ? const StudioResult<bool>.ok(true)
              : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));

  // ── خروجی‌ها ──

  Future<StudioResult<List<StudioExit>>> listExits() =>
      _call('GET', '/exits').then((r) {
        if (!r.isOk) {
          return StudioResult<List<StudioExit>>.err(r.code!);
        }
        final raw = (r.value!['items'] as List?) ?? const [];
        return StudioResult<List<StudioExit>>.ok(<StudioExit>[
          for (final e in raw)
            if (e is Map)
              if (StudioExit.fromWire(e.cast<String, Object?>()) != null)
                StudioExit.fromWire(e.cast<String, Object?>())!,
        ]);
      });

  Future<StudioResult<StudioExitAddResult>> addExits(
      List<Map<String, Object?>> items) {
    final arr = <Map<String, Object?>>[
      for (final it in items)
        <String, Object?>{
          'url': it['url'],
          if (it['cc'] != null) 'cc': it['cc'],
        },
    ];
    return _call('POST', '/exits', body: <String, Object?>{'items': arr})
        .then((r) {
      if (!r.isOk) {
        return StudioResult<StudioExitAddResult>.err(r.code!);
      }
      final added = (r.value!['added'] as List?) ?? const [];
      final rejectedRaw = (r.value!['rejected'] as List?) ?? const [];
      final rejected = <String, String>{};
      for (final e in rejectedRaw) {
        if (e is Map) {
          final m = e.cast<String, Object?>();
          final url = (m['url'] ?? '').toString();
          if (url.isNotEmpty) rejected[url] = (m['reason'] ?? '').toString();
        }
      }
      return StudioResult<StudioExitAddResult>.ok(StudioExitAddResult(
        added: <String>[for (final e in added) e.toString()],
        rejected: rejected,
      ));
    });
  }

  Future<StudioResult<StudioExitAddResult>> importExits(
      String url, String? cc) {
    return _call('POST', '/exits:import',
            body: <String, Object?>{
          'url': url,
          if (cc != null && cc.isNotEmpty) 'cc': cc,
        })
        .then((r) {
      if (!r.isOk) {
        return StudioResult<StudioExitAddResult>.err(r.code!);
      }
      final added = (r.value!['added'] as List?) ?? const [];
      final rejectedRaw = (r.value!['rejected'] as List?) ?? const [];
      final rejected = <String, String>{};
      for (final e in rejectedRaw) {
        if (e is Map) {
          final m = e.cast<String, Object?>();
          final u = (m['url'] ?? '').toString();
          if (u.isNotEmpty) rejected[u] = (m['reason'] ?? '').toString();
        }
      }
      return StudioResult<StudioExitAddResult>.ok(StudioExitAddResult(
        added: <String>[for (final e in added) e.toString()],
        rejected: rejected,
      ));
    });
  }

  Future<StudioResult<bool>> patchExit(
    String id, {
    bool? enabled,
    String? cc,
  }) {
    final body = <String, Object?>{};
    if (enabled != null) body['enabled'] = enabled;
    if (cc != null) body['cc'] = cc;
    return _call('PATCH', '/exits/${Uri.encodeComponent(id)}', body: body)
        .then((r) => r.isOk
            ? const StudioResult<bool>.ok(true)
            : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));
  }

  Future<StudioResult<bool>> deleteExit(String id) =>
      _call('DELETE', '/exits/${Uri.encodeComponent(id)}')
          .then((r) => r.isOk
              ? const StudioResult<bool>.ok(true)
              : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));

  /// آزمودن یک خروجی. روی ۲۰۰، اگر `error` پر باشد، همان را برمی‌گرداند.
  Future<StudioResult<StudioExit>> testExit(String id) =>
      _call('POST', '/exits/${Uri.encodeComponent(id)}:test')
          .then((r) {
        if (!r.isOk) {
          return StudioResult<StudioExit>.err(r.code!);
        }
        final err = (r.value!['error'] as String?)?.trim();
        final exit = StudioExit.fromWire(r.value!);
        if (exit == null) {
          return const StudioResult<StudioExit>.err('malformed_response');
        }
        if (err != null && err.isNotEmpty) {
          return StudioResult<StudioExit>.err(err);
        }
        return StudioResult<StudioExit>.ok(exit);
      });

  // ── قالب‌ها ──

  Future<StudioResult<List<StudioTemplate>>> listTemplates(
          {bool includeArchived = false}) =>
      _call('GET', '/templates${includeArchived ? '?archived=1' : ''}')
          .then((r) {
        if (!r.isOk) {
          return StudioResult<List<StudioTemplate>>.err(r.code!);
        }
        final raw = (r.value!['items'] as List?) ?? const [];
        return StudioResult<List<StudioTemplate>>.ok(<StudioTemplate>[
          for (final e in raw)
            if (e is Map)
              if (StudioTemplate.fromWire(e.cast<String, Object?>()) != null)
                StudioTemplate.fromWire(e.cast<String, Object?>())!,
        ]);
      });

  Future<StudioResult<StudioTemplate>> putTemplate(StudioTemplate t) =>
      _call('PUT', '/templates/${Uri.encodeComponent(t.id)}', body: t.toBody())
          .then((r) {
        if (!r.isOk) {
          return StudioResult<StudioTemplate>.err(r.code!);
        }
        final parsed = StudioTemplate.fromWire(r.value!);
        return parsed == null
            ? const StudioResult<StudioTemplate>.err('malformed_response')
            : StudioResult<StudioTemplate>.ok(parsed);
      });

  Future<StudioResult<bool>> deleteTemplate(String id) =>
      _call('DELETE', '/templates/${Uri.encodeComponent(id)}')
          .then((r) => r.isOk
              ? const StudioResult<bool>.ok(true)
              : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));

  // ── بسته‌ها ──

  Future<StudioResult<List<StudioPlan>>> listPlans(
          {bool includeArchived = false}) =>
      _call('GET', '/plans${includeArchived ? '?archived=1' : ''}')
          .then((r) {
        if (!r.isOk) {
          return StudioResult<List<StudioPlan>>.err(r.code!);
        }
        final raw = (r.value!['items'] as List?) ?? const [];
        return StudioResult<List<StudioPlan>>.ok(<StudioPlan>[
          for (final e in raw)
            if (e is Map)
              if (StudioPlan.fromWire(e.cast<String, Object?>()) != null)
                StudioPlan.fromWire(e.cast<String, Object?>())!,
        ]);
      });

  Future<StudioResult<StudioPlan>> putPlan(StudioPlan p) =>
      _call('PUT', '/plans/${Uri.encodeComponent(p.id)}', body: p.toBody())
          .then((r) {
        if (!r.isOk) {
          return StudioResult<StudioPlan>.err(r.code!);
        }
        final parsed = StudioPlan.fromWire(r.value!);
        return parsed == null
            ? const StudioResult<StudioPlan>.err('malformed_response')
            : StudioResult<StudioPlan>.ok(parsed);
      });

  Future<StudioResult<bool>> archivePlan(String id) =>
      _call('DELETE', '/plans/${Uri.encodeComponent(id)}')
          .then((r) => r.isOk
              ? const StudioResult<bool>.ok(true)
              : StudioResult<bool>.err(r.code!, httpStatus: r.httpStatus));

  Future<StudioResult<int>> countPlanUsers(String id) =>
      _call('GET', '/plans/${Uri.encodeComponent(id)}/users')
          .then((r) {
        if (!r.isOk) return StudioResult<int>.err(r.code!);
        final n = (r.value!['users'] as num?)?.toInt() ?? 0;
        return StudioResult<int>.ok(n);
      });

  Future<StudioResult<int>> applyPlan(String id, List<String> fields) =>
      _call('POST', '/plans/${Uri.encodeComponent(id)}:apply',
              body: <String, Object?>{'fields': fields})
          .then((r) {
        if (!r.isOk) return StudioResult<int>.err(r.code!);
        final n = (r.value!['users'] as num?)?.toInt() ?? 0;
        return StudioResult<int>.ok(n);
      });

  StudioResult<StudioUser> _userResult(
      StudioResult<Map<String, Object?>> r) {
    if (!r.isOk) return StudioResult<StudioUser>.err(r.code!);
    final user =
        StudioUser.fromWire(r.value!, installation.accountId);
    return user == null
        ? const StudioResult<StudioUser>.err('malformed_response')
        : StudioResult<StudioUser>.ok(user);
  }

  static Future<StudioHttpReply> _httpTransport(
    String method,
    Uri url,
    Map<String, String> headers,
    Object? body,
  ) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.openUrl(method, url).timeout(_timeout);
      headers.forEach(req.headers.set);
      if (body != null) {
        final raw = utf8.encode(jsonEncode(body));
        req.headers.contentLength = raw.length;
        req.add(raw);
      }
      final res = await req.close().timeout(_timeout);
      final text = await res
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      return StudioHttpReply(res.statusCode, text);
    } finally {
      client.close(force: true);
    }
  }
}

/// خواندن یک عدد بایتی برای نمایش: `۸۷۴ مگابایت`.
String formatStudioBytes(int bytes, {bool fa = true}) {
  const units = <String>['بایت', 'کیلوبایت', 'مگابایت', 'گیگابایت', 'ترابایت'];
  const unitsEn = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final rounded = unit == 0
      ? value.toStringAsFixed(0)
      : (value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1));
  final name = fa ? units[unit] : unitsEn[unit];
  return '$rounded $name';
}
