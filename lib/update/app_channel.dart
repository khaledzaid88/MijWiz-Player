import 'dart:async';

import 'package:flutter/services.dart';

/// Talks to MijWiz's Android side: the update notifications and what to open
/// when MijWiz is opened from one.
class AppChannel {
  static const _channel = MethodChannel('mijwiz/app');
  static final _actions = StreamController<String>.broadcast();
  static bool _ready = false;

  /// "update" when MijWiz was opened from an update notification.
  static Stream<String> get actions {
    _setup();
    return _actions.stream;
  }

  static void _setup() {
    if (_ready) return;
    _ready = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action') await _pull();
      return null;
    });
  }

  static Future<void> _pull() async {
    try {
      final a = await _channel.invokeMethod<String>('takeAction');
      if (a != null && a.isNotEmpty) _actions.add(a);
    } catch (_) {}
  }

  static Future<void> start() async {
    _setup();
    await _pull();
  }

  static Future<bool> updateNotificationsEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('updateNotificationsEnabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setUpdateNotifications(bool on) async {
    try {
      await _channel.invokeMethod<void>('setUpdateNotifications', on);
    } catch (_) {}
  }
}
