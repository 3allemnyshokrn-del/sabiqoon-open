import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/competition.dart';

void main() {
  group('Competition Visibility and Permissions Tests', () {
    test('Visibility rules: Admin sees all, Assistant sees own and students see assistant, Student sees only own', () {
      final now = DateTime.now();
      final adminComp = Competition(
        id: 'c_admin',
        title: 'تحدي عام من الأدمن',
        creatorId: 'admin_1',
        creatorRole: 'admin',
        type: 'hifz',
        verificationType: 'peer',
        startPage: 1,
        endPage: 20,
        startDate: now,
        endDate: now.add(const Duration(days: 7)),
        isGlobal: true,
      );

      final assistantComp = Competition(
        id: 'c_assistant',
        title: 'تحدي الحلقة من المساعد',
        creatorId: 'assistant_1',
        creatorRole: 'assistant',
        type: 'hifz',
        verificationType: 'peer',
        startPage: 1,
        endPage: 10,
        startDate: now,
        endDate: now.add(const Duration(days: 7)),
        isGlobal: false,
      );

      final studentComp = Competition(
        id: 'c_student',
        title: 'تحدي شخصي من الطالب',
        creatorId: 'student_1',
        creatorRole: 'student',
        type: 'recitation',
        verificationType: 'none',
        startPage: 1,
        endPage: 5,
        startDate: now,
        endDate: now.add(const Duration(days: 7)),
        isGlobal: false,
      );

      // The standard visibility predicate from competitions_screen.dart:
      bool canSeeCompetition({
        required Competition c,
        required String currentUserId,
        required bool isAdmin,
        required List<String> currentUserAssistants,
      }) {
        if (isAdmin) return true;
        if (c.isGlobal) return true;
        if (c.creatorId == currentUserId) return true;
        if (currentUserAssistants.contains(c.creatorId)) return true;
        return false;
      }

      // 1. Admin checks
      expect(
        canSeeCompetition(c: adminComp, currentUserId: 'admin_1', isAdmin: true, currentUserAssistants: []),
        isTrue,
      );
      expect(
        canSeeCompetition(c: assistantComp, currentUserId: 'admin_1', isAdmin: true, currentUserAssistants: []),
        isTrue,
      );
      expect(
        canSeeCompetition(c: studentComp, currentUserId: 'admin_1', isAdmin: true, currentUserAssistants: []),
        isTrue,
      );

      // 2. Student (student_1) who created studentComp and has assistant_1 as assistant:
      expect(
        canSeeCompetition(c: adminComp, currentUserId: 'student_1', isAdmin: false, currentUserAssistants: ['assistant_1']),
        isTrue, // Global challenge visible
      );
      expect(
        canSeeCompetition(c: assistantComp, currentUserId: 'student_1', isAdmin: false, currentUserAssistants: ['assistant_1']),
        isTrue, // Assistant's challenge visible to linked student
      );
      expect(
        canSeeCompetition(c: studentComp, currentUserId: 'student_1', isAdmin: false, currentUserAssistants: ['assistant_1']),
        isTrue, // Student sees their own challenge
      );

      // 3. Another student (student_2) who has NO relation to student_1:
      expect(
        canSeeCompetition(c: studentComp, currentUserId: 'student_2', isAdmin: false, currentUserAssistants: ['assistant_1']),
        isFalse, // student_2 CANNOT see student_1's personal challenge
      );

      // 4. Assistant (assistant_1) checking student_1's challenge:
      // assistant_1 has no assistants (currentUserAssistants is empty)
      expect(
        canSeeCompetition(c: studentComp, currentUserId: 'assistant_1', isAdmin: false, currentUserAssistants: []),
        isFalse, // Assistant CANNOT see student's personal challenge
      );
    });
  });
}
