import 'package:flutter/widgets.dart';

/// Opens pages inside the tab you're on, so the tab bar and the mini player
/// stay below them. The app shell sets [push]; until then the page opens
/// over everything.
class MijNav {
  static Future<void> Function(Route<void> route)? push;

  static Future<void> open(BuildContext context, Route<void> route) {
    final p = push;
    if (p != null) return p(route);
    return Navigator.of(context).push(route);
  }
}
