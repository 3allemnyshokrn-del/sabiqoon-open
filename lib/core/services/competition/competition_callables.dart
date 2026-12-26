part of '../competition_service.dart';

Future<Object?> _callAndroidDemoFunctionsEmulator(
  String functionName,
  Map<String, dynamic> data,
) async {
  const localProjectId = 'demo-alsheikh-hifz';
  final app = Firebase.app();
  if (app.options.projectId != localProjectId) {
    throw StateError('رفض إرسال طلب محاكي الدوال لمشروع Firebase غير محلي.');
  }

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    throw FirebaseFunctionsException(
      code: 'unauthenticated',
      message: 'يجب تسجيل الدخول قبل تنفيذ العملية.',
    );
  }
  final idToken = await user.getIdToken();
  if (idToken == null || idToken.isEmpty) {
    throw FirebaseFunctionsException(
      code: 'unauthenticated',
      message: 'تعذر الحصول على جلسة حساب الاختبار المحلي.',
    );
  }

  // Android's Functions plugin requests a Firebase Installations token before
  // calling even a local emulator. Demo options intentionally have no live API
  // key, so send the documented callable envelope straight to the fixed,
  // reverse-mapped local emulator instead of contacting a Firebase service.
  final response = await http
      .post(
        Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: 15001,
          path: '$localProjectId/us-central1/$functionName',
        ),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode(<String, dynamic>{'data': data}),
      )
      .timeout(const Duration(seconds: 185));

  final decoded = jsonDecode(response.body);
  if (decoded is! Map<String, dynamic>) {
    throw FirebaseFunctionsException(
      code: 'internal',
      message: 'أعاد محاكي الدوال استجابة غير مفهومة.',
    );
  }
  final callError = decoded['error'];
  if (callError is Map) {
    final rawCode = callError['status']?.toString() ?? 'INTERNAL';
    throw FirebaseFunctionsException(
      code: rawCode.toLowerCase().replaceAll('_', '-'),
      message: callError['message']?.toString() ?? 'فشل تنفيذ الدالة المحلية.',
      details: callError['details'],
    );
  }
  if (response.statusCode < 200 ||
      response.statusCode >= 300 ||
      !decoded.containsKey('result')) {
    throw FirebaseFunctionsException(
      code: 'internal',
      message: 'تعذر إكمال الطلب على محاكي Firebase المحلي.',
      details: <String, Object?>{
        'httpStatus': response.statusCode,
        'response': response.body,
      },
    );
  }
  return decoded['result'];
}

Future<Object?> _callCompetitionCallable(
  String functionName,
  Map<String, dynamic> data,
) async {
  final useLocalAndroidCallable =
      Env.useFirebaseEmulators &&
      kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;
  if (useLocalAndroidCallable) {
    return _callAndroidDemoFunctionsEmulator(functionName, data);
  }

  final result = await FirebaseFunctions.instanceFor(
    region: 'us-central1',
  ).httpsCallable(functionName).call(data);
  return result.data;
}
