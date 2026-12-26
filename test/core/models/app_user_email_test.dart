import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Firestore profile ignores a legacy stored email', () {
    final user = AppUser.fromFirestore('user-id', {
      'fullName': 'Public Name',
      'username': 'public-name',
      'email': 'old@example.test',
    });

    expect(user.email, isEmpty);
    expect(user.fullName, 'Public Name');
    expect(user.username, 'public-name');
  });

  test('self email comes from Auth and is excluded from Firestore writes', () {
    final user = AppUser.fromFirestore('user-id', {
      'email': 'old@example.test',
    }, authEmail: 'current@example.test');

    expect(user.email, 'current@example.test');
    expect(user.copyWith(fullName: 'New Name').email, user.email);
    expect(user.toFirestore(), isNot(contains('email')));
  });
}
