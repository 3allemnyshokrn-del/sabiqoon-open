import 'package:alsheikh_app/features/competitions/competition_request_screen.dart';
import 'package:alsheikh_app/features/notifications/notifications_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('competitionSessionRequestDestination', () {
    test('a request notification opens that one request', () {
      final destination = competitionSessionRequestDestination(
        'compReq:Ab12Cd_Se34Ss',
      );
      expect(destination, isA<CompetitionRequestScreen>());
      final screen = destination! as CompetitionRequestScreen;
      expect(screen.competitionId, 'Ab12Cd');
      expect(screen.sessionId, 'Se34Ss');
    });

    test('a reference without a session never opens the competition', () {
      // The private competition's details screen is the old dead end.
      expect(competitionSessionRequestDestination('compReq:Ab12Cd'), isNull);
      expect(competitionSessionRequestDestination('compReq:Ab12Cd_'), isNull);
    });

    test('no reference: nothing opens', () {
      expect(competitionSessionRequestDestination(null), isNull);
      expect(competitionSessionRequestDestination(''), isNull);
      expect(competitionSessionRequestDestination('compReq:'), isNull);
    });
  });
}
