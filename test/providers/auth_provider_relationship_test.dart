import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthProvider relationship-backed assistant discovery', () {
    test('reverse student links grant assistant capability', () {
      expect(
        AuthProvider.hasAnyStudentLink(reverseStudentIds: const ['student-1']),
        isTrue,
      );
    });

    test('no linked students cannot create competitions', () {
      expect(
        AuthProvider.hasAnyStudentLink(reverseStudentIds: const ['  ']),
        isFalse,
      );
      expect(
        AuthProvider.hasAnyStudentLink(reverseStudentIds: const []),
        isFalse,
      );
    });
  });
}
