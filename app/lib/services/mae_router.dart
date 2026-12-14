import '../models/mae_service.dart';
import 'mae_policy.dart';
import 'mae_probe.dart';
import 'mae_registry.dart';
import 'mae_rules.dart';
import 'mae_store.dart';

/// نتیجه‌های سنجش را به تصمیم مسیر و قاعدهٔ Xray تبدیل می‌کند.
class MaeRouter {
  MaeRouter._();

  /// مسیر مستقیم در MAE؛ همان برچسب خروجی `direct` در کانفیگ.
  static const String directOutbound = 'direct';

  /// مسیر تونل؛ برچسب خروجی `proxy`. قاعده‌ای برایش ساخته نمی‌شود، چون
  /// پیش‌فرض کانفیگ همین است.
  static const String tunnelOutbound = 'proxy';

  /// نامزدی‌های یک سرویس از روی آخرین سنجش‌ها.
  /// مسیر «خروجی خارج» جدا شمارده نمی‌شود: مالک خروجی، خود تونل است.
  static List<Candidate> candidates(
    MaeService service,
    Map<String, MaeProbeResult> results,
  ) {
    final direct = results[MaeStore.key(service.id, MaeProbe.directRoute)];
    final tunnel = results[MaeStore.key(service.id, MaeProbe.tunnelRoute)];
    return <Candidate>[
      Candidate(
        routeId: directOutbound,
        kind: RouteKind.direct,
        metrics: metricsOf(direct),
        health: _healthOf(direct),
        usable: direct?.ok,
      ),
      Candidate(
        routeId: tunnelOutbound,
        kind: RouteKind.bypass,
        metrics: metricsOf(tunnel),
        health: _healthOf(tunnel),
        usable: tunnel?.ok,
      ),
    ];
  }

  static RouteMetrics metricsOf(MaeProbeResult? result) {
    if (result == null) return const RouteMetrics();
    final total = result.successes + result.failures;
    return RouteMetrics(
      successes: result.successes,
      failures: result.failures,
      consecutiveFailures: result.ok ? 0 : result.failures,
      rttMs: result.ok ? result.ms?.toDouble() : null,
      lastOkAt: result.ok ? result.at : 0,
      lastTestedAt: result.at,
      okRate: total == 0 ? null : result.successes / total,
    );
  }

  static Health _healthOf(MaeProbeResult? result) {
    if (result == null) return Health.unknown;
    if (result.ok) return Health.healthy;
    return Health.unavailable;
  }

  static MaeDecision decide(
    MaeService service,
    Map<String, MaeProbeResult> results, {
    String? current,
  }) {
    final list = candidates(service, results);
    // تا سنجشی نباشد، تصمیمی گرفته نمی‌شود.
    if (list.every((c) => c.usable == null)) {
      return const MaeDecision.use(tunnelOutbound, FamilyPolicy.both, 0,
          'not tested on this network yet; the default path');
    }
    // سرویسی که همواره خروجی خارج می‌خواهد، از مسیر مستقیم نمی‌رود.
    if (service.hints.wantsForeign || service.hints.wantsBypass) {
      return _noDirect(list, service, current);
    }
    return RouteScorer.decide(
      hints: service.hints,
      candidates: list,
      current: current,
      fallbackRoute: tunnelOutbound,
    );
  }

  static MaeDecision _noDirect(
    List<Candidate> list,
    MaeService service,
    String? current,
  ) {
    final tunnel = list.firstWhere((c) => c.routeId == tunnelOutbound);
    if (tunnel.usable == false) {
      return const MaeDecision.block(
          'the service needs a foreign exit and the tunnel could not reach it');
    }
    return RouteScorer.decide(
      hints: service.hints,
      candidates: list.where((c) => c.kind != RouteKind.direct).toList(),
      current: current,
      fallbackRoute: tunnelOutbound,
    );
  }

  /// قاعده‌ها فقط برای سرویس‌هایی ساخته می‌شوند که واقعاً سنجیده شده‌اند؛
  /// تا سنجشی نباشد، رفتار برنامه همان رفتار پیش‌فرض می‌ماند.
  static List<Map<String, dynamic>> rulesFor(
    MaeRegistry registry,
    Map<String, MaeProbeResult> results,
  ) {
    final blocked = <MaeService>[];
    final direct = <MaeService>[];
    for (final service in registry.all) {
      final hasDirect =
          results.containsKey(MaeStore.key(service.id, MaeProbe.directRoute));
      final hasTunnel =
          results.containsKey(MaeStore.key(service.id, MaeProbe.tunnelRoute));
      if (!hasDirect && !hasTunnel) continue;

      final decision = decide(service, results);
      if (decision.blocked) {
        blocked.add(service);
        continue;
      }
      final plain = !service.hints.wantsForeign && !service.hints.wantsBypass;
      if (plain && decision.routeId == directOutbound) direct.add(service);
    }
    return MaeRules.build(blocked: blocked, direct: direct);
  }

  /// قاعده‌های MAE را به کانفیگ اضافه می‌کند، اگر کاربر آن را خواسته باشد.
  static Future<String> applyTo(String config) async {
    if (!await MaeStore.applyEnabled()) return config;
    final registry = await MaeRegistry.load();
    final results = await MaeStore.load();
    return MaeRules.inject(config, rulesFor(registry, results));
  }
}
