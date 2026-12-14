import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/mae_service.dart';

/// نتیجهٔ یک سنجش واقعی: آیا این سرویس از این مسیر جواب می‌دهد؟
enum MaeVerdict {
  /// جواب درست آمد.
  ok,

  /// جواب آمد ولی خود سرویس می‌گوید «در کشور شما نیست».
  geoBlocked,

  /// هیچ جوابی نیامد: قطع، ریست، یا بی‌پاسخ.
  unreachable,

  /// جواب آمد ولی آن‌چیزی نبود که می‌شناسیم.
  error,
}

extension MaeVerdictLabel on MaeVerdict {
  bool get isOk => this == MaeVerdict.ok;
}

/// یک سنجش، برای یک سرویس روی یک مسیر.
class MaeProbeResult {
  const MaeProbeResult({
    required this.serviceId,
    required this.route,
    required this.verdict,
    this.status,
    this.ms,
    this.successes = 0,
    this.failures = 0,
    this.at = 0,
    this.note,
  });

  /// شناسهٔ سرویس در فهرست MAE.
  final String serviceId;

  /// `direct` یا `tunnel`.
  final String route;

  final MaeVerdict verdict;
  final int? status;
  final int? ms;
  final int successes;
  final int failures;
  final int at;
  final String? note;

  bool get ok => verdict == MaeVerdict.ok;

  MaeProbeResult copyWith({
    String? route,
    MaeVerdict? verdict,
    int? status,
    int? ms,
    int? successes,
    int? failures,
    int? at,
    String? note,
  }) =>
      MaeProbeResult(
        serviceId: serviceId,
        route: route ?? this.route,
        verdict: verdict ?? this.verdict,
        status: status ?? this.status,
        ms: ms ?? this.ms,
        successes: successes ?? this.successes,
        failures: failures ?? this.failures,
        at: at ?? this.at,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'serviceId': serviceId,
        'route': route,
        'verdict': verdict.name,
        'status': status,
        'ms': ms,
        'successes': successes,
        'failures': failures,
        'at': at,
        if (note != null) 'note': note,
      };

  factory MaeProbeResult.fromJson(Map<String, dynamic> json) => MaeProbeResult(
        serviceId: json['serviceId'] as String? ?? '',
        route: json['route'] as String? ?? 'direct',
        verdict: MaeVerdict.values.firstWhere(
          (v) => v.name == json['verdict'],
          orElse: () => MaeVerdict.error,
        ),
        status: (json['status'] as num?)?.toInt(),
        ms: (json['ms'] as num?)?.toInt(),
        successes: (json['successes'] as num?)?.toInt() ?? 0,
        failures: (json['failures'] as num?)?.toInt() ?? 0,
        at: (json['at'] as num?)?.toInt() ?? 0,
        note: json['note'] as String?,
      );

  /// نتیجهٔ تازه را روی نتیجهٔ قبلی می‌گذارد: شمارش جمع، تأخیر میانگین متحرک.
  MaeProbeResult merge(MaeProbeResult older) => MaeProbeResult(
        serviceId: serviceId,
        route: route,
        verdict: verdict,
        status: status,
        ms: ok && older.ms != null && ms != null
            ? (older.ms! * 0.7 + ms! * 0.3).round()
            : ms,
        successes: older.successes + successes,
        failures: older.failures + failures,
        at: at > older.at ? at : older.at,
        note: note ?? older.note,
      );
}

/// سنجش واقعی سرویس‌های MAE.
///
/// - مسیر مستقیم: از این گوشی با TLS به خود سرویس، تا امضای «کشور شما» هم
///   دیده شود.
/// - مسیر تونل: از پورت SOCKS محلی، فقط بازشدن مسیر TCP تا سرویس
///   (`CONNECT`). این می‌گوید خروجی تونل به آن سرویس می‌رسد یا نه. چون
///   TLS روی SOCKS در Dart ساده نیست، محتوای صفحه از تونل خوانده نمی‌شود.
class MaeProbe {
  MaeProbe._();

  static const String directRoute = 'direct';
  static const String tunnelRoute = 'tunnel';
  static const int _bodyCap = 65536;

  /// همهٔ [services] را می‌سنجد. [socksPort] اگر صفر باشد، مسیر تونل سنجیده
  /// نمی‌شود. [limit] صفر یعنی همه.
  static Future<List<MaeProbeResult>> runAll(
    List<MaeService> services, {
    int socksPort = 0,
    int limit = 0,
    int parallel = 4,
    Duration timeout = const Duration(seconds: 8),
    void Function(MaeProbeResult result)? onResult,
  }) async {
    final queue = <MaeService>[
      for (final s in services)
        if (s.probes.isNotEmpty || s.domains.isNotEmpty) s,
    ];
    if (limit > 0 && queue.length > limit) queue.removeRange(limit, queue.length);

    final out = <MaeProbeResult>[];
    var index = 0;

    Future<void> worker() async {
      while (index < queue.length) {
        final service = queue[index++];
        final direct = await run(service, timeout: timeout);
        out.add(direct);
        onResult?.call(direct);
        if (socksPort > 0) {
          final tunnel =
              await probeTunnel(service, socksPort: socksPort, timeout: timeout);
          out.add(tunnel);
          onResult?.call(tunnel);
        }
      }
    }

    final workers = <Future<void>>[
      for (var i = 0; i < parallel; i++) worker(),
    ];
    await Future.wait(workers);
    return out;
  }

  /// سنجش کامل یک سرویس از مسیر مستقیم (TLS).
  static Future<MaeProbeResult> run(
    MaeService service, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final specs = service.probes.isNotEmpty
        ? service.probes
        : <ProbeSpec>[
            if (service.domains.isNotEmpty)
              ProbeSpec(url: 'https://${service.domains.first}/'),
          ];
    if (specs.isEmpty) {
      return MaeProbeResult(
        serviceId: service.id,
        route: directRoute,
        verdict: MaeVerdict.error,
        note: 'no probe target',
        failures: 1,
        at: _now(),
      );
    }

    MaeProbeResult? best;
    for (final spec in specs) {
      final result = await _attempt(service.id, spec, timeout);
      if (result.ok) return result;
      if (best == null || result.verdict == MaeVerdict.geoBlocked) best = result;
    }
    return best!;
  }

  /// سنجش مسیر تونل: بازشدن مسیر TCP تا سرویس از SOCKS محلی.
  static Future<MaeProbeResult> probeTunnel(
    MaeService service, {
    required int socksPort,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final host = _hostOf(service);
    if (host == null) {
      return MaeProbeResult(
        serviceId: service.id,
        route: tunnelRoute,
        verdict: MaeVerdict.error,
        note: 'no probe target',
        failures: 1,
        at: _now(),
      );
    }
    final watch = Stopwatch()..start();
    try {
      final socket = await _socksConnect(socksPort, host, 443, timeout);
      socket.destroy();
      return MaeProbeResult(
        serviceId: service.id,
        route: tunnelRoute,
        verdict: MaeVerdict.ok,
        ms: watch.elapsedMilliseconds,
        successes: 1,
        at: _now(),
        note: 'tcp via tunnel',
      );
    } on TimeoutException {
      return MaeProbeResult(
        serviceId: service.id,
        route: tunnelRoute,
        verdict: MaeVerdict.unreachable,
        failures: 1,
        at: _now(),
        note: 'timeout',
      );
    } catch (error) {
      return MaeProbeResult(
        serviceId: service.id,
        route: tunnelRoute,
        verdict: MaeVerdict.unreachable,
        failures: 1,
        at: _now(),
        note: error.toString(),
      );
    }
  }

  /// آیا جواب سرویس همان چیزی است که می‌شناسیم؟
  static MaeVerdict classify(int status, String body, ProbeSpec spec) {
    final low = body.toLowerCase();
    for (final signature in spec.geoSignatures) {
      if (signature.isNotEmpty && low.contains(signature.toLowerCase())) {
        return MaeVerdict.geoBlocked;
      }
    }
    if (spec.okSignatures.isNotEmpty) {
      final matched = spec.okSignatures
          .any((s) => s.isNotEmpty && low.contains(s.toLowerCase()));
      if (matched) return MaeVerdict.ok;
      // صفحه آمد ولی نشانهٔ آشنا نداشت: نمی‌گویم سالم است.
      if (status >= 200 && status < 300) return MaeVerdict.error;
    }
    if (status >= 200 && status < 400) return MaeVerdict.ok;
    return MaeVerdict.error;
  }

  // ------------------------------------------------------------ internals

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static String? _hostOf(MaeService service) {
    if (service.probes.isNotEmpty) {
      final host = Uri.tryParse(service.probes.first.url)?.host;
      if (host != null && host.isNotEmpty) return host;
    }
    return service.domains.isNotEmpty ? service.domains.first : null;
  }

  static Future<MaeProbeResult> _attempt(
    String serviceId,
    ProbeSpec spec,
    Duration timeout,
  ) async {
    final uri = Uri.tryParse(spec.url);
    if (uri == null || uri.host.isEmpty) {
      return MaeProbeResult(
        serviceId: serviceId,
        route: directRoute,
        verdict: MaeVerdict.error,
        note: 'bad probe url',
        failures: 1,
        at: _now(),
      );
    }
    final tls = uri.scheme != 'http';
    final port = uri.hasPort ? uri.port : (tls ? 443 : 80);
    final path = uri.path.isEmpty ? '/' : uri.path;
    final query = uri.hasQuery ? '?${uri.query}' : '';

    Socket? socket;
    _Reader? reader;
    final watch = Stopwatch()..start();
    try {
      final raw = await Socket.connect(uri.host, port,
          timeout: const Duration(seconds: 6));
      if (tls) {
        try {
          socket = await SecureSocket.secure(
            raw,
            host: uri.host,
            onBadCertificate: (_) => true,
          ).timeout(timeout);
        } catch (_) {
          raw.destroy();
          rethrow;
        }
      } else {
        socket = raw;
      }
      socket.setOption(SocketOption.tcpNoDelay, true);
      reader = _Reader(socket);
      final request = 'GET $path$query HTTP/1.1\r\n'
          'Host: ${uri.host}\r\n'
          'User-Agent: Mozilla/5.0 (Linux; Android 14) HasanVPN/MAE\r\n'
          'Accept: */*\r\n'
          'Accept-Language: en-US,en;q=0.8\r\n'
          'Connection: close\r\n'
          '\r\n';
      socket.add(ascii.encode(request));

      final head = await reader.readHead(timeout);
      final status = _statusOf(head);
      final want = spec.readBytes > 0 ? spec.readBytes : 2048;
      final body = await reader.readBody(want > _bodyCap ? _bodyCap : want, timeout);
      final verdict = classify(status, body, spec);
      return MaeProbeResult(
        serviceId: serviceId,
        route: directRoute,
        verdict: verdict,
        status: status,
        ms: watch.elapsedMilliseconds,
        successes: verdict == MaeVerdict.ok ? 1 : 0,
        failures: verdict == MaeVerdict.ok ? 0 : 1,
        at: _now(),
      );
    } on TimeoutException {
      return MaeProbeResult(
        serviceId: serviceId,
        route: directRoute,
        verdict: MaeVerdict.unreachable,
        failures: 1,
        at: _now(),
        note: 'timeout',
      );
    } catch (error) {
      return MaeProbeResult(
        serviceId: serviceId,
        route: directRoute,
        verdict: MaeVerdict.unreachable,
        failures: 1,
        at: _now(),
        note: error.toString(),
      );
    } finally {
      await reader?.close();
      socket?.destroy();
    }
  }

  static int _statusOf(String head) {
    final line = head.split('\r\n').first;
    final parts = line.split(' ');
    if (parts.length < 2) return 0;
    return int.tryParse(parts[1]) ?? 0;
  }

  /// SOCKS5 بدون احراز هویت؛ فقط تا بازشدن مسیر.
  static Future<Socket> _socksConnect(
    int socksPort,
    String host,
    int port,
    Duration timeout,
  ) async {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      socksPort,
      timeout: const Duration(seconds: 3),
    );
    final reader = _Reader(socket);
    try {
      socket.add(const <int>[0x05, 0x01, 0x00]);
      final greeting = await reader.readExactly(2, timeout);
      if (greeting[0] != 0x05 || greeting[1] != 0x00) {
        throw const SocketException('socks5 greeting rejected');
      }
      final hostBytes = utf8.encode(host);
      socket.add(<int>[
        0x05,
        0x01,
        0x00,
        0x03,
        hostBytes.length,
        ...hostBytes,
        (port >> 8) & 0xFF,
        port & 0xFF,
      ]);
      final head = await reader.readExactly(4, timeout);
      if (head[1] != 0x00) {
        throw SocketException('socks5 connect failed (code ${head[1]})');
      }
      int rest;
      if (head[3] == 0x01) {
        rest = 6;
      } else if (head[3] == 0x04) {
        rest = 18;
      } else if (head[3] == 0x03) {
        final len = await reader.readExactly(1, timeout);
        rest = len[0] + 2;
      } else {
        throw const SocketException('socks5 bad address type');
      }
      await reader.readExactly(rest, timeout);
      return socket;
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }
}

class _Reader {
  _Reader(Socket socket) : _it = StreamIterator<Uint8List>(socket);
  final StreamIterator<Uint8List> _it;
  final List<int> _buf = <int>[];

  Future<void> _fill(Duration timeout) async {
    final has = await _it.moveNext().timeout(timeout);
    if (!has) throw const SocketException('connection closed by peer');
    _buf.addAll(_it.current);
  }

  Future<List<int>> readExactly(int n, Duration timeout) async {
    while (_buf.length < n) {
      await _fill(timeout);
    }
    final out = List<int>.from(_buf.sublist(0, n));
    _buf.removeRange(0, n);
    return out;
  }

  Future<String> readHead(Duration timeout) async {
    while (true) {
      for (var i = 0; i + 3 < _buf.length; i++) {
        if (_buf[i] == 13 &&
            _buf[i + 1] == 10 &&
            _buf[i + 2] == 13 &&
            _buf[i + 3] == 10) {
          final head = utf8.decode(_buf.sublist(0, i), allowMalformed: true);
          _buf.removeRange(0, i + 4);
          return head;
        }
      }
      if (_buf.length > 32768) {
        throw const FormatException('http response head too large');
      }
      await _fill(timeout);
    }
  }

  /// بدنه را تا [limit] بایت می‌خواند. پایان یا وقت تمام‌شدن، خطا نیست.
  Future<String> readBody(int limit, Duration timeout) async {
    final start = DateTime.now();
    try {
      while (_buf.length < limit) {
        final left = timeout - DateTime.now().difference(start);
        if (left <= Duration.zero) break;
        await _fill(left < const Duration(milliseconds: 400)
            ? const Duration(milliseconds: 400)
            : left);
      }
    } catch (_) {
      // پایان اتصال یا پایان وقت: هرچه داریم کافی است.
    }
    final n = _buf.length < limit ? _buf.length : limit;
    return utf8.decode(_buf.sublist(0, n), allowMalformed: true);
  }

  Future<void> close() async {
    try {
      await _it.cancel();
    } catch (_) {}
  }
}
