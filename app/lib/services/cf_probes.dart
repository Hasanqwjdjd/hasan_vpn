import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'cf_doctor.dart';

/// آزمون‌های شبکهٔ Cloudflare Doctor — پورت `NetProbes`، `Wire` و `DnsWire`.
/// همه چیز با `dart:io` انجام می‌شود؛ کتابخانهٔ native لازم نیست.

class CfProbeSpec {
  final String id;
  final String host;
  final String? ip;
  final int port;
  final String sni;
  final String path;
  final String route;
  final String kind; // dns | tcp | tls | http
  final bool privateEndpoint;
  final String method;
  final int maxBody;

  const CfProbeSpec(
    this.id, {
    this.host = 'api.cloudflare.com',
    this.ip,
    this.port = 443,
    String? sni,
    this.path = '/',
    this.route = 'system',
    this.kind = 'http',
    this.privateEndpoint = false,
    this.method = 'GET',
    this.maxBody = 4096,
  }) : sni = sni ?? host;

  CfProbeSpec copyWith({String? sni, int? port, String? route}) => CfProbeSpec(
        id,
        host: host,
        ip: ip,
        port: port ?? this.port,
        sni: sni ?? this.sni,
        path: path,
        route: route ?? this.route,
        kind: kind,
        privateEndpoint: privateEndpoint,
        method: method,
        maxBody: maxBody,
      );
}

class CfDataBudget {
  final int limit;
  int used = 0;
  CfDataBudget(this.limit);
  bool get exceeded => used > limit;
  void count(int n) {
    if (n > 0) used += n;
  }
}

class CfNetProbes {
  final CfDataBudget budget;
  final Map<String, List<String>> dnsAnswers = {};

  CfNetProbes(this.budget);

  /// یک آزمون کامل: DNS، TCP، TLS و HTTP.
  Future<CfEvidence> run(CfProbeSpec spec, int timeoutMs) async {
    final watch = Stopwatch()..start();
    var phase = 'dns';
    final times = <String, int>{};
    Socket? raw;
    try {
      final List<String> addresses;
      if (spec.ip != null) {
        addresses = [spec.ip!];
      } else {
        final looked = await InternetAddress.lookup(spec.host)
            .timeout(Duration(milliseconds: timeoutMs));
        addresses = looked.map((a) => a.address).toList();
      }
      if (addresses.isEmpty) {
        throw const SocketException('nxdomain');
      }
      final ip = addresses.first;
      times['dns_ms'] = watch.elapsedMilliseconds;
      if (spec.kind == 'dns') dnsAnswers[spec.route] = addresses;
      if (addresses.any(CfBogon.isBogon)) {
        return CfEvidence(spec.id, spec.route, code: 'dns_bogon');
      }
      if (spec.kind == 'dns') {
        return CfEvidence(spec.id, spec.route,
            code: 'ok', numbers: {'count': addresses.length, ...times});
      }

      phase = 'tcp';
      final tcpWatch = Stopwatch()..start();
      raw = await Socket.connect(ip, spec.port,
          timeout: Duration(milliseconds: timeoutMs));
      raw.setOption(SocketOption.tcpNoDelay, true);
      times['tcp_ms'] = tcpWatch.elapsedMilliseconds;
      if (spec.kind == 'tcp') {
        return CfEvidence(spec.id, spec.route, code: 'ok', numbers: times);
      }

      Socket channel = raw;
      final headers = <String, String>{};
      if (!const [80, 8080, 8880, 2052, 2082, 2086, 2095].contains(spec.port)) {
        phase = 'tls';
        final tlsWatch = Stopwatch()..start();
        final context = SecurityContext(withTrustedRoots: true);
        try {
          channel = await SecureSocket.secure(
            raw,
            host: spec.sni,
            context: context,
          ).timeout(Duration(milliseconds: timeoutMs));
        } on HandshakeException {
          return CfEvidence(spec.id, spec.route,
              code: 'cert_unexpected', elapsedMs: watch.elapsedMilliseconds);
        } on TlsException {
          return CfEvidence(spec.id, spec.route,
              code: 'tls_alert', elapsedMs: watch.elapsedMilliseconds);
        }
        times['tls_ms'] = tlsWatch.elapsedMilliseconds;
        times['tls'] = 1;
      }
      if (spec.kind == 'tls') {
        return CfEvidence(spec.id, spec.route, code: 'ok', numbers: times);
      }

      phase = 'http';
      final httpWatch = Stopwatch()..start();
      final request = StringBuffer()
        ..write('${spec.method} ${spec.path} HTTP/1.1\r\n')
        ..write('Host: ${spec.host}\r\n')
        ..write('Connection: close\r\n')
        ..write('Accept-Encoding: identity\r\n\r\n');
      channel.write(request.toString());
      await channel.flush();

      final collected = BytesBuilder(copy: false);
      await channel
          .timeout(Duration(milliseconds: timeoutMs))
          .listen((chunk) {
        if (collected.length >= spec.maxBody) return;
        final room = spec.maxBody - collected.length;
        collected.add(chunk.length > room ? chunk.sublist(0, room) : chunk);
        budget.count(chunk.length);
      }).asFuture<void>().timeout(Duration(milliseconds: timeoutMs));

      times['http_ms'] = httpWatch.elapsedMilliseconds;
      final bytes = collected.takeBytes();
      final text = latin1.decode(bytes, allowInvalid: true);
      final split = text.indexOf('\r\n\r\n');
      final head = split < 0 ? text : text.substring(0, split);
      final body = split < 0 ? '' : text.substring(split + 4);
      final lines = head.split('\r\n');
      final status =
          int.tryParse(lines.first.split(' ').elementAtOrNull(1) ?? '') ?? 0;
      for (final line in lines.skip(1)) {
        final i = line.indexOf(':');
        if (i > 0) {
          headers[line.substring(0, i).toLowerCase()] =
              line.substring(i + 1).trim();
        }
      }
      final evidence = CfEvidence.httpResult(
          spec.id, spec.route, status, headers, body,
          privateEndpoint: spec.privateEndpoint)
          .copyWith(numbers: times, elapsedMs: watch.elapsedMilliseconds);
      // برای T6 هر پاسخ زیر ۵۰۰ کافی است: فقط می‌خواهیم بدانیم مسیر باز است.
      if (spec.id == 'T6' &&
          status >= 200 &&
          status <= 499 &&
          evidence.code != 'http_blockpage') {
        return evidence.copyWith(code: 'ok');
      }
      return evidence;
    } catch (e) {
      final elapsed = watch.elapsedMilliseconds;
      return CfEvidence.failure(spec.id, spec.route, phase, e, ms: elapsed)
          .copyWith(numbers: times);
    } finally {
      try {
        raw?.destroy();
      } catch (_) {}
    }
  }

  /// DNS رمزنگاری‌شده روی HTTPS. آدرس 1.1.1.1 در گواهی کلادفلر هست.
  Future<CfEvidence> dns(String id, String resolver,
      {int type = 1, int timeoutMs = 4000}) async {
    final watch = Stopwatch()..start();
    final query = CfDnsWire.query(type == 65 ? 'cloudflare-ech.com' : 'api.cloudflare.com', type);
    final client = HttpClient()..connectionTimeout = Duration(milliseconds: timeoutMs);
    try {
      final request = await client
          .postUrl(Uri.parse('https://$resolver/dns-query'))
          .timeout(Duration(milliseconds: timeoutMs));
      request.headers.set('content-type', 'application/dns-message');
      request.headers.set('accept', 'application/dns-message');
      request.add(query);
      final response =
          await request.close().timeout(Duration(milliseconds: timeoutMs));
      final body = BytesBuilder(copy: false);
      await response
          .timeout(Duration(milliseconds: timeoutMs))
          .forEach((chunk) {
        budget.count(chunk.length);
        body.add(chunk);
      }).timeout(Duration(milliseconds: timeoutMs));
      if (response.statusCode != 200) {
        return CfEvidence(id, resolver,
            code: 'http_status', http: response.statusCode);
      }
      final parsed = CfDnsWire.parse(body.takeBytes(), timeoutMs);
      dnsAnswers[id] = parsed.addresses;
      final code = parsed.rcode != 0
          ? 'dns_nxdomain'
          : parsed.addresses.any(CfBogon.isBogon)
              ? 'dns_bogon'
              : (parsed.addresses.isEmpty && type != 65 ? 'dns_empty' : 'ok');
      return CfEvidence(id, resolver, code: code, numbers: {
        'count': parsed.addresses.length,
        'ech': parsed.ech ? 1 : 0,
      }, elapsedMs: watch.elapsedMilliseconds);
    } catch (e) {
      return CfEvidence.failure(id, resolver, 'dns', e,
          ms: watch.elapsedMilliseconds);
    } finally {
      client.close(force: true);
    }
  }

  /// آزمون UDP/QUIC: بستهٔ درست ساخته و پاسخ کلادفلر بررسی می‌شود.
  Future<CfEvidence> quic(String ip, int timeoutMs) async {
    final watch = Stopwatch()..start();
    RawDatagramSocket? socket;
    try {
      final packet = CfQuicProbe.packet();
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final received = Completer<Uint8List?>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        budget.count(datagram.data.length);
        if (!received.isCompleted) received.complete(datagram.data);
      });
      socket.send(packet.bytes, InternetAddress(ip), 443);
      final reply = await received.future
          .timeout(Duration(milliseconds: timeoutMs), onTimeout: () => null);
      await sub.cancel();
      return CfEvidence(
        'Q1',
        ip,
        code: reply == null
            ? 'udp_timeout'
            : (CfQuicProbe.validResponse(reply, packet) ? 'ok' : 'udp_unknown'),
        elapsedMs: watch.elapsedMilliseconds,
      );
    } catch (e) {
      return CfEvidence.failure('Q1', ip, 'udp', e,
          ms: watch.elapsedMilliseconds);
    } finally {
      socket?.close();
    }
  }
}

/// DNS سیمی: ساخت پرسش و خواندن پاسخ A / HTTPS.
class CfDnsWire {
  static Uint8List query(String host, int type) {
    final random = Random.secure();
    final out = BytesBuilder();
    final id = random.nextInt(65536);
    out.add([id >> 8, id & 0xff, 0x01, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
    for (final label in host.split('.')) {
      final bytes = ascii.encode(label);
      out.add([bytes.length, ...bytes]);
    }
    out.add([0, type >> 8, type & 0xff, 0, 1]);
    return out.takeBytes();
  }

  static ({List<String> addresses, int rcode, bool ech}) parse(
      Uint8List data, int timeoutMs) {
    if (data.length < 12) return (addresses: const <String>[], rcode: 1, ech: false);
    final rcode = data[3] & 0x0f;
    final qd = (data[4] << 8) | data[5];
    final an = (data[6] << 8) | data[7];
    var p = 12;
    for (var i = 0; i < qd; i++) {
      while (p < data.length && data[p] != 0) {
        p += data[p] + 1;
      }
      p += 5;
    }
    final addresses = <String>[];
    var ech = false;
    for (var i = 0; i < an && p + 10 <= data.length; i++) {
      // نام ممکن است فشرده باشد.
      while (p < data.length) {
        final len = data[p];
        if (len == 0) {
          p += 1;
          break;
        }
        if (len & 0xc0 == 0xc0) {
          p += 2;
          break;
        }
        p += len + 1;
      }
      if (p + 10 > data.length) break;
      final type = (data[p] << 8) | data[p + 1];
      final length = (data[p + 8] << 8) | data[p + 9];
      p += 10;
      if (p + length > data.length) break;
      if (type == 1 && length == 4) {
        addresses.add('${data[p]}.${data[p + 1]}.${data[p + 2]}.${data[p + 3]}');
      } else if (type == 28 && length == 16) {
        final parts = <String>[];
        for (var j = 0; j < 16; j += 2) {
          parts.add(((data[p + j] << 8) | data[p + j + 1]).toRadixString(16));
        }
        addresses.add(parts.join(':'));
      } else if (type == 65) {
        ech = true;
      }
      p += length;
    }
    return (addresses: addresses, rcode: rcode, ech: ech);
  }
}

/// بستهٔ QUIC برای آزمون UDP. پاسخ معتبر کوتاه‌شدن شناسه‌ها را برمی‌گرداند.
class CfQuicProbe {
  static ({Uint8List bytes, Uint8List dcid, Uint8List scid}) packet() {
    final random = Random.secure();
    final dcid = Uint8List.fromList(
        List<int>.generate(8, (_) => random.nextInt(256)));
    final scid = Uint8List.fromList(
        List<int>.generate(8, (_) => random.nextInt(256)));
    final out = BytesBuilder()
      ..add([0xc0, 0xfa, 0xfa, 0xfa, 0xfa])
      ..add([dcid.length])
      ..add(dcid)
      ..add([scid.length])
      ..add(scid);
    final padding = 1200 - out.length;
    if (padding > 0) {
      out.add(List<int>.generate(padding, (_) => random.nextInt(256)));
    }
    return (bytes: out.takeBytes(), dcid: dcid, scid: scid);
  }

  static bool validResponse(
      Uint8List reply, ({Uint8List bytes, Uint8List dcid, Uint8List scid}) q) {
    try {
      if (reply.length < 7 || reply[0] & 0x80 == 0) return false;
      for (var i = 1; i <= 4; i++) {
        if (reply[i] != 0) return false;
      }
      final d = reply[5];
      if (d != q.scid.length) return false;
      for (var i = 0; i < d; i++) {
        if (reply[6 + i] != q.scid[i]) return false;
      }
      final s = reply[6 + d];
      if (s != q.dcid.length) return false;
      for (var i = 0; i < s; i++) {
        if (reply[7 + d + i] != q.dcid[i]) return false;
      }
      final p = 7 + d + s;
      return reply.length > p && (reply.length - p) % 4 == 0;
    } catch (_) {
      return false;
    }
  }
}
