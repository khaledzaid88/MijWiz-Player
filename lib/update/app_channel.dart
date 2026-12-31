import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../platform/desktop.dart';

/// Talks to MijWiz's Android side: the update notifications and what to open
/// when MijWiz is opened from one.
class AppChannel {
  static const _channel = MethodChannel('mijwiz/app');

  /// Keeps the screen on (while a video is being made).
  /// Opens Android's installer for a downloaded update: "ok", or
  /// "permission" when MijWiz may not install apps yet (the settings page
  /// for that is opened).
  static Future<String?> installApk(String path, {bool dryRun = false}) =>
      _channel.invokeMethod<String>('installApk', {'path': path, 'dryRun': dryRun});

  static Future<void> keepScreenOn(bool on) async {
    try {
      await _channel.invokeMethod<void>('keepScreenOn', on);
    } catch (_) {}
  }
  static final _actions = StreamController<String>.broadcast();
  static bool _ready = false;

  /// "update" (update notification), "liked", "daylist", "car", "search"
  /// (icon shortcuts) or "fresh" (new songs from followed singers).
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
    if (isDesktop) return Desktop.saveText(name, text);
    final ok = await _channel.invokeMethod<bool>('saveFile', {'name': name, 'text': text});
    return ok ?? false;
  }

  /// Lets the person pick a file and returns its text (null if they cancelled).
  static Future<String?> openFile() => isDesktop ? Desktop.openText() : _channel.invokeMethod<String>('openFile');

  /// Songs picked from the phone: uri, title, artist, album, durationMs, art (a
  /// picture path) for each; empty if cancelled.
  static Future<List<Map<String, dynamic>>> pickAudio() async {
    if (isDesktop) return Desktop.pickAudio();
    try {
      final r = await _channel.invokeMethod<List<Object?>>('pickAudio');
      return [for (final e in r ?? const []) Map<String, dynamic>.from(e as Map)];
    } catch (_) {
      return const [];
    }
  }

  /// A picture from the gallery, copied small into the app (its path), or null.
  static Future<String?> pickImage() async {
    if (isDesktop) return Desktop.pickImage();
    try {
      return await _channel.invokeMethod<String>('pickImage');
    } catch (_) {
      return null;
    }
  }

  /// Saves a PNG in the gallery (Pictures/MijWiz). False if it couldn't.
  static Future<bool> saveImage(Uint8List bytes, String name) async {
    if (isDesktop) return Desktop.saveImage(bytes, name);
    try {
      return await _channel.invokeMethod<bool>('saveImage', {'bytes': bytes, 'name': name}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// A video from the phone (stays where it is): its content link, or null.
  static Future<String?> pickVideo() async {
    if (isDesktop) return Desktop.pickVideo();
    try {
      return await _channel.invokeMethod<String>('pickVideo');
    } catch (_) {
      return null;
    }
  }

  /// A notice in the notification shade; tapping it opens [todo] in the app.
  static Future<void> notify({required int id, required String title, required String text, String? todo}) async {
    try {
      await _channel.invokeMethod<void>('notify', {'id': id, 'title': title, 'text': text, 'do': todo});
    } catch (_) {}
  }

  /// The song alarm: on, hour, minute, days (bit 0 = Monday), source, volume, next (ms).
  static Future<Map<String, dynamic>> getAlarm() async {
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>('getAlarm');
      return Map<String, dynamic>.from(m ?? const {});
    } catch (_) {
      return const {};
    }
  }

  static Future<Map<String, dynamic>> setAlarm(Map<String, dynamic> changes) async {
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>('setAlarm', changes);
      return Map<String, dynamic>.from(m ?? const {});
    } catch (_) {
      return const {};
    }
  }

  static Future<void> setUpdateNotifications(bool on) async {
    try {
      await _channel.invokeMethod<void>('setUpdateNotifications', on);
    } catch (_) {}
  }
}
