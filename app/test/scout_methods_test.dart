import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/scout_methods.dart';
import 'package:hasan_vpn/services/scout_rules.dart';

void main() {
  test('a ping makes a working variant, no ping an inconclusive one', () {
    final variants = scoutVariantsFromPings(const [
      ScoutConfigRow(id: 'a', label: 'A', protocol: 'vless', ping: 120),
      ScoutConfigRow(id: 'b', label: 'B', protocol: 'vmess', ping: -1),
      ScoutConfigRow(id: 'c', label: 'C', protocol: 'trojan'),
    ]);
    expect(variants[0].status, ScoutStatus.works);
    expect(variants[0].numbers.latencyMs, 120);
    expect(variants[1].status, ScoutStatus.failed);
    expect(variants[2].status, ScoutStatus.inconclusive);
    expect(variants[2].numbers.latencyMs, isNull);
  });

  test('the faster config scores higher, a dead one is left out', () {
    final variants = scoutVariantsFromPings(const [
      ScoutConfigRow(id: 'slow', label: 'slow', protocol: 'vless', ping: 400),
      ScoutConfigRow(id: 'fast', label: 'fast', protocol: 'vless', ping: 100),
      ScoutConfigRow(id: 'dead', label: 'dead', protocol: 'vless', ping: -1),
    ]);
    final scores = scoutScoreConfigs(variants);
    expect(scores.length, 2);
    expect(scores.first.id, 'fast');
    expect(scores.first.total, greaterThan(scores.last.total));
    expect(scores.any((s) => s.id == 'dead'), isFalse);
  });

  test('nothing healthy means no ranking at all', () {
    final variants = scoutVariantsFromPings(const [
      ScoutConfigRow(id: 'dead', label: 'dead', protocol: 'vless', ping: -1),
    ]);
    expect(scoutScoreConfigs(variants), isEmpty);
  });
}
