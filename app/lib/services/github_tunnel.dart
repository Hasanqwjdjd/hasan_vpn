import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

const String _info = 'mlmvpn-gt-session-v2';

class GhSession {
  final String sessionId;
  final List<String> hosts;
  final String wsPath;
  final String uuid;
  final Map<String, String> uuids;
  final DateTime? endsAt;

  const GhSession({
    required this.sessionId,
    required this.hosts,
    required this.wsPath,
    required this.uuid,
    required this.uuids,
    this.endsAt,
  });

  static GhSession fromJson(Map<String, Object?> j, String sessionId) {
    final hosts = <String>[];
    final rawHosts = j['hosts'];
    if (rawHosts is List) {
      for (final h in rawHosts) {
        if (h is Map) {
          final host = (h['host'] ?? '').toString();
          if (host.isNotEmpty) hosts.add(host);
        } else if (h is String && h.isNotEmpty) {
          hosts.add(h);
        }
      }
    }
    final uuids = <String, String>{};
    final u = j['uuids'];
    if (u is Map) {
      u.forEach((k, v) => uuids[k.toString()] = v.toString());
    }
    return GhSession(
      sessionId: sessionId,
      hosts: hosts,
      wsPath: (j['wsPath'] ?? '/').toString(),
      uuid: (j['uuid'] ?? uuids['direct'] ?? '').toString(),
      uuids: uuids,
      endsAt: j['endsAt'] is String
          ? DateTime.tryParse(j['endsAt'] as String)
          : null,
    );
  }
}

class GhError implements Exception {
  final String kind;
  const GhError(this.kind);
  @override
  String toString() => 'github $kind';
}

class GitHubTunnel {
  GitHubTunnel._();

  static const String repoName = 'hasan-gt';
  static const String workflowFile = 'mlmvpn-tunnel-v2.yml';
  static const String sessionPrefix = 'sessions/';

  static const List<Map<String, String>> _assets = [
    {'repo': '.github/workflows/mlmvpn-tunnel-v2.yml', 'asset': 'assets/gt/workflow-v2.yml'},
    {'repo': 'agent/gt-agent.mjs', 'asset': 'assets/gt/agent/gt-agent.mjs'},
    {'repo': 'agent/seal.mjs', 'asset': 'assets/gt/agent/seal.mjs'},
    {'repo': 'agent/xray-config.mjs', 'asset': 'assets/gt/agent/xray-config.mjs'},
    {'repo': 'agent/exits.mjs', 'asset': 'assets/gt/agent/exits.mjs'},
    {'repo': 'agent/relays.mjs', 'asset': 'assets/gt/agent/relays.mjs'},
    {'repo': 'broker_worker.js', 'asset': 'assets/gt/broker_worker.js'},
  ];

  static Future<HttpClient> _client() async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 30);
    return c;
  }

  static Future<Map<String, Object?>> _req(
    String method,
    String path, {
    required String token,
    Map<String, Object?>? json,
  }) async {
    final client = await _client();
    try {
      final req = await client.openUrl(method, Uri.parse('https://api.github.com$path'))
          .timeout(const Duration(seconds: 30));
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('X-GitHub-Api-Version', '2022-11-28');
      req.headers.set('User-Agent', 'hasan-vpn');
      if (json != null) {
        final raw = utf8.encode(jsonEncode(json));
        req.headers.contentType = ContentType.json;
        req.headers.contentLength = raw.length;
        req.add(raw);
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
      Map<String, Object?> decoded;
      try {
        decoded = text.isEmpty ? const {} : (jsonDecode(text) as Map).cast<String, Object?>();
      } catch (_) {
        decoded = const <String, Object?>{};
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (res.statusCode == 401 || res.statusCode == 403) throw const GhError('auth');
        if (res.statusCode == 404) throw const GhError('notFound');
        if (res.statusCode == 422) throw const GhError('conflict');
        if (res.statusCode >= 500) throw const GhError('server');
        throw const GhError('other');
      }
      return decoded;
    } on GhError {
      rethrow;
    } on SocketException {
      throw const GhError('network');
    } on TimeoutException {
      throw const GhError('network');
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> login(String token) async {
    final r = await _req('GET', '/user', token: token);
    final l = (r['login'] ?? '').toString();
    if (l.isEmpty) throw const GhError('other');
    return l;
  }

  static Future<void> ensureRepo(String token, String owner) async {
    try {
      await _req('GET', '/repos/$owner/$repoName', token: token);
      return;
    } on GhError catch (e) {
      if (e.kind != 'notFound') rethrow;
    }
    await _req('POST', '/user/repos', token: token, json: {
      'name': repoName,
      'private': true,
      'auto_init': true,
      'description': 'hasan-vpn tunnel',
    });
    await Future<void>.delayed(const Duration(seconds: 3));
  }

  static Future<void> commitAssets(String token, String owner) async {
    for (final f in _assets) {
      final repoPath = f['repo']!;
      final assetPath = f['asset']!;
      final content = await rootBundle.loadString(assetPath);
      final encoded = base64.encode(utf8.encode(content));
      String? sha;
      try {
        final r = await _req('GET', '/repos/$owner/$repoName/contents/$repoPath',
            token: token);
        sha = (r['sha'] ?? '').toString();
        if (sha.isEmpty) sha = null;
      } on GhError catch (e) {
        if (e.kind != 'notFound') rethrow;
      }
      await _req('PUT', '/repos/$owner/$repoName/contents/$repoPath',
          token: token,
          json: {
            'message': 'hasan-vpn: update $repoPath',
            'content': encoded,
            if (sha != null) 'sha': sha,
          });
    }
  }

  static Future<String> newClientKey(String sessionId) async {
    final algo = X25519();
    final kp = await algo.newKeyPair();
    final pub = await kp.extractPublicKey();
    final priv = await kp.extractPrivateKeyBytes();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gt_priv_$sessionId', base64.encode(priv));
    await prefs.setString('gt_pub_$sessionId', base64.encode(pub.bytes));
    return base64Url.encode(pub.bytes).replaceAll('=', '');
  }

  static Future<GhSession> startSession(
    String token, {
    Duration timeout = const Duration(minutes: 6),
    void Function(String stage)? onStage,
  }) async {
    onStage?.call('login');
    final owner = await login(token);
    onStage?.call('repo');
    await ensureRepo(token, owner);
    onStage?.call('commit');
    await commitAssets(token, owner);

    final sessionId = _randomId();
    onStage?.call('key');
    final clientPub = await newClientKey(sessionId);

    onStage?.call('dispatch');
    await _req('POST', '/repos/$owner/$repoName/actions/workflows/$workflowFile/dispatches',
        token: token,
        json: {'ref': 'main', 'inputs': {'client_pub': clientPub, 'session_id': sessionId}});

    onStage?.call('wait');
    final deadline = DateTime.now().add(timeout);
    Map<String, Object?>? sealed;
    while (DateTime.now().isBefore(deadline)) {
      try {
        final r = await _req('GET', '/repos/$owner/$repoName/contents/$sessionPrefix$sessionId.json',
            token: token);
        final content = (r['content'] ?? '').toString().replaceAll('\n', '');
        if (content.isNotEmpty) {
          final bytes = base64.decode(content);
          sealed = (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
          break;
        }
      } on GhError catch (e) {
        if (e.kind != 'notFound') rethrow;
      }
      await Future<void>.delayed(const Duration(seconds: 15));
    }
    if (sealed == null) throw const GhError('timeout');

    onStage?.call('open');
    final session = await openSealed(sessionId, sealed);
    return session;
  }

  static Future<GhSession> openSealed(String sessionId, Map<String, Object?> sealed) async {
    final epkB64u = (sealed['epk'] ?? '').toString();
    final ivB64u = (sealed['iv'] ?? '').toString();
    final ctB64u = (sealed['ct'] ?? '').toString();
    final epk = _b64uDecode(epkB64u);
    final iv = _b64uDecode(ivB64u);
    final ct = _b64uDecode(ctB64u);

    final prefs = await SharedPreferences.getInstance();
    final privB64 = prefs.getString('gt_priv_$sessionId');
    final pubB64 = prefs.getString('gt_pub_$sessionId');
    if (privB64 == null || pubB64 == null) throw const GhError('other');
    final privBytes = base64.decode(privB64);
    final clientPubBytes = base64.decode(pubB64);

    final xAlgo = X25519();
    final kp = await xAlgo.newKeyPairFromSeed(privBytes);
    final remotePub = SimplePublicKey(epk, type: KeyPairType.x25519);
    final shared = await xAlgo.sharedSecretKey(keyPair: kp, remotePublicKey: remotePub);
    final sharedBytes = await shared.extractBytes();
    final sharedU8 = Uint8List.fromList(sharedBytes);

    final saltBuf = Uint8List(epk.length + clientPubBytes.length);
    saltBuf.setRange(0, epk.length, epk);
    saltBuf.setRange(epk.length, saltBuf.length, clientPubBytes);

    final keyBytes = _hkdfSha256(sharedU8, saltBuf, utf8.encode(_info), 32);
    final aad = utf8.encode('$_info|$sessionId');

    final tag = ct.sublist(ct.length - 16);
    final cipherText = ct.sublist(0, ct.length - 16);
    final aes = AesGcm.with256bits();
    final box = SecretBox(cipherText, nonce: iv, mac: Mac(tag));
    final plain = await aes.decrypt(box, secretKey: SecretKey(keyBytes), aad: aad);
    final payload = (jsonDecode(utf8.decode(plain)) as Map).cast<String, Object?>();
    return GhSession.fromJson(payload, sessionId);
  }

  static Uint8List _hkdfSha256(List<int> ikm, List<int> salt, List<int> info, int length) {
    final prk = crypto.Hmac(crypto.sha256, salt).convert(ikm).bytes;
    final out = BytesBuilder();
    var t = <int>[];
    var counter = 1;
    while (out.length < length) {
      final data = <int>[...t, ...info, counter];
      final digest = crypto.Hmac(crypto.sha256, prk).convert(data);
      t = digest.bytes;
      out.add(t);
      counter++;
    }
    return Uint8List.fromList(out.toBytes().sublist(0, length));
  }

  static String _randomId() {
    final rnd = Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  static Uint8List _b64uDecode(String s) {
    var pad = s;
    while (pad.length % 4 != 0) {
      pad += '=';
    }
    return base64Url.decode(pad);
  }

  static Map<String, Object?> buildConfig(GhSession s) {
    final host = s.hosts.isEmpty ? '' : s.hosts.first;
    return {
      'log': {'loglevel': 'warning'},
      'inbounds': [
        {'tag': 'socks', 'listen': '127.0.0.1', 'port': 10808, 'protocol': 'socks', 'settings': {'auth': 'noauth', 'udp': true}},
      ],
      'outbounds': [
        {
          'tag': 'proxy',
          'protocol': 'vless',
          'settings': {
            'vnext': [
              {
                'address': host,
                'port': 443,
                'users': [
                  {'id': s.uuid, 'encryption': 'none'},
                ],
              }
            ],
          },
          'streamSettings': {
            'network': 'ws',
            'security': 'tls',
            'wsSettings': {'path': s.wsPath, 'headers': {'Host': host}},
            'tlsSettings': {'serverName': host, 'allowInsecure': false},
          },
        },
        {'tag': 'direct', 'protocol': 'freedom'},
        {'tag': 'block', 'protocol': 'blackhole'},
      ],
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': [
          {'type': 'field', 'ip': ['geoip:private'], 'outboundTag': 'block'},
        ],
      },
    };
  }

  static Future<void> cleanup(String token, String owner) async {
    try {
      await _req('DELETE', '/repos/$owner/$repoName', token: token);
    } catch (_) {}
  }
}
