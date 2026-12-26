import '../enums/app_mode.dart';

bool shouldClearFingerTrackerOnRelease({
  required AppMode? mode,
  required String? routineTitle,
}) =>
    mode != AppMode.freeReading || routineTitle != null;
