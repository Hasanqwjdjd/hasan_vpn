import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/cf_doctor.dart';

CfEvidence row(String id, String route, {String code = 'ok', int http = 200}) =>
    CfEvidence(id, route, code: code, http: http);

void main() {
  group('CfBogon', () {
    test('private and invalid addresses are bogon', () {
      expect(CfBogon.isBogon('10.1.2.3'), isTrue);
      expect(CfBogon.isBogon('192.168.1.1'), isTrue);
      expect(CfBogon.isBogon('127.0.0.1'), isTrue);
      expect(CfBogon.isBogon('not-an-ip'), isTrue);
      expect(CfBogon.isBogon('104.16.113.28'), isFalse);
    });

    test('Cloudflare ranges are detected', () {
      expect(CfBogon.isCloudflare('104.16.113.28'), isTrue);
      expect(CfBogon.isCloudflare('172.64.72.232'), isTrue);
      expect(CfBogon.isCloudflare('188.114.99.155'), isTrue);
      expect(CfBogon.isCloudflare('8.8.8.8'), isFalse);
      expect(CfBogon.isCloudflare('104.16.113.28.1'), isFalse);
    });
  });

  group('CfTriage', () {
    test('no connectivity when all controls fail', () {
      final flags = CfTriage.classify([
        row('T6', 'foreign', code: 'tcp_timeout', http: 0),
        row('T6', 'foreign', code: 'tcp_timeout', http: 0),
        row('T6', 'foreign', code: 'tcp_timeout', http: 0),
        row('T6', 'domestic', code: 'tcp_timeout', http: 0),
        row('T6', 'domestic', code: 'tcp_timeout', http: 0),
        row('T1', '104.16.113.28', code: 'tcp_timeout', http: 0),
      ]);
      expect(flags, contains('NO_CONNECTIVITY'));
    });

    test('no international when only domestic works', () {
      final flags = CfTriage.classify([
        row('T6', 'foreign', code: 'timeout', http: 0),
        row('T6', 'foreign', code: 'timeout', http: 0),
        row('T6', 'foreign', code: 'timeout', http: 0),
        row('T6', 'domestic'),
        row('T6', 'domestic'),
      ]);
      expect(flags, contains('NO_INTERNATIONAL'));
      expect(flags, isNot(contains('NO_CONNECTIVITY')));
    });

    test('DNS poisoning is a flag', () {
      final flags = CfTriage.classify([
        row('D1', 'system', code: 'dns_bogon'),
        row('X1', '/client/v4/ips'),
      ]);
      expect(flags, contains('DNS_POISONED'));
    });

    test('all addresses blocked', () {
      final flags = CfTriage.classify([
        row('T1', '104.16.113.28', code: 'tcp_timeout', http: 0),
        row('T1', '104.17.120.41', code: 'tcp_refused', http: 0),
      ]);
      expect(flags, contains('IP_BLOCK_ALL'));
    });

    test('TLS works but the name is cut', () {
      final flags = CfTriage.classify([
        row('T1', '104.16.113.28', code: 'ok', http: 0),
        const CfEvidence('S1', 'api.cloudflare.com',
            code: 'tls_alert', numbers: {'tls': 0}),
      ]);
      expect(flags, contains('TLS_BLOCK_ALL'));
    });

    test('ok flag when Cloudflare answers and nothing failed', () {
      final flags = CfTriage.classify([
        row('X1', '/client/v4/ips'),
        row('T1', '104.16.113.28'),
      ]);
      expect(flags, contains('OK'));
    });
  });

  group('CfAdviceBuilder', () {
    test('all good when nothing is blocked and the run finished', () {
      final advice = CfAdviceBuilder.build(
        [row('X1', '/client/v4/ips'), row('T1', '104.16.113.28')],
        {'OK'},
        complete: true,
      );
      expect(advice.overall, CfOverall.allGood);
      expect(advice.findings, isEmpty);
    });

    test('a total address block is a finding', () {
      final advice = CfAdviceBuilder.build(
        [row('T1', '104.16.113.28', code: 'tcp_timeout', http: 0)],
        {'IP_BLOCK_ALL'},
        complete: true,
      );
      expect(advice.overall, CfOverall.problems);
      expect(advice.findings, contains(CfFinding.ipBlockAll));
    });

    test('a partial block is only a note', () {
      final advice = CfAdviceBuilder.build(
        [],
        {'IP_BLOCK_PARTIAL'},
        complete: false,
      );
      expect(advice.findings, isEmpty);
      expect(advice.notes, contains(CfFinding.ipBlockPartial));
      expect(advice.overall, CfOverall.partial);
    });

    test('DoH and alternate port are listed as working', () {
      final advice = CfAdviceBuilder.build(
        [
          row('D2', '8.8.8.8'),
          row('T2', '104.16.113.28:8443', http: 0),
        ],
        {'OK'},
        complete: true,
      );
      expect(advice.works, contains(CfWorks.doh));
      expect(advice.works, contains(CfWorks.altPort));
    });

    test('every finding has a text in both languages', () {
      for (final f in CfFinding.values) {
        expect(CfAdvice.findingText(f, true), isNot(f.name));
        expect(CfAdvice.findingText(f, false), isNot(f.name));
      }
      for (final w in CfWorks.values) {
        expect(CfAdvice.worksText(w, true), isNot(w.name));
        expect(CfAdvice.worksText(w, false), isNot(w.name));
      }
    });
  });

  group('CfDoctorReport', () {
    test('report holds the header, verdict and one JSON line per check', () {
      final advice = CfAdviceBuilder.build(
        [row('X1', '/client/v4/ips')],
        {'OK'},
        complete: true,
      );
      final text = CfDoctorReport.render(
        plan: '1',
        rows: [
          row('X1', '/client/v4/ips'),
          const CfEvidence('D1', 'system',
              code: 'dns_bogon',
              numbers: {'count': 0},
              errors: [1015]),
        ],
        flags: {'OK'},
        decisions: const ['run:X1:core'],
        complete: true,
        environment: const {'net': 'wifi'},
        advice: advice,
      );
      expect(text, contains('HEADER MLMVPN DOCTOR v3'));
      expect(text, contains('VERDICT finished'));
      expect(text, contains('TABLES attempts=2 success=1 failed=1'));
      final raw = text.split('RAW\n').last.trim().split('\n');
      expect(raw.length, 2);
      final first = jsonDecode(raw.first) as Map<String, dynamic>;
      expect(first['id'], 'X1');
      final second = jsonDecode(raw.last) as Map<String, dynamic>;
      expect(second['e'], [1015]);
    });

    test('route text is cut to safe tokens', () {
      final advice = CfAdviceBuilder.build([], const {}, complete: false);
      final text = CfDoctorReport.render(
        plan: '1',
        rows: [row('X1', 'https://api.cloudflare.com/client/v4/ips?x=1')],
        flags: const {},
        decisions: const [],
        complete: false,
        advice: advice,
      );
      final raw = text.split('RAW\n').last.trim();
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      expect(parsed['r'], 'https://api.cloudflare.com/client/v4/ips_x_1');
      expect(text.contains('?'), isFalse);
    });

    test('token keeps only safe characters', () {
      expect(CfDoctorReport.token('a b/c?d=http'), 'a_b/c_d_http');
      expect(CfDoctorReport.token('x\ny z'), 'x_y_z');
    });
  });
}
