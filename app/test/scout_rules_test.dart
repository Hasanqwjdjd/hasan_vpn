import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/scout_rules.dart';

ScoutVariant v(String id, ScoutStatus status,
        {ScoutFam fam = ScoutFam.auto,
        int? latency,
        double? mbps,
        int? ok,
        int? total,
        bool full = true,
        int at = 0}) =>
    ScoutVariant(
      id: id,
      label: id,
      fam: fam,
      status: status,
      full: full,
      at: at,
      numbers: ScoutNumbers(
          latencyMs: latency,
          mbps: mbps,
          stabilityOk: ok,
          stabilityTotal: total),
    );

void main() {
  group('aggregate', () {
    test('one working variant is enough', () {
      expect(
        ScoutRules.aggregate([
          v('obfs4', ScoutStatus.works),
          v('meek', ScoutStatus.failed),
        ], 0),
        ScoutStatus.works,
      );
    });

    test('waits while variants remain', () {
      expect(
        ScoutRules.aggregate([v('meek', ScoutStatus.failed)], 2),
        ScoutStatus.waiting,
      );
    });

    test('a short run says cancelled, not failed', () {
      expect(
        ScoutRules.aggregate([
          v('a', ScoutStatus.failed),
          v('b', ScoutStatus.cancelled),
        ], 0),
        ScoutStatus.cancelled,
      );
    });

    test('weak is better than failed', () {
      expect(
        ScoutRules.aggregate([
          v('a', ScoutStatus.failed),
          v('b', ScoutStatus.weak),
        ], 0),
        ScoutStatus.weak,
      );
    });
  });

  group('representative', () {
    test('healthy before failed, then the faster one', () {
      final best = ScoutRules.representative([
        v('slow', ScoutStatus.works, mbps: 1, latency: 300),
        v('fast', ScoutStatus.works, mbps: 9, latency: 120),
        v('dead', ScoutStatus.failed),
      ]);
      expect(best!.id, 'fast');
    });

    test('a full measurement speaks before a sweep', () {
      final best = ScoutRules.representative([
        v('swept', ScoutStatus.works, full: false, latency: 50),
        v('full', ScoutStatus.works, latency: 400),
      ]);
      expect(best!.id, 'full');
    });
  });

  group('judgeUdp', () {
    test('one valid answer opens UDP', () {
      final verdict = scoutJudgeUdp(const [
        ScoutUdpProbe(target: '8.8.8.8', port: 53, attempts: 2, valid: 1),
      ], true);
      expect(verdict.udp, ScoutTri.yes);
      expect(verdict.why, ScoutUdpWhy.answered);
    });

    test('no TCP means unknown, not closed', () {
      final verdict = scoutJudgeUdp(const [
        ScoutUdpProbe(target: '8.8.8.8', port: 53, attempts: 2, valid: 0),
      ], false);
      expect(verdict.udp, ScoutTri.unknown);
      expect(verdict.why, ScoutUdpWhy.tcpDown);
    });

    test('three independent silent probes prove closed', () {
      final verdict = scoutJudgeUdp(const [
        ScoutUdpProbe(target: '8.8.8.8', port: 53, attempts: 2, valid: 0),
        ScoutUdpProbe(target: '1.1.1.1', port: 53, attempts: 2, valid: 0),
        ScoutUdpProbe(target: '8.8.8.8', port: 443, attempts: 2, valid: 0),
      ], true);
      expect(verdict.udp, ScoutTri.no);
    });

    test('one probe is not enough to call UDP closed', () {
      final verdict = scoutJudgeUdp(const [
        ScoutUdpProbe(target: '8.8.8.8', port: 53, attempts: 2, valid: 0),
      ], true);
      expect(verdict.udp, ScoutTri.unknown);
      expect(verdict.why, ScoutUdpWhy.notEnough);
    });
  });

  group('weakness gates', () {
    test('a tunnel that does not open a filtered site is weak', () {
      expect(
        ScoutGates.weakness(ScoutKind.tunnel,
            const ScoutNumbers(filtered: ScoutTri.no)),
        ScoutWeak.noFiltered,
      );
    });

    test('an Iranian exit is weak for a tunnel', () {
      expect(
        ScoutGates.weakness(ScoutKind.tunnel,
            const ScoutNumbers(filtered: ScoutTri.yes, exitCountry: 'IR')),
        ScoutWeak.iranExit,
      );
    });

    test('an unstable link is weak', () {
      expect(
        ScoutGates.weakness(ScoutKind.tunnel,
            const ScoutNumbers(filtered: ScoutTri.yes, stabilityOk: 5, stabilityTotal: 10)),
        ScoutWeak.unstable,
      );
    });

    test('a healthy measurement has no weakness', () {
      expect(
        ScoutGates.weakness(ScoutKind.tunnel,
            const ScoutNumbers(filtered: ScoutTri.yes, stabilityOk: 10, stabilityTotal: 10, latencyMs: 200)),
        isNull,
      );
    });
  });

  group('score', () {
    List<ScoutScoreResult> run() => ScoutScore.score(const [
          ScoutScoreInput(
              id: 'fast',
              latencyMs: 120,
              mbps: 50,
              stability: 0.70,
              connectMs: 900),
          ScoutScoreInput(
              id: 'steady',
              latencyMs: 140,
              mbps: 42,
              stability: 1.0,
              connectMs: 1000),
        ]);

    test('stability weighs more than a faster sample', () {
      final result = run();
      expect(result.first.id, 'steady');
    });

    test('each score stays inside 0..100', () {
      for (final r in run()) {
        expect(r.total, inInclusiveRange(0, 100));
      }
    });

    test('history adds trust but never past 100', () {
      final withHistory = ScoutScore.score(const [
        ScoutScoreInput(
            id: 'a',
            latencyMs: 100,
            mbps: 10,
            stability: 1,
            connectMs: 500,
            historyOk: 5,
            historyRuns: 5),
      ]);
      expect(withHistory.single.total, lessThanOrEqualTo(100));
      expect(withHistory.single.total, greaterThan(0));
    });

    test('an unmeasured round does not punish', () {
      final result = ScoutScore.score(const [
        ScoutScoreInput(id: 'a', latencyMs: 100, stability: 1),
        ScoutScoreInput(id: 'b', latencyMs: 100, stability: 1, mbps: 4),
      ]);
      expect(result.length, 2);
      expect(result.every((r) => r.total > 0), isTrue);
    });
  });

  group('line facts', () {
    test('survive a JSON round trip, and null stays null', () {
      const facts = ScoutLineFacts(
        netType: 'wifi',
        dnsMs: 40,
        dnsTampered: ScoutTri.no,
        v4: ScoutFamState.works,
        v6: ScoutFamState.broken,
        tcpOk: 3,
        tcpTotal: 3,
        udp: ScoutTri.unknown,
        rttMs: 120,
        mbpsStart: 8.5,
      );
      final again = ScoutLineFacts.from(facts.toJson());
      expect(again.netType, 'wifi');
      expect(again.v4, ScoutFamState.works);
      expect(again.v6, ScoutFamState.broken);
      expect(again.dnsMs, 40);
      expect(again.udp, ScoutTri.unknown);
      expect(again.tlsMs, isNull);
      expect(again.mbps, 8.5);
    });

    test('an empty map is not measured, not zero', () {
      final facts = ScoutLineFacts.from(const {});
      expect(facts.dnsMs, isNull);
      expect(facts.tcpOk, isNull);
      expect(facts.udp, isNull);
    });
  });

  group('variants', () {
    test('only undone variants are pending', () {
      final list = [v('a', ScoutStatus.waiting), v('b', ScoutStatus.waiting)];
      final pending = ScoutRules.pendingVariants(list, {'a'});
      expect(pending.map((e) => e.id), ['b']);
    });

    test('status names survive a JSON round trip', () {
      final one = v('obfs4', ScoutStatus.works, latency: 300, mbps: 2);
      final again = ScoutVariant.from(one.toJson());
      expect(again.status, ScoutStatus.works);
      expect(again.numbers.mbps, 2);
      expect(again.numbers.latencyMs, 300);
    });
  });
}
