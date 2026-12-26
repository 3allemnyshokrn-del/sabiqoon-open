// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:alsheikh_app/features/competitions/competition_standings_source.dart';
import 'package:alsheikh_app/features/competitions/widgets/competition_progress_indicators.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/competition_ui_firestore.dart';
import 'competition_entry_ui_test.dart' show challenge;

class _ProgressFirestore extends CompetitionUiFirestore {
  final watches = <StreamController<DocumentSnapshot<Map<String, dynamic>>>>[];

  @override
  UiCollection collection(String path) => _ProgressCollection(this, path);
}

class _ProgressCollection extends UiCollection {
  _ProgressCollection(_ProgressFirestore super.db, super.path);

  @override
  UiDocument doc([String? id]) =>
      _ProgressDocument(db as _ProgressFirestore, '$path/$id');
}

class _ProgressDocument extends UiDocument {
  _ProgressDocument(_ProgressFirestore super.db, super.path);

  @override
  UiCollection collection(String collectionPath) =>
      _ProgressCollection(db as _ProgressFirestore, '$path/$collectionPath');

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #snapshots) {
      final watch = StreamController<DocumentSnapshot<Map<String, dynamic>>>();
      (db as _ProgressFirestore).watches.add(watch);
      return watch.stream;
    }
    return super.noSuchMethod(invocation);
  }
}

Widget wrap(Widget child) => MaterialApp(
  theme: ThemeData.dark(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ),
);

CompetitionTimeProgress timeAt(
  DateTime now, {
  required DateTime start,
  required DateTime end,
}) => CompetitionTimeProgress.compute(startDate: start, endDate: end, now: now);

void main() {
  // Seven-day window: 1 Dec 00:00 through 7 Dec 23:59:59, as the app stores it.
  final weekStart = DateTime(2026, 12, 1);
  final weekEnd = DateTime(2026, 12, 7, 23, 59, 59);

  group('time window', () {
    test('exact start is zero percent with six calendar days left', () {
      final progress = timeAt(weekStart, start: weekStart, end: weekEnd);
      expect(progress.phase, CompetitionTimePhase.running);
      expect(progress.percent, 0);
      expect(progress.elapsedFraction, 0);
      expect(progress.daysRemaining, 6);
      expect(progress.statusText, 'باقي 6 أيام');
    });

    test('midpoint shows fifty percent and three days left', () {
      final progress = timeAt(
        DateTime(2026, 12, 4, 12),
        start: weekStart,
        end: weekEnd,
      );
      expect(progress.percent, 50);
      expect(progress.elapsedFraction, closeTo(0.5, 0.0001));
      expect(progress.statusText, 'باقي 3 أيام');
    });

    test('one second before the end stays at ninety-nine percent', () {
      final progress = timeAt(
        weekEnd.subtract(const Duration(seconds: 1)),
        start: weekStart,
        end: weekEnd,
      );
      expect(progress.phase, CompetitionTimePhase.running);
      expect(progress.percent, 99);
      expect(progress.statusText, 'ينتهي اليوم');
    });

    test('exact end is one hundred percent and still ends today', () {
      final progress = timeAt(weekEnd, start: weekStart, end: weekEnd);
      expect(progress.phase, CompetitionTimePhase.running);
      expect(progress.percent, 100);
      expect(progress.elapsedFraction, 1);
      expect(progress.statusText, 'ينتهي اليوم');
    });

    test('after the end is ended, full, and says انتهت', () {
      final progress = timeAt(
        weekEnd.add(const Duration(seconds: 1)),
        start: weekStart,
        end: weekEnd,
      );
      expect(progress.phase, CompetitionTimePhase.ended);
      expect(progress.percent, 100);
      expect(progress.elapsedFraction, 1);
      expect(progress.statusText, 'انتهت');
    });

    test('before the start counts calendar days and stays at zero', () {
      final progress = timeAt(
        DateTime(2026, 11, 28, 18),
        start: weekStart,
        end: weekEnd,
      );
      expect(progress.phase, CompetitionTimePhase.upcoming);
      expect(progress.percent, 0);
      expect(progress.elapsedFraction, 0);
      expect(progress.daysUntilStart, 3);
      expect(progress.statusText, 'تبدأ بعد 3 أيام');
    });

    test('same calendar day before the start hour says starts today', () {
      final start = DateTime(2026, 12, 1, 9);
      final progress = timeAt(
        DateTime(2026, 12, 1, 6),
        start: start,
        end: weekEnd,
      );
      expect(progress.phase, CompetitionTimePhase.upcoming);
      expect(progress.statusText, 'تبدأ اليوم');
    });

    test('percent floors partial progress instead of rounding it up', () {
      final start = DateTime(2026, 1, 1);
      final end = start.add(const Duration(seconds: 1000));
      final progress = timeAt(
        start.add(const Duration(seconds: 289)),
        start: start,
        end: end,
      );
      expect(progress.percent, 28);

      final shortEnd = start.add(const Duration(microseconds: 999));
      final shortProgress = timeAt(
        start.add(const Duration(microseconds: 500)),
        start: start,
        end: shortEnd,
      );
      expect(shortProgress.percent, 50);
      expect(shortProgress.elapsedFraction, closeTo(0.5, 0.001));
    });

    test('a zero-length window never divides by zero', () {
      final instant = DateTime(2026, 12, 1, 12);
      final before = timeAt(
        DateTime(2026, 12, 1, 11),
        start: instant,
        end: instant,
      );
      expect(before.percent, 0);
      expect(before.elapsedFraction, 0);
      expect(before.statusText, 'تبدأ اليوم');

      final after = timeAt(
        DateTime(2026, 12, 1, 13),
        start: instant,
        end: instant,
      );
      expect(after.percent, 100);
      expect(after.elapsedFraction, 1);
      expect(after.statusText, 'انتهت');

      final exact = timeAt(instant, start: instant, end: instant);
      expect(exact.elapsedFraction.isFinite, isTrue);
      expect(exact.percent, 100);
    });

    test('day counts follow Arabic agreement after بعد', () {
      final start = DateTime(2027, 1, 1);
      final end = DateTime(2027, 1, 31, 23, 59, 59);
      final expected = {
        1: 'تبدأ بعد يوم',
        2: 'تبدأ بعد يومين',
        3: 'تبدأ بعد 3 أيام',
        10: 'تبدأ بعد 10 أيام',
        11: 'تبدأ بعد 11 يومًا',
      };
      for (final entry in expected.entries) {
        final now = DateTime(2027, 1, 1 - entry.key, 12);
        expect(
          timeAt(now, start: start, end: end).statusText,
          entry.value,
          reason: '${entry.key} days before start',
        );
      }
    });

    test('day counts follow Arabic agreement after باقي', () {
      final start = DateTime(2026, 1, 1);
      final end = DateTime(2026, 12, 31, 23, 59, 59);
      final expected = {
        1: 'باقي يوم',
        2: 'باقي يومان',
        3: 'باقي 3 أيام',
        10: 'باقي 10 أيام',
        11: 'باقي 11 يومًا',
      };
      for (final entry in expected.entries) {
        final now = DateTime(2026, 12, 31 - entry.key, 12);
        final progress = timeAt(now, start: start, end: end);
        expect(progress.daysRemaining, entry.key);
        expect(progress.statusText, entry.value, reason: '${entry.key} left');
      }
    });
  });

  group('size and percentage source', () {
    test('hifz uses the inclusive page range', () {
      final competition = challenge('c', endPage: 5);
      expect(competitionSizeInPages(competition), 5);
    });

    test('tadabbur uses the frozen manifest count, or zero when missing', () {
      expect(
        competitionSizeInPages(
          challenge('t', type: 'tadabbur', endPage: 604, eligiblePagesCount: 2),
        ),
        2,
      );
      expect(
        competitionSizeInPages(challenge('t', type: 'tadabbur', endPage: 604)),
        0,
      );
    });

    test('size is the denominator of the standing percentage', () {
      final hifz = challenge('c', endPage: 5);
      final hifzStanding = CompetitionStanding.fromData(hifz, 'me', {
        'cycleId': 'c',
        'completedPages': [1, 2, 4, 5],
      });
      expect(
        hifzStanding!.percent,
        closeTo(4 * 100 / competitionSizeInPages(hifz), 0.0001),
      );

      final tadabbur = challenge(
        'tadabbur-percent',
        type: 'tadabbur',
        cycle: 'tadabbur-cycle',
        endPage: 604,
        eligiblePagesCount: 4,
      );
      final tadabburStanding = CompetitionStanding.fromData(
        tadabbur,
        'member',
        {
          'cycleId': 'tadabbur-cycle',
          'completedPages': [3],
        },
      );
      expect(
        tadabburStanding!.percent,
        closeTo(1 * 100 / competitionSizeInPages(tadabbur), 0.0001),
      );
    });
  });

  group('indicator widgets', () {
    testWidgets('time bar shows dates, bar value, and status while running', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          CompetitionTimeProgressIndicator(
            startDate: weekStart,
            endDate: weekEnd,
            clock: () => DateTime(2026, 12, 4, 12),
          ),
        ),
      );

      expect(find.text('من 2026/12/01 إلى 2026/12/07'), findsOneWidget);
      expect(find.text('باقي 3 أيام'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.5, 0.001));
      expect(tester.takeException(), isNull);
    });

    testWidgets('time bar shows the upcoming and ended wording', (
      tester,
    ) async {
      var now = DateTime(2026, 12, 7, 12);
      await tester.pumpWidget(
        wrap(
          CompetitionTimeProgressIndicator(
            startDate: DateTime(2026, 12, 10),
            endDate: DateTime(2026, 12, 16, 23, 59, 59),
            clock: () => now,
          ),
        ),
      );
      expect(find.text('تبدأ بعد 3 أيام'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      now = DateTime(2026, 12, 20, 12);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('انتهت'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('time bar refreshes its labels every minute', (tester) async {
      var now = DateTime(2026, 12, 4, 12);
      await tester.pumpWidget(
        wrap(
          CompetitionTimeProgressIndicator(
            startDate: weekStart,
            endDate: weekEnd,
            clock: () => now,
          ),
        ),
      );
      expect(find.text('50%'), findsOneWidget);

      now = DateTime(2026, 12, 4, 18);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('53%'), findsOneWidget);
      expect(find.text('50%'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('pages bar tracks the standing and replaces its subscription', (
      tester,
    ) async {
      final db = _ProgressFirestore();
      Widget pages({String? cycle, int endPage = 5}) => wrap(
        CompetitionPagesProgressIndicator(
          firestore: db,
          competition: challenge('c', cycle: cycle, endPage: endPage),
          userId: 'me',
        ),
      );

      final loading = find.text('جارٍ تحميل تقدمك…');
      final failed = find.text('تعذر تحميل تقدمك الآن');
      final bar = find.byType(LinearProgressIndicator);
      await tester.pumpWidget(pages());
      expect(loading, findsOneWidget);
      expect(bar, findsNothing);
      final original = db.watches.single;
      original.add(
        UiDocumentSnapshot('me', {
          'cycleId': 'c',
          'completedPages': [1, 2, 4, 5],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('أنجزت 4 من 5 صفحة'), findsOneWidget);
      // Pages bar shows one decimal (commit 32a341d).
      expect(find.text('80.0%'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0.8);

      await tester.pumpWidget(pages());
      expect(db.watches.single, same(original));
      expect(original.hasListener, isTrue);
      original.addError(StateError('progress read failed'));
      await tester.pumpAndSettle();
      expect(failed, findsOneWidget);
      expect(bar, findsNothing);

      await tester.pumpWidget(pages(cycle: 'next', endPage: 6));
      expect(db.watches, hasLength(2));
      expect(original.hasListener, isFalse);
      expect(loading, findsOneWidget);
      expect(failed, findsNothing);
      final replacement = db.watches.last;
      replacement.add(
        UiDocumentSnapshot('me', {
          'cycleId': 'next',
          'completedPages': [1, 2, 4, 5],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('أنجزت 4 من 6 صفحة'), findsOneWidget);
      expect(find.text('66.7%'), findsOneWidget);
      expect(
        tester.widget<LinearProgressIndicator>(bar).value,
        closeTo(2 / 3, 0.001),
      );

      await tester.pumpWidget(const SizedBox());
      expect(replacement.hasListener, isFalse);
      await tester.pumpWidget(pages(cycle: 'next', endPage: 6));
      expect(db.watches, hasLength(3));
      expect(db.watches.last.hasListener, isTrue);
      expect(loading, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      // Closing a single-subscription stream with no listener waits for a
      // listener, so do not await the close: that would hang the test.
      for (final watch in db.watches) {
        unawaited(watch.close());
      }
    });

    testWidgets('missing progress document reads as zero of the known total', (
      tester,
    ) async {
      final db = CompetitionUiFirestore();
      await tester.pumpWidget(
        wrap(
          CompetitionPagesProgressIndicator(
            firestore: db,
            competition: challenge('c', endPage: 5),
            userId: 'me',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('أنجزت 0 من 5 صفحة'), findsOneWidget);
      expect(find.text('0.0%'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'unknown tadabbur size drops the total but keeps zero percent',
      (tester) async {
        final db = CompetitionUiFirestore()
          ..documents['competitions/t/progress/me'] = {
            'cycleId': 't',
            'completedPages': [3],
          };
        await tester.pumpWidget(
          wrap(
            CompetitionPagesProgressIndicator(
              firestore: db,
              competition: challenge('t', type: 'tadabbur', endPage: 604),
              userId: 'me',
            ),
          ),
        );
        await tester.pump();

        expect(find.text('أنجزت 1 صفحة'), findsOneWidget);
        expect(find.text('0.0%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
