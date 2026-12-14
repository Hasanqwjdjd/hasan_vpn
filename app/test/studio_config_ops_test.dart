import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/studio_config.dart';
import 'package:hasan_vpn/models/studio_draft.dart';
import 'package:hasan_vpn/models/studio_spec.dart';
import 'package:hasan_vpn/services/link_parser.dart';
import 'package:hasan_vpn/services/studio_config_ops.dart';

const String _host = 'fast-route-0a1b2c3d.sub.workers.dev';

void main() {
  test('a VLESS credential is a UUID and a Trojan one is 32 hex', () {
    final vless = StudioConfigOps.newCredential(ConfigShape.vlessWs);
    expect(
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
            .hasMatch(vless),
        isTrue);
    final trojan = StudioConfigOps.newCredential(ConfigShape.trojanWs);
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(trojan), isTrue);
    expect(StudioConfigOps.newCredential(ConfigShape.vlessWs), isNot(vless));
  });

  test('Trojan needs SHA-224 and VLESS needs nothing', () {
    // SHA-224("abc"), from the published test vector.
    expect(StudioConfigOps.authHash(ProtocolType.trojan, 'abc'),
        '23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7');
    expect(StudioConfigOps.authHash(ProtocolType.vless, 'abc'), isNull);
  });

  test('a second config takes a path of its own', () {
    final key = StudioConfigOps.routeKey(supportsRouteKey: true, typed: '');
    expect(key, isNotNull);
    expect(key!.startsWith('u/'), isTrue);
    expect(StudioConfigOps.routeKey(supportsRouteKey: false, typed: ''),
        isNull);
    expect(
        StudioConfigOps.routeKey(supportsRouteKey: true, typed: '/mine/'),
        'mine');
  });

  test('a rendered config is a link the app itself can read', () {
    final template = StudioConfigOps.templateFor(
      shape: ConfigShape.vlessWs,
      fingerprint: ConfigFingerprint.chrome,
      useRootPath: false,
    );
    final config = StudioConfigEntry(
      id: 'c1',
      userId: 'u1',
      credential: '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0',
      uriTemplate: template,
      routeKey: 'u/ab12cd',
    );
    final link = StudioConfigOps.render(config,
        workerHost: _host, username: 'ali')!;
    expect(link.startsWith('vless://'), isTrue);
    expect(link.contains('@$_host:443'), isTrue);
    expect(link.contains('sni=$_host'), isTrue);
    final parsed = LinkParser.parse(link, id: 'c1');
    expect(parsed, isNotNull);
    expect(parsed!.host, _host);
    expect(parsed.port, 443);
    expect(parsed.displayName, 'ali');
  });

  test('a config on the root path renders the root path', () {
    final template = StudioConfigOps.templateFor(
      shape: ConfigShape.vlessWs,
      fingerprint: ConfigFingerprint.chrome,
      useRootPath: true,
    );
    final link = StudioConfigOps.render(
      StudioConfigEntry(
        id: 'c1',
        userId: 'u1',
        credential: '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0',
        uriTemplate: template,
      ),
      workerHost: _host,
      username: 'ali',
    )!;
    expect(link.contains('path=%2F&'), isTrue);
  });

  test('an XHTTP config keeps packet-up', () {
    final template = StudioConfigOps.templateFor(
      shape: ConfigShape.vlessXhttp,
      fingerprint: ConfigFingerprint.ios,
      useRootPath: true,
    );
    final link = StudioConfigOps.render(
      StudioConfigEntry(
        id: 'c1',
        userId: 'u1',
        credential: '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0',
        uriTemplate: template,
      ),
      workerHost: _host,
      username: 'ali',
    )!;
    expect(link.contains('type=xhttp'), isTrue);
    expect(link.contains('mode=packet-up'), isTrue);
    expect(link.contains('fp=ios'), isTrue);
  });

  test('a config with no template has no link', () {
    expect(
      StudioConfigOps.render(
        const StudioConfigEntry(id: 'c1', userId: 'u1'),
        workerHost: _host,
        username: 'ali',
      ),
      isNull,
    );
  });

  test('the worker host comes out of the address', () {
    expect(StudioConfigOps.workerHost('https://$_host'), _host);
    expect(StudioConfigOps.workerHost(_host), _host);
    expect(StudioConfigOps.workerHost(''), '');
  });

  test('a config read off the wire keeps its path and flags', () {
    final c = StudioConfigEntry.fromWire({
      'id': 'c1',
      'user_id': 'u1',
      'label': 'gaming',
      'enabled': true,
      'protocol': 'v',
      'transport_type': 'ws',
      'credential': 'abc',
      'uri_template': 'vless://{{cred}}@{{host}}:{{port}}',
      'route_key': 'u/ab',
      'exit_cc': 'DE',
    })!;
    expect(c.label, 'gaming');
    expect(c.routeKey, 'u/ab');
    expect(c.exitCc, 'DE');
    expect(c.enabled, isTrue);
    expect(StudioConfigEntry.fromWire({'user_id': 'u1'}), isNull);
  });

  test('a name shows the user and the label', () {
    const c = StudioConfigEntry(id: 'c1', userId: 'u1', label: 'gaming');
    expect(StudioConfigOps.displayName(c, 'ali'), 'ali · gaming');
    expect(
        StudioConfigOps.displayName(
            const StudioConfigEntry(id: 'c1', userId: 'u1'), 'ali'),
        'ali');
  });
}
