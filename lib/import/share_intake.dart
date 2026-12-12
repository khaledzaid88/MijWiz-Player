import 'dart:async';

import 'package:flutter/services.dart';

/// Text shared to MijWiz from other apps ("Share → MijWiz").
class ShareIntake {
  static const _channel = MethodChannel('mijwiz/share');
  static final _controller = StreamController<String>.broadcast();
  static bool _ready = false;

  static Stream<String> get stream {
    _setup();
    return _controller.stream;
  }

  static void _setup() {
    if (_ready) return;
    _ready = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _pull();
      return null;
    });
  }

  static Future<void> _pull() async {
    try {
      final text = await _channel.invokeMethod<String>('take');
      if (text != null && text.trim().isNotEmpty) _controller.add(text);
    } catch (_) {}
  }

  /// Picks up anything shared while MijWiz was starting.
  static Future<void> start() async {
    _setup();
    await _pull();
  }
}
