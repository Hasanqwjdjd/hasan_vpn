import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/github_tunnel.dart';

void main() {
  test('buildConfig uses the first host and the session uuid', () {
    const s = GhSession(
      sessionId: 'abc',
      hosts: ['a.trycloudflare.com', 'b.trycloudflare.com'],
      wsPath: '/ws',
      uuid: '11111111-2222-3333-4444-555555555555',
      uuids: {'direct': '11111111-2222-3333-4444-555555555555'},
    );
    final c = GitHubTunnel.buildConfig(s);
    final out = (c['outbounds'] as List).first as Map;
    final vnext = ((out['settings'] as Map)['vnext'] as List).first as Map;
    expect(vnext['address'], 'a.trycloudflare.com');
    expect((vnext['users'] as List).first['id'],
        '11111111-2222-3333-4444-555555555555');
    final ws = (out['streamSettings'] as Map)['wsSettings'] as Map;
    expect(ws['path'], '/ws');
  });

  test('GhSession.fromJson reads hosts and uuids', () {
    final s = GhSession.fromJson({
      'hosts': [
        {'host': 'h1.example.com'},
        'h2.example.com',
      ],
      'wsPath': '/p',
      'uuids': {'direct': 'u-direct'},
    }, 'sid-1');
    expect(s.sessionId, 'sid-1');
    expect(s.hosts, ['h1.example.com', 'h2.example.com']);
    expect(s.wsPath, '/p');
    expect(s.uuid, 'u-direct');
  });

  test('GhSession.fromJson handles an empty payload', () {
    final s = GhSession.fromJson(const {}, 'sid-2');
    expect(s.hosts, isEmpty);
    expect(s.wsPath, '/');
    expect(s.uuid, '');
  });
}
