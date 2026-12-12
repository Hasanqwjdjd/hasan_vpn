import '../models/server.dart';
import 'scout_rules.dart';
import 'socks_probe.dart';
import 'v2ray_engine.dart';

/// Scout — گام ۲، بخش کانفیگ‌ها: کانفیگ‌های ذخیره‌شدهٔ کاربر با همان مسیر
/// تست برنامه آزموده و امتیاز می‌شوند.
///
/// آزمون هر سرور با `ServerRepository.testOne` انجام می‌شود؛ پس همان
/// پینگ و همان وضعیتی را می‌دهد که صفحهٔ کانفیگ‌ها می‌دهد.
class ScoutConfigRow {
  final String id;
  final String label;
  final String protocol;
  final int? ping;

  const ScoutConfigRow({
    required this.id,
    required this.label,
    required this.protocol,
    this.ping,
  });
}

/// پینگ را به یک نتیجهٔ Scout تبدیل می‌کند. null یعنی «اندازه‌گیری نشد».
List<ScoutVariant> scoutVariantsFromPings(List<ScoutConfigRow> rows) => rows
    .map((row) => ScoutVariant(
          id: row.id,
          label: row.label,
          status: row.ping == null
              ? ScoutStatus.inconclusive
              : (row.ping! > 0 ? ScoutStatus.works : ScoutStatus.failed),
          numbers: ScoutNumbers(latencyMs: row.ping),
          detail: row.protocol,
        ))
    .toList();

/// رتبهٔ کانفیگ‌ها بر پایهٔ تأخیر. کانفیگی که پاسخ نداد امتیاز نمی‌گیرد.
List<ScoutScoreResult> scoutScoreConfigs(List<ScoutVariant> variants) {
  final healthy = variants.where((v) => v.status.healthy).toList();
  if (healthy.isEmpty) return const [];
  return ScoutScore.score(healthy
      .map((v) => ScoutScoreInput(id: v.id, latencyMs: v.numbers.latencyMs))
      .toList());
}

/// سنجش روشی که همین حالا وصل است: دادهٔ واقعی از داخل تونل.
/// پورت SOCKS هسته استفاده می‌شود؛ اگر تونلی نباشد null برمی‌گردد.
Future<ScoutVariant?> scoutMeasureActive({int samples = 3}) async {
  if (!V2RayEngine.isConnected) return null;
  final port = V2RayEngine.localSocksPort;
  if (port <= 0) return null;
  final active = V2RayEngine.current;
  final watch = Stopwatch()..start();
  final probe = await SocksProbe.measure(port: port, samples: samples);
  final connectMs = watch.elapsedMilliseconds;
  final latency = probe.ms;
  final numbers = ScoutNumbers(
    connectMs: connectMs,
    latencyMs: latency,
    latencyP95Ms: latency == null ? null : latency + (probe.jitter ?? 0),
    stabilityOk: probe.ok ? samples : 0,
    stabilityTotal: samples,
    speedAttempted: false,
  );
  if (!probe.ok) {
    return ScoutVariant(
      id: active?.id ?? 'active',
      label: active?.displayName ?? 'VPN',
      status: ScoutStatus.failed,
      reason: probe.error,
      numbers: numbers,
    );
  }
  final weak = ScoutGates.weakness(ScoutKind.tunnel, numbers);
  return ScoutVariant(
    id: active?.id ?? 'active',
    label: active?.displayName ?? 'VPN',
    status: weak == null ? ScoutStatus.works : ScoutStatus.weak,
    reason: weak?.name,
    detail: active?.protocol.name,
    numbers: numbers,
  );
}

/// کانفیگ‌های مخزن را به ردیف‌های Scout تبدیل می‌کند: هر سرور یک حالت.
List<ScoutConfigRow> scoutRowsFromServers(List<VpnServer> servers,
    {int limit = 30}) {
  final rows = <ScoutConfigRow>[];
  for (final server in servers) {
    if (rows.length >= limit) break;
    if (server.shareLink.isEmpty) continue;
    rows.add(ScoutConfigRow(
      id: server.id,
      label: server.displayName,
      protocol: server.protocol.name,
      ping: server.ping,
    ));
  }
  return rows;
}
