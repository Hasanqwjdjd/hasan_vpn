import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/models/studio_template.dart';

void main() {
  test('a template read off the wire keeps its shape', () {
    final t = StudioTemplate.fromWire({
      'id': 't1',
      'name': 'ws',
      'protocol': 'v',
      'transport_type': 'ws',
      'security': {'fingerprint': 'chrome', 'alpn': ['h2']},
      'advanced': {'own_path': true},
      'nodes': ['n1'],
      'is_default': true,
    })!;
    expect(t.name, 'ws');
    expect(t.protocol, 'v');
    expect(t.transportType, 'ws');
    expect(t.fingerprint, 'chrome');
    expect(t.alpn, ['h2']);
    expect(t.ownPath, isTrue);
    expect(t.nodeIds, ['n1']);
    expect(t.isDefault, isTrue);
  });

  test('a template with no id is dropped', () {
    expect(StudioTemplate.fromWire({'name': 'x'}), isNull);
  });
}
