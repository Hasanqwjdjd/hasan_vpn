import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/openvpn_profile.dart';

const String _config = '''
client
dev tun
proto udp
remote vpn.example.com 1194
resolv-retry infinite
nobind
cipher AES-256-CBC
auth SHA256

<ca>
-----BEGIN CERTIFICATE-----
MIIB
-----END CERTIFICATE-----
</ca>
''';

void main() {
  test('reads the host, the port and the proto', () {
    final profile = OpenVpnProfile.parse(_config);
    expect(profile.host, 'vpn.example.com');
    expect(profile.port, 1194);
    expect(profile.proto, 'udp');
  });

  test('names the profile after the host', () {
    expect(OpenVpnProfile.parse(_config).name, 'vpn.example.com');
  });

  test('a given name wins over the host', () {
    expect(OpenVpnProfile.parse(_config, name: 'گرجستان').name, 'گرجستان');
  });

  test('reads the port from a separate line', () {
    final profile = OpenVpnProfile.parse(
        'client\nremote 1.2.3.4\nport 443\nproto tcp-client\n');
    expect(profile.port, 443);
    expect(profile.proto, 'tcp');
  });

  test('refuses a config with no remote line', () {
    expect(
      () => OpenVpnProfile.parse('client\ndev tun\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('refuses a remote port outside 1..65535', () {
    expect(
      () => OpenVpnProfile.parse('client\nremote 1.2.3.4 70000\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('refuses a username and password profile', () {
    expect(
      () => OpenVpnProfile.parse(
          'client\nremote 1.2.3.4 1194\nauth-user-pass\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('refuses an empty config', () {
    expect(() => OpenVpnProfile.parse('   '), throwsA(isA<FormatException>()));
  });

  test('survives a save and a load', () {
    final first = OpenVpnProfile.parse(_config, name: 'تست');
    final second = OpenVpnProfile.fromJson(first.toJson());
    expect(second, isNotNull);
    expect(second!.name, 'تست');
    expect(second.host, first.host);
    expect(second.port, first.port);
    expect(second.config, first.config);
    expect(second.addedAt, first.addedAt);
  });

  test('a stored profile with a broken config is dropped', () {
    final stored = OpenVpnProfile.parse(_config).toJson();
    stored['config'] = 'client only';
    expect(OpenVpnProfile.fromJson(stored), isNull);
  });
}
