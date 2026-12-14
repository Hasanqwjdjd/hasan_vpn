import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/mae_service.dart';
import 'package:hasan_vpn/services/mae_rules.dart';

const MaeService youtube = MaeService(
  id: 'youtube',
  nameKey: 'youtube',
  displayName: 'YouTube',
  domains: ['youtube.com', 'ytimg.com'],
);

const MaeService telegram = MaeService(
  id: 'telegram',
  nameKey: 'telegram',
  displayName: 'Telegram',
  ipRanges: ['149.154.160.0/20'],
);

void main() {
  test('a domain rule names the domains and only TCP', () {
    final rule = MaeRules.ruleFor(youtube, 'proxy');
    expect(rule['domain'], ['domain:youtube.com', 'domain:ytimg.com']);
    expect(rule['network'], 'tcp');
    expect(rule['outboundTag'], 'proxy');
  });

  test('a rule with IP ranges also covers UDP', () {
    final rule = MaeRules.ruleFor(telegram, 'direct');
    expect(rule['ip'], ['ip:149.154.160.0/20']);
    expect(rule['network'], 'tcp,udp');
    expect(rule.containsKey('domain'), isFalse);
  });

  test('blocked services come before direct ones', () {
    final rules = MaeRules.build(blocked: [telegram], direct: [youtube]);
    expect(rules.length, 2);
    expect(rules.first['outboundTag'], 'block');
    expect(rules.last['outboundTag'], 'direct');
  });

  test('the rules go in front of the existing Xray rules', () {
    const base = '{"routing":{"rules":[{"type":"field","network":"tcp",'
        '"outboundTag":"proxy"}]},"outbounds":[]}';
    final merged = MaeRules.inject(base, MaeRules.build(direct: [youtube]));
    final root = jsonDecode(merged) as Map<String, dynamic>;
    final rules = (root['routing'] as Map)['rules'] as List;
    expect(rules.length, 2);
    expect((rules.first as Map)['outboundTag'], 'direct');
    expect((rules.last as Map)['outboundTag'], 'proxy');
    expect(root['outbounds'], isEmpty);
  });

  test('a config without routing is left alone', () {
    const base = '{"outbounds":[]}';
    expect(MaeRules.inject(base, MaeRules.build(direct: [youtube])), base);
  });

  test('broken JSON is left alone', () {
    expect(MaeRules.inject('not json', MaeRules.build(direct: [youtube])),
        'not json');
  });
}
