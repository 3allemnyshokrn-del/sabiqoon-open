import 'package:cloud_functions/cloud_functions.dart';

abstract class CompetitionNotificationGateway {
  Future<void> sendNotifications(List<Map<String, dynamic>> notifications);
}

class FirebaseCompetitionNotificationGateway
    implements CompetitionNotificationGateway {
  @override
  Future<void> sendNotifications(
    List<Map<String, dynamic>> notifications,
  ) async {
    await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('sendUserNotifications')
        .call(<String, dynamic>{'notifications': notifications});
  }
}
