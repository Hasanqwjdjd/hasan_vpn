/// یک خروجی روی موتور: نشانی یک سرور که ترافیک از کشور دیگری بیرون می‌زند.
library;

class StudioExit {
  const StudioExit({
    required this.id,
    this.cc = 'ZZ',
    this.label = '',
    this.url = '',
    this.display = '',
    this.enabled = true,
    this.health = 'unknown',
    this.exitIp,
    this.exitCc,
    this.latencyMs,
    this.checkedAt,
  });

  final String id;
  final String cc;
  final String label;
  final String url;
  final String display;
  final bool enabled;
  final String health;
  final String? exitIp;
  final String? exitCc;
  final int? latencyMs;
  final int? checkedAt;

  static StudioExit? fromWire(Map<String, Object?> j) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final cc = (j['cc'] ?? '').toString();
    final exitCc = (j['exit_cc'] ?? '').toString();
    return StudioExit(
      id: id,
      cc: cc.length == 2 ? cc : 'ZZ',
      label: (j['label'] ?? '').toString(),
      url: (j['url'] ?? '').toString(),
      display: (j['display'] ?? '').toString(),
      enabled: j['enabled'] != false,
      health: (j['health'] ?? 'unknown').toString(),
      exitIp: (j['exit_ip'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['exit_ip'] as String?),
      exitCc: exitCc.length == 2 ? exitCc : null,
      latencyMs: (j['latency_ms'] as num?)?.toInt(),
      checkedAt: (j['checked_at'] as num?)?.toInt(),
    );
  }
}

class StudioExitAddResult {
  const StudioExitAddResult({
    this.added = const <String>[],
    this.rejected = const <String, String>{},
  });

  final List<String> added;
  final Map<String, String> rejected;
}
