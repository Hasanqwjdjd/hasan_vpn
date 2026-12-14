import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/studio_user.dart';
import 'package:hasan_vpn/services/studio_client.dart';
import 'package:hasan_vpn/services/studio_engine.dart';

const StudioInstallation _install = StudioInstallation(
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

class _Call {
  _Call(this.method, this.url, this.headers, this.body);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final Object? body;
}

void main() {
  test('a user read off the wire keeps the figures the screen prints', () {
    final u = StudioUser.fromWire({
      'id': 'u1',
      'username': 'ali',
      'status': 'active',
      'policy': {
        'expires_at': 1900000000000,
        'quota_bytes': 1073741824,
        'device_limit': 2,
        'enforcement': 'strict',
      },
      'usage': {'used_bytes': 536870912},
    }, 'acc')!;
    expect(u.username, 'ali');
    expect(u.status, StudioUserStatus.active);
    expect(u.policy.quotaBytes, 1073741824);
    expect(u.policy.deviceLimit, 2);
    expect(u.policy.enforcement, StudioEnforcement.strict);
    expect(u.usage.remainingOf(u.policy.quotaBytes), 536870912);
    expect(u.stoppedReason(now: 1800000000000), isNull);
  });

  test('zero on the wire means never, not 1970', () {
    final u = StudioUser.fromWire({
      'id': 'u1',
      'username': 'ali',
      'policy': {'expires_at': 0, 'quota_bytes': 0},
    }, 'acc')!;
    expect(u.policy.expiresAt, isNull);
    expect(u.policy.quotaBytes, isNull);
    expect(u.daysLeft(), isNull);
    expect(u.policy.isUnlimitedVolume, isTrue);
  });

  test('a user with no id is dropped, not carried', () {
    expect(StudioUser.fromWire({'username': 'ali'}, 'acc'), isNull);
  });

  test('the reasons a user is stopped have an order', () {
    final u = StudioUser.fromWire({
      'id': 'u1',
      'username': 'ali',
      'status': 'disabled',
      'policy': {'expires_at': 1, 'quota_bytes': 1},
      'usage': {'used_bytes': 5},
    }, 'acc')!;
    expect(u.stoppedReason(now: 100), StudioStoppedReason.disabled);
  });

  test('a policy body sends only what is set', () {
    const policy = StudioPolicy(quotaBytes: 1024, deviceLimit: 3);
    final body = policy.toBody();
    expect(body['quota_bytes'], 1024);
    expect(body['device_limit'], 3);
    expect(body.containsKey('expires_at'), isFalse);
    expect(body['enforcement'], 'soft');
  });

  test('clearing a cap sends null on purpose', () {
    const policy = StudioPolicy(quotaBytes: 1024);
    final body = policy.toBody(clear: {'quota_bytes'});
    expect(body.containsKey('quota_bytes'), isTrue);
    expect(body['quota_bytes'], isNull);
  });

  test('the client sends the key and the expected path', () async {
    final calls = <_Call>[];
    final client = StudioClient(_install, transport: (m, u, h, b) async {
      calls.add(_Call(m, u, h, b));
      return const StudioHttpReply(200, '{"items":[]}');
    });
    final res = await client.listUsers(query: 'ali');
    expect(res.isOk, isTrue);
    expect(calls.single.method, 'GET');
    expect(calls.single.url.path, '/route123/v1/users');
    expect(calls.single.url.queryParameters['q'], 'ali');
    expect(calls.single.headers['Authorization'], 'Bearer cs_kid_sec');
  });

  test('an engine error keeps its own code', () async {
    final client = StudioClient(_install, transport: (m, u, h, b) async =>
        const StudioHttpReply(
            409, '{"error":{"code":"username_taken","message":"taken"}}'));
    final res = await client.createUser(
        username: 'ali', policy: const StudioPolicy());
    expect(res.isOk, isFalse);
    expect(res.code, 'username_taken');
  });

  test('a dropped connection is network, not an engine refusal', () async {
    final client = StudioClient(_install, transport: (m, u, h, b) async {
      throw Exception('offline');
    });
    final res = await client.dashboard();
    expect(res.code, 'network');
  });

  test('a renewal sends days and mode on the renew route', () async {
    Map<String, Object?>? sent;
    final client = StudioClient(_install, transport: (m, u, h, b) async {
      sent = b as Map<String, Object?>;
      return const StudioHttpReply(200, '{"id":"u1","username":"ali"}');
    });
    final res = await client.renew('u1', addDays: 30);
    expect(res.isOk, isTrue);
    expect(sent!['add_days'], 30);
    expect(sent!['mode'], 'extend');
  });

  test('a deleted user is a success with no body', () async {
    final client = StudioClient(_install, transport: (m, u, h, b) async =>
        const StudioHttpReply(204, ''));
    final res = await client.deleteUser('u1');
    expect(res.isOk, isTrue);
    expect(res.value, isTrue);
  });

  test('a config create carries the template and the Trojan hash', () async {
    Map<String, Object?>? sent;
    final client = StudioClient(_install, transport: (m, u, h, b) async {
      sent = b as Map<String, Object?>;
      return const StudioHttpReply(200, '{"id":"c1","user_id":"u1"}');
    });
    final res = await client.createConfig(
      userId: 'u1',
      uriTemplate: 'trojan://{{cred}}@{{host}}:{{port}}',
      protocol: 'trojan',
      transportType: 'ws',
      credential: 'abc',
      routeKey: 'u/1',
      authHash: 'h',
    );
    expect(res.isOk, isTrue);
    expect(sent!['auth_hash'], 'h');
    expect(sent!['route_key'], 'u/1');
    expect(sent!['uri_template'], contains('{{cred}}'));
    expect(sent!['user_id'], 'u1');
  });

  test('a config list drops a row with no id', () async {
    final client = StudioClient(_install, transport: (m, u, h, b) async =>
        const StudioHttpReply(200,
            '{"items":[{"id":"c1","protocol":"v"},{"protocol":"v"}]}'));
    final res = await client.listConfigs('u1');
    expect(res.isOk, isTrue);
    expect(res.value!.length, 1);
    expect(res.value!.single.id, 'c1');
  });

  test('bytes read as a person would say them', () {
    expect(formatStudioBytes(874 * 1024 * 1024, fa: false), '874 MB');
    expect(formatStudioBytes(1536, fa: false), '1.5 KB');
    expect(formatStudioBytes(500, fa: false), '500 B');
  });
}
