import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String methodBody(String source, String marker) {
  final start = source.indexOf(marker);
  if (start < 0) return '';
  final paramsStart = source.indexOf('(', start);
  var parenDepth = 0;
  var paramsEnd = -1;
  for (var i = paramsStart; i < source.length; i++) {
    if (source[i] == '(') parenDepth++;
    if (source[i] == ')') {
      parenDepth--;
      if (parenDepth == 0) {
        paramsEnd = i;
        break;
      }
    }
  }
  if (paramsEnd < 0) return '';
  final brace = source.indexOf('{', paramsEnd);
  if (brace < 0) return '';
  var depth = 0;
  for (var i = brace; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}') {
      depth--;
      if (depth == 0) return source.substring(brace, i + 1);
    }
  }
  return '';
}

bool hasIndex(
  List<dynamic> indexes,
  String collection,
  List<String> fields,
) {
  return indexes.any((raw) {
    final index = raw as Map<String, dynamic>;
    if (index['collectionGroup'] != collection) return false;
    if (index['queryScope'] != 'COLLECTION') return false;
    final actual = (index['fields'] as List<dynamic>).map((rawField) {
      final field = rawField as Map<String, dynamic>;
      final order = field['order'] as String?;
      return order == null
          ? field['fieldPath'] as String
          : '${field['fieldPath']}:$order';
    }).toList();
    if (actual.length != fields.length) return false;
    for (var i = 0; i < fields.length; i++) {
      if (actual[i] != fields[i]) return false;
    }
    return true;
  });
}

void main() {
  final service = File('lib/core/services/firestore_service.dart')
      .readAsStringSync();
  final notification = File('lib/providers/notification_provider.dart')
      .readAsStringSync();
  final waiting = File('lib/features/sessions/widgets/assistant_waiting_screen.dart')
      .readAsStringSync();

  test('N-05/S4-04: removed sweep and unused session readers are gone', () {
    expect(service.contains('cleanupExpiredRequests'), isFalse);
    expect(service.contains('pendingSessionsForAssistant'), isFalse);
    expect(service.contains('activeSessionsForUser'), isFalse);
    expect(notification.contains('cleanupExpiredRequests'), isFalse);
  });

  test('R3-10: claim has no pre-read and no direct notification', () {
    final body = methodBody(
      service,
      'Future<RecitationClaimResult> claimRecitationRequest(',
    );
    expect(body, isNotEmpty);
    expect(body.contains('preDoc'), isFalse);
    expect(body.contains('_createNotification'), isFalse);
    expect(
      body.contains('runContendedTransaction<RecitationClaimResult>'),
      isTrue,
    );
  });

  test('N-06: createRecitationRequest sends no direct notification', () {
    final body = methodBody(
      service,
      'Future<String> createRecitationRequest(',
    );
    expect(body, isNotEmpty);
    expect(body.contains('_createNotification'), isFalse);
    expect(body.contains('return docRef.id;'), isTrue);
  });

  test('N-03: waiting screen checks the claiming assistant', () {
    expect(waiting.contains('claimedBy'), isTrue);
    expect(
      waiting.contains("data['claimedBy'] != widget.assistantUid"),
      isTrue,
    );
  });

  test('indexes: the seven new collection indexes are present', () {
    final decoded = jsonDecode(
      File('firestore.indexes.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final indexes = decoded['indexes'] as List<dynamic>;

    expect(
      hasIndex(indexes, 'recitationRequests', [
        'studentUid:ASCENDING',
        'status:ASCENDING',
        'createdAt:DESCENDING',
      ]),
      isTrue,
    );
    expect(
      hasIndex(indexes, 'recitationRequests', [
        'status:ASCENDING',
        'studentUid:ASCENDING',
        'scheduledAt:ASCENDING',
      ]),
      isTrue,
    );
    expect(
      hasIndex(indexes, 'recitationRequests', [
        'status:ASCENDING',
        'claimedBy:ASCENDING',
        'scheduledAt:ASCENDING',
      ]),
      isTrue,
    );
    expect(
      hasIndex(indexes, 'studentRequests', [
        'studentUid:ASCENDING',
        'status:ASCENDING',
        'type:ASCENDING',
        'createdAt:DESCENDING',
      ]),
      isTrue,
    );
    expect(
      hasIndex(indexes, 'studentRequests', [
        'assistantUid:ASCENDING',
        'status:ASCENDING',
        'type:ASCENDING',
        'createdAt:DESCENDING',
      ]),
      isTrue,
    );
    expect(
      hasIndex(indexes, 'sessions', [
        'status:ASCENDING',
        'studentUid:ASCENDING',
        'startedAt:DESCENDING',
      ]),
      isTrue,
    );
    expect(
      hasIndex(indexes, 'sessions', [
        'status:ASCENDING',
        'assistantUid:ASCENDING',
        'startedAt:DESCENDING',
      ]),
      isTrue,
    );
  });
}
