import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';

void main() {
  int? next(Set<int> unread, int? current) => nextUnreadRouteItem<int>(
    [1, 2, 3, 4],
    isUnread: unread.contains,
    isCurrent: current == null ? null : (page) => page == current,
  );

  test('Next leaves an unread page that is not recorded as read yet', () {
    expect(next({1, 2, 3}, 1), 2);
  });

  test('Next skips read pages and wraps to a skipped one', () {
    expect(next({1, 4}, 2), 4);
    expect(next({1, 4}, 4), 1);
  });

  test('without a current page the first unread one is returned', () {
    expect(next({2, 3}, null), 2);
    expect(next({2}, 2), isNull);
  });
}
