import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../models/cf_account.dart';

/// خطای یک درخواست کلادفلر. متن خطای خود کلادفلر روی صفحه نمی‌رود؛
/// فقط نوع خطا و دو شماره نگه داشته می‌شود.
class CfError implements Exception {
  /// auth | permission | rate | network | server | invalid | other
  final String kind;
  final int http;
  final int? code;

  const CfError(this.kind, this.http, {this.code});

  static CfError of(int http, int? code) {
    if (http == 401 || http == 403) {
      return CfError(code == 10000 ? 'auth' : 'permission', http, code: code);
    }
    if (http == 429) return CfError('rate', http, code: code);
    if (http >= 500) return CfError('server', http, code: code);
    if (http == 404) return CfError('invalid', http, code: code);
    return CfError('other', http, code: code);
  }

  /// نام رشتهٔ ترجمه برای نمایش.
  String get messageKey => switch (kind) {
        'auth' => 'cf_err_auth',
        'permission' => 'cf_err_permission',
        'rate' => 'cf_err_rate',
        'network' => 'cf_err_network',
        'server' => 'cf_err_server',
        'invalid' => 'cf_err_invalid',
        _ => 'cf_err_other',
      };

  @override
  String toString() => 'cloudflare $kind http=$http code=${code ?? 0}';
}

/// در کلادفلر، یک حساب می‌تواند چند «حساب» در پاسخ /accounts داشته باشد.
/// هر ورودی با همان توکن کاربر کار می‌کند.
class CfApi {
  CfApi({this.base = 'https://api.cloudflare.com/client/v4'});

  final String base;
  static const Duration _timeout = Duration(seconds: 30);

  Future<HttpClient> _client() async {
    final c = HttpClient()..connectionTimeout = _timeout;
    c.badCertificateCallback = (_, __, ___) => false;
    return c;
  }

  Future<Map<String, Object?>> _send(
    String method,
    String path, {
    required String token,
    Map<String, Object?>? json,
    Uint8List? body,
    String? contentType,
  }) async {
    final client = await _client();
    try {
      final uri = Uri.parse('$base$path');
      final req = await client.openUrl(method, uri).timeout(_timeout);
      req.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        req.headers.contentType =
            ContentType.parse(contentType ?? 'application/octet-stream');
        req.headers.contentLength = body.length;
        req.add(body);
      } else if (json != null) {
        final raw = utf8.encode(jsonEncode(json));
        req.headers.contentType = ContentType.json;
        req.headers.contentLength = raw.length;
        req.add(raw);
      }
      final res = await req.close().timeout(_timeout);
      final text = await res.transform(utf8.decoder).join().timeout(_timeout);
      Map<String, Object?> decoded;
      try {
        decoded = (jsonDecode(text) as Map).cast<String, Object?>();
      } catch (_) {
        decoded = const <String, Object?>{};
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final errors = decoded['errors'];
        int? code;
        if (errors is List && errors.isNotEmpty && errors.first is Map) {
          final c = (errors.first as Map)['code'];
          if (c is num) code = c.toInt();
        }
        throw CfError.of(res.statusCode, code);
      }
      return decoded;
    } on CfError {
      rethrow;
    } on SocketException {
      throw const CfError('network', 0);
    } on TimeoutException {
      throw const CfError('network', 0);
    } on HttpException {
      throw const CfError('network', 0);
    } finally {
      client.close(force: true);
    }
  }

  /// حساب‌های زیر این توکن.
  Future<List<CfAccount>> accounts(String token) async {
    final r = await _send('GET', '/accounts', token: token);
    final list = r['result'];
    final out = <CfAccount>[];
    if (list is List) {
      for (final e in list) {
        if (e is Map) {
          final id = (e['id'] ?? '').toString();
          if (id.isEmpty) continue;
          out.add(CfAccount(
            accountId: id,
            name: (e['name'] ?? id).toString(),
            token: token,
          ));
        }
      }
    }
    if (out.isEmpty) throw const CfError('invalid', 200);
    return out;
  }

  /// زیردامنهٔ workers.dev این حساب؛ اگر نبود با [fallback] ساخته می‌شود.
  Future<String> subdomain(CfAccount a, {required String fallback}) async {
    final r = await _send('GET', '/accounts/${a.accountId}/workers/subdomain',
        token: a.token);
    final res = r['result'];
    if (res is Map) {
      final s = (res['subdomain'] ?? '').toString();
      if (s.isNotEmpty) return s;
    }
    final clean = fallback.toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]'), '');
    final name = clean.isEmpty
        ? 'hasan-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
        : clean;
    await _send(
      'PUT',
      '/accounts/${a.accountId}/workers/subdomain',
      token: a.token,
      json: {'subdomain': name},
    );
    return name;
  }

  Future<bool> hasWorker(CfAccount a, String script) async {
    try {
      await _send('GET', '/accounts/${a.accountId}/workers/scripts/$script',
          token: a.token);
      return true;
    } on CfError catch (e) {
      if (e.kind == 'invalid') return false;
      rethrow;
    }
  }

  /// اسکریپت را می‌گذارد یا تازه می‌کند. [secrets] رمز می‌شود، [plain] ساده.
  Future<void> putWorker(
    CfAccount a,
    String script, {
    required String module,
    required String moduleName,
    Map<String, String> secrets = const {},
    Map<String, String> plain = const {},
  }) async {
    final bindings = <Map<String, Object?>>[
      for (final e in plain.entries)
        {'type': 'plain_text', 'name': e.key, 'text': e.value},
      for (final e in secrets.entries)
        {'type': 'secret_text', 'name': e.key, 'text': e.value},
    ];
    final metadata = jsonEncode({
      'main_module': moduleName,
      'compatibility_date': '2024-09-23',
      if (bindings.isNotEmpty) 'bindings': bindings,
    });
    final boundary = _boundary();
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'
          'Content-Disposition: form-data; name="metadata"\r\n'
          'Content-Type: application/json\r\n\r\n'
          '$metadata\r\n'
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$moduleName"; '
          'filename="$moduleName"\r\n'
          'Content-Type: application/javascript+module\r\n\r\n'))
      ..add(utf8.encode(module))
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    await _send(
      'PUT',
      '/accounts/${a.accountId}/workers/scripts/$script',
      token: a.token,
      body: body.takeBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
    );
  }

  /// workers.dev را برای این اسکریپت روشن می‌کند.
  Future<void> enableRoute(CfAccount a, String script) async {
    await _send(
      'POST',
      '/accounts/${a.accountId}/workers/scripts/$script/subdomain',
      token: a.token,
      json: {'enabled': true, 'previews_enabled': false},
    );
  }

  Future<void> deleteWorker(CfAccount a, String script) async {
    await _send('DELETE', '/accounts/${a.accountId}/workers/scripts/$script',
        token: a.token);
  }

  // ── Config Studio ──

  /// همهٔ اسکریپت‌های Worker این حساب.
  Future<List<Map<String, Object?>>> workers(CfAccount a) async {
    final r = await _send('GET', '/accounts/${a.accountId}/workers/scripts',
        token: a.token);
    final list = r['result'];
    return <Map<String, Object?>>[
      if (list is List)
        for (final e in list)
          if (e is Map) e.cast<String, Object?>(),
    ];
  }

  /// زیردامنهٔ موجود، یا رشتهٔ خالی. برخلاف [subdomain] چیزی نمی‌سازد.
  Future<String> existingSubdomain(CfAccount a) async {
    final r = await _send('GET', '/accounts/${a.accountId}/workers/subdomain',
        token: a.token);
    final res = r['result'];
    return res is Map ? (res['subdomain'] ?? '').toString() : '';
  }

  /// تنظیمات و بایندینگ‌های یک اسکریپت. `null` یعنی اسکریپتی با این نام نیست.
  Future<Map<String, Object?>?> scriptSettings(
      CfAccount a, String script) async {
    try {
      final r = await _send(
          'GET', '/accounts/${a.accountId}/workers/scripts/$script/settings',
          token: a.token);
      final res = r['result'];
      return res is Map ? res.cast<String, Object?>() : null;
    } on CfError catch (e) {
      if (e.kind == 'invalid') return null;
      rethrow;
    }
  }

  /// راز اسکریپت را می‌نویسد. این تنها راه عوض کردن راز موجود است؛ آپلود
  /// multipart رازِ از پیش موجود را نگه می‌دارد و مقدار تازه را دور می‌ریزد.
  Future<bool> putSecret(
      CfAccount a, String script, String name, String value) async {
    try {
      await _send('PUT',
          '/accounts/${a.accountId}/workers/scripts/$script/secrets',
          token: a.token,
          json: {'name': name, 'text': value, 'type': 'secret_text'});
      return true;
    } on CfError {
      return false;
    }
  }

  /// دیتابیس‌های D1 این حساب.
  Future<List<Map<String, Object?>>> d1Databases(CfAccount a) async {
    final r = await _send('GET', '/accounts/${a.accountId}/d1/database?per_page=100',
        token: a.token);
    final list = r['result'];
    return <Map<String, Object?>>[
      if (list is List)
        for (final e in list)
          if (e is Map) e.cast<String, Object?>(),
    ];
  }

  /// دیتابیس D1 می‌سازد و شناسه‌اش را برمی‌گرداند، یا `null`.
  Future<String?> createD1(CfAccount a, String name) async {
    final r = await _send('POST', '/accounts/${a.accountId}/d1/database',
        token: a.token, json: {'name': name});
    final res = r['result'];
    final id = res is Map ? (res['uuid'] ?? '').toString() : '';
    return id.isEmpty ? null : id;
  }

  /// آپلود ماژول با فرادادهٔ کامل (بایندینگ، مهاجرت Durable Object).
  /// [putWorker] برای Workerهای ساده است و مهاجرت نمی‌فرستد.
  Future<void> putWorkerRaw(
    CfAccount a,
    String script, {
    required String moduleName,
    required String module,
    required Map<String, Object?> metadata,
  }) async {
    final boundary = _boundary();
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'
          'Content-Disposition: form-data; name="metadata"\r\n'
          'Content-Type: application/json\r\n\r\n'
          '${jsonEncode(metadata)}\r\n'
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$moduleName"; '
          'filename="$moduleName"\r\n'
          'Content-Type: application/javascript+module\r\n\r\n'))
      ..add(utf8.encode(module))
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    await _send(
      'PUT',
      '/accounts/${a.accountId}/workers/scripts/$script',
      token: a.token,
      body: body.takeBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
    );
  }

  static String _boundary() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(12, (_) => rnd.nextInt(256));
    return 'hasan${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }
}
