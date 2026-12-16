import 'dart:async';

import 'package:flutter/services.dart';

/// Talks to MijWiz's Android side: the update notifications and what to open
/// when MijWiz is opened from one.
class AppChannel {
  static const _channel = MethodChannel('mijwiz/app');

  /// Keeps the screen on (while a video is being made).
  static Future<void> keepScreenOn(bool on) async {
    try {
      await _channel.invokeMethod<void>('keepScreenOn', on);
    } catch (_) {}
  }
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

  /// Saves [text] to a file where the person chooses; true when saved.
  static Future<bool> saveFile(String name, String text) async {
    final ok = await _channel.invokeMethod<bool>('saveFile', {'name': name, 'text': text});
    return ok ?? false;
  }

  /// Lets the person pick a file and returns its text (null if they cancelled).
  static Future<String?> openFile() => _channel.invokeMethod<String>('openFile');

  static Future<void> setUpdateNotifications(bool on) async {
    try {
      await _channel.invokeMethod<void>('setUpdateNotifications', on);
    } catch (_) {}
  }
}
