import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/studio_plan.dart';

void main() {
  test('a plan read off the wire keeps its terms', () {
    final p = StudioPlan.fromWire({
      'id': 'p1',
      'name': 'starter',
      'quota_bytes': 1000,
      'duration_days': 30,
      'policy': {
        'expiry_mode': 'on_first_connect',
        'daily_quota_bytes': 100,
        'reset': 'daily',
        'device_limit': 2,
        'conn_limit': 3,
        'ip_limit': 4,
      },
      'template_id': 't1',
      'is_default': true,
    })!;
    expect(p.name, 'starter');
    expect(p.quotaBytes, 1000);
    expect(p.durationDays, 30);
    expect(p.expiryMode, StudioExpiryMode.onFirstConnect);
    expect(p.dailyQuotaBytes, 100);
    expect(p.reset, StudioResetPolicy.daily);
    expect(p.deviceLimit, 2);
    expect(p.connLimit, 3);
    expect(p.ipLimit, 4);
    expect(p.templateId, 't1');
    expect(p.isDefault, isTrue);
  });

  test('a plan with no id is dropped', () {
    expect(StudioPlan.fromWire({'name': 'x'}), isNull);
  });

  test('unlimited volume and open ended', () {
    const p = StudioPlan(id: 'p2', name: 'x');
    expect(p.isUnlimitedVolume, isTrue);
    expect(p.isOpenEnded, isTrue);
  });
}
