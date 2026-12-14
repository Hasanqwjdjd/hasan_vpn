import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cf_account.dart';
import 'cf_api.dart';
import 'studio_naming.dart';

/// موتور Config Studio روی حساب کلادفلر — نصب، پذیرفتن نصب موجود، یا به‌روزرسانی.
///
/// پورت `StudioDeployer.kt` و `StudioDiscovery.kt`. سه قاعده که اینجا هم
/// رعایت می‌شود و هر سه از خرابی‌های واقعی آمده‌اند:
///
///  1. **نخست می‌بیند، بعد نصب می‌کند.** نصب کنار ورکری که دیده نشد، همان
///     ورکر دوم را می‌سازد که [StudioNaming] برای پیشگیری‌اش نوشته شد.
///  2. **به عقب برنمی‌گردد.** دو گوشی با دو نسخه یک نصب را شریک‌اند؛ آپلود
///     نسخهٔ کهنه روی تازه مهاجرت یک‌طرفه را برمی‌گرداند.
///  3. **راز با `secret_text` می‌رود، نه `plain_text`.**
class StudioEngine {
  StudioEngine({CfApi? api}) : _api = api ?? CfApi();

  final CfApi _api;

  static const String scriptAsset = 'assets/mlm_worker.js';

  /// تاریخ سازگاری ثابت، مثل هر نصب‌کنندهٔ دیگر این برنامه. تاریخ محاسبه‌شده
  /// برای وقت‌هایی که منطقهٔ زمانی از UTC جلوتر است بین نیمه‌شب و ۰۳:۳۰ رد
  /// می‌شود، چون کلادفلر تاریخ آینده را نمی‌پذیرد.
  static const String compatibilityDate = '2024-03-03';

  static Future<String> loadScript() => rootBundle.loadString(scriptAsset);

  /// شمارهٔ ساخت موتور، از خود اسکریپت — نه از ثابت برنامه.
  static int shippingBuild(String script) {
    final m = RegExp(r'STUDIO_API_VERSION\s*=\s*(\d+)').firstMatch(script);
    return m == null ? 0 : (int.tryParse(m.group(1)!) ?? 0);
  }

  /// شناسه و راز از پاسخ bootstrap: `cs_<keyId>_<secret>`.
  ///
  /// تکه‌تکه خوانده می‌شود تا پاسخ بدشکل به جای توکنی که هر فراخوانی بعدی را
  /// بی‌دلیل ناموفق می‌کند، `null` شود.
  static StudioKey? bootstrapKey(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final full = (decoded['key'] ?? '').toString();
      final parts = full.split('_');
      if (parts.length != 3 || parts[0] != 'cs') return null;
      if (parts[1].isEmpty || parts[2].isEmpty) return null;
      return StudioKey(parts[1], parts[2]);
    } catch (_) {
      return null;
    }
  }

  /// کدام شکل آپلود را به ترتیب امتحان کنیم، از آنچه کلادفلر گفته اعمال شده
  /// است. همان جدول `StudioDeployer.installSteps`.
  ///
  /// - نصب تازه: کلاس را بساز، بعد بدون شیء.
  /// - نصب موجود که تگش خوانده نشد: بساز، بدون شیء، بعد تکرار تگ.
  /// - نصب موجود با تگ: فقط بایندینگ، بعد تکرار تگ.
  /// - نصب موجود با فیلد تگ خالی: بساز، بعد بدون شیء.
  static List<StudioMigration> migrationAttempts({
    required bool found,
    required String? knownTag,
  }) {
    if (!found) {
      return const [StudioMigration.create, StudioMigration.none];
    }
    if (knownTag == null) {
      return const [
        StudioMigration.create,
        StudioMigration.none,
        StudioMigration.replay,
      ];
    }
    if (knownTag.isNotEmpty) {
      return const [StudioMigration.none, StudioMigration.replay];
    }
    return const [StudioMigration.create, StudioMigration.none];
  }

  /// نصب، پذیرش، یا به‌روزرسانی — هر کدام که این حساب لازم دارد.
  Future<StudioInstallResult> install(
    CfAccount account, {
    bool force = false,
    void Function(int percent, String step)? onProgress,
  }) async {
    try {
      onProgress?.call(10, 'checking the account');
      final seen = await scan(account);
      if (seen.failure != null) {
        return StudioInstallResult.failed(
            'The account could not be checked: ${seen.failure}');
      }
      final found = seen.found;
      final previous = StudioEngineStore.instance.get(account.accountId);

      final script = await loadScript();
      final shipping = shippingBuild(script);
      if (!force && found != null && found.build > shipping) {
        return StudioInstallResult.wouldDowngrade(found.build, shipping);
      }

      onProgress?.call(25, 'preparing the account');
      final subdomain = await _api.existingSubdomain(account);
      if (subdomain.isEmpty) {
        return StudioInstallResult.failed(
            'This account has no workers.dev subdomain yet');
      }

      final databaseId = found?.databaseId ??
          previous?.databaseId ??
          await _findOrCreateDatabase(account);
      if (databaseId == null) {
        return StudioInstallResult.failed('The database could not be created');
      }

      onProgress?.call(45, 'installing the engine');
      // نصب پذیرفته‌شده نامی را که دارد نگه می‌دارد: تغییر نام URL را عوض
      // می‌کند و همهٔ لینک‌های دست مردم به نام کهنه اشاره می‌کنند.
      final scriptName =
          found?.scriptName ?? StudioNaming.scriptName(account.accountId);
      final apiRoute =
          found?.apiRoute ?? previous?.apiRoute ?? StudioNaming.newApiRoute();

      // راز تازهٔ bootstrap روی هر نصب. کلادفلر راز `secret_text` را باز
      // نمی‌خواند، پس bootstrap برای گوشی تازه فقط با راز تازه دوباره مسلح
      // می‌شود.
      final bootstrapSecret = StudioNaming.randomHex(32);
      final attempts = migrationAttempts(
        found: found != null,
        knownTag: found?.migrationTag,
      );

      var uploaded = false;
      var durableObject = false;
      String detail = '';
      for (final migration in attempts) {
        try {
          await _api.putWorkerRaw(
            account,
            scriptName,
            moduleName: 'worker.js',
            module: script,
            metadata: _metadata(
              databaseId: databaseId,
              apiRoute: apiRoute,
              bootstrapHash: StudioNaming.sha256Hex(bootstrapSecret),
              adminPassword: _adminPassword(account.accountId),
              migration: migration,
            ),
          );
          uploaded = true;
          durableObject = true;
          break;
        } on CfError catch (e) {
          detail = e.toString();
        }
      }
      if (!uploaded) {
        // بدون شیء هم نصب شود بهتر از نصب نشدن است: کاربران روی همین ورکر
        // هستند و محدودیت دستگاه چیزی است که بعداً اضافه می‌شود.
        onProgress?.call(50, 'installing the engine without device limits');
        await _api.putWorkerRaw(
          account,
          scriptName,
          moduleName: 'worker.js',
          module: script,
          metadata: _metadata(
            databaseId: databaseId,
            apiRoute: apiRoute,
            bootstrapHash: StudioNaming.sha256Hex(bootstrapSecret),
            adminPassword: _adminPassword(account.accountId),
            migration: null,
          ),
        );
        uploaded = true;
        durableObject = false;
      }
      if (!uploaded) {
        return StudioInstallResult.failed('The engine upload failed: $detail');
      }

      onProgress?.call(70, 'turning the address on');
      await _api.enableRoute(account, scriptName);
      final workerUrl = 'https://$scriptName.$subdomain.workers.dev';

      onProgress?.call(78, 'setting the key');
      final hash = StudioNaming.sha256Hex(bootstrapSecret);
      final secretOk =
          await _api.putSecret(account, scriptName, 'STUDIO_BOOTSTRAP_HASH', hash);
      if (!secretOk) {
        return StudioInstallResult.failed(
            'The bootstrap key could not be set on the engine');
      }

      onProgress?.call(85, 'asking the engine for a key');
      StudioKey? key;
      for (var attempt = 1; attempt <= 5; attempt++) {
        key = await _bootstrap(workerUrl, apiRoute, bootstrapSecret);
        if (key != null) break;
        if (attempt < 5) {
          onProgress?.call(85, 'asking the engine for a key (${attempt + 1}/5)');
          await Future<void>.delayed(const Duration(seconds: 6));
        }
      }
      if (key == null) {
        return StudioInstallResult.failed('No key was returned by the engine');
      }

      // کلید قبلی این دستگاه بازنشسته می‌شود، ولی بعد از آنکه کلید تازه کار
      // کرد: هر نصب کلید تازه می‌سازد و کلیدهای جامانده روی موتور زنده می‌مانند.
      final oldKeyId = previous?.keyId;
      if (oldKeyId != null && oldKeyId.isNotEmpty && oldKeyId != key.id) {
        await _revokeKey(workerUrl, apiRoute, 'cs_${key.id}_${key.secret}', oldKeyId);
      }

      final installation = StudioInstallation(
        accountId: account.accountId,
        scriptName: scriptName,
        workerUrl: workerUrl,
        databaseId: databaseId,
        apiRoute: apiRoute,
        keyId: key.id,
        keySecret: key.secret,
        build: shipping,
        deviceLimits: durableObject,
        adopted: found != null,
      );
      await StudioEngineStore.instance.save(installation);

      onProgress?.call(100, 'ready');
      return StudioInstallResult.ready(installation);
    } on CfError catch (e) {
      return StudioInstallResult.failed('Cloudflare could not be reached ($e)');
    } on SocketException {
      return StudioInstallResult.failed(
          'The connection to Cloudflare dropped; check the network and try again');
    } on TimeoutException {
      return StudioInstallResult.failed(
          'The connection to Cloudflare timed out; try again');
    }
  }

  Map<String, Object?> _metadata({
    required String databaseId,
    required String apiRoute,
    required String bootstrapHash,
    required String adminPassword,
    required StudioMigration? migration,
  }) {
    final bindings = <Map<String, Object?>>[
      {'type': 'd1', 'name': 'DB', 'id': databaseId},
      {'type': 'plain_text', 'name': 'STUDIO_ROUTE', 'text': apiRoute},
      {
        'type': 'secret_text',
        'name': 'STUDIO_BOOTSTRAP_HASH',
        'text': bootstrapHash,
      },
      // هنوز فرستاده می‌شود و باید: `getAdminHash` نصب‌هایی که هیچ رازی در
      // دیتابیس ندارند به این تکیه می‌کنند.
      {'type': 'plain_text', 'name': 'ADMIN_PASSWORD', 'text': adminPassword},
      // DEBUG فرستاده نمی‌شود: هر درخواست یک ردیف گزارش می‌نوشت، برای همیشه.
    ];
    if (migration != null) {
      bindings.add({
        'type': 'durable_object_namespace',
        'name': 'SESSIONS',
        'class_name': 'SessionDO',
      });
    }
    final migrations = migration == null ? null : _migration(migration);
    return <String, Object?>{
      'main_module': 'worker.js',
      'compatibility_date': compatibilityDate,
      'bindings': bindings,
      if (migrations != null) 'migrations': migrations,
    };
  }

  Map<String, Object?>? _migration(StudioMigration migration) {
    switch (migration) {
      case StudioMigration.none:
        return null;
      case StudioMigration.create:
        return {
          'new_tag': StudioNaming.doTag,
          'new_sqlite_classes': ['SessionDO'],
        };
      case StudioMigration.replay:
        return {'old_tag': StudioNaming.doTag, 'new_tag': StudioNaming.doTag};
    }
  }

  /// گذرواژهٔ پنل قدیمی، ماندگار و بی‌ربط به «admin».
  ///
  /// از شناسهٔ حساب ساخته می‌شود تا هر دستگاه همان را بسازد؛ پنل قدیمی فقط
  /// زمانی می‌خواندش که رازی در دیتابیس نباشد.
  static String _adminPassword(String accountId) =>
      'p-${StudioNaming.sha256Hex('cs.v1.admin.$accountId').substring(0, 24)}';

  Future<String?> _findOrCreateDatabase(CfAccount account) async {
    final list = await _api.d1Databases(account);
    for (final db in list) {
      if (StudioNaming.isStudioDatabaseName((db['name'] ?? '').toString())) {
        final id = (db['uuid'] ?? '').toString();
        if (id.isNotEmpty) return id;
      }
    }
    return _api.createD1(account, StudioNaming.databaseName(account.accountId));
  }

  Future<StudioKey?> _bootstrap(
      String workerUrl, String apiRoute, String secret) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final uri = Uri.parse('$workerUrl/$apiRoute/v1/auth/bootstrap');
      final req = await client.postUrl(uri);
      final body = utf8.encode(jsonEncode({
        'secret': secret,
        'label': Platform.isAndroid ? 'android' : 'ios',
      }));
      req.headers.contentType = ContentType.json;
      req.headers.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return bootstrapKey(text);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _revokeKey(
      String workerUrl, String apiRoute, String bearer, String keyId) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$workerUrl/$apiRoute/v1/auth/keys/$keyId');
      final req = await client.deleteUrl(uri);
      req.headers.set('Authorization', 'Bearer $bearer');
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
    } catch (_) {
      // نصب شده است؛ کلید جامانده را `GET /v1/auth/keys` نشان می‌دهد.
    } finally {
      client.close(force: true);
    }
  }

  // ── جست‌وجوی نصب موجود ──

  /// آیا نصب Config Studio روی این حساب هست؟
  Future<StudioScan> scan(CfAccount account) async {
    final List<Map<String, Object?>> workers;
    try {
      workers = await _api.workers(account);
    } on CfError catch (e) {
      return StudioScan.failure('could not list the workers ($e)');
    }
    final String subdomain;
    try {
      subdomain = await _api.existingSubdomain(account);
    } on CfError catch (e) {
      return StudioScan.failure('could not read the subdomain ($e)');
    }
    if (subdomain.isEmpty) {
      return workers.isEmpty
          ? const StudioScan.none()
          : const StudioScan.failure('this account has no workers.dev subdomain yet');
    }

    final expected = StudioNaming.scriptName(account.accountId);
    final names = <String>[
      for (final w in workers) (w['id'] ?? w['name'] ?? '').toString(),
    ];
    final candidates = <String>[
      if (names.contains(expected)) expected,
      for (final n in names)
        if (n != expected && StudioNaming.isLegacyScriptName(n)) n,
    ];
    if (candidates.isEmpty) return const StudioScan.none();

    final tagOf = <String, String?>{
      for (final w in workers)
        (w['id'] ?? w['name'] ?? '').toString(): (w['migration_tag'] as String?),
    };

    StudioFound? best;
    final unexamined = <String>[];
    for (final name in candidates) {
      Map<String, Object?>? settings;
      try {
        settings = await _api.scriptSettings(account, name);
      } on CfError {
        settings = null;
      }
      String? databaseId;
      String? route;
      var hasDurableObject = false;
      final bindings = settings?['bindings'];
      if (bindings is List) {
        for (final b in bindings) {
          if (b is! Map) continue;
          switch ((b['type'] ?? '').toString()) {
            case 'd1':
              final id = (b['id'] ?? '').toString();
              if (id.isNotEmpty) databaseId = id;
            case 'plain_text':
              if ((b['name'] ?? '').toString() == 'STUDIO_ROUTE') {
                final text = (b['text'] ?? '').toString();
                if (text.isNotEmpty) route = text;
              }
            case 'durable_object_namespace':
              if ((b['name'] ?? '').toString() == 'SESSIONS') {
                hasDurableObject = true;
              }
          }
        }
      }
      // بایندینگ D1 کمینه‌ترین نشانه است: هر نصب یکی دارد و ورکر بدون آن
      // هر موتور دیگری است، هر چه نامش باشد.
      if (settings != null && databaseId == null) continue;

      final url = 'https://$name.$subdomain.workers.dev';
      final build = route == null ? 0 : await _probeHealth(url, route);
      if (route != null && build > 0) {
        best ??= StudioFound(
          scriptName: name,
          workerUrl: url,
          databaseId: databaseId,
          apiRoute: route,
          build: build,
          migrationTag: tagOf[name],
          hasDurableObject: hasDurableObject,
        );
        continue;
      }
      if (await _probeLegacy(url)) {
        best ??= StudioFound(
          scriptName: name,
          workerUrl: url,
          databaseId: databaseId,
          apiRoute: null,
          build: 0,
          migrationTag: tagOf[name],
          hasDurableObject: hasDurableObject,
          legacy: true,
        );
        continue;
      }
      // هیچ نشانه‌ای نگرفت و بایندینگ هم خوانده نشد: هویتش معلوم نیست، نه
      // اینکه بررسی شد و رد شد. «نمی‌دانم» نباید «چیزی نیست» شود.
      if (settings == null) unexamined.add(name);
    }

    if (best != null) return StudioScan.found(best);
    return unexamined.isEmpty
        ? const StudioScan.none()
        : StudioScan.failure('could not examine ${unexamined.join(', ')}');
  }

  Future<int> _probeHealth(String workerUrl, String route) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$workerUrl/$route/v1/health');
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) return 0;
      final decoded = jsonDecode(text);
      if (decoded is! Map || !decoded.containsKey('schema_version')) return 0;
      final v = decoded['version'];
      return v is num ? v.toInt() : 0;
    } catch (_) {
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  /// پنل پیش از Config Studio صفحهٔ nginx جعلی به هر چیز ناشناس می‌دهد؛ همان
  /// نشانهٔ مثبت آن است.
  Future<bool> _probeLegacy(String workerUrl) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(workerUrl));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      return res.statusCode >= 200 &&
          res.statusCode < 300 &&
          text.toLowerCase().contains('nginx');
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

/// یک کلید API موتور، تکه‌تکه از `cs_<id>_<secret>`.
class StudioKey {
  const StudioKey(this.id, this.secret);
  final String id;
  final String secret;
}

/// شکلی که مهاجرت Durable Object با آن فرستاده می‌شود.
enum StudioMigration {
  /// بایندینگ بدون مهاجرت.
  none,

  /// کلاس را بساز. فرستادن دوباره‌اش برای کلاسی که ساخته شده خطاست.
  create,

  /// تگ اعمال‌شده را دوباره اعلام کن، بدون ساختن چیزی.
  replay,
}

class StudioFound {
  const StudioFound({
    required this.scriptName,
    required this.workerUrl,
    required this.databaseId,
    required this.apiRoute,
    required this.build,
    this.migrationTag,
    this.hasDurableObject = false,
    this.legacy = false,
  });

  final String scriptName;
  final String workerUrl;
  final String? databaseId;
  final String? apiRoute;
  final int build;
  final String? migrationTag;
  final bool hasDurableObject;
  final bool legacy;
}

class StudioScan {
  const StudioScan._(this.found, this.failure);
  const StudioScan.found(StudioFound f) : this._(f, null);
  const StudioScan.none() : this._(null, null);
  const StudioScan.failure(String message) : this._(null, message);

  final StudioFound? found;
  final String? failure;
}

class StudioInstallation {
  const StudioInstallation({
    required this.accountId,
    required this.scriptName,
    required this.workerUrl,
    required this.databaseId,
    required this.apiRoute,
    required this.keyId,
    required this.keySecret,
    required this.build,
    required this.deviceLimits,
    required this.adopted,
  });

  final String accountId;
  final String scriptName;
  final String workerUrl;
  final String databaseId;
  final String apiRoute;
  final String keyId;

  /// راز کلید. بیرون از حافظهٔ گوشی نمی‌رود مگر در سرصفحهٔ `Authorization`
  /// به همان موتور.
  final String keySecret;
  final int build;

  /// `false` یعنی کلادفلر شیء Durable Object را نداد، پس محدودیت دستگاه فقط
  /// ثبت می‌شود.
  final bool deviceLimits;
  final bool adopted;

  String get bearer => 'cs_${keyId}_$keySecret';

  Map<String, Object?> toJson() => {
        'account': accountId,
        'script': scriptName,
        'url': workerUrl,
        'db': databaseId,
        'route': apiRoute,
        'kid': keyId,
        'key': keySecret,
        'build': build,
        'limits': deviceLimits,
        'adopted': adopted,
      };

  static StudioInstallation fromJson(Map<String, Object?> o) =>
      StudioInstallation(
        accountId: (o['account'] ?? '').toString(),
        scriptName: (o['script'] ?? '').toString(),
        workerUrl: (o['url'] ?? '').toString(),
        databaseId: (o['db'] ?? '').toString(),
        apiRoute: (o['route'] ?? '').toString(),
        keyId: (o['kid'] ?? '').toString(),
        keySecret: (o['key'] ?? '').toString(),
        build: (o['build'] as num?)?.toInt() ?? 0,
        deviceLimits: o['limits'] == true,
        adopted: o['adopted'] == true,
      );
}

class StudioInstallResult {
  const StudioInstallResult._({
    required this.installation,
    this.wouldDowngrade = false,
    this.installedBuild = 0,
    this.shippingBuild = 0,
    this.error,
  });

  factory StudioInstallResult.ready(StudioInstallation installation) =>
      StudioInstallResult._(installation: installation);

  factory StudioInstallResult.wouldDowngrade(int installed, int shipping) =>
      StudioInstallResult._(
        installation: null,
        wouldDowngrade: true,
        installedBuild: installed,
        shippingBuild: shipping,
      );

  factory StudioInstallResult.failed(String message) =>
      StudioInstallResult._(installation: null, error: message);

  final StudioInstallation? installation;
  final bool wouldDowngrade;
  final int installedBuild;
  final int shippingBuild;
  final String? error;

  bool get isReady => installation != null;
}

/// نصب‌های این گوشی، به کلید شناسهٔ حساب.
class StudioEngineStore {
  StudioEngineStore._();

  static final StudioEngineStore instance = StudioEngineStore._();

  static const String _key = 'studio_engine_v1';

  final Map<String, StudioInstallation> _byAccount = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((k, v) {
        if (v is Map) {
          _byAccount[k.toString()] =
              StudioInstallation.fromJson(v.cast<String, Object?>());
        }
      });
    } catch (_) {
      _byAccount.clear();
    }
  }

  StudioInstallation? get(String accountId) => _byAccount[accountId];

  List<StudioInstallation> get all => _byAccount.values.toList();

  Future<void> save(StudioInstallation installation) async {
    _byAccount[installation.accountId] = installation;
    await _persist();
  }

  Future<void> remove(String accountId) async {
    _byAccount.remove(accountId);
    await _persist();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        for (final e in _byAccount.entries) e.key: e.value.toJson(),
      }),
    );
  }
}
