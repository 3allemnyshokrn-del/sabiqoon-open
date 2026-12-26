class HiveBoxes {
  HiveBoxes._();

  static const String boards = 'boards';
  static const String boardParts = 'boardParts';
  static const String mistakes = 'mistakes';
  static const String evaluations = 'evaluations';
  static const String syncQueue = 'sync_queue';
  // Older clients interpret unknown sync actions as addMistake.
  static const String swipeQueue = 'swipe_queue';
  static const String settings = 'settings';

  static const List<String> all = [
    boards,
    boardParts,
    mistakes,
    evaluations,
    syncQueue,
    swipeQueue,
    settings,
  ];
}
