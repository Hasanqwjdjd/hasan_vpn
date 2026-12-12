import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_vless/flutter_vless.dart';

import 'package:hasan_vpn/services/link_parser.dart';
import 'package:hasan_vpn/services/outline_key.dart';

String _b64(String s) =>
    base64.encode(utf8.encode(s)).replaceAll('=', '');

void main() {
  group('OutlineKey.parseSs', () {
    test('reads SIP002 keys', () {
      final key = OutlineKey.parseSs(
        'ss://${_b64('aes-256-gcm:secret pass')}@1.2.3.4:8388#My%20Server',
      );
      expect(key, isNotNull);
      expect(key!.method, 'aes-256-gcm');
      expect(key.password, 'secret pass');
      expect(key.host, '1.2.3.4');
      expect(key.port, 8388);
      expect(key.name, 'My Server');
      expect(key.isSupportedMethod, isTrue);
    });

    test('reads legacy all-in-one base64 keys', () {
      final key = OutlineKey.parseSs(
        'ss://${_b64('chacha20-ietf-poly1305:pw@example.com:443')}#legacy',
      );
      expect(key, isNotNull);
      expect(key!.method, 'chacha20-ietf-poly1305');
      expect(key.password, 'pw');
      expect(key.host, 'example.com');
      expect(key.port, 443);
      expect(key.name, 'legacy');
    });

    test('reads plain userinfo keys', () {
      final key =
          OutlineKey.parseSs('ss://aes-128-gcm:pw@[2001:db8::1]:9000#v6');
      expect(key, isNotNull);
      expect(key!.host, '2001:db8::1');
      expect(key.port, 9000);
      expect(key.toShareLink(), contains('[2001:db8::1]:9000'));
    });

    test('flags unsupported ciphers', () {
      final key = OutlineKey.parseSs('ss://${_b64('aes-256-cfb:pw')}@h:1');
      expect(key, isNotNull);
      expect(key!.isSupportedMethod, isFalse);
    });

    test('keeps the SIP003 plugin flag', () {
      final key = OutlineKey.parseSs(
        'ss://${_b64('aes-256-gcm:pw')}@h:1?plugin=obfs-local',
      );
      expect(key!.plugin, 'obfs-local');
      expect(key.hasPlugin, isTrue);
      expect(key.toShareLink(), contains('plugin='));
    });

    test('rejects garbage', () {
      expect(OutlineKey.parseSs('not a key'), isNull);
      expect(OutlineKey.parseSs('ss://'), isNull);
    });
  });

  group('OutlineKey access key content', () {
    test('reads JSON servers', () {
      final content = jsonEncode({
        'servers': [
          {'server': '1.1.1.1', 'serverPort': 8388, 'method': 'aes-256-gcm',
            'password': 'p', 'name': 'A'},
          'ss://${_b64('aes-128-gcm:p')}@2.2.2.2:8389#B',
        ],
      });
      final keys = OutlineKey.parseAccessKeyContent(content);
      expect(keys.length, 2);
      expect(keys.first.host, '1.1.1.1');
      expect(keys.last.host, '2.2.2.2');
    });

    test('reads plain lines and base64 text', () {
      final link = 'ss://${_b64('aes-256-gcm:p')}@3.3.3.3:443#C';
      expect(OutlineKey.parseAccessKeyContent(link).single.host, '3.3.3.3');
      expect(
          OutlineKey.parseAccessKeyContent(_b64(link)).single.host, '3.3.3.3');
    });
  });

  group('LinkParser shadowsocks', () {
    test('normalizes to SIP002 and keeps host/port', () {
      final server = LinkParser.parse(
        'ss://${_b64('aes-256-gcm:pw@old.example')}@9.9.9.9:8443#Name',
        id: 'x',
      );
      expect(server, isNotNull);
      expect(server!.protocol.name, 'shadowsocks');
      expect(server.host, '9.9.9.9');
      expect(server.port, 8443);
      expect(server.shareLink.startsWith('ss://'), isTrue);
      expect(server.shareLink, isNot(contains('@old.example')));
    });

    test('canonical link builds a shadowsocks outbound in Xray', () {
      final key = OutlineKey.parseSs(
        'ss://${_b64('aes-256-gcm:pw')}@1.2.3.4:8388#Outline',
      )!;
      final parser = FlutterVless.parse(key.toShareLink());
      final config = parser.getFullConfiguration();
      final decoded = jsonDecode(config) as Map<String, dynamic>;
      final outbounds = decoded['outbounds'] as List;
      final proxy = outbounds.firstWhere(
        (o) => (o as Map)['tag'] == 'proxy' || o['protocol'] == 'shadowsocks',
      ) as Map;
      expect(proxy['protocol'], 'shadowsocks');
      final server = (proxy['settings']['servers'] as List).first as Map;
      expect(server['address'], '1.2.3.4');
      expect(server['port'], 8388);
      expect(server['method'], 'aes-256-gcm');
      expect(server['password'], 'pw');
    });
  });
}
