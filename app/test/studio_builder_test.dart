import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/studio_draft.dart';
import 'package:hasan_vpn/models/studio_spec.dart';
import 'package:hasan_vpn/services/link_parser.dart';
import 'package:hasan_vpn/services/studio_builder.dart';
import 'package:hasan_vpn/services/studio_templates.dart';

const String _uuid = '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0';

ConfigSpec _vlessWs({
  String path = '/ws',
  String host = 'edge.example.com',
  List<String> alpn = const <String>['h2', 'http/1.1'],
}) =>
    ConfigSpec(
      protocol: const ProtocolProfile(ProtocolType.vless, _uuid),
      transport: TransportProfile(
        TransportType.ws,
        settings: <String, String>{'path': path, 'host': host},
      ),
      security: SecurityProfile(
        SecurityType.tls,
        sni: host,
        fingerprint: 'chrome',
        alpn: alpn,
      ),
      host: host,
      port: 443,
      remark: 'my line',
    );

void main() {
  test('a VLESS WebSocket link has the fields a client reads', () {
    final uri = StudioBuilder.buildUri(_vlessWs());
    expect(uri.startsWith('vless://$_uuid@edge.example.com:443?'), isTrue);
    expect(uri.contains('encryption=none'), isTrue);
    expect(uri.contains('type=ws'), isTrue);
    expect(uri.contains('path=%2Fws'), isTrue);
    expect(uri.contains('host=edge.example.com'), isTrue);
    expect(uri.contains('security=tls'), isTrue);
    expect(uri.contains('sni=edge.example.com'), isTrue);
    expect(uri.contains('fp=chrome'), isTrue);
    expect(uri.endsWith('#my%20line'), isTrue);
  });

  test('h2 is removed from ALPN on WebSocket', () {
    final uri = StudioBuilder.buildUri(_vlessWs());
    expect(uri.contains('alpn=http%2F1.1'), isTrue);
    expect(uri.contains('alpn=h2'), isFalse);
  });

  test('XHTTP keeps its packet-up mode and the h2 choice', () {
    const spec = ConfigSpec(
      protocol: ProtocolProfile(ProtocolType.vless, _uuid),
      transport: TransportProfile(
        TransportType.xhttp,
        settings: <String, String>{
          'path': '/x',
          'host': 'edge.example.com',
          'mode': 'auto',
        },
      ),
      security: SecurityProfile(
        SecurityType.tls,
        sni: 'edge.example.com',
        alpn: <String>['h2'],
      ),
      host: 'edge.example.com',
      port: 443,
    );
    final uri = StudioBuilder.buildUri(spec);
    expect(uri.contains('mode=packet-up'), isTrue);
    expect(uri.contains('alpn=h2'), isTrue);
  });

  test('a Trojan link puts the password in the userinfo', () {
    const spec = ConfigSpec(
      protocol: ProtocolProfile(ProtocolType.trojan, 'a-long-password'),
      transport: TransportProfile(
        TransportType.ws,
        settings: <String, String>{'path': '/'},
      ),
      security: SecurityProfile(SecurityType.tls, sni: 't.example.com'),
      host: 't.example.com',
      port: 443,
    );
    final uri = StudioBuilder.buildUri(spec);
    expect(uri.startsWith('trojan://a-long-password@t.example.com:443?'), isTrue);
    expect(uri.contains('encryption'), isFalse);
  });

  test('a vmess link carries base64 json', () {
    const spec = ConfigSpec(
      protocol: ProtocolProfile(ProtocolType.vmess, _uuid),
      transport: TransportProfile(
        TransportType.ws,
        settings: <String, String>{'path': '/ws', 'host': 'v.example.com'},
      ),
      security: SecurityProfile(SecurityType.tls, sni: 'v.example.com'),
      host: 'v.example.com',
      port: 443,
      remark: 'vm',
    );
    final uri = StudioBuilder.buildUri(spec);
    expect(uri.startsWith('vmess://'), isTrue);
    final json = jsonDecode(
        utf8.decode(base64Decode(uri.substring('vmess://'.length))));
    expect(json['add'], 'v.example.com');
    expect(json['id'], _uuid);
    expect(json['net'], 'ws');
    expect(json['tls'], 'tls');
  });

  test('a shadowsocks link is base64 of method and password', () {
    const spec = ConfigSpec(
      protocol: ProtocolProfile(ProtocolType.shadowsocks, 'secret',
          extra: <String, String>{'method': 'chacha20-ietf-poly1305'}),
      transport: TransportProfile(TransportType.tcp),
      security: SecurityProfile(SecurityType.none),
      host: 's.example.com',
      port: 8388,
    );
    final uri = StudioBuilder.buildUri(spec);
    final userinfo = uri.substring('ss://'.length).split('@').first;
    final decoded = utf8.decode(base64Url.decode(base64Url.normalize(userinfo)));
    expect(decoded, 'chacha20-ietf-poly1305:secret');
    expect(uri.contains('@s.example.com:8388'), isTrue);
  });

  test('the xray outbound matches the link', () {
    final outbound = StudioBuilder.buildXrayOutbound(_vlessWs());
    expect(outbound['protocol'], 'vless');
    final stream = outbound['streamSettings'] as Map<String, dynamic>;
    expect(stream['network'], 'ws');
    expect(stream['security'], 'tls');
    final ws = stream['wsSettings'] as Map<String, dynamic>;
    expect(ws['path'], '/ws');
    expect(ws['host'], 'edge.example.com');
    final tls = stream['tlsSettings'] as Map<String, dynamic>;
    expect(tls['alpn'], <String>['http/1.1']);
  });

  test('a template holds placeholders and no sentinel', () {
    final template = StudioTemplates.templateFor(const ConfigDraft());
    expect(StudioTemplates.isWellFormed(template), isTrue);
    expect(template.contains('{{cred}}'), isTrue);
    expect(template.contains('{{host}}'), isTrue);
    expect(template.contains('{{sni}}'), isTrue);
    expect(template.contains('{{path}}'), isTrue);
    expect(StudioTemplates.isWellFormed(template.replaceAll('{{port}}', '')),
        isFalse);
  });

  test('a rendered template is the same link the builder makes', () {
    const draft = ConfigDraft(shape: ConfigShape.vlessWs);
    final template = StudioTemplates.templateFor(draft);
    final rendered = StudioTemplates.render(
      template,
      credential: _uuid,
      host: 'edge.example.com',
      port: 443,
      sni: 'edge.example.com',
      path: '/ws',
      remark: 'line',
    );
    final built = StudioBuilder.buildUri(_vlessWs(
      host: 'edge.example.com',
      path: '/ws',
      alpn: const <String>[],
    ).copyWithRemark('line'));
    expect(rendered, built);
  });

  test('a draft refuses a credential a link cannot carry', () {
    expect(
      const ConfigDraft(customCredential: 'has space').credentialProblem(),
      CredentialProblem.badCharacters,
    );
    expect(
      const ConfigDraft(customCredential: 'not-a-uuid').credentialProblem(),
      CredentialProblem.notAUuid,
    );
    expect(
      const ConfigDraft(customCredential: _uuid).credentialProblem(),
      isNull,
    );
  });

  test('a draft refuses a reserved path', () {
    expect(
      const ConfigDraft(customPath: '/api').pathProblem(),
      PathProblem.reserved,
    );
    expect(const ConfigDraft(customPath: '/mine').pathProblem(), isNull);
  });

  test('every link the studio makes parses back into a server', () {
    for (final shape in ConfigShape.values) {
      final settings = <String, String>{
        'path': shape.supportsRouteKey ? '/sub' : '/',
        'host': 'edge.example.com',
        if (shape.transport == TransportType.xhttp) 'mode': 'packet-up',
      };
      final spec = ConfigSpec(
        protocol: ProtocolProfile(shape.protocol, _uuid),
        transport: TransportProfile(shape.transport, settings: settings),
        security: SecurityProfile(
          SecurityType.tls,
          sni: 'edge.example.com',
          fingerprint: 'chrome',
          alpn: shape.alpnIsAChoice
              ? const <String>['h2', 'http/1.1']
              : const <String>[],
        ),
        host: 'edge.example.com',
        port: 443,
        remark: 'studio line',
      );
      final uri = StudioBuilder.buildUri(spec);
      final server = LinkParser.parse(uri, id: 'studio_test');
      expect(server, isNotNull, reason: '${shape.label} did not parse');
      expect(server!.protocol.name, shape.protocol.name);
      expect(server.host, 'edge.example.com');
      expect(server.port, 443);
      expect(server.shareLink, isNotEmpty);
    }
  });
}

extension on ConfigSpec {
  ConfigSpec copyWithRemark(String remark) => ConfigSpec(
        protocol: protocol,
        transport: transport,
        security: security,
        host: host,
        port: port,
        remark: remark,
      );
}
