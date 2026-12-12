import 'dart:async';

import '../models/server.dart';
import 'geph_service.dart';
import 'lantern_service.dart';
import 'psiphon_service.dart';
import 'scout_rules.dart';
import 'socks_probe.dart';
import 'tor_service.dart';
import 'v2ray_engine.dart';
import 'warp_masque_service.dart';

/// موتورهایی که Scout می‌تواند خودش بالا بیاورد و از داخلشان داده بفرستد.
enum ScoutEngine { tor, warpMasque, lantern, geph, psiphon }

String scoutEngineLabel(ScoutEngine e) => switch (e) {
      ScoutEngine.tor => 'Tor',
      ScoutEngine.warpMasque => 'WARP MASQUE',
      ScoutEngine.lantern => 'Lantern',
      ScoutEngine.geph => 'Geph',
      ScoutEngine.psiphon => 'Psiphon',
    };

const List<ScoutEngine> kScoutEngines = ScoutEngine.values;

/// نتیجهٔ یک موتور را از شماره‌های خام می‌سازد. جدا از شبکه است تا تست شود.
ScoutVariant scoutEngineVariant({
  required ScoutEngine engine,
  required int startMs,
  required int port,
  ProbeResult? probe,
  String? startError,
  int samples = 3,
}) {
  final label = scoutEngineLabel(engine);
  final status = probe;
  final numbers = ScoutNumbers(
    connectMs: startMs,
    latencyMs: status?.ms,
    latencyP95Ms:
        status?.ms == null ? null : status!.ms! + (status.jitter ?? 0),
    stabilityOk: status?.ok == true ? samples : 0,
    stabilityTotal: samples,
    speedAttempted: false,
  );

  if (port <= 0 || status == null) {
    return ScoutVariant(
      id: engine.name,
      label: label,
      status: ScoutStatus.failed,
      reason: startError ?? 'no SOCKS port',
      numbers: numbers,
    );
  }
  if (!status.ok) {
    return ScoutVariant(
      id: engine.name,
      label: label,
      status: ScoutStatus.failed,
      reason: status.error ?? 'no data',
      numbers: numbers,
    );
  }

  final weak = ScoutGates.weakness(ScoutKind.tunnel, numbers);
  return ScoutVariant(
    id: engine.name,
    label: label,
    status: weak == null ? ScoutStatus.works : ScoutStatus.weak,
    reason: weak?.name,
    detail: 'socks :$port',
    numbers: numbers,
  );
}

/// یک موتور را بالا می‌آورد، از داخل پورت SOCKS آن درخواست می‌فرستد و
/// بعد خاموشش می‌کند. [timeout] فقط برای بالا آمدن موتور است.
Future<ScoutVariant> scoutTestEngine(
  ScoutEngine engine, {
  Duration timeout = const Duration(seconds: 100),
  int samples = 3,
  VpnServer? psiphonServer,
}) async {
  final watch = Stopwatch()..start();
  var port = 0;
  String? error;

  try {
    switch (engine) {
      case ScoutEngine.tor:
        final r = await TorService.start().timeout(timeout);
        if (r['ok'] == true) {
          port = (r['socksPort'] as num?)?.toInt() ?? 0;
        } else {
          error = (r['error'] ?? 'tor did not start').toString();
        }
        if (port <= 0) {
          final st = await TorService.status();
          if (st['running'] == true) {
            port = (st['socksPort'] as num?)?.toInt() ?? 0;
          }
        }
      case ScoutEngine.warpMasque:
        final ok = await WarpMasqueService.start().timeout(timeout);
        if (ok) {
          port = WarpMasqueService.socksPort;
        } else {
          error = WarpMasqueService.lastError ?? 'masque did not start';
        }
      case ScoutEngine.lantern:
        final ok = await LanternServiceDart.connect().timeout(timeout);
        if (ok) {
          port = LanternServiceDart.port;
        } else {
          error = LanternServiceDart.lastError ?? 'lantern did not start';
        }
      case ScoutEngine.geph:
        final ok = await GephServiceDart.connect().timeout(timeout);
        if (ok) {
          port = GephServiceDart.socksPort;
        } else {
          error = GephServiceDart.lastError ?? 'geph did not start';
        }
      case ScoutEngine.psiphon:
        if (psiphonServer == null) {
          error = 'no Psiphon config';
          break;
        }
        final ok = await PsiphonService.connect(psiphonServer).timeout(timeout);
        if (ok) {
          port = V2RayEngine.localSocksPort;
        } else {
          error = PsiphonService.lastError ?? 'psiphon did not start';
        }
    }
  } on TimeoutException {
    error = 'start timeout';
  } catch (e) {
    error = e.toString();
  }

  final startMs = watch.elapsedMilliseconds;
  ProbeResult? probe;
  if (port > 0) {
    probe = await SocksProbe.measure(port: port, samples: samples);
    await _stop(engine);
  }

  return scoutEngineVariant(
    engine: engine,
    startMs: startMs,
    port: port,
    probe: probe,
    startError: error,
    samples: samples,
  );
}

/// موتورها را یکی‌یکی تست می‌کند و بعد از هر کدام نتیجه را می‌دهد.
Stream<ScoutVariant> scoutTestEngines({
  List<ScoutEngine> engines = kScoutEngines,
  Duration timeout = const Duration(seconds: 100),
  int samples = 3,
  VpnServer? psiphonServer,
}) async* {
  for (final e in engines) {
    yield await scoutTestEngine(
      e,
      timeout: timeout,
      samples: samples,
      psiphonServer: psiphonServer,
    );
  }
}

Future<void> _stop(ScoutEngine engine) async {
  try {
    switch (engine) {
      case ScoutEngine.tor:
        await TorService.stop();
      case ScoutEngine.warpMasque:
        await WarpMasqueService.stop();
      case ScoutEngine.lantern:
        await LanternServiceDart.stop();
      case ScoutEngine.geph:
        await GephServiceDart.stop();
      case ScoutEngine.psiphon:
        await PsiphonService.stop();
    }
  } catch (_) {}
}
