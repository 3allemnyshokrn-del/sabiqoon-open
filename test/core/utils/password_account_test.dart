import 'package:alsheikh_app/core/utils/password_account.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Punycode matches RFC 3492 and the server reference values', () {
    // RFC 3492, section 7.1 (A): Arabic (Egyptian).
    expect(
      punycodeEncode(
        '\u0644\u064A\u0647\u0645\u0627\u0628\u062A\u0643\u0644\u0645\u0648'
        '\u0634\u0639\u0631\u0628\u064A\u061F',
      ),
      'egbpdaj6bu4bxfgehfvwxn',
    );
    // Same values as functions/test/username_alias.test.cjs.
    expect(punycodeEncode('سابقون'), 'mgbc5a0dual');
    expect(punycodeEncode('سابقون2'), '2-ymcd6b9dyan');
    expect(punycodeEncode('أحمد.علي_1'), '._1-6ye4cm5e8df8c');
  });

  test('decoding reverses encoding and rejects malformed input', () {
    for (final name in ['سابقون', 'سابقون2', 'أحمد.علي_1', 'محمد-٣']) {
      expect(punycodeDecode(punycodeEncode(name)), name);
    }
    expect(punycodeDecode('!!'), isNull);
  });

  test('sign-in addresses keep ASCII aliases and encode Arabic ones', () {
    expect(passwordLoginEmail(' Member '), 'member@users.sabiqoon.web.app');
    expect(passwordLoginEmail('Member@gmail.com'), 'member@gmail.com');
    expect(
      passwordLoginEmail('سابقون'),
      'xn--mgbc5a0dual@users.sabiqoon.web.app',
    );
    expect(
      usernameFromLoginEmail('xn--mgbc5a0dual@users.sabiqoon.web.app'),
      'سابقون',
    );
    expect(usernameFromLoginEmail('member@users.sabiqoon.web.app'), 'member');
    expect(usernameFromLoginEmail('member@gmail.com'), isNull);
  });

  test('password usernames accept Arabic and English but not symbols', () {
    for (final ok in ['سابقون', 'سابقون2', 'member.one', 'أحمد_علي', 'a-b']) {
      expect(isPasswordUsername(ok), isTrue, reason: ok);
    }
    for (final bad in [
      'سَابِقون', // diacritics
      'سابـقون', // tatweel
      'name!',
      '.name',
      'name.',
      'a..b',
      'xn--abc',
      'a+b',
      'a' * 65,
    ]) {
      expect(isPasswordUsername(bad), isFalse, reason: bad);
    }
  });
}
