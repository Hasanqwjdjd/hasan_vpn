import 'dart:math';

/// Scout — پورت `engines/scout` (بخش مدل، قاعده و امتیاز).
/// سؤال Scout: «روی اینترنت من، کدام راه برنامه واقعاً کار می‌کند و کدام بهتر است؟»
/// هر عدد اندازه‌گیری‌شده است؛ null یعنی «اندازه‌گیری نشد»، هرگز صفر.

enum ScoutStatus {
  waiting,
  checking,
  works,
  weak,
  failed,
  needsSetup,
  notInstalled,
  serviceDown,
  notApplicable,
  onDemand,
  cancelled,
  inconclusive,
  upcoming;

  bool get finished => this != waiting && this != checking;
  bool get healthy => this == works || this == weak;

  static ScoutStatus of(String? s) => ScoutStatus.values.firstWhere(
        (e) => e.name == s,
        orElse: () => ScoutStatus.inconclusive,
      );
}

/// تا کجا اثبات شده: دادهٔ واقعی رد شده، یا فقط سرور نشست را پذیرفته.
enum ScoutEvidence { data, handshake }

/// سه گونه هرگز با هم رتبه نمی‌گیرند.
enum ScoutKind { tunnel, unfilter, antisanction }

enum ScoutFam {
  v4('IPv4'),
  v6('IPv6'),
  auto('');

  final String label;
  const ScoutFam(this.label);

  static ScoutFam of(String? s) =>
      ScoutFam.values.firstWhere((e) => e.name == s, orElse: () => ScoutFam.auto);
}

enum ScoutTri {
  yes,
  no,
  unknown;

  static ScoutTri? of(String? s) {
    for (final t in ScoutTri.values) {
      if (t.name == s) return t;
    }
    return null;
  }
}

enum ScoutStep { preparing, connecting, measuring }

enum ScoutFamState {
  none,
  broken,
  works;

  static ScoutFamState? of(String? s) {
    for (final f in ScoutFamState.values) {
      if (f.name == s) return f;
    }
    return null;
  }
}

/// اعداد یک حالت. null یعنی اندازه‌گیری نشد.
class ScoutNumbers {
  final int? connectMs;
  final int? latencyMs;
  final int? latencyP95Ms;
  final int? stabilityOk;
  final int? stabilityTotal;
  final double? mbps;
  final int? speedBytes;
  final bool speedApprox;
  final ScoutTri filtered;
  final String? exitCountry;
  final bool speedAttempted;

  const ScoutNumbers({
    this.connectMs,
    this.latencyMs,
    this.latencyP95Ms,
    this.stabilityOk,
    this.stabilityTotal,
    this.mbps,
    this.speedBytes,
    this.speedApprox = false,
    this.filtered = ScoutTri.unknown,
    this.exitCountry,
    this.speedAttempted = false,
  });

  int? get jitterMs => (latencyMs != null && latencyP95Ms != null)
      ? max(0, latencyP95Ms! - latencyMs!)
      : null;

  double? get stabilityRate {
    if (stabilityOk == null || stabilityTotal == null || stabilityTotal! <= 0) {
      return null;
    }
    return stabilityOk! / stabilityTotal!;
  }

  Map<String, Object?> toJson() => {
        if (connectMs != null) 'c': connectMs,
        if (latencyMs != null) 'l': latencyMs,
        if (latencyP95Ms != null) 'l95': latencyP95Ms,
        if (stabilityOk != null) 'so': stabilityOk,
        if (stabilityTotal != null) 'st': stabilityTotal,
        if (mbps != null) 'm': mbps,
        if (speedBytes != null) 'sb': speedBytes,
        if (speedApprox) 'sa': true,
        if (speedAttempted) 'sd': true,
        'f': filtered.name,
        if (exitCountry != null) 'x': exitCountry,
      };

  static ScoutNumbers from(Map<String, Object?>? o) {
    if (o == null) return const ScoutNumbers();
    int? i(String k) => o[k] is int ? o[k] as int : null;
    double? d(String k) => o[k] is num ? (o[k] as num).toDouble() : null;
    return ScoutNumbers(
      connectMs: i('c'),
      latencyMs: i('l'),
      latencyP95Ms: i('l95'),
      stabilityOk: i('so'),
      stabilityTotal: i('st'),
      mbps: d('m'),
      speedBytes: i('sb'),
      speedApprox: o['sa'] == true,
      filtered: ScoutTri.of(o['f'] as String?) ?? ScoutTri.unknown,
      exitCountry: o['x'] as String?,
      speedAttempted: o['sd'] == true,
    );
  }
}

/// نتیجهٔ یک حالت از یک روش (یک تور با obfs4، یک پنل ابری، یک خانوادهٔ IP).
class ScoutVariant {
  final String id;
  final String label;
  final ScoutFam fam;
  final ScoutStatus status;
  final String? reason;
  final ScoutStep? failedAt;
  final ScoutNumbers numbers;
  final String? detail;
  final int at;
  final bool full;

  const ScoutVariant({
    required this.id,
    required this.label,
    this.fam = ScoutFam.auto,
    required this.status,
    this.reason,
    this.failedAt,
    this.numbers = const ScoutNumbers(),
    this.detail,
    this.at = 0,
    this.full = true,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'lb': label,
        'fa': fam.name,
        's': status.name,
        if (reason != null) 'r': reason,
        if (failedAt != null) 'fs': failedAt!.name,
        'n': numbers.toJson(),
        if (detail != null) 'd': detail,
        'at': at,
        if (!full) 'sw': true,
      };

  static ScoutStep? _stepOf(Object? name) {
    for (final s in ScoutStep.values) {
      if (s.name == name) return s;
    }
    return null;
  }

  static ScoutVariant from(Map<String, Object?> o) => ScoutVariant(
        id: (o['id'] ?? '') as String,
        label: (o['lb'] ?? '') as String,
        fam: ScoutFam.of(o['fa'] as String?),
        status: ScoutStatus.of(o['s'] as String?),
        reason: o['r'] as String?,
        failedAt: _stepOf(o['fs']),
        numbers: ScoutNumbers.from(o['n'] as Map<String, Object?>?),
        detail: o['d'] as String?,
        at: (o['at'] as num?)?.toInt() ?? 0,
        full: o['sw'] != true,
      );
}

/// جایگاه یک روش در یک اجرا.
class ScoutMethod {
  final String id;
  final ScoutStatus status;
  final String? reason;
  final ScoutStep? step;
  final String? stepNote;
  final List<ScoutVariant> variants;
  final int pending;
  final int updatedAt;

  const ScoutMethod({
    required this.id,
    this.status = ScoutStatus.waiting,
    this.reason,
    this.step,
    this.stepNote,
    this.variants = const [],
    this.pending = 0,
    this.updatedAt = 0,
  });

  ScoutVariant? get best => ScoutRules.representative(variants);

  Map<String, Object?> toJson() => {
        'id': id,
        's': status.name,
        if (reason != null) 'r': reason,
        'v': variants.map((v) => v.toJson()).toList(),
        if (pending > 0) 'p': pending,
        'u': updatedAt,
      };

  static ScoutMethod from(Map<String, Object?> o) => ScoutMethod(
        id: (o['id'] ?? '') as String,
        status: ScoutStatus.of(o['s'] as String?),
        reason: o['r'] as String?,
        variants: (o['v'] as List<Object?>? ?? const [])
            .map((e) => ScoutVariant.from(e as Map<String, Object?>))
            .toList(),
        pending: (o['p'] as num?)?.toInt() ?? 0,
        updatedAt: (o['u'] as num?)?.toInt() ?? 0,
      );
}

/// «اینترنت شما»: آنچه خط می‌تواند. null = اندازه‌گیری نشد؛ ScoutTri.unknown = اندازه‌گیری شد و معلوم نیست.
class ScoutLineFacts {
  final String? netType;
  final String? operator;
  final bool? metered;
  final bool? validated;
  final bool? captive;
  final bool? privateDns;
  final ScoutTri? intl;
  final ScoutTri? domestic;
  final ScoutFamState? v4;
  final ScoutFamState? v6;
  final int? v4Ms;
  final int? v6Ms;
  final int? tcpOk;
  final int? tcpTotal;
  final int? tcpMs;
  final ScoutTri? udp;
  final String? udpWhy;
  final ScoutTri? quic;
  final int? dnsMs;
  final ScoutTri? dnsTampered;
  final ScoutTri? doh;
  final int? tlsMs;
  final ScoutTri? sniFilter;
  final ScoutTri? http;
  final ScoutTri? httpTampered;
  final ScoutTri? https;
  final int? rttMs;
  final int? icmpMs;
  final double? jitterMs;
  final double? lossPct;
  final int? udpSamples;
  final double? mbpsStart;
  final double? mbpsEnd;
  final int? mtu;
  final bool mtuTried;
  final int? clockSkewS;
  final String? family;

  const ScoutLineFacts({
    this.netType,
    this.operator,
    this.metered,
    this.validated,
    this.captive,
    this.privateDns,
    this.intl,
    this.domestic,
    this.v4,
    this.v6,
    this.v4Ms,
    this.v6Ms,
    this.tcpOk,
    this.tcpTotal,
    this.tcpMs,
    this.udp,
    this.udpWhy,
    this.quic,
    this.dnsMs,
    this.dnsTampered,
    this.doh,
    this.tlsMs,
    this.sniFilter,
    this.http,
    this.httpTampered,
    this.https,
    this.rttMs,
    this.icmpMs,
    this.jitterMs,
    this.lossPct,
    this.udpSamples,
    this.mbpsStart,
    this.mbpsEnd,
    this.mtu,
    this.mtuTried = false,
    this.clockSkewS,
    this.family,
  });

  double? get mbps => mbpsStart ?? mbpsEnd;

  ScoutLineFacts copyWith({
    String? netType,
    ScoutTri? intl,
    ScoutTri? domestic,
    ScoutFamState? v4,
    ScoutFamState? v6,
    int? v4Ms,
    int? v6Ms,
    int? tcpOk,
    int? tcpTotal,
    int? tcpMs,
    ScoutTri? udp,
    String? udpWhy,
    ScoutTri? quic,
    int? dnsMs,
    ScoutTri? dnsTampered,
    ScoutTri? doh,
    int? tlsMs,
    ScoutTri? sniFilter,
    ScoutTri? http,
    ScoutTri? httpTampered,
    ScoutTri? https,
    int? rttMs,
    int? icmpMs,
    double? jitterMs,
    double? lossPct,
    int? udpSamples,
    double? mbpsStart,
    double? mbpsEnd,
    int? mtu,
    bool? mtuTried,
    int? clockSkewS,
    String? family,
  }) =>
      ScoutLineFacts(
        netType: netType ?? this.netType,
        operator: operator,
        metered: metered,
        validated: validated,
        captive: captive,
        privateDns: privateDns,
        intl: intl ?? this.intl,
        domestic: domestic ?? this.domestic,
        v4: v4 ?? this.v4,
        v6: v6 ?? this.v6,
        v4Ms: v4Ms ?? this.v4Ms,
        v6Ms: v6Ms ?? this.v6Ms,
        tcpOk: tcpOk ?? this.tcpOk,
        tcpTotal: tcpTotal ?? this.tcpTotal,
        tcpMs: tcpMs ?? this.tcpMs,
        udp: udp ?? this.udp,
        udpWhy: udpWhy ?? this.udpWhy,
        quic: quic ?? this.quic,
        dnsMs: dnsMs ?? this.dnsMs,
        dnsTampered: dnsTampered ?? this.dnsTampered,
        doh: doh ?? this.doh,
        tlsMs: tlsMs ?? this.tlsMs,
        sniFilter: sniFilter ?? this.sniFilter,
        http: http ?? this.http,
        httpTampered: httpTampered ?? this.httpTampered,
        https: https ?? this.https,
        rttMs: rttMs ?? this.rttMs,
        icmpMs: icmpMs ?? this.icmpMs,
        jitterMs: jitterMs ?? this.jitterMs,
        lossPct: lossPct ?? this.lossPct,
        udpSamples: udpSamples ?? this.udpSamples,
        mbpsStart: mbpsStart ?? this.mbpsStart,
        mbpsEnd: mbpsEnd ?? this.mbpsEnd,
        mtu: mtu ?? this.mtu,
        mtuTried: mtuTried ?? this.mtuTried,
        clockSkewS: clockSkewS ?? this.clockSkewS,
        family: family ?? this.family,
      );

  Map<String, Object?> toJson() => {
        if (netType != null) 'nt': netType,
        if (operator != null) 'op': operator,
        if (metered != null) 'me': metered,
        if (validated != null) 'va': validated,
        if (captive != null) 'ca': captive,
        if (privateDns != null) 'pd': privateDns,
        if (intl != null) 'in': intl!.name,
        if (domestic != null) 'do': domestic!.name,
        if (v4 != null) 'v4': v4!.name,
        if (v6 != null) 'v6': v6!.name,
        if (v4Ms != null) 'v4m': v4Ms,
        if (v6Ms != null) 'v6m': v6Ms,
        if (tcpOk != null) 'to': tcpOk,
        if (tcpTotal != null) 'tt': tcpTotal,
        if (tcpMs != null) 'tm': tcpMs,
        if (udp != null) 'u': udp!.name,
        if (udpWhy != null) 'uw': udpWhy,
        if (quic != null) 'q': quic!.name,
        if (dnsMs != null) 'dm': dnsMs,
        if (dnsTampered != null) 'dt': dnsTampered!.name,
        if (doh != null) 'dh': doh!.name,
        if (tlsMs != null) 'tl': tlsMs,
        if (sniFilter != null) 'sf': sniFilter!.name,
        if (http != null) 'h': http!.name,
        if (httpTampered != null) 'ht': httpTampered!.name,
        if (https != null) 'hs': https!.name,
        if (rttMs != null) 'r': rttMs,
        if (icmpMs != null) 'ic': icmpMs,
        if (jitterMs != null) 'j': jitterMs,
        if (lossPct != null) 'lo': lossPct,
        if (udpSamples != null) 'us': udpSamples,
        if (mbpsStart != null) 'ms': mbpsStart,
        if (mbpsEnd != null) 'mE': mbpsEnd,
        if (mtu != null) 'mt': mtu,
        if (mtuTried) 'mtt': true,
        if (clockSkewS != null) 'cs': clockSkewS,
        if (family != null) 'fm': family,
      };

  static ScoutLineFacts from(Map<String, Object?>? o) {
    if (o == null) return const ScoutLineFacts();
    bool? b(String k) => o[k] is bool ? o[k] as bool : null;
    int? i(String k) => o[k] is num ? (o[k] as num).toInt() : null;
    double? d(String k) => o[k] is num ? (o[k] as num).toDouble() : null;
    return ScoutLineFacts(
      netType: o['nt'] as String?,
      operator: o['op'] as String?,
      metered: b('me'),
      validated: b('va'),
      captive: b('ca'),
      privateDns: b('pd'),
      intl: ScoutTri.of(o['in'] as String?),
      domestic: ScoutTri.of(o['do'] as String?),
      v4: ScoutFamState.of(o['v4'] as String?),
      v6: ScoutFamState.of(o['v6'] as String?),
      v4Ms: i('v4m'),
      v6Ms: i('v6m'),
      tcpOk: i('to'),
      tcpTotal: i('tt'),
      tcpMs: i('tm'),
      udp: ScoutTri.of(o['u'] as String?),
      udpWhy: o['uw'] as String?,
      quic: ScoutTri.of(o['q'] as String?),
      dnsMs: i('dm'),
      dnsTampered: ScoutTri.of(o['dt'] as String?),
      doh: ScoutTri.of(o['dh'] as String?),
      tlsMs: i('tl'),
      sniFilter: ScoutTri.of(o['sf'] as String?),
      http: ScoutTri.of(o['h'] as String?),
      httpTampered: ScoutTri.of(o['ht'] as String?),
      https: ScoutTri.of(o['hs'] as String?),
      rttMs: i('r'),
      icmpMs: i('ic'),
      jitterMs: d('j'),
      lossPct: d('lo'),
      udpSamples: i('us'),
      mbpsStart: d('ms'),
      mbpsEnd: d('mE'),
      mtu: i('mt'),
      mtuTried: o['mtt'] == true,
      clockSkewS: i('cs'),
      family: o['fm'] as String?,
    );
  }
}

/// قاعده‌هایی که اندازه‌گیری را به سخن تبدیل می‌کنند. خالص، پس آزمون‌پذیر.
class ScoutRules {
  static int rank(ScoutStatus s) => const [
        ScoutStatus.works,
        ScoutStatus.weak,
        ScoutStatus.checking,
        ScoutStatus.waiting,
        ScoutStatus.cancelled,
        ScoutStatus.inconclusive,
        ScoutStatus.serviceDown,
        ScoutStatus.failed,
        ScoutStatus.onDemand,
        ScoutStatus.needsSetup,
        ScoutStatus.notInstalled,
        ScoutStatus.notApplicable,
        ScoutStatus.upcoming,
      ].indexOf(s);

  /// یک حالت سالم برای «کار می‌کند» کافی است.
  static ScoutStatus aggregate(List<ScoutVariant> variants, int pending) {
    final statuses = variants.map((v) => v.status).toList();
    if (statuses.contains(ScoutStatus.works)) return ScoutStatus.works;
    if (statuses.contains(ScoutStatus.weak)) return ScoutStatus.weak;
    if (pending > 0 || statuses.isEmpty) return ScoutStatus.waiting;
    statuses.sort((a, b) => rank(a).compareTo(rank(b)));
    return statuses.first;
  }

  /// خروجی کامل و سالم اول؛ توان پیش از تأخیر.
  static ScoutVariant? representative(List<ScoutVariant> variants) {
    if (variants.isEmpty) return null;
    final sorted = [...variants]..sort((a, b) {
        final r = rank(a.status).compareTo(rank(b.status));
        if (r != 0) return r;
        final f = (a.full ? 0 : 1).compareTo(b.full ? 0 : 1);
        if (f != 0) return f;
        final m = (b.numbers.mbps ?? -1).compareTo(a.numbers.mbps ?? -1);
        if (m != 0) return m;
        final l = (a.numbers.latencyMs ?? 1 << 62)
            .compareTo(b.numbers.latencyMs ?? 1 << 62);
        if (l != 0) return l;
        return b.at.compareTo(a.at);
      });
    return sorted.first;
  }

  static List<ScoutVariant> pendingVariants(
          List<ScoutVariant> variants, Set<String> done) =>
      variants.where((v) => !done.contains(v.id)).toList();
}

/// یک آزمون مستقل UDP: یک سرور و پورت، چند بار پرسیده شد و چند پاسخ معتبر آمد.
class ScoutUdpProbe {
  final String target;
  final int port;
  final int attempts;
  final int valid;
  const ScoutUdpProbe(
      {required this.target,
      required this.port,
      required this.attempts,
      required this.valid});
}

enum ScoutUdpWhy { answered, tcpDown, allSilent, notEnough }

class ScoutUdpVerdict {
  final ScoutTri udp;
  final ScoutUdpWhy why;
  final List<String> answeredBy;
  const ScoutUdpVerdict(this.udp, this.why,
      [this.answeredBy = const <String>[]]);
}

/// قاعدهٔ سخت: OPEN با یک پاسخ معتبر از بیرون. CLOSED فقط با سه آزمون مستقل و سکوت کامل.
ScoutUdpVerdict scoutJudgeUdp(List<ScoutUdpProbe> probes, bool tcpWorks) {
  final answered = probes.where((p) => p.valid > 0).toList();
  if (answered.isNotEmpty) {
    return ScoutUdpVerdict(
        ScoutTri.yes, ScoutUdpWhy.answered, answered.map((p) => p.target).toSet().toList());
  }
  if (!tcpWorks) return const ScoutUdpVerdict(ScoutTri.unknown, ScoutUdpWhy.tcpDown);
  final solid = probes.where((p) => p.attempts >= 2).toList();
  final independent = solid.map((p) => '${p.target}:${p.port}').toSet();
  final hosts = solid.map((p) => p.target).toSet().length;
  final ports = solid.map((p) => p.port).toSet().length;
  if (independent.length >= 3 && hosts >= 2 && ports >= 2) {
    return const ScoutUdpVerdict(ScoutTri.no, ScoutUdpWhy.allSilent);
  }
  return const ScoutUdpVerdict(ScoutTri.unknown, ScoutUdpWhy.notEnough);
}

/// چرا روشی که داده رد کرده باز هم «ضعیف» است.
enum ScoutWeak { noFiltered, iranExit, unstable, slowResponse, slowSpeed }

class ScoutGates {
  static const double stability = 0.80;
  static const int latencyMs = 3000;
  static const double mbps = 0.3;

  static ScoutWeak? weakness(ScoutKind kind, ScoutNumbers n,
      {bool requireForeignExit = true}) {
    if (kind != ScoutKind.antisanction && n.filtered == ScoutTri.no) {
      return ScoutWeak.noFiltered;
    }
    if (requireForeignExit &&
        kind != ScoutKind.unfilter &&
        (n.exitCountry ?? '').toUpperCase() == 'IR') {
      return ScoutWeak.iranExit;
    }
    if ((n.stabilityRate ?? 1.0) < stability) return ScoutWeak.unstable;
    if ((n.latencyMs ?? 0) > latencyMs) return ScoutWeak.slowResponse;
    if (n.mbps != null && n.mbps! < mbps) return ScoutWeak.slowSpeed;
    return null;
  }
}

/// رتبه‌بندی. هر بخش نسبت به بهترین همان اجرا و همان گونه است و با میانگین هندسی وزنی جمع می‌شود.
class ScoutScore {
  static const String latency = 'latency';
  static const String speed = 'speed';
  static const String stability = 'stability';
  static const String connect = 'connect';
  static const String family = 'family';

  static const Map<String, double> weights = {
    latency: 0.30,
    speed: 0.25,
    stability: 0.30,
    connect: 0.10,
    family: 0.05,
  };

  /// کار کردن در اجراهای پیشین همین شبکه: حداکثر این قدر اضافه.
  static const double trustMax = 0.03;

  static double _clamp(double v) => v.clamp(0.01, 1.0);

  static List<ScoutScoreResult> score(List<ScoutScoreInput> inputs) {
    if (inputs.isEmpty) return const [];
    int? bestLatency;
    double? bestSpeed;
    double? bestStability;
    int? bestConnect;
    for (final i in inputs) {
      final l = i.latencyMs;
      if (l != null && l > 0 && (bestLatency == null || l < bestLatency)) {
        bestLatency = l;
      }
      final s = i.mbps;
      if (s != null && s > 0 && (bestSpeed == null || s > bestSpeed)) {
        bestSpeed = s;
      }
      final st = i.stability;
      if (st != null && st > 0 && (bestStability == null || st > bestStability)) {
        bestStability = st;
      }
      final c = i.connectMs;
      if (c != null && c > 0 && (bestConnect == null || c < bestConnect)) {
        bestConnect = c;
      }
    }
    final results = <ScoutScoreResult>[];
    for (final i in inputs) {
      final parts = <String, double>{};
      if (bestLatency != null && i.latencyMs != null) {
        parts[latency] = _clamp(bestLatency / max(1, i.latencyMs!));
      }
      if (bestSpeed != null && i.mbps != null) {
        parts[speed] = _clamp(i.mbps! / bestSpeed);
      }
      if (bestStability != null && i.stability != null) {
        final v = _clamp(i.stability! / bestStability);
        parts[stability] = _clamp(v * v);
      }
      if (bestConnect != null && i.connectMs != null) {
        parts[connect] = _clamp(bestConnect / max(1, i.connectMs!));
      }
      if (i.famFit != null) parts[family] = _clamp(i.famFit!);
      final weightSum = parts.keys.fold<double>(0, (a, k) => a + weights[k]!);
      final geometric = weightSum <= 0
          ? 0.0
          : exp(parts.entries
                  .fold<double>(0, (a, e) => a + weights[e.key]! * log(e.value)) /
              weightSum);
      final trust = i.historyRuns > 0
          ? trustMax * i.historyOk / i.historyRuns
          : 0.0;
      results.add(ScoutScoreResult(
          i.id, 100.0 * min(1.0, geometric * (1 + trust)), parts));
    }
    results.sort((a, b) {
      final r = b.total.compareTo(a.total);
      if (r != 0) return r;
      final la = inputs.firstWhere((i) => i.id == a.id).latencyMs ?? (1 << 62);
      final lb = inputs.firstWhere((i) => i.id == b.id).latencyMs ?? (1 << 62);
      return la.compareTo(lb);
    });
    return results;
  }
}

class ScoutScoreInput {
  final String id;
  final int? latencyMs;
  final double? mbps;
  final double? stability;
  final int? connectMs;
  final double? famFit;
  final int historyOk;
  final int historyRuns;

  const ScoutScoreInput({
    required this.id,
    this.latencyMs,
    this.mbps,
    this.stability,
    this.connectMs,
    this.famFit,
    this.historyOk = 0,
    this.historyRuns = 0,
  });
}

class ScoutScoreResult {
  final String id;
  final double total;
  final Map<String, double> parts;
  const ScoutScoreResult(this.id, this.total, this.parts);
}
