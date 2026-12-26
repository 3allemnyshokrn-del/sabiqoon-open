import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';

import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:alsheikh_app/features/competitions/create_competition_screen.dart';
import 'package:alsheikh_app/features/competitions/competitions_screen.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:alsheikh_app/providers/competition_provider.dart';

/// مزيف للصلاحيات: يُحقن من خلاله مستخدم مخوّل (مدير) أو مستخدم عادي
/// دون أي اتصال بـ Firebase أو Firestore.
class FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  FakeAuthProvider._({
    required AppUser? user,
    required bool admin,
    required bool assistant,
  }) : _fakeUser = user,
       _admin = admin,
       _assistant = assistant;

  factory FakeAuthProvider.admin({String uid = 'admin-uid'}) {
    return FakeAuthProvider._(
      user: AppUser(
        uid: uid,
        email: 'admin@example.com',
        fullName: 'مشرف',
        username: 'admin',
        gender: 'male',
        role: UserRole.admin,
        createdAt: DateTime(2024, 1, 1),
      ),
      admin: true,
      assistant: false,
    );
  }

  /// مستخدم مسجّل الدخول لكنه لا يملك صلاحية إنشاء المنافسات.
  factory FakeAuthProvider.withoutStudents() {
    return FakeAuthProvider._(
      user: AppUser(
        uid: 'student-uid',
        email: 'student@example.com',
        fullName: 'طالب',
        username: 'student',
        gender: 'male',
        role: UserRole.student,
        students: const <String>[],
        createdAt: DateTime(2024, 1, 1),
      ),
      admin: false,
      assistant: false,
    );
  }

  final AppUser? _fakeUser;
  final bool _admin;
  final bool _assistant;

  @override
  AppUser? get user => _fakeUser;

  @override
  bool get isLoggedIn => _fakeUser != null;

  @override
  bool get isAdmin => _admin;

  @override
  bool get isAssistant => _assistant;

  @override
  bool get canCreateCompetitions =>
      _admin || (_assistant && (_fakeUser?.students.isNotEmpty ?? false));

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// سجل مُقيّد بوسائط استدعاء createCompetition، بنسخة مكتوبة من النوع.
typedef CreateCall = ({
  String title,
  String type,
  String verificationType,
  String? designatedAssistantId,
  String? defaultVerificationRoute,
  int startPage,
  int endPage,
  DateTime startDate,
  DateTime endDate,
  String creatorId,
  bool isAdmin,
  bool isAssistant,
  bool isGlobal,
  bool autoExtend,
  int durationDays,
  List<String>? participantIds,
  String? recurrenceType,
  String? recurrenceTimeZone,
});

class SpyCompetitionProvider extends ChangeNotifier
    implements CompetitionProvider {
  SpyCompetitionProvider({this.failure});

  final Object? failure;
  final List<CreateCall> calls = <CreateCall>[];

  @override
  Future<String> createCompetition({
    required String title,
    required String type,
    required String verificationType,
    String? designatedAssistantId,
    String? defaultVerificationRoute,
    required int startPage,
    required int endPage,
    required DateTime startDate,
    required DateTime endDate,
    required String creatorId,
    required bool isAdmin,
    required bool isAssistant,
    bool isGlobal = true,
    bool autoExtend = false,
    int durationDays = 7,
    List<String>? participantIds,
    String? recurrenceType,
    String? recurrenceTimeZone,
    String? requestId,
    ValueChanged<int>? onExcludedParticipants,
  }) async {
    calls.add((
      title: title,
      type: type,
      verificationType: verificationType,
      designatedAssistantId: designatedAssistantId,
      defaultVerificationRoute: defaultVerificationRoute,
      startPage: startPage,
      endPage: endPage,
      startDate: startDate,
      endDate: endDate,
      creatorId: creatorId,
      isAdmin: isAdmin,
      isAssistant: isAssistant,
      isGlobal: isGlobal,
      autoExtend: autoExtend,
      durationDays: durationDays,
      participantIds: participantIds,
      recurrenceType: recurrenceType,
      recurrenceTimeZone: recurrenceTimeZone,
    ));
    if (failure case final error?) throw error;
    return 'created-competition-id';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> pumpScreen(
  WidgetTester tester, {
  required AuthProvider auth,
  required SpyCompetitionProvider spy,
  String initialType = 'hifz',
}) async {
  await tester.binding.setSurfaceSize(const Size(900, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<CompetitionProvider>.value(value: spy),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ),
  );
  navigatorKey.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: CreateCompetitionScreen(initialType: initialType),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class BrowserCompetitionProvider extends ChangeNotifier
    implements CompetitionProvider {
  final createdTypes = <String>[];
  final _createdCompetitions = <Competition>[];
  final historyCalls =
      <({bool mine, DateTime before, CompetitionHistoryCursor? after})>[];
  final historyPages = <CompetitionHistoryPage>[];

  @override
  List<Competition> get allCompetitions => _createdCompetitions;

  @override
  List<Competition> get userCompetitions => const [];

  @override
  bool get isLoading => false;

  @override
  void init(String userId) {}

  @override
  void attachCatalog(
    String uid, {
    required List<String> assistantIds,
    required bool isAdmin,
  }) {}

  @override
  void detachCatalog() {}

  @override
  Future<CompetitionHistoryPage> loadCompetitionHistory(
    String uid, {
    required List<String> assistantIds,
    required bool isAdmin,
    required bool membershipsOnly,
    required DateTime before,
    CompetitionHistoryCursor? after,
  }) async {
    historyCalls.add((mine: membershipsOnly, before: before, after: after));
    return historyPages.isEmpty
        ? (competitions: const <Competition>[], nextCursor: null)
        : historyPages.removeAt(0);
  }

  @override
  Future<String> createCompetition({
    required String title,
    required String type,
    required String verificationType,
    String? designatedAssistantId,
    String? defaultVerificationRoute,
    required int startPage,
    required int endPage,
    required DateTime startDate,
    required DateTime endDate,
    required String creatorId,
    required bool isAdmin,
    required bool isAssistant,
    bool isGlobal = true,
    bool autoExtend = false,
    int durationDays = 7,
    List<String>? participantIds,
    String? recurrenceType,
    String? recurrenceTimeZone,
    String? requestId,
    ValueChanged<int>? onExcludedParticipants,
  }) async {
    createdTypes.add(type);
    _createdCompetitions.add(
      Competition(
        id: 'new-competition',
        title: title,
        creatorId: creatorId,
        type: type,
        verificationType: verificationType,
        startPage: startPage,
        endPage: endPage,
        startDate: startDate,
        endDate: endDate,
        participants: [creatorId],
      ),
    );
    notifyListeners();
    return 'new-competition';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<BrowserCompetitionProvider> pumpCompetitionBrowser(
  WidgetTester tester, {
  String initialType = 'hifz',
}) async {
  await tester.binding.setSurfaceSize(const Size(900, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final provider = BrowserCompetitionProvider();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(
          value: FakeAuthProvider.admin(),
        ),
        ChangeNotifierProvider<CompetitionProvider>.value(value: provider),
        ChangeNotifierProvider<AppConfigProvider>(
          create: (_) => AppConfigProvider(),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: CompetitionsScreen(initialType: initialType),
      ),
    ),
  );
  await pumpBrowserTransition(tester);
  return provider;
}

Future<void> pumpBrowserTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

/// عناصر الشاشة داخل ListView، لذا نضمن إظهارها قبل أي تفاعل معها.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
}

Future<void> selectMode(WidgetTester tester, String key) async {
  final chip = find.byKey(Key(key));
  await reveal(tester, chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

Future<void> selectJuz(WidgetTester tester, int juz) async {
  final dropdown = find.byKey(const Key('juz_dropdown'));
  await reveal(tester, dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text('الجزء $juz').last);
  await tester.pumpAndSettle();
}

Future<void> enterTextIn(WidgetTester tester, String key, String value) async {
  final field = find.byKey(Key(key));
  await reveal(tester, field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<bool> isCreateEnabled(WidgetTester tester) async {
  final button = find.byKey(const Key('create_button'));
  await reveal(tester, button);
  return tester.widget<ElevatedButton>(button).enabled;
}

void main() {
  tearDown(AppNotice.hide);

  testWidgets('العنوان وحده لا يفعّل زر الإنشاء', (tester) async {
    final spy = SpyCompetitionProvider();
    await pumpScreen(tester, auth: FakeAuthProvider.admin(), spy: spy);

    expect(find.text('لم يتم اختيار نطاق المنافسة بعد'), findsWidgets);
    await enterTextIn(tester, 'title_field', 'تحدي بلا نطاق');

    expect(await isCreateEnabled(tester), isFalse);
    expect(spy.calls, isEmpty);
  });

  testWidgets('الجزء 10 يعطي 182–201 ويُرسل الوسائط الصحيحة', (tester) async {
    addTearDown(AppNotice.hide);
    final spy = SpyCompetitionProvider();
    await pumpScreen(tester, auth: FakeAuthProvider.admin(), spy: spy);

    await selectMode(tester, 'range_mode_wholeJuz');
    await selectJuz(tester, 10);
    await enterTextIn(tester, 'title_field', 'تحدي الجزء العاشر');

    expect(find.textContaining('182'), findsWidgets);
    expect(find.textContaining('201'), findsWidgets);
    expect(
      find.text('نطاق المنافسة من الصفحة 182 إلى الصفحة 201، 20 صفحة'),
      findsOneWidget,
    );
    expect(await isCreateEnabled(tester), isTrue);

    final button = find.byKey(const Key('create_button'));
    await reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(spy.calls, hasLength(1));
    final call = spy.calls.single;
    expect(call.title, 'تحدي الجزء العاشر');
    expect(call.type, 'hifz');
    expect(call.verificationType, 'assistants');
    expect(call.designatedAssistantId, isNull);
    expect(call.defaultVerificationRoute, 'assistants');
    expect(call.startPage, 182);
    expect(call.endPage, 201);
    expect(call.creatorId, 'admin-uid');
    expect(call.isAdmin, isTrue);
    expect(call.isAssistant, isFalse);
    expect(call.isGlobal, isTrue);
    expect(call.autoExtend, isFalse);
    expect(call.durationDays, 7);
    expect(call.participantIds, isNull);
    expect(call.recurrenceType, isNull);
    expect(call.recurrenceTimeZone, isNull);
    expect(call.endDate.isAfter(call.startDate), isTrue);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('الأرقام الهندية والعكسي والصفحة الواحدة وإعادة التعيين', (
    tester,
  ) async {
    final spy = SpyCompetitionProvider();
    await pumpScreen(tester, auth: FakeAuthProvider.admin(), spy: spy);

    await selectMode(tester, 'range_mode_manualPages');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('start_page_field')))
          .controller!
          .text,
      isEmpty,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('end_page_field')))
          .controller!
          .text,
      isEmpty,
    );
    expect(await isCreateEnabled(tester), isFalse);

    await enterTextIn(tester, 'start_page_field', '١٨٢');
    await enterTextIn(tester, 'end_page_field', '٢٠١');
    expect(find.textContaining('182'), findsWidgets);
    expect(find.textContaining('201'), findsWidgets);
    expect(await isCreateEnabled(tester), isTrue);

    // النطاق المعكوس يُظهر تنبيهاً داخلياً ويُعطّل الزر.
    await enterTextIn(tester, 'end_page_field', '١٨١');
    expect(
      find.textContaining('صفحة البداية أكبر من صفحة النهاية'),
      findsOneWidget,
    );
    expect(await isCreateEnabled(tester), isFalse);
    expect(
      find.textContaining('لم يتم اختيار نطاق المنافسة بعد'),
      findsWidgets,
    );

    // صفحة واحدة مسموحة.
    await enterTextIn(tester, 'start_page_field', '٥');
    await enterTextIn(tester, 'end_page_field', '٥');
    expect(find.textContaining('صفحة واحدة'), findsOneWidget);
    expect(await isCreateEnabled(tester), isTrue);

    // مغادرة الوضع لا تنقل قيمه إلى الوضع الآخر.
    await selectMode(tester, 'range_mode_wholeJuz');
    expect(find.byKey(const Key('juz_dropdown')), findsOneWidget);
    expect(find.byKey(const Key('start_page_field')), findsNothing);
    expect(find.text('اختر الجزء'), findsOneWidget);
    expect(await isCreateEnabled(tester), isFalse);

    await selectMode(tester, 'range_mode_manualPages');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('start_page_field')))
          .controller!
          .text,
      isEmpty,
    );
    expect(await isCreateEnabled(tester), isFalse);
    expect(spy.calls, isEmpty);
  });

  testWidgets('الجزء 30 ينتهي عند الصفحة 604', (tester) async {
    final spy = SpyCompetitionProvider();
    await pumpScreen(tester, auth: FakeAuthProvider.admin(), spy: spy);

    await selectMode(tester, 'range_mode_wholeJuz');
    await selectJuz(tester, 30);

    expect(find.textContaining('582'), findsWidgets);
    expect(find.textContaining('604'), findsWidgets);
    expect(find.textContaining('23 صفحة'), findsOneWidget);
    expect(await isCreateEnabled(tester), isTrue);
    expect(spy.calls, isEmpty);
  });

  testWidgets('مستخدم بلا طلاب يرى تنبيه الصلاحية دون إدخال النطاق', (
    tester,
  ) async {
    final spy = SpyCompetitionProvider();
    await pumpScreen(
      tester,
      auth: FakeAuthProvider.withoutStudents(),
      spy: spy,
      initialType: 'tadabbur',
    );

    expect(await isCreateEnabled(tester), isTrue);
    final button = find.byKey(const Key('create_button'));
    await reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('طلاب مرتبطون بحسابك في «مجتمعي»'),
      findsOneWidget,
    );
    expect(spy.calls, isEmpty);
  });

  testWidgets('رفض الخادم لإنشاء التدبر يظهر رسالة الصلاحية فقط', (
    tester,
  ) async {
    final spy = SpyCompetitionProvider(
      failure: FirebaseFunctionsException(
        code: 'permission-denied',
        message:
            'إنشاء المنافسة متاح لمن لديه طلاب مرتبطون به\n#0 CloudFunctionsHostApi.call',
      ),
    );
    await pumpScreen(
      tester,
      auth: FakeAuthProvider.admin(),
      spy: spy,
      initialType: 'tadabbur',
    );
    await selectMode(tester, 'range_mode_wholeJuz');
    await selectJuz(tester, 10);
    await enterTextIn(tester, 'title_field', 'منافسة تدبر');
    final button = find.byKey(const Key('create_button'));
    await reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(spy.calls.single.type, 'tadabbur');
    expect(
      find.text(
        'لإنشاء منافسة، يجب أن يكون لديك طلاب مرتبطون بحسابك في «مجتمعي».',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('CloudFunctionsHostApi'), findsNothing);
    expect(find.textContaining('permission-denied'), findsNothing);
    AppNotice.hide();
    await tester.pump();
  });

  testWidgets('finished and mine page independently with a stable cursor', (
    tester,
  ) async {
    final provider = await pumpCompetitionBrowser(tester);
    final ended = DateTime.now().subtract(const Duration(days: 1));
    Competition pastCompetition(String id) => Competition(
      id: id,
      title: id,
      creatorId: 'admin-uid',
      type: 'hifz',
      verificationType: 'peer',
      startPage: 1,
      endPage: 3,
      startDate: ended.subtract(const Duration(days: 1)),
      endDate: ended,
      participants: ['admin-uid'],
    );
    final cursor = (endDate: Timestamp.fromDate(ended), id: 'first page');
    provider.historyPages.addAll([
      (competitions: [pastCompetition('first page')], nextCursor: cursor),
      (competitions: [pastCompetition('second page')], nextCursor: null),
      (competitions: [pastCompetition('mine history')], nextCursor: null),
    ]);

    await tester.tap(find.text('المنتهية'));
    await pumpBrowserTransition(tester);
    expect(find.text('first page'), findsOneWidget);

    await tester.tap(find.text('تحميل المزيد'));
    await pumpBrowserTransition(tester);
    expect(find.text('first page'), findsOneWidget);
    expect(find.text('second page'), findsOneWidget);
    expect(provider.historyCalls[1].after, cursor);
    expect(provider.historyCalls[1].before, provider.historyCalls[0].before);

    await tester.tap(find.text('منافساتي'));
    await pumpBrowserTransition(tester);
    expect(provider.historyCalls[2].mine, isTrue);
    expect(provider.historyCalls[2].after, isNull);
    expect(find.text('first page'), findsNothing);
    expect(find.text('mine history'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'المنتهية'), findsOneWidget);
  });

  testWidgets('بعد إنشاء نوع آخر يفتح تبويبه ويعيد الفلتر إلى النشطة', (
    tester,
  ) async {
    final provider = await pumpCompetitionBrowser(tester);
    await tester.tap(find.text('المنتهية'));
    await pumpBrowserTransition(tester);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'المنتهية'))
          .selected,
      isTrue,
    );

    await tester.tap(find.text('إنشاء منافسة جديدة'));
    await pumpBrowserTransition(tester);
    await tester.tap(find.text('حفظ قرآن كريم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تلاوة وقراءة').last);
    await tester.pumpAndSettle();
    await selectMode(tester, 'range_mode_wholeJuz');
    await selectJuz(tester, 10);
    await enterTextIn(tester, 'title_field', 'تلاوة جديدة');
    final createButton = find.byKey(const Key('create_button'));
    await reveal(tester, createButton);
    await tester.tap(createButton);
    await pumpBrowserTransition(tester);
    await pumpBrowserTransition(tester);

    expect(provider.createdTypes, ['recitation']);
    expect(find.text('تلاوة جديدة'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('تلاوة')).style?.color,
      AppPalette.dark.accent,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'الكل'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'المنتهية'))
          .selected,
      isFalse,
    );
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('منافسة الحفظ تظهر بعد الإنشاء من تبويب التلاوة', (tester) async {
    final provider = await pumpCompetitionBrowser(
      tester,
      initialType: 'recitation',
    );
    await tester.tap(find.text('المنتهية'));
    await pumpBrowserTransition(tester);
    await tester.tap(find.text('إنشاء منافسة جديدة'));
    await pumpBrowserTransition(tester);
    await tester.tap(find.text('تلاوة وقراءة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ قرآن كريم').last);
    await tester.pumpAndSettle();
    await selectMode(tester, 'range_mode_wholeJuz');
    await selectJuz(tester, 1);
    await enterTextIn(tester, 'title_field', 'حفظ جديد');
    final createButton = find.byKey(const Key('create_button'));
    await reveal(tester, createButton);
    await tester.tap(createButton);
    await pumpBrowserTransition(tester);
    await pumpBrowserTransition(tester);

    expect(provider.createdTypes, ['hifz']);
    expect(find.text('حفظ جديد'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'الكل'))
          .selected,
      isTrue,
    );
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('إلغاء الإنشاء يحافظ على التبويب والفلتر السابقين', (
    tester,
  ) async {
    await pumpCompetitionBrowser(tester);
    await tester.tap(find.text('تلاوة'));
    await pumpBrowserTransition(tester);
    await tester.tap(find.text('المنتهية'));
    await pumpBrowserTransition(tester);
    await tester.tap(find.text('إنشاء منافسة جديدة'));
    await pumpBrowserTransition(tester);
    await tester.pageBack();
    await pumpBrowserTransition(tester);

    expect(
      tester.widget<Text>(find.text('تلاوة')).style?.color,
      AppPalette.dark.accent,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'المنتهية'))
          .selected,
      isTrue,
    );
  });
}
