import 'package:flutter/material.dart';

final AppPopupRouteObserver appPopupRouteObserver = AppPopupRouteObserver();

/// Tracks modal routes so global floating content can yield while a dialog or
/// bottom sheet is asking the user to act.
class AppPopupRouteObserver extends NavigatorObserver {
  final Set<Route<dynamic>> _popupRoutes = <Route<dynamic>>{};
  final ValueNotifier<bool> hasPopupRoute = ValueNotifier<bool>(false);

  void _update(Route<dynamic>? route, {required bool isPopup, required bool add}) {
    if (route == null || !isPopup) return;
    if (add) {
      _popupRoutes.add(route);
    } else {
      _popupRoutes.remove(route);
    }
    hasPopupRoute.value = _popupRoutes.isNotEmpty;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _update(route, isPopup: route is PopupRoute<dynamic>, add: true);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _update(route, isPopup: route is PopupRoute<dynamic>, add: false);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _update(route, isPopup: route is PopupRoute<dynamic>, add: false);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _update(oldRoute, isPopup: oldRoute is PopupRoute<dynamic>, add: false);
    _update(newRoute, isPopup: newRoute is PopupRoute<dynamic>, add: true);
  }
}
