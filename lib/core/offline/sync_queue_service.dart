import 'package:hive_ce/hive.dart';
import 'hive_boxes.dart';

enum SyncAction {
  addMistake,
  updateEvaluation,
  deleteMistake,

  /// One durable board finalization (mistakes, healing, evaluation summary,
  /// lifecycle and the once-only marker) replayed through the same path as
  /// an online save.
  finalizeBoard,
  completeSession,
  recordSwipe,
}

enum SyncItemStatus { pending, failed }

class SyncQueueItem {
  final String id;
  final SyncAction action;
  final String studentUid;
  final String boardDocId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int retryCount;

  /// The signed-in account that produced the item. Items replay only under
  /// this account. Null for items written by older versions; those are kept
  /// but never replayed automatically.
  final String? ownerUid;
  final SyncItemStatus status;
  final String? lastError;

  SyncQueueItem({
    required this.id,
    required this.action,
    required this.studentUid,
    required this.boardDocId,
    required this.payload,
    required this.createdAt,
    this.retryCount = 0,
    this.ownerUid,
    this.status = SyncItemStatus.pending,
    this.lastError,
  });

  bool get isFailed => status == SyncItemStatus.failed;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'action': action.name,
      'studentUid': studentUid,
      'boardDocId': boardDocId,
      'payload': payload,
      // UTC, so the replay order survives a device time-zone change.
      'createdAt': createdAt.toUtc().toIso8601String(),
      'retryCount': retryCount,
      'ownerUid': ownerUid,
      'status': status.name,
      'lastError': lastError,
    };
  }

  factory SyncQueueItem.fromMap(Map<String, dynamic> map) {
    return SyncQueueItem(
      id: map['id'] as String,
      action: SyncAction.values.firstWhere(
        (e) => e.name == map['action'],
        orElse: () => SyncAction.addMistake,
      ),
      studentUid: map['studentUid'] as String,
      boardDocId: map['boardDocId'] as String,
      payload: _deepStringMap(map['payload'] as Map),
      // Items from older versions have no offset and parse as local time.
      createdAt: DateTime.parse(map['createdAt'] as String).toLocal(),
      retryCount: map['retryCount'] as int? ?? 0,
      ownerUid: map['ownerUid'] as String?,
      status: map['status'] == SyncItemStatus.failed.name
          ? SyncItemStatus.failed
          : SyncItemStatus.pending,
      lastError: map['lastError'] as String?,
    );
  }

  SyncQueueItem copyWith({
    int? retryCount,
    Map<String, dynamic>? payload,
    SyncItemStatus? status,
    String? lastError,
  }) {
    return SyncQueueItem(
      id: id,
      action: action,
      studentUid: studentUid,
      boardDocId: boardDocId,
      payload: payload ?? this.payload,
      createdAt: createdAt,
      retryCount: retryCount ?? this.retryCount,
      ownerUid: ownerUid,
      status: status ?? this.status,
      lastError: lastError ?? this.lastError,
    );
  }

  /// Hive returns nested maps as `Map<dynamic, dynamic>`; normalise them so
  /// payloads read back exactly as they were written.
  static Map<String, dynamic> _deepStringMap(Map source) {
    return source.map((k, v) => MapEntry(k.toString(), _deepValue(v)));
  }

  static dynamic _deepValue(dynamic v) {
    if (v is Map) return _deepStringMap(v);
    if (v is List) return v.map(_deepValue).toList();
    return v;
  }
}

class SyncQueueService {
  static final SyncQueueService _instance = SyncQueueService._();
  factory SyncQueueService() => _instance;
  SyncQueueService._();

  static const int maxRetries = 3;

  Box<Map> get _box => Hive.box<Map>(HiveBoxes.syncQueue);
  Box<Map> get _swipes => Hive.box<Map>(HiveBoxes.swipeQueue);
  Box<Map> _boxFor(String id) => id.startsWith('swipe|') ? _swipes : _box;

  int get pendingCount => _box.length + _swipes.length;

  bool get hasPendingItems => pendingCount > 0;

  bool hasPendingSwipes(String ownerUid, String studentUid) => _swipes.values.any(
    (item) => item['ownerUid'] == ownerUid && item['studentUid'] == studentUid,
  );

  List<SyncQueueItem> getPendingItems() {
    final items = <SyncQueueItem>[];
    for (final box in [_box, _swipes]) {
      for (final data in box.values) {
        items.add(SyncQueueItem.fromMap(Map<String, dynamic>.from(data)));
      }
    }
    items.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return items;
  }

  SyncQueueItem? getItem(String itemId) {
    final data = _boxFor(itemId).get(itemId);
    if (data == null) return null;
    return SyncQueueItem.fromMap(Map<String, dynamic>.from(data));
  }

  /// Items of [ownerUid] that are still to be replayed, oldest first.
  List<SyncQueueItem> replayableItemsFor(String ownerUid) => getPendingItems()
      .where((i) => i.ownerUid == ownerUid && !i.isFailed)
      .toList();

  /// Items of [ownerUid] that exhausted their retries; kept until the user
  /// retries or discards them.
  List<SyncQueueItem> failedItemsFor(String ownerUid) => getPendingItems()
      .where((i) => i.ownerUid == ownerUid && i.isFailed)
      .toList();

  int unsyncedCountFor(String ownerUid) =>
      getPendingItems().where((i) => i.ownerUid == ownerUid).length;

  Future<void> addToQueue(SyncQueueItem item) async {
    await _boxFor(item.id).put(item.id, item.toMap());
  }

  /// Stores a board finalization job. A repeated finish of the same job
  /// keeps its place in the queue (`createdAt`) and its original finish time;
  /// a job that already started writing (it holds a plan) also keeps its
  /// plan and cursor, so healing is never re-planned. A failed job is made
  /// pending again (the user retried it).
  Future<SyncQueueItem> putFinalization(SyncQueueItem item) async {
    final existing = getItem(item.id);
    if (existing == null) {
      await _box.put(item.id, item.toMap());
      return item;
    }
    final payload = existing.payload['plan'] != null
        ? existing.payload
        : {
            ...item.payload,
            if (existing.payload['finishedAt'] != null)
              'finishedAt': existing.payload['finishedAt'],
          };
    final resumed = SyncQueueItem(
      id: existing.id,
      action: existing.action,
      studentUid: existing.studentUid,
      boardDocId: existing.boardDocId,
      payload: payload,
      createdAt: existing.createdAt,
      ownerUid: existing.ownerUid,
    );
    await _box.put(item.id, resumed.toMap());
    return resumed;
  }

  Future<void> updatePayload(String itemId, Map<String, dynamic> payload) async {
    final item = getItem(itemId);
    if (item == null) return;
    await _boxFor(itemId).put(itemId, item.copyWith(payload: payload).toMap());
  }

  Future<void> removeFromQueue(String itemId) async {
    await _boxFor(itemId).delete(itemId);
  }

  /// Counts a failed attempt. At [maxRetries] the item becomes failed and is
  /// kept (never deleted silently).
  Future<SyncQueueItem?> recordFailure(String itemId, Object error) async {
    final item = getItem(itemId);
    if (item == null) return null;
    final retries = item.retryCount + 1;
    final updated = item.copyWith(
      retryCount: retries,
      status: retries >= maxRetries ? SyncItemStatus.failed : null,
      lastError: error.toString(),
    );
    await _boxFor(itemId).put(itemId, updated.toMap());
    return updated;
  }

  Future<void> incrementRetryCount(String itemId) async {
    final item = getItem(itemId);
    if (item != null) {
      await _boxFor(itemId).put(
        itemId,
        item.copyWith(retryCount: item.retryCount + 1).toMap(),
      );
    }
  }

  /// Makes a failed item replayable again (explicit user action).
  Future<void> resetFailed(String itemId) async {
    final item = getItem(itemId);
    if (item == null) return;
    await _boxFor(itemId).put(
      itemId,
      item.copyWith(retryCount: 0, status: SyncItemStatus.pending).toMap(),
    );
  }

  Future<void> clearQueue() async {
    await _box.clear();
    await _swipes.clear();
  }

  bool shouldRetry(SyncQueueItem item) {
    return !item.isFailed && item.retryCount < maxRetries;
  }
}
