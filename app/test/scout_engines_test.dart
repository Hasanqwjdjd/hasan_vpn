import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/scout_engines.dart';
import 'package:hasan_vpn/services/scout_rules.dart';
import 'package:hasan_vpn/services/socks_probe.dart';

void main() {
  test('every engine has a label and Psiphon is in the list', () {
    expect(kScoutEngines, contains(ScoutEngine.psiphon));
    for (final e in kScoutEngines) {
      expect(scoutEngineLabel(e), isNotEmpty);
    }
    expect(scoutEngineLabel(ScoutEngine.psiphon), 'Psiphon');

    final v = scoutEngineVariant(
      engine: ScoutEngine.psiphon,
      startMs: 0,
      port: 0,
      startError: 'no Psiphon config',
    );
    expect(v.status, ScoutStatus.failed);
    expect(v.reason, 'no Psiphon config');
  });

  group('scoutEngineVariant', () {
    test('no SOCKS port means failed with the start error', () {
      final v = scoutEngineVariant(
        engine: ScoutEngine.tor,
        startMs: 900,
        port: 0,
        startError: 'start timeout',
      );
      expect(v.label, 'Tor');
      expect(v.status, ScoutStatus.failed);
      expect(v.reason, 'start timeout');
      expect(v.numbers.connectMs, 900);
      expect(v.numbers.latencyMs, isNull);
    });

    test('a probe that carried no data means failed', () {
      final v = scoutEngineVariant(
        engine: ScoutEngine.geph,
        startMs: 400,
        port: 9909,
        probe: const ProbeResult(error: 'socks5 greeting rejected'),
      );
      expect(v.status, ScoutStatus.failed);
      expect(v.reason, 'socks5 greeting rejected');
    });

    test('a fast answer means works and keeps the numbers', () {
      final v = scoutEngineVariant(
        engine: ScoutEngine.lantern,
        startMs: 1200,
        port: 8123,
        probe: const ProbeResult(ms: 180, jitter: 20, connectMs: 400),
      );
      expect(v.status, ScoutStatus.works);
      expect(v.reason, isNull);
      expect(v.numbers.latencyMs, 180);
      expect(v.numbers.jitterMs, 20);
      expect(v.detail, 'socks :8123');
      expect(v.numbers.stabilityOk, 3);
    });

    test('a slow answer means weak with the slow gate', () {
      final v = scoutEngineVariant(
        engine: ScoutEngine.warpMasque,
        startMs: 900,
        port: 1819,
        probe: const ProbeResult(ms: 4200, jitter: 10),
      );
      expect(v.status, ScoutStatus.weak);
      expect(v.reason, ScoutWeak.slowResponse.name);
    });
  });
}
