import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/vpngate.dart';

const String _ovpn = '''
client
dev tun
proto tcp
remote 219.100.37.206 443
cipher AES-128-CBC
auth SHA1
<ca>
-----BEGIN CERTIFICATE-----
MIIB
-----END CERTIFICATE-----
</ca>
''';

String _row({
  String host = 'public-vpn-219',
  String ip = '219.100.37.206',
  String countryShort = 'JP',
  String config = '',
}) {
  final encoded = base64.encode(utf8.encode(config));
  return '$host,$ip,3036875,8,181754898,Japan,$countryShort,174,10808599799,'
      '2658118,230136798157598,2weeks,Daiyuu Nobori_,,$encoded';
}

String _csv(List<String> rows) {
  return '*vpn_servers\n'
      '#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,'
      'Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,'
      'OpenVPN_ConfigData_Base64\n'
      '${rows.join('\n')}\n*\n';
}

void main() {
  test('reads the columns of a row', () {
    final servers = VpnGateCsv.parse(_csv([_row(config: _ovpn)]));
    expect(servers, hasLength(1));
    final server = servers.single;
    expect(server.hostName, 'public-vpn-219');
    expect(server.ip, '219.100.37.206');
    expect(server.countryShort, 'JP');
    expect(server.sessions, 174);
    expect(server.score, 3036875);
  });

  test('reads the endpoint from the OpenVPN profile', () {
    final server = VpnGateCsv.parse(_csv([_row(config: _ovpn)])).single;
    expect(server.remoteHost, '219.100.37.206');
    expect(server.remotePort, 443);
  });

  test('gives back the OpenVPN text', () {
    final server = VpnGateCsv.parse(_csv([_row(config: _ovpn)])).single;
    expect(server.ovpnText(), contains('remote 219.100.37.206 443'));
  });

  test('skips the sentinel, the header and rows without a config', () {
    final servers = VpnGateCsv.parse(
      _csv([
        _row(config: _ovpn),
        _row(host: 'no-config', config: ''),
      ]),
    );
    expect(servers, hasLength(1));
  });

  test('turns a bad country code into XX', () {
    final server =
        VpnGateCsv.parse(_csv([_row(countryShort: 'J1', config: _ovpn)])).single;
    expect(server.countryShort, 'XX');
  });

  test('keeps the IP when the base64 is broken', () {
    const line = 'broken,1.2.3.4,10,12,1000,Japan,JP,1,1,1,1,1,op,,not-base64';
    final server = VpnGateCsv.parse(_csv([line])).single;
    expect(server.remoteHost, '1.2.3.4');
    expect(server.remotePort, 0);
  });

  test('speed comes out in Mbps', () {
    final server = VpnGateCsv.parse(_csv([_row(config: _ovpn)])).single;
    expect(server.speedMbps(), closeTo(1454.0, 1.0));
  });

  test('marks the relays of the project itself', () {
    final official = VpnGateCsv.parse(_csv([_row(config: _ovpn)])).single;
    final volunteer = VpnGateCsv
        .parse(_csv([_row(host: 'vpn123456', config: _ovpn)])).single;
    expect(official.isOfficialRelay, isTrue);
    expect(volunteer.isOfficialRelay, isFalse);
  });

  test('an empty text gives no servers and does not throw', () {
    expect(VpnGateCsv.parse(''), isEmpty);
    expect(VpnGateCsv.parse('*vpn_servers\n*\n'), isEmpty);
  });

  test('the list shipped in the app reads', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final csv = await rootBundle.loadString('assets/vpngate_default_servers.csv');
    final servers = VpnGateCsv.parse(csv);
    expect(servers.length, greaterThan(20));
    expect(servers.where((s) => s.remotePort > 0).length, servers.length);
    expect(servers.first.ovpnText(), contains('remote '));
  });
}
