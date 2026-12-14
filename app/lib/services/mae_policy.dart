import 'dart:math' as math;

import '../models/mae_service.dart';

/// مسیرهایی که MAE بین آن‌ها انتخاب می‌کند.
enum RouteKind {
  /// مسیر عادی شبکه؛ بدون تونل.
  direct,

  /// تونل معمولی (Xray، Amnezia، …).
  bypass,

  /// خروجی بیرون از ایران (URnetwork، Lantern، …).
  foreign,
}

enum FamilyPolicy { v4Only, v6Only, both }

enum Health { healthy, degraded, unavailable, unknown }

/// برآورد درست/غلط/نامعلوم برای یک ویژگی سرویس.
enum Tri { yes, no, unknown }

class AxisValue {
  const AxisValue(this.state, this.confidence, [this.reasons = const <String>[]]);
  final Tri state;
  final double confidence;
  final List<String> reasons;

  static const AxisValue unknown = AxisValue(Tri.unknown, 0.0);
}

/// عددهای یک مسیر برای یک سرویس روی یک شبکه. میانگین متحرک، تا نمونه‌های کهنه محو شوند.
class RouteMetrics {
  const RouteMetrics({
    this.successes = 0,
    this.failures = 0,
    this.consecutiveFailures = 0,
    this.rttMs,
    this.throughputBps,
    this.lastOkAt = 0,
    this.lastTestedAt = 0,
    this.okRate,
  });

  final int successes;
  final int failures;
  final int consecutiveFailures;
  final double? rttMs;
  final double? throughputBps;
  final int lastOkAt;
  final int lastTestedAt;
  final double? okRate;

  double get successRate =>
      okRate ??
      (successes + failures == 0 ? 0.5 : successes / (successes + failures));

  RouteMetrics record(bool ok, double? rttMs, int now) => RouteMetrics(
        successes: successes + (ok ? 1 : 0),
        failures: failures + (ok ? 0 : 1),
        consecutiveFailures: ok ? 0 : consecutiveFailures + 1,
        rttMs: ok && rttMs != null ? _ewma(this.rttMs, rttMs) : this.rttMs,
        throughputBps: throughputBps,
        lastOkAt: ok ? now : lastOkAt,
        lastTestedAt: now,
        okRate: _ewma(okRate ?? successRate, ok ? 1.0 : 0.0),
      );

  RouteMetrics withThroughput(double bps) => RouteMetrics(
        successes: successes,
        failures: failures,
        consecutiveFailures: consecutiveFailures,
        rttMs: rttMs,
        throughputBps: _ewma(throughputBps, bps),
        lastOkAt: lastOkAt,
        lastTestedAt: lastTestedAt,
        okRate: okRate,
      );

  static double _ewma(double? old, double value) =>
      old == null ? value : old * 0.7 + value * 0.3;
}

/// یک مسیر از دید امتیازدهنده، برای یک سرویس روی یک شبکه.
class Candidate {
  const Candidate({
    required this.routeId,
    required this.kind,
    this.metrics = const RouteMetrics(),
    this.health = Health.unknown,
    this.cost = 0.0,
    this.quotaLimited = false,
    this.usable,
    this.acceptedFamilies = const <FamilyPolicy>{},
  });

  final String routeId;
  final RouteKind kind;
  final RouteMetrics metrics;
  final Health health;
  final double cost;
  final bool quotaLimited;

  /// آزموده شد و سرویس واقعاً جواب داد؟ `null` یعنی هرگز آزموده نشده.
  final bool? usable;
  final Set<FamilyPolicy> acceptedFamilies;
}

class MaeDecision {
  const MaeDecision.use(this.routeId, this.family, this.score, this.why)
      : blocked = false;
  const MaeDecision.block(this.why)
      : routeId = '',
        family = FamilyPolicy.both,
        score = 0,
        blocked = true;

  final String routeId;
  final FamilyPolicy family;
  final double score;
  final String why;
  final bool blocked;
}

/// انتخاب مسیر برای یک سرویس: اول نیازها، بعد امتیاز.
class RouteScorer {
  RouteScorer._();

  /// مسیر تازه باید این‌قدر بهتر باشد تا جای مسیر فعلی را بگیرد (بدون لرزش).
  static const double hysteresis = 0.15;
  static const double minMargin = 0.05;

  static MaeDecision decide({
    required ServiceHints hints,
    required List<Candidate> candidates,
    String? current,
    String? pinned,
    String? fallbackRoute,
  }) {
    if (pinned != null) {
      for (final c in candidates) {
        if (c.routeId == pinned) {
          return MaeDecision.use(
              pinned, familyFor(c), score(c, hints.heavy), 'pinned by user');
        }
      }
    }

    final cold = candidates.every((c) => c.usable == null);
    final alive =
        candidates.where((c) => c.health != Health.unavailable).toList();

    final valid = <Candidate>[];
    for (final c in alive) {
      final ok = _validFor(c, hints, cold);
      if (!ok) continue;
      // مسیر محلی باید ثابت کرده باشد سرویس از آن جواب می‌دهد.
      if (c.kind == RouteKind.foreign || cold) {
        valid.add(c);
        continue;
      }
      final anyoneAccepted = candidates.any((x) => x.acceptedFamilies.isNotEmpty);
      if (c.usable == true &&
          (c.acceptedFamilies.isNotEmpty || !anyoneAccepted)) {
        valid.add(c);
      }
    }

    if (valid.isEmpty) {
      if (hints.failMode == FailMode.closed) {
        final abroad = alive
            .where((c) => c.kind == RouteKind.foreign && c.usable != false)
            .toList();
        if (abroad.isNotEmpty) {
          abroad.sort((a, b) => score(b, hints.heavy).compareTo(score(a, hints.heavy)));
          final best = abroad.first;
          return MaeDecision.use(best.routeId, familyFor(best), 0,
              'no proof right now; an app that must not look Iranian keeps a foreign exit');
        }
        return const MaeDecision.block(
            'needs a foreign exit and none is available; blocked rather than leak');
      }
      for (final c in alive) {
        if (c.routeId == fallbackRoute && c.usable != false) {
          return MaeDecision.use(c.routeId, FamilyPolicy.both, 0,
              "no proven route; the network's default path");
        }
      }
      for (final kind in [RouteKind.bypass, RouteKind.direct, RouteKind.foreign]) {
        for (final c in alive) {
          if (c.kind == kind && c.usable != false) {
            return MaeDecision.use(c.routeId, FamilyPolicy.both, 0,
                "no proven route; the network's default path");
          }
        }
      }
      if (candidates.isEmpty) return const MaeDecision.block('no route available');
      final any = alive.isNotEmpty ? alive.first : candidates.first;
      return MaeDecision.use(any.routeId, FamilyPolicy.both, 0,
          "no proven route; the network's default path");
    }

    final scored = valid.map((c) => (c, score(c, hints.heavy))).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    final best = scored.first;
    for (final entry in scored) {
      if (entry.$1.routeId == current) {
        if (entry.$1.routeId != best.$1.routeId &&
            best.$2 - entry.$2 < math.max(minMargin, best.$2 * hysteresis)) {
          return MaeDecision.use(entry.$1.routeId, familyFor(entry.$1),
              entry.$2, 'kept current: challenger ${best.$1.routeId} not clearly better');
        }
        break;
      }
    }
    return MaeDecision.use(
        best.$1.routeId, familyFor(best.$1), best.$2, explain(best.$1, hints));
  }

  static bool _validFor(Candidate c, ServiceHints hints, bool cold) {
    if (c.kind == RouteKind.foreign) {
      return c.acceptedFamilies.isNotEmpty && c.usable != false;
    }
    if (hints.failMode == FailMode.closed && cold) return false;
    if (hints.wantsBypass && c.kind == RouteKind.direct) return false;
    return c.usable != false;
  }

  static FamilyPolicy familyFor(Candidate c) {
    if (c.acceptedFamilies.isEmpty) return FamilyPolicy.both;
    if (c.acceptedFamilies.contains(FamilyPolicy.both)) return FamilyPolicy.both;
    if (c.acceptedFamilies.contains(FamilyPolicy.v4Only) &&
        c.acceptedFamilies.contains(FamilyPolicy.v6Only)) {
      return FamilyPolicy.both;
    }
    if (c.acceptedFamilies.contains(FamilyPolicy.v6Only)) {
      return FamilyPolicy.v6Only;
    }
    return FamilyPolicy.v4Only;
  }

  static double score(Candidate c, bool heavy) {
    final m = c.metrics;
    final tput = m.throughputBps == null
        ? 0.4
        : (math.log(math.max(m.throughputBps!, 1.0) / 10000.0) / math.ln10)
            .clamp(0.0, 3.0) /
            3.0;
    final rtt = m.rttMs == null ? 0.4 : 1.0 - math.min(1.0, m.rttMs! / 1500.0);
    final quota = c.quotaLimited ? (heavy ? 0.35 : 0.1) : 0.0;
    final health = c.health == Health.degraded ? 0.1 : 0.0;
    final streak = math.min(0.3, m.consecutiveFailures * 0.1);
    return 0.35 * m.successRate +
        (heavy ? 0.35 : 0.25) * tput +
        0.25 * rtt -
        c.cost * 0.2 -
        quota -
        health -
        streak;
  }

  static String explain(Candidate c, ServiceHints hints) {
    final b = StringBuffer(c.routeId);
    if (hints.wantsForeign) {
      b.write(': service needs a foreign exit; proven for it');
    } else if (c.kind == RouteKind.foreign) {
      b.write(': best score while geo is unknown');
    } else if (hints.wantsBypass) {
      b.write(': direct is filtered; fastest bypass');
    } else {
      b.write(': fastest working route');
    }
    final rtt = c.metrics.rttMs;
    if (rtt != null) b.write(', ${rtt.toInt()} ms');
    final bps = c.metrics.throughputBps;
    if (bps != null) b.write(', ${(bps / 125000).toStringAsFixed(1)} Mbps');
    return b.toString();
  }
}

/// قطع‌کنندهٔ مدار: مسیری که پشت‌سرهم می‌شکند، مدتی کنار می‌رود.
class CircuitBreaker {
  CircuitBreaker({
    this.threshold = 3,
    this.baseBackoffMs = 20000,
    this.maxBackoffMs = 600000,
    this.aliveGraceMs = 60000,
  });

  final int threshold;
  final int baseBackoffMs;
  final int maxBackoffMs;
  final int aliveGraceMs;

  final Map<String, _BreakerState> _states = <String, _BreakerState>{};

  static String key(String routeId, String net) => '$routeId@$net';

  bool allow(String id, int now) {
    final s = _states[id];
    if (s == null) return true;
    return s.openUntil == 0 || now >= s.openUntil;
  }

  void success(String id, [int now = 0]) {
    final s = _states[id];
    _states[id] = _BreakerState(
      everOk: true,
      aliveAt: math.max(now, s?.aliveAt ?? 0),
      consecutive: 0,
      openUntil: 0,
      opens: s?.opens ?? 0,
    );
  }

  void failure(String id, int now) {
    final s = _states[id] ?? const _BreakerState();
    final c = s.consecutive + 1;
    if (c >= threshold || s.openUntil != 0) {
      final opens = s.opens + 1;
      final shift = math.min(opens - 1, 10);
      final backoff = math.min(baseBackoffMs << shift, maxBackoffMs);
      _states[id] = _BreakerState(
        everOk: s.everOk,
        aliveAt: s.aliveAt,
        consecutive: c,
        openUntil: now + backoff,
        opens: opens,
      );
    } else {
      _states[id] = _BreakerState(
        everOk: s.everOk,
        aliveAt: s.aliveAt,
        consecutive: c,
        openUntil: 0,
        opens: s.opens,
      );
    }
  }

  Health health(String id, int now) {
    final s = _states[id];
    if (s == null) return Health.unknown;
    if (s.openUntil != 0 && now < s.openUntil) return Health.unavailable;
    if (s.consecutive > 0) return Health.degraded;
    if (s.everOk) return Health.healthy;
    return Health.unknown;
  }

  void reset() => _states.clear();
}

class _BreakerState {
  const _BreakerState({
    this.everOk = false,
    this.aliveAt = 0,
    this.consecutive = 0,
    this.openUntil = 0,
    this.opens = 0,
  });

  final bool everOk;
  final int aliveAt;
  final int consecutive;
  final int openUntil;
  final int opens;
}
