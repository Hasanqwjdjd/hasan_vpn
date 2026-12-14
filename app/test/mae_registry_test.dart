import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/mae_service.dart';
import 'package:hasan_vpn/services/mae_registry.dart';

void main() {
  late String catalog;

  setUpAll(() {
    catalog = File('assets/mae/services.json').readAsStringSync();
  });

  test('the shipped catalog parses', () {
    final services = MaeService.parseCatalog(catalog);
    expect(services.length, greaterThanOrEqualTo(19));
    final telegram = services.firstWhere((s) => s.id == 'telegram');
    expect(telegram.ipRanges, contains('149.154.160.0/20'));
    final gemini = services.firstWhere((s) => s.id == 'gemini');
    expect(gemini.hints.wantsForeign, isTrue);
    expect(gemini.hints.failMode, FailMode.closed);
    expect(gemini.bundle, isNotEmpty);
  });

  test('normalizes a typed URL to its host', () {
    expect(normalizeDomain('https://Www.Example.com/path?q=1'), 'example.com');
    expect(normalizeDomain('Example.com.'), 'example.com');
    expect(normalizeDomain('1.2.3.4'), isNull);
    expect(normalizeDomain('localhost'), isNull);
  });

  test('finds the service that owns a host and its subdomains', () {
    final registry = MaeRegistry.fromSource(catalog);
    expect(registry.lookup('www.youtube.com')?.id, 'youtube');
    expect(registry.lookup('i.ytimg.com')?.id, 'youtube');
    expect(registry.lookup('chatgpt.com')?.id, isNotNull);
    expect(registry.lookup('not-in-the-list.example'), isNull);
  });

  test('uses the longest matching domain', () {
    final registry = MaeRegistry.fromSource('''
{"services": [
  {"id": "a", "domains": ["example.com"]},
  {"id": "b", "domains": ["video.example.com"]}
]}''');
    expect(registry.lookup('cdn.video.example.com')?.id, 'b');
    expect(registry.lookup('www.example.com')?.id, 'a');
  });

  test('matches IPv4 ranges and refuses IPv6 ones', () {
    final service = MaeService.fromJson(<String, dynamic>{
      'id': 'x',
      'ipRanges': ['149.154.160.0/20', '2001:b28:f23d::/48'],
    });
    expect(service.ownsIp('149.154.167.1'), isTrue);
    expect(service.ownsIp('149.154.176.1'), isFalse);
    expect(service.ownsIp('2001:b28:f23d::1'), isFalse);
    expect(cidrContains('10.0.0.0/8', '10.9.9.9'), isTrue);
    expect(cidrContains('10.0.0.0/8', '11.0.0.1'), isFalse);
  });

  test('lists the services that need a foreign exit', () {
    final registry = MaeRegistry.fromSource(catalog);
    expect(registry.foreignOnly.map((s) => s.id), contains('gemini'));
    expect(registry.censored, isNotEmpty);
    expect(registry.byId('youtube')?.hints.heavy, isTrue);
  });
}
