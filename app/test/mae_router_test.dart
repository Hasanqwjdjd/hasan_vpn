import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/mae_probe.dart';
import 'package:hasan_vpn/services/mae_registry.dart';
import 'package:hasan_vpn/services/mae_router.dart';
import 'package:hasan_vpn/services/mae_store.dart';

const String _catalog = '''
{
 "services": [
  {"id": "github", "nameKey": "github", "domains": ["github.com"], "hints": {}},
  {"id": "chatgpt", "nameKey": "chatgpt", "domains": ["chatgpt.com"],
   "hints": {"likelyGeoRestricted": true, "failMode": "CLOSED"}},
  {"id": "youtube", "nameKey": "youtube", "domains": ["youtube.com"],
   "hints": {"likelyCensored": true}},
  {"id": "telegram", "nameKey": "telegram", "ipRanges": ["149.154.160.0/20"],
   "hints": {"likelyCensored": true}}
 ]
}
''';

MaeProbeResult _result(
  String serviceId,
  String route, {
  required bool ok,
  int ms = 200,
}) =>
    MaeProbeResult(
      serviceId: serviceId,
      route: route,
      verdict: ok ? MaeVerdict.ok : MaeVerdict.unreachable,
      ms: ok ? ms : null,
      successes: ok ? 1 : 0,
      failures: ok ? 0 : 1,
      at: 1000,
    );

void main() {
  late MaeRegistry registry;

  setUp(() {
    registry = MaeRegistry.fromSource(_catalog);
  });

  test('nothing is measured, so no rule is built', () {
    expect(MaeRouter.rulesFor(registry, <String, MaeProbeResult>{}), isEmpty);
    final decision = MaeRouter.decide(registry.byId('chatgpt')!,
        <String, MaeProbeResult>{});
    expect(decision.blocked, isFalse);
    expect(decision.routeId, MaeRouter.tunnelOutbound);
  });

  test('a plain service that answered directly goes direct', () {
    final results = <String, MaeProbeResult>{
      MaeStore.key('github', 'direct'): _result('github', 'direct', ok: true),
      MaeStore.key('github', 'tunnel'): _result('github', 'tunnel', ok: true),
    };
    final rules = MaeRouter.rulesFor(registry, results);
    final rule = rules.firstWhere((r) => r['outboundTag'] == 'direct');
    expect((rule['domain'] as List).contains('domain:github.com'), isTrue);
  });

  test('a filtered service never gets a direct rule', () {
    final results = <String, MaeProbeResult>{
      MaeStore.key('youtube', 'direct'): _result('youtube', 'direct', ok: true),
      MaeStore.key('youtube', 'tunnel'): _result('youtube', 'tunnel', ok: true),
    };
    final rules = MaeRouter.rulesFor(registry, results);
    expect(rules.where((r) => r['outboundTag'] == 'direct'), isEmpty);
  });

  test('a country-limited service with no tunnel is blocked', () {
    final results = <String, MaeProbeResult>{
      MaeStore.key('chatgpt', 'direct'):
          _result('chatgpt', 'direct', ok: false),
      MaeStore.key('chatgpt', 'tunnel'):
          _result('chatgpt', 'tunnel', ok: false),
    };
    final rules = MaeRouter.rulesFor(registry, results);
    final rule = rules.firstWhere((r) => r['outboundTag'] == 'block');
    expect((rule['domain'] as List).contains('domain:chatgpt.com'), isTrue);
  });

  test('a country-limited service that worked through the tunnel is not blocked',
      () {
    final results = <String, MaeProbeResult>{
      MaeStore.key('chatgpt', 'direct'): _result('chatgpt', 'direct', ok: false),
      MaeStore.key('chatgpt', 'tunnel'): _result('chatgpt', 'tunnel', ok: true),
    };
    final rules = MaeRouter.rulesFor(registry, results);
    expect(rules, isEmpty);
    final decision = MaeRouter.decide(registry.byId('chatgpt')!, results);
    expect(decision.blocked, isFalse);
    expect(decision.routeId, MaeRouter.tunnelOutbound);
  });

  test('an ip-only service gets an ip rule', () {
    final results = <String, MaeProbeResult>{
      MaeStore.key('telegram', 'tunnel'):
          _result('telegram', 'tunnel', ok: true),
    };
    final rules = MaeRouter.rulesFor(registry, results);
    expect(rules, isEmpty);
    expect(registry.lookupIp('149.154.160.10')?.id, 'telegram');
  });
}
