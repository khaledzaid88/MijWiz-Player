import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';

/// A Palestinian radio station that streams online.
class RadioStation {
  const RadioStation({
    required this.id,
    required this.name,
    required this.stream,
    this.city = '',
    this.freq = '',
    this.genre = '',
    this.logo = '',
  });

  final String id;
  final String name;
  final String stream;
  final String city;
  final String freq;
  final String genre;
  final String logo;

  factory RadioStation.fromJson(Map<String, dynamic> j) => RadioStation(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        stream: (j['stream'] ?? '').toString(),
        city: (j['city'] ?? '').toString(),
        freq: (j['freq'] ?? '').toString(),
        genre: (j['genre'] ?? '').toString(),
        logo: (j['logo'] ?? '').toString(),
      );

  /// "رام الله · 96.4" or "إنترنت فقط".
  String get subtitle {
    final parts = <String>[
      if (city.isNotEmpty) city,
      freq.isNotEmpty ? 'FM $freq' : 'على الإنترنت',
    ];
    return parts.join(' · ');
  }

  Song toSong() => Song(
        id: 'radio:$id',
        title: name,
        singer: 'راديو فلسطين · $subtitle',
        image: logo.isEmpty ? null : logo,
        audioUrl: stream,
      );
}

/// The station list (from MijWiz's site, kept fresh by a weekly check) and
/// the stations you pinned to the top, in your order.
class RadioStore extends ChangeNotifier {
  static const String listUrl = 'https://khaledzaid88.github.io/MijWiz-Player/radio/stations.json';
  static const _kCache = 'radio_cache_v1';
  static const _kPins = 'radio_pins';

  List<RadioStation> stations = const [];
  final List<String> pins = [];
  SharedPreferences? _prefs;

  Future<void> load() async {
    final p = _prefs = await SharedPreferences.getInstance();
    pins
      ..clear()
      ..addAll(p.getStringList(_kPins) ?? const []);
    stations = _parse(p.getString(_kCache)) ?? const [];
    if (stations.isEmpty) {
      try {
        stations = _parse(await rootBundle.loadString('assets/radio_stations.json')) ?? const [];
      } catch (_) {}
    }
    notifyListeners();
    unawaited(refresh());
  }

  /// Pinned stations changed elsewhere (another phone on the same account).
  void reloadPins() {
    final p = _prefs;
    if (p == null) return;
    pins
      ..clear()
      ..addAll(p.getStringList(_kPins) ?? const []);
    notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final r = await http.get(Uri.parse(listUrl)).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final body = utf8.decode(r.bodyBytes);
      final list = _parse(body);
      if (list == null || list.isEmpty) return;
      stations = list;
      await _prefs?.setString(_kCache, body);
      notifyListeners();
    } catch (_) {}
  }

  List<RadioStation>? _parse(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      final list = (j is Map ? j['stations'] : j) as List;
      return list
          .whereType<Map>()
          .map((e) => RadioStation.fromJson(Map<String, dynamic>.from(e)))
          .where((s) => s.id.isNotEmpty && s.stream.isNotEmpty)
          .toList();
    } catch (_) {
      return null;
    }
  }

  RadioStation? byId(String id) {
    for (final s in stations) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<RadioStation> get pinned => pins.map(byId).whereType<RadioStation>().toList();

  List<RadioStation> get unpinned => [for (final s in stations) if (!pins.contains(s.id)) s];

  /// Pinned first, in your order, then the rest.
  List<RadioStation> get ordered => [...pinned, ...unpinned];

  bool isPinned(String id) => pins.contains(id);

  void togglePin(String id) {
    if (!pins.remove(id)) pins.add(id);
    _savePins();
  }

  void movePin(int oldIndex, int newIndex) {
    final visible = pinned.map((s) => s.id).toList();
    if (oldIndex < 0 || oldIndex >= visible.length) return;
    if (newIndex > oldIndex) newIndex--;
    final id = visible.removeAt(oldIndex);
    visible.insert(newIndex.clamp(0, visible.length), id);
    // Pins of stations no longer listed keep their place at the end.
    final gone = pins.where((p) => !visible.contains(p)).toList();
    pins
      ..clear()
      ..addAll(visible)
      ..addAll(gone);
    _savePins();
  }

  void _savePins() {
    _prefs?.setStringList(_kPins, List.of(pins));
    notifyListeners();
  }
}
