import 'package:flutter_test/flutter_test.dart';
import 'package:hasan_vpn/services/urnetwork_service.dart';

void main() {
  test('splits the recovery phrase into words', () {
    final words = UrnetworkEngine.words('  one  two\nthree four ');
    expect(words, ['one', 'two', 'three', 'four']);
  });

  test('gives no words for an empty phrase', () {
    expect(UrnetworkEngine.words('   '), isEmpty);
  });

  test('masks the phrase to two words and the last one', () {
    expect(
      UrnetworkEngine.mask('alpha beta gamma delta epsilon'),
      'alpha beta … epsilon',
    );
  });

  test('masks a very short phrase with dots only', () {
    expect(UrnetworkEngine.mask('alpha beta'), '••••');
  });
}
