import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Car mode for cars without Android Auto: a driving screen in the app. It can
/// open by itself when the car's Bluetooth connects while MijWiz is open.
class CarMode extends ChangeNotifier {
  static const _kDevice = 'car_bt_name';
  static const _kAuto = 'car_auto_open';

  String? device;
  bool autoOpen = true;
  bool showing = false;
  DateTime? _lastOpen;

  final _open = StreamController<void>.broadcast();

  /// Fires when the chosen car device connects (and car mode isn't open).
  Stream<void> get openRequests => _open.stream;

  StreamSubscription<AudioDevicesChangedEvent>? _sub;

  Future<void> start() async {
    final p = await SharedPreferences.getInstance();
    device = p.getString(_kDevice);
    autoOpen = p.getBool(_kAuto) ?? true;
    notifyListeners();
    try {
      final session = await AudioSession.instance;
      _sub = session.devicesChangedEventStream.listen((e) {
        final name = device;
        if (name == null || !autoOpen || showing) return;
        if (e.devicesAdded.any((d) => d.isOutput && d.name == name && _isBluetooth(d))) {
          // One request per connection (music and calls arrive together).
          final now = DateTime.now();
          if (_lastOpen != null && now.difference(_lastOpen!) < const Duration(seconds: 10)) return;
          _lastOpen = now;
          _open.add(null);
        }
      });
    } catch (_) {}
  }

  static bool _isBluetooth(AudioDevice d) =>
      d.type == AudioDeviceType.bluetoothA2dp ||
      d.type == AudioDeviceType.bluetoothSco;

  /// Bluetooth outputs connected now (to choose the car from).
  static Future<List<String>> connectedBluetooth() async {
    try {
      final session = await AudioSession.instance;
      final all = await session.getDevices(includeInputs: false);
      return {for (final d in all) if (_isBluetooth(d) && d.name.trim().isNotEmpty) d.name}.toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> setDevice(String? name) async {
    device = name;
    final p = await SharedPreferences.getInstance();
    if (name == null) {
      await p.remove(_kDevice);
    } else {
      await p.setString(_kDevice, name);
    }
    notifyListeners();
  }

  Future<void> setAutoOpen(bool on) async {
    autoOpen = on;
    (await SharedPreferences.getInstance()).setBool(_kAuto, on);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _open.close();
    super.dispose();
  }
}
