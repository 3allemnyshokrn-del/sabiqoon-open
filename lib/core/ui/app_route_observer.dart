import 'package:flutter/material.dart';

/// Tells a page when another route covers it or is popped back to it.
///
/// Overlays that float above the navigator, such as the competition progress
/// ticker, use this to hide while their page is covered.
final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();
