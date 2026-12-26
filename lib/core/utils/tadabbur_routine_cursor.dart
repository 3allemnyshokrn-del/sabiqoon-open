/// Selects the next page with Tadabbur content for a daily routine.
///
/// Lifetime crown markers are used only to choose an unread page. They do not
/// determine whether today's routine is complete; that is tracked separately
/// by the routine's daily completion timestamp.
int? nextTadabburRoutinePage({
  required Iterable<int> eligiblePages,
  required Set<int> crownedPages,
  required int startPage,
  required int endPage,
  required int currentPage,
}) {
  final pages =
      eligiblePages
          .where((page) => page >= startPage && page <= endPage)
          .toSet()
          .toList()
        ..sort();
  if (pages.isEmpty) return null;

  final cursor = pages.indexWhere((page) => page >= currentPage);
  final startIndex = cursor < 0 ? 0 : cursor;
  for (final page in pages) {
    if (!crownedPages.contains(page)) return page;
  }

  // A completed range remains usable on subsequent days.
  return pages[startIndex];
}
