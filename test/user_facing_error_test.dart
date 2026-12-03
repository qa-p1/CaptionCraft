import 'package:caption_craft/core/utils/user_facing_error.dart';
import 'package:flutter_test/flutter_test.dart';

class _PackException implements Exception {
  @override
  String toString() => 'AssetPackException: The pack is damaged.';
}

void main() {
  test('drops the prefixes Dart adds to errors', () {
    expect(userFacingError(StateError('Link expired.')), 'Link expired.');
    expect(userFacingError(ArgumentError('Bad link.')), 'Bad link.');
    expect(userFacingError(Exception('Offline.')), 'Offline.');
    expect(userFacingError(const FormatException('Not JSON.')), 'Not JSON.');
    expect(userFacingError(_PackException()), 'The pack is damaged.');
    expect(userFacingError(Exception(StateError('Nested.'))), 'Nested.');
  });

  test('keeps ordinary sentences, falls back when empty, and truncates', () {
    expect(userFacingError('Error rate is high.'), 'Error rate is high.');
    expect(userFacingError(Exception('')), 'Something went wrong. Try again.');
    expect(userFacingError('x' * 400, maxLength: 10), '${'x' * 9}…');
  });
}
