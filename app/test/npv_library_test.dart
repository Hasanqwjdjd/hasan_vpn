import 'package:flutter_test/flutter_test.dart';

import 'package:hasan_vpn/services/npv_library.dart';

const String _vless =
    'vless://11111111-2222-3333-4444-555555555555@example.com:443'
    '?type=ws&security=tls&sni=example.com#Server%20One';
const String _trojan = 'trojan://pass@trojan.example:8443#Trojan%20Node';
const String _bad = 'vless://@:0?x=1';

void main() {
  group('NpvLibrary.extractLinks', () {
    test('keeps standard links and drops the rest', () {
      final links = NpvLibrary.extractLinks(
        'here you go\n$_vless\n$_trojan\nsocks://1.2.3.4:1080\n$_bad\n',
      );
      expect(links, <String>[_vless, _trojan]);
    });

    test('keeps each link once', () {
      final links = NpvLibrary.extractLinks('$_vless\n$_vless');
      expect(links.length, 1);
    });
  });

  group('NpvLibrary.isRunnableUri', () {
    test('accepts vless and trojan', () {
      expect(NpvLibrary.isRunnableUri(_vless), isTrue);
      expect(NpvLibrary.isRunnableUri(_trojan), isTrue);
    });

    test('rejects a scheme the Xray core does not read', () {
      expect(NpvLibrary.isRunnableUri('socks://1.2.3.4:1080'), isFalse);
      expect(NpvLibrary.isRunnableUri('vpn://abc'), isFalse);
    });
  });

  group('NpvLibrary.entriesFrom', () {
    test('names the entry from the fragment', () {
      final entries = NpvLibrary.entriesFrom('$_vless\n$_trojan', now: 7);
      expect(entries.length, 2);
      expect(entries.first.name, 'Server One');
      expect(entries.last.name, 'Trojan Node');
      expect(entries.first.source, 'mine');
      expect(entries.first.addedAt, 7);
    });

    test('skips a link that is already known', () {
      final known = <String>[NpvLibrary.idOf(_vless)];
      final entries = NpvLibrary.entriesFrom(
        '$_vless\n$_trojan',
        known: known,
      );
      expect(entries.length, 1);
      expect(entries.single.uri, _trojan);
    });

    test('skips a damaged link without failing the batch', () {
      final entries = NpvLibrary.entriesFrom('$_bad\n$_trojan');
      expect(entries.length, 1);
      expect(entries.single.uri, _trojan);
    });

    test('the id matches the V2Ray server id', () {
      final entries = NpvLibrary.entriesFrom(_vless);
      expect(entries.single.id, NpvLibrary.idOf(_vless));
    });
  });

  group('NpvLibrary.merge', () {
    test('adds only new entries', () {
      final a = NpvLibrary.entriesFrom(_vless, now: 1);
      final b = NpvLibrary.entriesFrom('$_vless\n$_trojan', now: 2);
      final merged = NpvLibrary.merge(a, b);
      expect(merged.length, 2);
      expect(merged.first.uri, _vless);
      expect(merged.last.uri, _trojan);
    });
  });

  group('NpvLibrary.rank', () {
    test('fastest first, then unmeasured, then the ones that failed', () {
      final entries = NpvLibrary.entriesFrom('$_vless\n$_trojan', now: 1);
      final live = <String, int>{
        NpvLibrary.idOf(_vless): -1,
        NpvLibrary.idOf(_trojan): 120,
      };
      final ranked = NpvLibrary.rank(entries, live: live);
      expect(ranked.first.uri, _trojan);
      expect(ranked.last.uri, _vless);
    });
  });

  group('NpvLibrary encode/decode', () {
    test('round-trips the library', () {
      final entries = NpvLibrary.entriesFrom('$_vless\n$_trojan', now: 3);
      final back = NpvLibrary.decode(NpvLibrary.encode(entries));
      expect(back.length, 2);
      expect(back.first.uri, _vless);
      expect(back.first.name, 'Server One');
      expect(back.first.addedAt, 3);
    });

    test('drops a damaged entry, keeps the rest', () {
      const raw = '[{"id":"","uri":"x"},{"id":"c_1","uri":"$_trojan"}]';
      final back = NpvLibrary.decode(raw);
      expect(back.length, 1);
      expect(back.single.id, 'c_1');
    });

    test('reads broken JSON as an empty library', () {
      expect(NpvLibrary.decode('{oops'), isEmpty);
      expect(NpvLibrary.decode(null), isEmpty);
    });
  });
}
