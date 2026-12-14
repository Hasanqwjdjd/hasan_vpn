import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/mae_probe.dart';
import 'package:hasan_vpn/models/mae_service.dart';

void main() {
  test('a country signature wins over a good status', () {
    const spec = ProbeSpec(
      url: 'https://api.openai.com/v1/models',
      geoSignatures: <String>['unsupported_country'],
      okSignatures: <String>['api key'],
    );
    expect(
      MaeProbe.classify(403, '{"error":{"code":"unsupported_country"}}', spec),
      MaeVerdict.geoBlocked,
    );
  });

  test('a known signature means the service answered', () {
    const spec = ProbeSpec(
      url: 'https://api.openai.com/v1/models',
      geoSignatures: <String>['unsupported_country'],
      okSignatures: <String>['api key'],
    );
    expect(
      MaeProbe.classify(401, '{"error":{"message":"You need an API key"}}', spec),
      MaeVerdict.ok,
    );
  });

  test('a page without the expected signature is not called ok', () {
    const spec = ProbeSpec(
      url: 'https://www.instagram.com/',
      okSignatures: <String>['instagram'],
    );
    expect(MaeProbe.classify(200, '<html>blocked</html>', spec),
        MaeVerdict.error);
  });

  test('a 204 with no signatures is ok', () {
    const spec = ProbeSpec(url: 'https://www.google.com/generate_204');
    expect(MaeProbe.classify(204, '', spec), MaeVerdict.ok);
  });

  test('a server error is not ok', () {
    const spec = ProbeSpec(url: 'https://example.com/');
    expect(MaeProbe.classify(502, '', spec), MaeVerdict.error);
  });

  test('merge keeps the count and the newest verdict', () {
    const older = MaeProbeResult(
      serviceId: 'github',
      route: 'direct',
      verdict: MaeVerdict.unreachable,
      failures: 2,
      successes: 1,
      ms: 300,
      at: 100,
    );
    const fresh = MaeProbeResult(
      serviceId: 'github',
      route: 'direct',
      verdict: MaeVerdict.ok,
      successes: 1,
      ms: 200,
      at: 500,
    );
    final merged = fresh.merge(older);
    expect(merged.verdict, MaeVerdict.ok);
    expect(merged.successes, 2);
    expect(merged.failures, 2);
    expect(merged.at, 500);
    expect(merged.ms, 270);
  });

  test('a result survives json', () {
    const result = MaeProbeResult(
      serviceId: 'telegram',
      route: 'tunnel',
      verdict: MaeVerdict.ok,
      ms: 120,
      successes: 1,
      at: 42,
      note: 'tcp via tunnel',
    );
    final back = MaeProbeResult.fromJson(result.toJson());
    expect(back.serviceId, 'telegram');
    expect(back.route, 'tunnel');
    expect(back.verdict, MaeVerdict.ok);
    expect(back.ms, 120);
    expect(back.note, 'tcp via tunnel');
  });
}
