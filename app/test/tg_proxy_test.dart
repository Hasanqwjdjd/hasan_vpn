import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hasan_vpn/models/cf_account.dart';
import 'package:hasan_vpn/services/cf_accounts.dart';
import 'package:hasan_vpn/services/cf_api.dart';
import 'package:hasan_vpn/services/tg_proxy.dart';

void main() {
  test('newSecret makes 32 hex digits that the worker accepts', () {
    final s = TgProxy.newSecret(Random(7));
    expect(s.length, 32);
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(s), isTrue);
    expect(TgProxy.isSecret(s), isTrue);
    expect(TgProxy.isSecret('dd$s'), isTrue);
    expect(TgProxy.isSecret('xyz'), isFalse);
    expect(TgProxy.isSecret(''), isFalse);
  });

  test('link and parseLink agree', () {
    const secret = '00112233445566778899aabbccddeeff';
    final link = TgProxy.link('hasan-tgproxy.abc.workers.dev', secret);
    expect(link, startsWith('tg://webproxy?server='));
    final parsed = TgProxy.parseLink(link);
    expect(parsed, isNotNull);
    expect(parsed!['host'], 'hasan-tgproxy.abc.workers.dev');
    expect(parsed['secret'], secret);
    expect(TgProxy.parseLink('https://example.com'), isNull);
    expect(TgProxy.parseLink('tg://webproxy?server=x&secret=bad'), isNull);
  });

  test('host puts the script in front of the workers.dev subdomain', () {
    expect(TgProxy.host('hasan-tgproxy', 'me'),
        'hasan-tgproxy.me.workers.dev');
  });

  test('CfError maps status codes to kinds', () {
    expect(CfError.of(401, 10000).kind, 'auth');
    expect(CfError.of(403, 9109).kind, 'permission');
    expect(CfError.of(429, null).kind, 'rate');
    expect(CfError.of(500, null).kind, 'server');
    expect(CfError.of(404, null).kind, 'invalid');
    expect(CfError.of(422, null).kind, 'other');
    expect(CfError.of(403, 9109).http, 403);
  });

  test('an account survives a save and a load', () async {
    SharedPreferences.setMockInitialValues({});
    final store = CfAccountStore.instance;
    await store.load();
    expect(store.accounts, isEmpty);

    const a = CfAccount(accountId: 'abc', name: 'me', token: 't0ken');
    await store.add(a);
    await store.add(a.copyWith(subdomain: 'me'));
    expect(store.accounts.length, 1);
    expect(store.accounts.first.subdomain, 'me');

    await store.load();
    expect(store.accounts.length, 1);
    expect(store.accounts.first.accountId, 'abc');
    expect(store.accounts.first.token, 't0ken');

    await store.remove('abc');
    expect(store.accounts, isEmpty);
  });
}
