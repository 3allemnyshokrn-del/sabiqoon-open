import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../../core/offline/sync_queue_service.dart';
import '../../../providers/evaluation_provider.dart';

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _formatFailedAt(DateTime time) {
  return '${time.day}/${time.month}/${time.year} - '
      '${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';
}

class FailedSyncBanner extends StatelessWidget {
  const FailedSyncBanner({super.key, this.swipesOnly = false});

  final bool swipesOnly;

  List<SyncQueueItem> _items(EvaluationProvider provider) =>
      provider.failedSyncItems.where((item) {
        return (item.action == SyncAction.recordSwipe) == swipesOnly;
      }).toList();

  String get _title => swipesOnly ? 'قراءات لم تُحفظ' : 'تقييمات لم تُحفظ';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<EvaluationProvider>();
    final count = _items(provider).length;
    if (count == 0) return const SizedBox.shrink();

    return TextButton.icon(
      onPressed: () => _showFailedSyncDialog(context),
      icon: const Icon(Icons.warning_amber_rounded, size: 18),
      label: Text('$_title ($count)'),
      style: TextButton.styleFrom(
        foregroundColor: Colors.orange.shade900,
        backgroundColor: Colors.orange.shade50,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  void _showFailedSyncDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => AppThemed(child: AlertDialog(
        title: Text(_title),
        content: SizedBox(
          width: double.maxFinite,
          child: Consumer<EvaluationProvider>(
            builder: (context, provider, _) {
              final items = _items(provider);
              if (items.isEmpty) {
                return Text(swipesOnly
                    ? 'لا توجد قراءات معلقة.'
                    : 'لا توجد تقييمات معلقة.');
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in items) ...[
                      _FailedItemTitle(key: ValueKey(item.id), item: item),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: () =>
                                provider.retryFailedSyncItem(item.id),
                            child: const Text('إعادة المحاولة'),
                          ),
                          TextButton(
                            onPressed: () =>
                                _confirmDiscard(context, provider, item.id),
                            child: const Text('حذف'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إغلاق'),
          ),
        ],
      )),
    );
  }

  Future<void> _confirmDiscard(
    BuildContext context,
    EvaluationProvider provider,
    String itemId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppThemed(child: AlertDialog(
        content: const Text('سيُلغى هذا الحفظ المعلق ولن يُعاد تلقائيًا.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      )),
    );
    if (confirmed == true) await provider.discardSyncItem(itemId);
  }
}

/// Names the page of a failed item so two items of one session can be told
/// apart. The queued mistakes carry the page offline; otherwise the board is
/// read once while the list is open.
class _FailedItemTitle extends StatefulWidget {
  final SyncQueueItem item;

  const _FailedItemTitle({super.key, required this.item});

  @override
  State<_FailedItemTitle> createState() => _FailedItemTitleState();
}

class _FailedItemTitleState extends State<_FailedItemTitle> {
  late final Future<int?> _page = _loadPage();

  Future<int?> _loadPage() async {
    final queuedPage = widget.item.payload['pageNumber'];
    if (queuedPage is num) return queuedPage.toInt();
    final mistakes = widget.item.payload['newMistakes'];
    if (mistakes is List && mistakes.isNotEmpty && mistakes.first is Map) {
      final page = (mistakes.first as Map)['pageNumber'];
      if (page is num) return page.toInt();
    }
    try {
      final board = await FirebaseFirestore.instance
          .collection('boards')
          .doc(widget.item.boardDocId)
          .get();
      return (board.data()?['pageNumber'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.item.action == SyncAction.completeSession) {
      return Text('إنهاء الجلسة — ${_formatFailedAt(widget.item.createdAt.toLocal())}');
    }
    return FutureBuilder<int?>(
      future: _page,
      builder: (context, snapshot) {
        final label = snapshot.data == null
            ? 'اللوحة ${widget.item.boardDocId}'
            : 'صفحة ${snapshot.data}';
        final action = widget.item.action == SyncAction.recordSwipe
            ? 'قراءة'
            : 'تقييم';
        return Text(
          '$action $label — ${_formatFailedAt(widget.item.createdAt.toLocal())}',
        );
      },
    );
  }
}
