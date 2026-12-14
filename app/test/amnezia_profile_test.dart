import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/amnezia_profile.dart';

const String _key = 'yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=';

const String _config = '''
[Interface]
PrivateKey = $_key
Address = 10.66.0.2/32
DNS = 1.1.1.1
Jc = 4
Jmin = 40
Jmax = 70
S1 = 12
S2 = 24
H1 = 111111
H2 = 222222
H3 = 333333
H4 = 444444

[Peer]
PublicKey = HIgo9xNzJMWLKASShiTqIybxZ0U3wGLiUeJ1PKf8ykw=
Endpoint = engage.cloudflareclient.com:2408
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
''';

void main() {
  test('reads the keys, the endpoint and the AmneziaWG numbers', () {
    final profile = AmneziaProfile.parse(_config);
    expect(profile.endpoint, 'engage.cloudflareclient.com:2408');
    expect(profile.obfuscation['Jc'], 4);
    expect(profile.obfuscation['Jmax'], 70);
    expect(profile.obfuscation['H4'], 444444);
  });

  test('names the profile after the host', () {
    final profile = AmneziaProfile.parse(_config);
    expect(profile.name, 'engage.cloudflareclient.com');
  });

  test('a given name wins over the host', () {
    final profile = AmneziaProfile.parse(_config, name:  '  خانه ');
    expect(profile.name, 'خانه');
  });

  test('refuses a config with no [Peer]', () {
    expect(
      () => AmneziaProfile.parse('[Interface]\nPrivateKey = $_key\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('refuses a config with no PrivateKey', () {
    expect(
      () => AmneziaProfile.parse(
          '[Interface]\nAddress = 10.0.0.2/32\n\n[Peer]\n'
          'PublicKey = HIgo9xNzJMWLKASShiTqIybxZ0U3wGLiUeJ1PKf8ykw=\n'
          'Endpoint = 1.2.3.4:51820\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('refuses an endpoint that is not host:port', () {
    expect(
      () => AmneziaProfile.parse(
          '[Interface]\nPrivateKey = $_key\n\n[Peer]\n'
          'PublicKey = HIgo9xNzJMWLKASShiTqIybxZ0U3wGLiUeJ1PKf8ykw=\n'
          'Endpoint = 1.2.3.4\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('refuses a hiding number that is not a number', () {
    final broken = _config.replaceFirst('Jc = 4', 'Jc = many');
    expect(() => AmneziaProfile.parse(broken), throwsA(isA<FormatException>()));
  });

  test('survives a save and a load', () {
    final first = AmneziaProfile.parse(_config, name: 'تست');
    final second = AmneziaProfile.fromJson(first.toJson());
    expect(second, isNotNull);
    expect(second!.name, 'تست');
    expect(second.endpoint, first.endpoint);
    expect(second.config, first.config);
    expect(second.addedAt, first.addedAt);
  });

  test('a stored profile with a broken config is dropped', () {
    final stored = AmneziaProfile.parse(_config).toJson();
    stored['config'] = 'not a config';
    expect(AmneziaProfile.fromJson(stored), isNull);
  });
}
