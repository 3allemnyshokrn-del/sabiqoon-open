import 'dart:async';

import 'package:alsheikh_app/core/utils/password_account.dart';
import 'package:alsheikh_app/features/auth/account_forms.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _fullName = Key('registration-full-name');
const _username = Key('registration-username');
const _password = Key('registration-password');
const _confirmation = Key('registration-confirmation');
const _identifier = Key('password-login-identifier');
const _loginPassword = Key('password-login-secret');
const UsernameCheck _free = (available: true, suggestions: <String>[]);

Future<void> _open(WidgetTester tester, Widget dialog) async {
  tester.view.physicalSize = const Size(800, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          return Scaffold(
            body: TextButton(
              onPressed: () =>
                  showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('Open'),
            ),
          );
        },
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder _field(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

Future<void> _enterRegistration(
  WidgetTester tester,
  String password,
  String confirmation,
) async {
  await tester.enterText(_field(_fullName), 'Member Name');
  await tester.enterText(_field(_username), 'Member');
  await tester.enterText(_field(_password), password);
  await tester.enterText(_field(_confirmation), confirmation);
  await tester.tap(find.text('ذكر'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('حفظ والدخول'));
  await tester.pumpAndSettle();
}

Future<void> _closeWarning(WidgetTester tester) async {
  expect(find.text('تنبيه'), findsOneWidget);
  await tester.tap(find.text('حسنًا'));
  await tester.pumpAndSettle();
  expect(find.text('تنبيه'), findsNothing);
}

void main() {
  for (final (password, confirmation, message) in [
    ('1234567', '1234567', 'كلمة السر يجب أن تتكون من 8 أحرف على الأقل.'),
    ('12345678', '12345679', 'كلمتا السر غير متطابقتين.'),
  ]) {
    testWidgets('registration shows $message', (tester) async {
      await _open(
        tester,
        RegistrationDialog(
          createPasswordAccount: true,
          checkUsername: (_, _) async => _free,
          register: (_) async => fail('Invalid registration must not submit'),
        ),
      );
      await _enterRegistration(tester, password, confirmation);
      expect(find.text(message), findsNWidgets(2));
      await _closeWarning(tester);
      expect(find.text(message), findsOneWidget);
    });
  }

  testWidgets('a missing full name blocks registration with a message', (
    tester,
  ) async {
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (_, _) async => _free,
        register: (_) async => fail('A missing name must not submit'),
      ),
    );
    await tester.enterText(_field(_username), 'Member');
    await tester.enterText(_field(_password), '12345678');
    await tester.enterText(_field(_confirmation), '12345678');
    await tester.tap(find.text('ذكر'));
    await tester.tap(find.text('حفظ والدخول'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل الاسم الكامل.'), findsNWidgets(2));
    await _closeWarning(tester);
    expect(find.text('أدخل الاسم الكامل.'), findsOneWidget);
  });

  testWidgets(
    'an empty Quranic CV below the fold is scrolled into view, not ignored',
    (tester) async {
      await _open(
        tester,
        RegistrationDialog(
          createPasswordAccount: true,
          checkUsername: (_, _) async => _free,
          register: (_) async => fail('An empty CV must not submit'),
        ),
      );
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      await tester.enterText(_field(_fullName), 'Member Name');
      await tester.enterText(_field(_username), 'Member');
      await tester.enterText(_field(_password), '12345678');
      await tester.enterText(_field(_confirmation), '12345678');
      await tester.ensureVisible(find.text('ذكر'));
      await tester.tap(find.text('ذكر'));
      final assistant = find.byType(CheckboxListTile);
      await tester.ensureVisible(assistant);
      await tester.tap(assistant);
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('الاسم الكامل'),
        find.byType(SingleChildScrollView),
        const Offset(0, 300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ والدخول'));
      await tester.pumpAndSettle();
      final error = find.textContaining('السيرة القرآنية يجب أن تكون');
      expect(error, findsNWidgets(2));
      await _closeWarning(tester);
      expect(error, findsOneWidget);
      final rect = tester.getRect(error);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(600));
    },
  );

  testWidgets('an already-registered Gmail shows its reason in a popup', (
    tester,
  ) async {
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (_, _) async => _free,
        register: (_) async =>
            throw FirebaseAuthException(code: 'email-already-in-use'),
      ),
    );
    await _enterRegistration(tester, '12345678', '12345678');
    const reason =
        'اسم المستخدم هذا مسجّل بالفعل. إذا كان حسابك، اضغط «إلغاء» ثم «لدي حساب» '
        'للدخول، أو اختر اسم مستخدم آخر.';
    expect(find.text(reason), findsNWidgets(2));
    await _closeWarning(tester);
    expect(find.text('حفظ والدخول'), findsOneWidget);
  });

  testWidgets('a Gmail already used by another account is named as the cause', (
    tester,
  ) async {
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (_, _) async => _free,
        register: (_) async =>
            throw FirebaseAuthException(code: 'email-already-in-use'),
      ),
    );
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(TextFormField, 'الجيميل (اختياري)'),
        matching: find.byType(EditableText),
      ),
      'used@gmail.com',
    );
    await _enterRegistration(tester, '12345678', '12345678');
    const reason =
        'هذا الجيميل مستخدم بالفعل في حساب آخر على التطبيق. اكتب جيميل مختلفًا، '
        'أو احذفه واترك الخانة فارغة.';
    expect(find.text(reason), findsNWidgets(2));
    await _closeWarning(tester);
  });

  testWidgets('an Arabic username registers without Gmail', (tester) async {
    RegistrationData? received;
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (_, _) async => _free,
        register: (data) async => received = data,
      ),
    );
    await tester.enterText(_field(_fullName), 'سابقون');
    await tester.enterText(_field(_username), 'سابقون2');
    await tester.enterText(_field(_password), '12345678');
    await tester.enterText(_field(_confirmation), '12345678');
    await tester.tap(find.text('ذكر'));
    await tester.tap(find.text('حفظ والدخول'));
    await tester.pumpAndSettle();
    expect(find.text('تنبيه'), findsNothing);
    expect(received?.username, 'سابقون2');
    expect(received?.gmail, isEmpty);
  });

  testWidgets('a username with symbols or diacritics explains the rule', (
    tester,
  ) async {
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (_, _) async => _free,
        register: (_) async => fail('An invalid username must not submit'),
      ),
    );
    await tester.enterText(_field(_fullName), 'سابقون');
    await tester.enterText(_field(_username), 'سَابِقون!');
    await tester.enterText(_field(_password), '12345678');
    await tester.enterText(_field(_confirmation), '12345678');
    await tester.tap(find.text('ذكر'));
    await tester.tap(find.text('حفظ والدخول'));
    await tester.pumpAndSettle();
    const rule =
        'اسم المستخدم يقبل الحروف العربية أو الإنجليزية والأرقام، والنقطة (.) '
        'والشرطة (-) والشرطة السفلية (_)، بدون مسافات أو تشكيل أو رموز أخرى.';
    expect(find.text(rule), findsNWidgets(2));
    await _closeWarning(tester);
  });

  testWidgets('registration blocks a taken username and offers a suggestion', (
    tester,
  ) async {
    final checks = <(String, bool)>[];
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (username, suggest) async {
          checks.add((username, suggest));
          return username == 'member'
              ? (available: false, suggestions: ['member1', 'member2'])
              : _free;
        },
        register: (_) async => fail('A taken username must not submit'),
      ),
    );
    await _enterRegistration(tester, '12345678', '12345678');
    expect(find.textContaining('أسماء متاحة'), findsOneWidget);
    await _closeWarning(tester);
    expect(find.text('اسم المستخدم "member" غير متاح'), findsOneWidget);
    expect(find.text('member1'), findsOneWidget);
    // Leaving the field and pressing save ask about "member" only once, and
    // that one request also brings the suggestions.
    expect(checks, [('member', true)]);
  });

  testWidgets('a free username is checked once across focus changes and save', (
    tester,
  ) async {
    var checks = 0;
    RegistrationData? received;
    await _open(
      tester,
      RegistrationDialog(
        createPasswordAccount: true,
        checkUsername: (_, _) async {
          checks++;
          return _free;
        },
        register: (data) async => received = data,
      ),
    );
    await tester.enterText(_field(_username), 'member');
    // Moving to another field asks the server once.
    await tester.enterText(_field(_fullName), 'Member Name');
    await tester.pumpAndSettle();
    expect(checks, 1);
    // Returning to the unchanged name and leaving again asks nothing.
    await tester.tap(_field(_username));
    await tester.pumpAndSettle();
    await tester.enterText(_field(_password), '12345678');
    await tester.enterText(_field(_confirmation), '12345678');
    await tester.tap(find.text('ذكر'));
    await tester.tap(find.text('حفظ والدخول'));
    await tester.pumpAndSettle();
    expect(received?.username, 'member');
    expect(checks, 1);
  });

  testWidgets(
    'Gmail is optional and both recovery and password visibility are explained',
    (tester) async {
      RegistrationData? received;
      await _open(
        tester,
        RegistrationDialog(
          createPasswordAccount: true,
          checkUsername: (_, _) async => _free,
          register: (data) async => received = data,
        ),
      );
      expect(
        find.text(
          'إضافة الجيميل اختيارية، وهي الطريقة الوحيدة لاسترجاع كلمة السر إذا نسيتها. '
          'يجب ألا يكون الجيميل مستخدمًا في حساب آخر على التطبيق.',
        ),
        findsOneWidget,
      );
      final showPassword = find.descendant(
        of: find.byKey(_password),
        matching: find.byTooltip('إظهار كلمة السر'),
      );
      expect(
        tester.widget<EditableText>(_field(_password)).obscureText,
        isTrue,
      );
      await tester.tap(showPassword);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(_field(_password)).obscureText,
        isFalse,
      );
      await _enterRegistration(tester, '12345678', '12345678');
      expect(received?.username, 'member');
      expect(received?.gmail, isEmpty);
      expect(received?.password, '12345678');
    },
  );

  for (final (identifier, email) in [
    (' Member ', 'member@users.sabiqoon.web.app'),
    ('Member@gmail.com', 'member@gmail.com'),
  ]) {
    testWidgets('password login resolves $identifier', (tester) async {
      String? receivedEmail;
      String? receivedPassword;
      await _open(
        tester,
        PasswordLoginDialog(
          signIn: (address, password) async {
            receivedEmail = address;
            receivedPassword = password;
            return true;
          },
          resetPassword: (_) async => fail('Sign-in must not send a reset'),
        ),
      );
      await tester.enterText(_field(_identifier), identifier);
      await tester.enterText(_field(_loginPassword), '12345678');
      await tester.tap(find.text('دخول'));
      await tester.pumpAndSettle();
      expect(receivedEmail, email);
      expect(receivedPassword, '12345678');
      expect(find.byType(PasswordLoginDialog), findsNothing);
    });
  }

  testWidgets('username sign-in failure gives a generic error and Gmail hint', (
    tester,
  ) async {
    await _open(
      tester,
      PasswordLoginDialog(
        signIn: (_, _) async =>
            throw FirebaseAuthException(code: 'user-not-found'),
        resetPassword: (_) async {},
      ),
    );
    await tester.enterText(_field(_identifier), 'member');
    await tester.enterText(_field(_loginPassword), '12345678');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();
    expect(find.textContaining('بيانات الدخول غير صحيحة.'), findsOneWidget);
    expect(
      find.textContaining('الحساب المسجّل بالجيميل يدخل باستخدام الجيميل.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'reset needs Gmail and shows the same confirmation on success or failure',
    (tester) async {
      final resets = <String>[];
      await _open(
        tester,
        PasswordLoginDialog(
          signIn: (_, _) async => fail('Reset must not sign in'),
          resetPassword: (gmail) async {
            resets.add(gmail);
            if (resets.length > 1) {
              throw FirebaseAuthException(code: 'user-not-found');
            }
          },
        ),
      );
      final reset = find.text('نسيت كلمة السر؟');
      await tester.enterText(_field(_identifier), 'member');
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'لاسترجاع كلمة السر، أدخل الجيميل الذي استخدمته عند التسجيل.',
        ),
        findsOneWidget,
      );
      expect(resets, isEmpty);

      for (final address in ['Member@gmail.com', 'missing@gmail.com']) {
        await tester.enterText(_field(_identifier), address);
        await tester.tap(reset);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'إذا كان الجيميل مرتبطًا بحساب، سيصلك رابط إعادة تعيين كلمة السر.',
          ),
          findsOneWidget,
        );
      }
      expect(resets, ['member@gmail.com', 'missing@gmail.com']);
    },
  );

  for (final passwordAccount in [true, false]) {
    for (final stalledStep in ['check', 'save']) {
      testWidgets(
        'a stalled $stalledStep stops waiting and can be retried '
        '(password account: $passwordAccount)',
        (tester) async {
          var stalled = true;
          var saved = 0;
          await _open(
            tester,
            RegistrationDialog(
              createPasswordAccount: passwordAccount,
              checkUsername: (_, _) => stalled && stalledStep == 'check'
                  ? Completer<UsernameCheck>().future
                  : Future.value(_free),
              register: (_) async {
                if (stalled) await Completer<void>().future;
                saved++;
              },
            ),
          );
          await tester.enterText(_field(_fullName), 'Member Name');
          await tester.enterText(_field(_username), 'Member');
          if (passwordAccount) {
            await tester.enterText(_field(_password), '12345678');
            await tester.enterText(_field(_confirmation), '12345678');
          }
          await tester.tap(find.text('ذكر'));
          await tester.tap(find.text('حفظ والدخول'));
          await tester.pump(const Duration(seconds: 29));
          expect(find.text('تنبيه'), findsNothing);
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
          expect(find.textContaining('لا يستجيب'), findsWidgets);
          await _closeWarning(tester);

          stalled = false;
          await tester.tap(find.text('حفظ والدخول'));
          await tester.pumpAndSettle();
          expect(saved, 1);
          expect(find.byType(RegistrationDialog), findsNothing);
        },
      );
    }
  }
}
