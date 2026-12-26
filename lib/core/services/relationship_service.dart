import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/student_request.dart';

class RelationshipService {
  final FirebaseFirestore _db;
  final DateTime Function() _now;

  RelationshipService({FirebaseFirestore? firestore, DateTime Function()? now})
      : _db = firestore ?? FirebaseFirestore.instance,
        _now = now ?? DateTime.now;

  /// Public requests older than this are hidden and cleaned up.
  static const Duration publicRequestWindow = Duration(hours: 24);

  /// Most public requests delivered to one assistant at a time.
  static const int publicRequestsLimit = 50;

  /// Minimum gap between two client cleanups for the same user.
  static const Duration cleanupInterval = Duration(hours: 24);

  static String cleanupPrefsKey(String uid) => 'relationshipCleanupAt_$uid';

  static String normalizeUid(String uid) => uid.trim();

  static void validateLink({
    required String studentUid,
    required String assistantUid,
  }) {
    final student = normalizeUid(studentUid);
    final assistant = normalizeUid(assistantUid);
    if (student.isEmpty || assistant.isEmpty) {
      throw ArgumentError('studentUid and assistantUid must not be empty');
    }
    if (student == assistant) {
      throw ArgumentError('A user cannot be linked as their own assistant');
    }
  }

  // Links in flight, by request id. MainScreen and Social both listen to
  // accepted requests; concurrent calls for one request share one commit.
  static final Map<String, Future<void>> _linksInFlight = {};

  Future<void> linkAssistantToStudent({
    required String studentUid,
    required String assistantUid,
    required String requestId,
  }) {
    final running = _linksInFlight[requestId];
    if (running != null) return running;
    final link = _commitLink(
      studentUid: studentUid,
      assistantUid: assistantUid,
      requestId: requestId,
    );
    _linksInFlight[requestId] = link;
    return link.whenComplete(() => _linksInFlight.remove(requestId));
  }

  Future<void> _commitLink({
    required String studentUid,
    required String assistantUid,
    required String requestId,
  }) async {
    validateLink(studentUid: studentUid, assistantUid: assistantUid);

    final student = normalizeUid(studentUid);
    final assistant = normalizeUid(assistantUid);
    debugPrint('Linking assistant=$assistant to student=$student');

    // The student's assistants list is the only link written here. The
    // assistant's legacy students mirror is no longer added.
    final batch = _db.batch();
    batch.update(_db.collection('users').doc(student), {
      'assistants': FieldValue.arrayUnion([assistant]),
      'relationshipRequestId': requestId,
    });
    batch.update(_db.collection('studentRequests').doc(requestId), {
      'status': 'completed',
    });
    await batch.commit();
  }

  // Create a relationship request
  Future<void> createRelationshipRequest({
    required String studentUid,
    required String studentName,
    required String assistantUid,
    required String assistantName,
    required String initiatorUid,
  }) async {
    final request = <String, dynamic>{
      'type': 'relationship',
      'assistantUid': assistantUid,
    };
    // The callable derives the initiator from Auth. An assistant-initiated
    // offer also supplies its target student, which the server validates
    // against the authenticated assistant UID.
    if (initiatorUid != studentUid) request['studentUid'] = studentUid;
    await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('createStudentRequest')
        .call(request);
  }

  // Get stream of pending relationship requests for a user where they are the recipient
  Stream<List<StudentRequest>> getPendingRelationshipRequestsStream({
    required String uid,
    required bool isAssistant,
  }) {
    if (isAssistant) {
      // Query where assistantUid is this user
      return _db
          .collection('studentRequests')
          .where('assistantUid', isEqualTo: uid)
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map((snapshot) {
        return snapshot.docs
            .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
            .where((req) => req.type == 'relationship' && req.initiatorUid != uid) // Ensure the request was initiated by the other party
            .toList();
      });
    } else {
      // Query where studentUid is this user
      return _db
          .collection('studentRequests')
          .where('studentUid', isEqualTo: uid)
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map((snapshot) {
        return snapshot.docs
            .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
            .where((req) => req.type == 'relationship' && req.initiatorUid != uid) // Ensure the request was initiated by the other party
            .toList();
      });
    }
  }

  // Accept request
  Future<void> acceptRelationshipRequest({
    required StudentRequest request,
    required String currentUserUid,
  }) async {
    final student = normalizeUid(request.studentUid);
    final assistant = normalizeUid(request.assistantUid);

    if (currentUserUid == student) {
      if (request.initiatorUid != assistant || request.status != 'pending') {
        throw StateError(
          'Only the student may accept an assistant-initiated pending request.',
        );
      }
      await linkAssistantToStudent(
        studentUid: student,
        assistantUid: assistant,
        requestId: request.id,
      );

      // Auto-close any pending public requests they have
      try {
        final publicReqs = await _db
            .collection('studentRequests')
            .where('studentUid', isEqualTo: student)
            .where('type', isEqualTo: 'public_search')
            .where('status', isEqualTo: 'pending')
            .get();
        for (var doc in publicReqs.docs) {
          await cancelPublicRequest(doc.id);
        }
      } catch (e) {
        debugPrint('Error auto-closing public requests: $e');
      }
    } else if (currentUserUid == assistant) {
      if (request.initiatorUid != student || request.status != 'pending') {
        throw StateError(
          'Only the assistant may accept a student-initiated pending request.',
        );
      }
      // The assistant is accepting the request (which was initiated by the student)
      // Since assistant cannot write to student's doc, they set status to 'accepted'
      // The student's app will sync this to complete the link
      await _db.collection('studentRequests').doc(request.id).update({
        'status': 'accepted',
      });
    } else {
      throw StateError(
        'The current user is not a party to this relationship request.',
      );
    }
    
    // Clean up the acting user's own associated notification
    await _deleteNotificationForRequest(request.id, actingUid: currentUserUid);
  }

  // Reject request
  Future<void> rejectRelationshipRequest(
    String requestId, {
    required String actingUid,
  }) async {
    await _db.collection('studentRequests').doc(requestId).update({
      'status': 'rejected'
    });
    await _deleteNotificationForRequest(requestId, actingUid: actingUid);
  }

  Future<void> _deleteNotificationForRequest(
    String requestId, {
    required String actingUid,
    String type = 'relationshipRequest',
  }) async {
    try {
      final notifsSnap = await _db
          .collection('notifications')
          .where('referenceId', isEqualTo: requestId)
          .where('type', isEqualTo: type)
          .where('recipientUid', isEqualTo: actingUid)
          .limit(10)
          .get();
      for (var doc in notifsSnap.docs) {
        await doc.reference.delete();
      }
    } catch (e) {
      debugPrint('Error deleting notification for request: $e');
    }
  }

  // Unlink assistant and student (remove from assistants array)
  Future<void> unlinkAssistantAndStudent({
    required String studentUid,
    required String assistantUid,
    required String currentUserUid,
  }) async {
    validateLink(studentUid: studentUid, assistantUid: assistantUid);

    final student = normalizeUid(studentUid);
    final assistant = normalizeUid(assistantUid);
    final actor = normalizeUid(currentUserUid);
    if (actor != student && actor != assistant) {
      throw ArgumentError('Only a student or their assistant may unlink.');
    }

    final studentRef = _db.collection('users').doc(student);
    // The student's assistants list is the only link; the assistant's students
    // mirror is no longer read or written.
    await _db.runTransaction((transaction) async {
      final studentSnapshot = await transaction.get(studentRef);
      final studentAssistants = List<String>.from(
        studentSnapshot.data()?['assistants'] ?? const <String>[],
      );

      if (studentSnapshot.exists && studentAssistants.contains(assistant)) {
        transaction.update(studentRef, {
          'assistants': FieldValue.arrayRemove([assistant]),
        });
      }
    });
    
    // Also delete any pending/accepted/completed relationship requests between them
    // so that the assistant's UI doesn't pull them back via the requests query.
    final reqsSnap = await _db.collection('studentRequests')
        .where('studentUid', isEqualTo: student)
        .where('assistantUid', isEqualTo: assistant)
        .where('type', isEqualTo: 'relationship')
        .get();
        
    for (final doc in reqsSnap.docs) {
      try {
        await doc.reference.delete();
        await _deleteNotificationForRequest(doc.id, actingUid: currentUserUid);
      } catch (e) {
        debugPrint('Error deleting relationship request during unlink: $e');
      }
    }
  }

  // Create a public search request
  Future<void> createPublicRequest({
    required String studentUid,
    required String studentName,
    required String studentGender,
  }) async {
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('createStudentRequest')
          .call(const <String, dynamic>{'type': 'public_search'});
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'resource-exhausted') {
        // The server message names the exact limit: the 2-in-30-days public
        // search limit or the daily request limit.
        throw Exception(error.message ?? 'تم بلوغ حد الطلبات، حاول لاحقًا.');
      }
      rethrow;
    }
  }

  // Cancel public search request
  Future<void> cancelPublicRequest(String requestId) async {
    await _db.collection('studentRequests').doc(requestId).delete();
    // Note: We don't delete notifications here because the user doesn't have read access
    // to other users' notifications. Orphaned notifications will be deleted automatically 
    // when clicked by the assistant (handled in NotificationScreen).
  }

  // Get stream of public requests (only active ones and filtered by gender).
  // The server always sets createdAt (createPublicSearchRequest), so the
  // 24-hour cutoff and the limit run in the query; the Dart filter still drops
  // rows that age out while the stream is open.
  Stream<List<StudentRequest>> getPublicRequestsStream(String userGender) {
    final cutoff = _now().subtract(publicRequestWindow);
    return _db
        .collection('studentRequests')
        .where('type', isEqualTo: 'public_search')
        .where('status', isEqualTo: 'pending')
        .where('studentGender', isEqualTo: userGender)
        .where('createdAt', isGreaterThan: Timestamp.fromDate(cutoff))
        .orderBy('createdAt', descending: true)
        .limit(publicRequestsLimit)
        .snapshots()
        .map((snapshot) {
      final now = _now();
      return snapshot.docs
          .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
          .where((req) => now.difference(req.createdAt) < publicRequestWindow)
          .toList();
    });
  }

  // Assistant offers help to a public request
  Future<void> offerAssistantHelp({
    required String publicRequestId,
    required String studentUid,
    required String studentName,
    required String assistantUid,
    required String assistantName,
  }) async {
    final existing = await _db
        .collection('studentRequests')
        .where('studentUid', isEqualTo: studentUid)
        .where('assistantUid', isEqualTo: assistantUid)
        .where('type', isEqualTo: 'relationship')
        .where('status', isEqualTo: 'pending')
        .get();

    if (existing.docs.isNotEmpty) {
      throw Exception('لقد قمت بتقديم عرض مساعدة لهذا الطالب بالفعل');
    }

    await createRelationshipRequest(
      studentUid: studentUid,
      studentName: studentName,
      assistantUid: assistantUid,
      assistantName: assistantName,
      initiatorUid: assistantUid,
    );
    await _deleteNotificationForRequest(
      publicRequestId,
      actingUid: assistantUid,
      type: 'publicRequest',
    );
  }

  // Clean up old requests (hard delete). No scheduled function expires
  // studentRequests, so the client still does it, but at most once a day.
  Future<void> cleanupOldRequests(String currentUserUid) async {
    final now = _now();
    SharedPreferences? prefs;
    final key = cleanupPrefsKey(currentUserUid);
    try {
      prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(key);
      if (last != null &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(last)) <
              cleanupInterval) {
        return;
      }
    } catch (e) {
      debugPrint('Cleanup throttle unavailable: $e');
    }

    try {
      final oldPublic = await _db
          .collection('studentRequests')
          .where('studentUid', isEqualTo: currentUserUid)
          .where('type', isEqualTo: 'public_search')
          .where('status', isEqualTo: 'pending')
          .get();
          
      for (var doc in oldPublic.docs) {
        final data = doc.data();
        final createdAt = data['createdAt'] as Timestamp?;
        if (createdAt != null) {
          if (now.difference(createdAt.toDate()).inDays >= 1) {
            await doc.reference.delete();
          }
        }
      }

      final oldOffers = await _db
          .collection('studentRequests')
          .where('initiatorUid', isEqualTo: currentUserUid)
          .where('assistantUid', isEqualTo: currentUserUid)
          .where('type', isEqualTo: 'relationship')
          .where('status', whereIn: ['pending', 'rejected'])
          .get();

      for (var doc in oldOffers.docs) {
        final data = doc.data();
        final createdAt = data['createdAt'] as Timestamp?;
        final initiatorUid = data['initiatorUid'] as String?;
        final assistantUid = data['assistantUid'] as String?;
        
        if (initiatorUid == assistantUid && createdAt != null) {
          if (now.difference(createdAt.toDate()).inDays > 10) {
            await doc.reference.delete();
          }
        }
      }
      await prefs?.setInt(key, now.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('Error cleaning up old requests: $e');
    }
  }
}
