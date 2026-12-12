import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'cf_doctor.dart';
import 'cf_probes.dart';
import 'scout_rules.dart';

/// سنجش خط برای Scout — پورت `ScoutLine`.
/// فقط می‌خواند و اندازه می‌گیرد. هیچ نشانی یا نام شبکه‌ای ذخیره نمی‌شود.

class ScoutLineMeter {
  final CfDataBudget budget = CfDataBudget(4 * 1024 * 1024);
  final void Function(ScoutLineFacts)? onPartial;

  ScoutLineMeter({this.onPartial});

  static const List<String> _tcpHosts = [
    'api.cloudflare.com',
    'www.cloudflare.com',
    'speed.cloudflare.com',
  ];

  ScoutLineFacts facts = const ScoutLineFacts();

  void _set(ScoutLineFacts next) {
    facts = next;
    onPartial?.call(next);
  }

  Future<ScoutLineFacts> measure({bool speed = true}) async {
    final tcpTimes = <int>[];
    var tcpFail = 0;

    // ---- DNS سیستمی و DoH
    final dnsWatch = Stopwatch()..start();
    List<String> system = const [];
    try {
      system = (await InternetAddress.lookup('api.cloudflare.com')
              .timeout(const Duration(seconds: 4)))
          .map((a) => a.address)
          .toList();
    } catch (_) {}
    final dnsMs = system.isEmpty ? null : dnsWatch.elapsedMilliseconds;

    final doh = await _dohAnswer('1.1.1.1');
    final tampered = system.isEmpty
        ? ScoutTri.unknown
        : system.any(CfBogon.isBogon)
            ? ScoutTri.yes
            : (doh.isNotEmpty && !system.any(CfBogon.isCloudflare))
                ? ScoutTri.yes
                : ScoutTri.no;
    _set(facts.copyWith(
      dnsMs: dnsMs,
      dnsTampered: tampered,
      doh: doh.isEmpty ? ScoutTri.no : ScoutTri.yes,
    ));

    // ---- TCP به سه میزبان کلادفلر
    for (final host in _tcpHosts) {
      final ms = await _tcp(host, 443, const Duration(seconds: 4));
      if (ms == null) {
        tcpFail++;
      } else {
        tcpTimes.add(ms);
      }
    }
    tcpTimes.sort();
    final tcpOk = tcpTimes.length;
    final tcpMedian = tcpTimes.isEmpty ? null : tcpTimes[tcpTimes.length ~/ 2];
    _set(facts.copyWith(
      tcpOk: tcpOk,
      tcpTotal: tcpOk + tcpFail,
      tcpMs: tcpMedian,
      rttMs: tcpMedian,
      lossPct: 100.0 * tcpFail / max(1, tcpOk + tcpFail),
      jitterMs: tcpTimes.isEmpty
          ? null
          : (tcpTimes.last - tcpTimes.first).toDouble(),
      v4: tcpOk > 0 ? ScoutFamState.works : ScoutFamState.broken,
      v4Ms: tcpMedian,
      intl: tcpOk > 0 ? ScoutTri.yes : ScoutTri.no,
    ));

    // ---- IPv6
    final v6Ms = await _tcp('2606:4700::1111', 443, const Duration(seconds: 3));
    _set(facts.copyWith(
      v6: v6Ms == null ? ScoutFamState.broken : ScoutFamState.works,
      v6Ms: v6Ms,
    ));

    // ---- میزبان داخلی
    final domestic = await _tcp('www.aparat.com', 443, const Duration(seconds: 4));
    _set(facts.copyWith(domestic: domestic == null ? ScoutTri.no : ScoutTri.yes));

    // ---- TLS و HTTPS
    final tls = await _tlsHandshake('api.cloudflare.com');
    _set(facts.copyWith(
      tlsMs: tls,
      https: tls == null ? ScoutTri.no : ScoutTri.yes,
      sniFilter: tls == null && tcpOk > 0 ? ScoutTri.yes : ScoutTri.no,
    ));

    // ---- HTTP ساده
    final plain = await _httpStatus('speed.cloudflare.com', 80);
    _set(facts.copyWith(
      http: plain == null ? ScoutTri.no : ScoutTri.yes,
      httpTampered: plain == null
          ? ScoutTri.unknown
          : (plain.contains('10.10.34.') ? ScoutTri.yes : ScoutTri.no),
    ));

    // ---- UDP: دو سرور DNS و یک آزمون QUIC، هر کدام دو بار
    final probes = <ScoutUdpProbe>[];
    for (final server in const ['8.8.8.8', '1.1.1.1']) {
      var valid = 0;
      for (var i = 0; i < 2; i++) {
        if (await _udpDnsValid(server)) valid++;
      }
      probes.add(ScoutUdpProbe(
          target: server, port: 53, attempts: 2, valid: valid));
    }
    var quicValid = 0;
    for (var i = 0; i < 2; i++) {
      final reply = await _quicValid('104.16.113.28');
      if (reply) quicValid++;
    }
    probes.add(ScoutUdpProbe(
        target: '104.16.113.28', port: 443, attempts: 2, valid: quicValid));
    final verdict = scoutJudgeUdp(probes, tcpOk > 0);
    _set(facts.copyWith(
      udp: verdict.udp,
      udpWhy: verdict.why.name,
      udpSamples: probes.fold<int>(0, (a, p) => a + p.attempts),
      quic: quicValid > 0 ? ScoutTri.yes : ScoutTri.no,
    ));

    // ---- سرعت: نمونهٔ یک مگابایتی، نه آزمون کامل سرعت
    if (speed) {
      final mbps = await _speedSample();
      _set(facts.copyWith(mbpsStart: mbps, mbpsEnd: mbps));
    }
    return facts;
  }

  Future<List<String>> _dohAnswer(String resolver) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final query = CfDnsWire.query('api.cloudflare.com', 1);
      final request = await client
          .postUrl(Uri.parse('https://$resolver/dns-query'))
          .timeout(const Duration(seconds: 4));
      request.headers.set('content-type', 'application/dns-message');
      request.headers.set('accept', 'application/dns-message');
      request.add(query);
      final response =
          await request.close().timeout(const Duration(seconds: 4));
      final body = BytesBuilder(copy: false);
      await response.forEach((chunk) {
        budget.count(chunk.length);
        body.add(chunk);
      }).timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return const [];
      return CfDnsWire.parse(body.takeBytes(), 4000).addresses;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<int?> _tcp(String host, int port, Duration timeout) async {
    final watch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return watch.elapsedMilliseconds;
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  Future<int?> _tlsHandshake(String host) async {
    final watch = Stopwatch()..start();
    Socket? raw;
    try {
      raw = await Socket.connect(host, 443, timeout: const Duration(seconds: 4));
      final secure = await SecureSocket.secure(raw, host: host)
          .timeout(const Duration(seconds: 4));
      secure.destroy();
      return watch.elapsedMilliseconds;
    } catch (_) {
      return null;
    } finally {
      raw?.destroy();
    }
  }

  Future<String?> _httpStatus(String host, int port) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port,
          timeout: const Duration(seconds: 4));
      socket.write('HEAD / HTTP/1.1\r\nHost: $host\r\nConnection: close\r\n\r\n');
      final collected = BytesBuilder(copy: false);
      await socket
          .timeout(const Duration(seconds: 4))
          .listen((chunk) {
        if (collected.length < 2048) collected.add(chunk);
      }).asFuture<void>().timeout(const Duration(seconds: 4));
      return String.fromCharCodes(collected.takeBytes());
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  Future<bool> _udpDnsValid(String server) async {
    RawDatagramSocket? socket;
    final watch = Stopwatch()..start();
    try {
      final query = CfDnsWire.query('api.cloudflare.com', 1);
      final id = (query[0] << 8) | query[1];
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final received = Completer<Uint8List?>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        budget.count(datagram.data.length);
        if (!received.isCompleted) received.complete(datagram.data);
      });
      socket.send(query, InternetAddress(server), 53);
      final reply = await received.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
      await sub.cancel();
      if (reply == null) return false;
      final parsed = CfDnsWire.parse(reply, 3000);
      final replyId = reply.length >= 2 ? (reply[0] << 8) | reply[1] : -1;
      return replyId == id && parsed.rcode == 0 && parsed.addresses.isNotEmpty;
    } catch (_) {
      return false;
    } finally {
      if (watch.elapsedMilliseconds > 0) socket?.close();
    }
  }

  Future<bool> _quicValid(String ip) async {
    final probes = CfNetProbes(CfDataBudget(65536));
    final evidence = await probes.quic(ip, 3000);
    return evidence.ok;
  }

  Future<double?> _speedSample() async {
    final watch = Stopwatch()..start();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .getUrl(Uri.parse(
              'https://speed.cloudflare.com/__down?bytes=1000000'))
          .timeout(const Duration(seconds: 8));
      final response =
          await request.close().timeout(const Duration(seconds: 8));
      var bytes = 0;
      await response.timeout(const Duration(seconds: 15)).forEach((chunk) {
        bytes += chunk.length;
        budget.count(chunk.length);
      }).timeout(const Duration(seconds: 15));
      final seconds = watch.elapsedMilliseconds / 1000.0;
      if (bytes == 0 || seconds <= 0.05) return null;
      return (bytes * 8 / 1000000) / seconds;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
