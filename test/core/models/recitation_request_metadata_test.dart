import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/recitation_request.dart';
import 'package:alsheikh_app/core/models/session.dart';

void main() {
  final createdAt = DateTime(2026, 10, 11, 9);

  test('recitation request preserves plan and extra-selection metadata', () {
    final request = RecitationRequest.fromFirestore('request-1', {
      'studentUid': 'student-1',
      'studentName': 'Student',
      'assistantUids': <String>['assistant-1'],
      'status': 'open',
      'sessionType': 'new',
      'createdAt': Timestamp.fromDate(createdAt),
      'planId': 'plan-1',
      'planSelectionMode': 'mixed',
      'segments': [
        {
          'partId': 1,
          'boardIds': [1],
          'extraNewBoardIds': [2, 3],
        },
      ],
    });

    expect(request.planId, 'plan-1');
    expect(request.planSelectionMode, 'mixed');
    expect(request.segments.single.allExtraBoardIds, [2, 3]);
    expect(request.toMap()['planId'], 'plan-1');
    expect(request.toMap()['planSelectionMode'], 'mixed');
  });

  test('session preserves plan and extra-selection metadata', () {
    final session = Session.fromFirestore('session-1', {
      'studentUid': 'student-1',
      'assistantUid': 'assistant-1',
      'status': 'completed',
      'requestedAt': Timestamp.fromDate(createdAt),
      'planId': 'plan-1',
      'planSelectionMode': 'extra_only',
      'segments': [
        {
          'partId': 1,
          'boardIds': [1],
          'extraReviewBoardIds': [4],
        },
      ],
    });

    expect(session.planId, 'plan-1');
    expect(session.planSelectionMode, 'extra_only');
    expect(session.segments.single.allExtraBoardIds, [4]);
    expect(session.toMap()['planId'], 'plan-1');
    expect(session.toMap()['planSelectionMode'], 'extra_only');
  });
}
