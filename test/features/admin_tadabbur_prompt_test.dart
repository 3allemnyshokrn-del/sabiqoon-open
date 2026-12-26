import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/question.dart';
import 'package:alsheikh_app/core/services/board_question_security_service.dart';
import 'package:alsheikh_app/features/boards/widgets/admin_tadabbur_prompt_dialog.dart';
import 'package:alsheikh_app/features/boards/widgets/admin_tadabbur_video_dialog.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:flutter/material.dart';

class RecordingTadabburService implements BoardQuestionSecurityService {
  final calls = <Map<String, Object?>>[];

  @override
  Future<void> saveTadabburContent({
    required int pageNumber,
    String? text,
    String? teaser,
    List<Map<String, dynamic>>? postQuestions,
    List<Map<String, dynamic>>? preQuestions,
  }) async {
    calls.add({
      'pageNumber': pageNumber,
      'text': text,
      'teaser': teaser,
      'post': postQuestions,
      'pre': preQuestions,
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Admin Tadabbur Prompt & PreQuestions Model Tests', () {
    test('Master Prompt contains expected instructions and JSON schema', () {
      expect(kTadabburMasterPrompt, contains('النص التدبري الذي قمت بتوليده'));
      expect(kTadabburMasterPrompt, contains('preQuestions'));
      expect(kTadabburMasterPrompt, contains('questions'));
      expect(kTadabburMasterPrompt, contains('التشكيل التام والإلزامي'));
      expect(kTadabburMasterPrompt, contains('100%'));
      expect(kTadabburMasterPrompt, contains('قيمة preQuestions نص عادي فقط'));
      expect(kTadabburMasterPrompt, contains('"preQuestions": "'));
    });

    test('Board model correctly serializes and deserializes preQuestions', () {
      final preQ = Question(
        second: 0,
        questionText: 'مَا هُوَ شُعُورُكَ عِنْدَمَا تَقْرَأُ الْآيَةَ؟',
        options: ['الْأَوَّلُ', 'الثَّانِي', 'الثَّالِثُ'],
        correctIndex: 0,
        isMandatory: false,
      );

      final postQ = Question(
        second: 0,
        questionText: 'مَا هِيَ الرِّسَالَةُ الْأَسَاسِيَّةُ؟',
        options: ['أ', 'ب', 'ج'],
        correctIndex: 1,
        isMandatory: true,
      );

      final board = Board(
        boardId: 1,
        partId: 1,
        title: 'صفحة 1',
        startSurah: 'الفاتحة',
        startVerse: '1',
        endSurah: 'الفاتحة',
        endVerse: '7',
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0.0,
        hLeft: 0.0,
        hWidth: 100.0,
        hHeight: 100.0,
        pageNumber: 1,
        questions: [postQ],
        preQuestions: [preQ],
        hasTadabbur: true,
      );

      final map = board.toMap();
      expect(map['hasTadabbur'], isTrue);
      expect((map['preQuestions'] as List).length, 1);
      expect((map['questions'] as List).length, 1);

      final restored = Board.fromFirestore('doc_1', map);
      expect(restored.preQuestions.length, 1);
      expect(
        restored.preQuestions.first.questionText,
        'مَا هُوَ شُعُورُكَ عِنْدَمَا تَقْرَأُ الْآيَةَ؟',
      );
      expect(restored.preQuestions.first.options.length, 3);
      expect(restored.preQuestions.first.correctIndex, 0);

      expect(restored.questions.length, 1);
      expect(
        restored.questions.first.questionText,
        'مَا هِيَ الرِّسَالَةُ الْأَسَاسِيَّةُ؟',
      );
      expect(restored.questions.first.correctIndex, 1);
    });

    test('Board copyWith preserves preQuestions when not updated', () {
      final preQ = Question(
        second: 0,
        questionText: 'سؤال تجريبي',
        options: ['1', '2'],
        correctIndex: 0,
      );

      final board = Board(
        boardId: 1,
        partId: 1,
        title: 'صفحة 1',
        startSurah: 'الفاتحة',
        startVerse: '1',
        endSurah: 'الفاتحة',
        endVerse: '7',
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0.0,
        hLeft: 0.0,
        hWidth: 100.0,
        hHeight: 100.0,
        preQuestions: [preQ],
      );

      final updated = board.copyWith(title: 'عنوان جديد');
      expect(updated.preQuestions.length, 1);
      expect(updated.preQuestions.first.questionText, 'سؤال تجريبي');
      expect(updated.title, 'عنوان جديد');
    });

    test('Board stores the page video and plain teaser separately', () {
      final board = Board.fromFirestore('page_42', {
        'boardId': 42,
        'pageNumber': 42,
        'partId': 3,
        'title': 'صفحة 42',
        'startSurah': 'البقرة',
        'startVerse': '1',
        'endSurah': 'البقرة',
        'endVerse': '5',
        'imageMadina': '',
        'imageShamrali': '',
        'videoUrl': 'https://example.org/legacy-audio.mp3',
        'audioUrl': '',
        'tadabburVideoUrl': 'https://youtu.be/abc123xyz00',
        'tadabburTeaser': 'تأمل الفقرة قبل الدخول للمادة.',
        'preQuestions': [],
      });

      expect(board.videoUrl, 'https://example.org/legacy-audio.mp3');
      expect(board.tadabburVideoUrl, 'https://youtu.be/abc123xyz00');
      expect(board.tadabburTeaser, 'تأمل الفقرة قبل الدخول للمادة.');
      expect(board.toMap()['tadabburVideoUrl'], board.tadabburVideoUrl);
      expect(board.toMap()['tadabburTeaser'], board.tadabburTeaser);

      final copied = board.copyWith(
        tadabburVideoUrl: 'https://youtu.be/new123',
      );
      expect(copied.tadabburTeaser, board.tadabburTeaser);
      expect(copied.tadabburVideoUrl, 'https://youtu.be/new123');
    });

    testWidgets(
      'JSON preQuestions string previews as a teaser without MCQ choices',
      (tester) async {
        addTearDown(AppNotice.hide);
        const teaser = 'فقرة تشويقية لا تحتاج إلى إجابة.';
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AdminTadabburPromptDialog(initialPageNumber: 42),
            ),
          ),
        );
        await tester.enterText(
          find.byKey(const ValueKey('tadabbur_json_input')),
          '{"preQuestions":"$teaser","questions":[]}',
        );
        final parseButton = find.byKey(const ValueKey('parse_tadabbur_json'));
        await tester.ensureVisible(parseButton);
        await tester.tap(parseButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey('tadabbur_teaser_preview')),
          findsOneWidget,
        );
        expect(find.text(teaser), findsOneWidget);
        expect(find.textContaining('أسئلة قبلية قديمة'), findsNothing);
        AppNotice.hide();
      },
    );

    testWidgets('Tadabbur editor fits a narrow phone with the keyboard open', (
      tester,
    ) async {
      addTearDown(AppNotice.hide);
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AdminTadabburPromptDialog(initialPageNumber: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('حفظ الصفحة 10'), findsOneWidget);
    });

    testWidgets('Text-only save omits the existing questions and teaser', (
      tester,
    ) async {
      addTearDown(AppNotice.hide);
      final service = RecordingTadabburService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminTadabburPromptDialog(
              initialPageNumber: 42,
              questionService: service,
            ),
          ),
        ),
      );
      final input = find.byKey(const ValueKey('tadabbur_text_input'));
      await tester.ensureVisible(input);
      await tester.enterText(input, 'نص التدبر الجديد');
      await tester.tap(find.byKey(const ValueKey('save_tadabbur_content')));
      await tester.pump();

      expect(service.calls, [
        {
          'pageNumber': 42,
          'text': 'نص التدبر الجديد',
          'teaser': null,
          'post': null,
          'pre': null,
        },
      ]);
      AppNotice.hide();
    });

    test('video link validation only accepts parseable HTTPS YouTube URLs', () {
      expect(
        AdminTadabburVideoDialog.isValidYouTubeUrl(
          'https://www.youtube.com/watch?v=abc123xyz00',
        ),
        isTrue,
      );
      expect(
        AdminTadabburVideoDialog.isValidYouTubeUrl(
          'https://youtu.be/abc123xyz00',
        ),
        isTrue,
      );
      expect(
        AdminTadabburVideoDialog.isValidYouTubeUrl(
          'http://www.youtube.com/watch?v=abc123xyz00',
        ),
        isFalse,
      );
      expect(
        AdminTadabburVideoDialog.isValidYouTubeUrl(
          'https://example.org/watch?v=abc123xyz00',
        ),
        isFalse,
      );
    });

    testWidgets('video entry refuses to save without a page number', (
      tester,
    ) async {
      addTearDown(AppNotice.hide);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AdminTadabburVideoDialog())),
      );
      await tester.enterText(
        find.byKey(const ValueKey('tadabbur_video_url')),
        'https://youtu.be/abc123xyz00',
      );
      await tester.tap(find.text('حفظ فيديو الصفحة'));
      await tester.pump();

      expect(find.text('أدخل رقم صفحة صحيحًا من 1 إلى 604.'), findsOneWidget);
      AppNotice.hide();
    });
  });
}
