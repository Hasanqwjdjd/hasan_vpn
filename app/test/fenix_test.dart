import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/fenix.dart';

const String _listJson = '''
{"data":[
 {"country":{"code":"de","name":"Germany","cities":[
   {"servers":[{"hostname":"muc139.m1.fastly-masque.net","port":2499}]}]}},
 {"country":{"code":"us","name":"United States","cities":[
   {"servers":[{"hostname":"qar1.m1.fastly-masque.net","port":2499,"quarantined":true},
               {"hostname":"iad1.m1.fastly-masque.net","port":2499}]}]}},
 {"country":{"code":"US","name":"CatchAll Anycast","cities":[
   {"servers":[{"hostname":"any1.m1.fastly-masque.net","port":2499}]}]}},
 {"country":{"code":"fr","name":"France","cities":[
   {"servers":[{"hostname":"","port":2499},{"hostname":"par1.m1.fastly-masque.net","port":0}]}]}}
]}
''';

void main() {
  group('server list', () {
    test('one server per country, lower-case code raised', () {
      final servers = FenixServers.parse(_listJson);
      expect(servers.map((s) => s.country), ['DE', 'US']);
      expect(servers.first.host, 'muc139.m1.fastly-masque.net');
      expect(servers.first.port, 2499);
    });

    test('a quarantined server is skipped, the next one is used', () {
      final us = FenixServers.parse(_listJson).firstWhere((s) => s.country == 'US');
      expect(us.host, 'iad1.m1.fastly-masque.net');
    });

    test('a bad record never throws', () {
      expect(FenixServers.parse('not json'), isEmpty);
      expect(FenixServers.parse('{"data":[]}'), isEmpty);
    });
  });

  group('Xray config', () {
    const server = FenixServer('DE', 'Germany', 'muc139.m1.fastly-masque.net', 2499);

    Map<String, Object?> config() => jsonDecode(
        FenixConfig.build(server, 'pass-token')) as Map<String, Object?>;

    test('the outbound is a TLS HTTP proxy with the pass', () {
      final out = (config()['outbounds'] as List).first as Map<String, Object?>;
      expect(out['protocol'], 'http');
      final settings = out['settings'] as Map<String, Object?>;
      final proxy = (settings['servers'] as List).first as Map<String, Object?>;
      expect(proxy['address'], 'muc139.m1.fastly-masque.net');
      expect(proxy['port'], 2499);
      expect((settings['headers'] as Map)['Proxy-Authorization'],
          'Bearer pass-token');
      final tls = (out['streamSettings'] as Map)['tlsSettings'] as Map;
      expect(tls['serverName'], 'muc139.m1.fastly-masque.net');
      expect(tls['alpn'], ['h2']);
    });

    test('a literal address is dialled and the name is still verified', () {
      final text = FenixConfig.build(server, 't', address: '151.101.1.1');
      final out = (jsonDecode(text) as Map)['outbounds'][0] as Map;
      final proxy = (out['settings']['servers'] as List).first as Map;
      expect(proxy['address'], '151.101.1.1');
      expect(out['streamSettings']['tlsSettings']['serverName'],
          'muc139.m1.fastly-masque.net');
    });

    test('UDP is blocked inside the tunnel, DNS goes through it', () {
      final rules = ((config()['routing'] as Map)['rules'] as List)
          .cast<Map<String, Object?>>();
      final udp = rules.firstWhere((r) => r['network'] == 'udp');
      expect(udp['outboundTag'], 'blocked');
      final dns = ((config()['dns'] as Map)['servers'] as List).first;
      expect(dns, 'fakedns');
      final dnsRule = rules.firstWhere((r) => r['port'] == '53');
      expect(dnsRule['outboundTag'], 'dns-out');
    });

    test('LAN stays direct', () {
      final rules = ((config()['routing'] as Map)['rules'] as List)
          .cast<Map<String, Object?>>();
      final lan = rules.firstWhere((r) =>
          r['ip'] is List &&
          (r['ip'] as List).join(',') == FenixConfig.lanRanges.join(','));
      expect(lan['outboundTag'], 'direct');
    });
  });

  group('Firefox password protocol', () {
    test('authPW is stable and 64 hex characters', () {
      final one = FenixCrypto.authPw('user@example.com', 'secret');
      final two = FenixCrypto.authPw('user@example.com', 'secret');
      expect(one, two);
      expect(one.length, 64);
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(one), isTrue);
      expect(FenixCrypto.authPw('user@example.com', 'other'), isNot(one));
    });

    test('HKDF output has the asked length and follows the input', () {
      final a = FenixCrypto.hkdf([1, 2, 3], 'info', 64);
      expect(a.length, 64);
      expect(FenixCrypto.hkdf([1, 2, 4], 'info', 64), isNot(a));
    });

    test('hex survives a round trip', () {
      final bytes = [0, 1, 15, 16, 255];
      expect(FenixCrypto.fromHex(FenixCrypto.toHex(bytes)), bytes);
    });

    test('the Hawk header names the key, the time and the payload hash', () {
      final credentials =
          FenixCrypto.hawkCredentials(FenixCrypto.toHex(List.filled(32, 7)));
      final header = FenixCrypto.hawkHeader(
        method: 'POST',
        url: Uri.parse('https://api.accounts.firefox.com/v1/account/login'),
        id: credentials.id,
        key: credentials.key,
        body: utf8.encode('{"a":1}'),
        timestamp: 1700000000,
        nonce: 'abc123',
      );
      expect(header, contains('id="${credentials.id}"'));
      expect(header, contains('ts="1700000000"'));
      expect(header, contains('nonce="abc123"'));
      expect(header, contains('hash="'));
      expect(header, contains('mac="'));
    });

    test('a GET with no body carries no payload hash', () {
      final credentials = FenixCrypto.hawkCredentials(FenixCrypto.toHex(List.filled(32, 1)));
      final header = FenixCrypto.hawkHeader(
        method: 'GET',
        url: Uri.parse('https://api.accounts.firefox.com/v1/oauth/token'),
        id: credentials.id,
        key: credentials.key,
        body: const [],
        timestamp: 1700000000,
        nonce: 'n',
      );
      expect(header, isNot(contains('hash=')));
    });
  });

  group('account', () {
    test('survives a round trip', () {
      const account = FenixAccount(
        email: 'a@b.c',
        access: 'access',
        refresh: 'refresh',
        expiresAt: 123,
      );
      final again = FenixAccount.from(account.toJson());
      expect(again.email, 'a@b.c');
      expect(again.access, 'access');
      expect(again.refresh, 'refresh');
      expect(again.expiresAt, 123);
      expect(again.signedOut, isFalse);
    });
  });
}
