import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/studio_engine.dart';
import 'package:hasan_vpn/services/studio_naming.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a script name is derived from the account and uses a frozen prefix',
      () {
    final a = StudioNaming.scriptName('0123456789abcdef0123456789abcdef');
    final b = StudioNaming.scriptName('0123456789abcdef0123456789abcdef');
    expect(a, b);
    expect(StudioNaming.prefixes.any(a.startsWith), isTrue);
    expect(RegExp(r'^[a-z-]+-[0-9a-f]{8}$').hasMatch(a), isTrue);
    expect(a.contains('mlm'), isFalse);
  });

  test('a second account gets its own name and database', () {
    final one = StudioNaming.scriptName('a');
    final two = StudioNaming.scriptName('b');
    expect(one == two, isFalse);
    expect(StudioNaming.databaseName('a').startsWith('cs_'), isTrue);
    expect(StudioNaming.databaseName('a').length, 3 + 10);
  });

  test('a legacy name is recognised by its suffix only', () {
    expect(StudioNaming.isLegacyScriptName('old-thing-mlm'), isTrue);
    expect(StudioNaming.isLegacyScriptName('fast-route-0a1b2c3d'), isFalse);
    expect(StudioNaming.isStudioDatabaseName('mlm_db_x'), isTrue);
    expect(StudioNaming.isStudioDatabaseName('cs_abc'), isTrue);
    expect(StudioNaming.isStudioDatabaseName('bpb-db'), isFalse);
  });

  test('the shipping build comes from the script, not the app', () {
    expect(StudioEngine.shippingBuild('const STUDIO_API_VERSION = 24;'), 24);
    expect(StudioEngine.shippingBuild('nothing here'), 0);
  });

  test('a bootstrap answer splits into a key', () {
    final key = StudioEngine.bootstrapKey('{"key":"cs_abc123_secret456"}');
    expect(key, isNotNull);
    expect(key!.id, 'abc123');
    expect(key.secret, 'secret456');
    expect(StudioEngine.bootstrapKey('{"key":"nonsense"}'), isNull);
    expect(StudioEngine.bootstrapKey('not json'), isNull);
  });

  test('migration attempts follow what Cloudflare applied', () {
    expect(StudioEngine.migrationAttempts(found: false, knownTag: null),
        [StudioMigration.create, StudioMigration.none]);
    expect(StudioEngine.migrationAttempts(found: true, knownTag: null), [
      StudioMigration.create,
      StudioMigration.none,
      StudioMigration.replay,
    ]);
    expect(StudioEngine.migrationAttempts(found: true, knownTag: 'v1'),
        [StudioMigration.none, StudioMigration.replay]);
    expect(StudioEngine.migrationAttempts(found: true, knownTag: ''),
        [StudioMigration.create, StudioMigration.none]);
  });

  test('an installation survives json', () {
    const install = StudioInstallation(
      accountId: 'acc',
      scriptName: 'fast-route-0a1b2c3d',
      workerUrl: 'https://fast-route-0a1b2c3d.sub.workers.dev',
      databaseId: 'db',
      apiRoute: 'route123',
      keyId: 'kid',
      keySecret: 'sec',
      build: 24,
      deviceLimits: true,
      adopted: false,
    );
    final back = StudioInstallation.fromJson(install.toJson());
    expect(back.scriptName, install.scriptName);
    expect(back.workerUrl, install.workerUrl);
    expect(back.build, 24);
    expect(back.deviceLimits, isTrue);
    expect(back.adopted, isFalse);
    expect(back.bearer, 'cs_kid_sec');
  });

  test('the bundled engine is present and is build 24 or later', () async {
    final script = await StudioEngine.loadScript();
    expect(script.length, greaterThan(100000));
    expect(StudioEngine.shippingBuild(script), greaterThanOrEqualTo(24));
  });
}
