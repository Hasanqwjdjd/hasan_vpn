import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/mae_service.dart';
import 'package:hasan_vpn/services/mae_policy.dart';

const ServiceHints censored = ServiceHints(likelyCensored: true);
const ServiceHints foreign = ServiceHints(
  likelyGeoRestricted: true,
  requiresForeign: true,
  failMode: FailMode.closed,
);
const ServiceHints plain = ServiceHints();

Candidate cand(
  String id,
  RouteKind kind, {
  Health health = Health.unknown,
  bool? usable,
  double? rtt,
  double? bps,
  Set<FamilyPolicy> families = const <FamilyPolicy>{},
  int fails = 0,
}) =>
    Candidate(
      routeId: id,
      kind: kind,
      health: health,
      usable: usable,
      acceptedFamilies: families,
      metrics: RouteMetrics(
        rttMs: rtt,
        throughputBps: bps,
        failures: fails,
        consecutiveFailures: fails,
      ),
    );

void main() {
  group('RouteScorer', () {
    test('a filtered service never takes the direct route', () {
      final decision = RouteScorer.decide(
        hints: censored,
        candidates: [
          cand('direct', RouteKind.direct, usable: true, rtt: 20),
          cand('tunnel', RouteKind.bypass, usable: true, rtt: 300),
        ],
      );
      expect(decision.blocked, isFalse);
      expect(decision.routeId, 'tunnel');
    });

    test('a plain service keeps the faster direct route', () {
      final decision = RouteScorer.decide(
        hints: plain,
        candidates: [
          cand('direct', RouteKind.direct, usable: true, rtt: 30),
          cand('tunnel', RouteKind.bypass, usable: true, rtt: 400),
        ],
      );
      expect(decision.routeId, 'direct');
    });

    test('a service that bans Iranian addresses keeps a foreign exit', () {
      final decision = RouteScorer.decide(
        hints: foreign,
        candidates: [
          cand('direct', RouteKind.direct, usable: true, rtt: 25),
          cand('abroad', RouteKind.foreign,
              usable: true,
              rtt: 220,
              families: {FamilyPolicy.both}),
        ],
      );
      expect(decision.routeId, 'abroad');
    });

    test('blocks when it needs a foreign exit and there is none', () {
      final decision = RouteScorer.decide(
        hints: foreign,
        candidates: [
          cand('direct', RouteKind.direct, usable: false, rtt: 25),
          cand('tunnel', RouteKind.bypass, usable: false, rtt: 200),
        ],
      );
      expect(decision.blocked, isTrue);
    });

    test('with no proof at all it falls back instead of blocking', () {
      final decision = RouteScorer.decide(
        hints: censored,
        candidates: [
          cand('direct', RouteKind.direct, usable: false),
          cand('tunnel', RouteKind.bypass, health: Health.degraded),
        ],
        fallbackRoute: 'tunnel',
      );
      expect(decision.blocked, isFalse);
      expect(decision.routeId, 'tunnel');
    });

    test('a pinned route wins', () {
      final decision = RouteScorer.decide(
        hints: plain,
        candidates: [
          cand('direct', RouteKind.direct, usable: true, rtt: 20),
          cand('tunnel', RouteKind.bypass, usable: true, rtt: 200),
        ],
        pinned: 'tunnel',
      );
      expect(decision.routeId, 'tunnel');
      expect(decision.why, 'pinned by user');
    });

    test('keeps the current route when the challenger is not clearly better', () {
      final decision = RouteScorer.decide(
        hints: plain,
        candidates: [
          cand('direct', RouteKind.direct, usable: true, rtt: 100),
          cand('tunnel', RouteKind.bypass, usable: true, rtt: 90, bps: 90000),
        ],
        current: 'direct',
      );
      expect(decision.routeId, 'direct');
    });

    test('a heavy service prefers throughput', () {
      final heavy = ScoreCheck.score(
        cand('a', RouteKind.bypass, bps: 5000000, rtt: 400),
        heavy: true,
      );
      final light = ScoreCheck.score(
        cand('b', RouteKind.bypass, bps: 20000, rtt: 400),
        heavy: true,
      );
      expect(heavy, greaterThan(light));
    });
  });

  group('CircuitBreaker', () {
    test('opens after three failures and closes after the backoff', () {
      final breaker = CircuitBreaker(threshold: 3, baseBackoffMs: 1000);
      breaker.failure('r@net', 1);
      breaker.failure('r@net', 2);
      expect(breaker.health('r@net', 3), Health.degraded);
      breaker.failure('r@net', 3);
      expect(breaker.health('r@net', 4), Health.unavailable);
      expect(breaker.allow('r@net', 4), isFalse);
      expect(breaker.allow('r@net', 3000), isTrue);
    });

    test('a success makes the route healthy again', () {
      final breaker = CircuitBreaker();
      breaker.failure('r@net', 1);
      breaker.success('r@net', 2);
      expect(breaker.health('r@net', 2), Health.healthy);
    });

    test('an unknown route is allowed and unknown', () {
      final breaker = CircuitBreaker();
      expect(breaker.allow('x@net', 1), isTrue);
      expect(breaker.health('x@net', 1), Health.unknown);
    });
  });

  test('metrics move as a moving average', () {
    // اولین نمونه از ۰٫۵ (بدون سابقه) به ۱٫۰ می‌رود: ۰٫۵×۰٫۷ + ۱٫۰×۰٫۳
    final first = const RouteMetrics().record(true, 100, 1);
    expect(first.successRate, closeTo(0.65, 0.0001));
    final second = first.record(false, null, 2);
    expect(second.successRate, closeTo(0.65 * 0.7, 0.0001));
    expect(second.consecutiveFailures, 1);
  });
}

/// فقط برای خواندن امتیاز از بیرون.
class ScoreCheck {
  static double score(Candidate c, {required bool heavy}) =>
      RouteScorer.score(c, heavy);
}
