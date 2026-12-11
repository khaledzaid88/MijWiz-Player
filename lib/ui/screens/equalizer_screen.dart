import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../theme/themes.dart';
import '../widgets/common.dart';

/// Presets tuned for Arabic music. Gains (dB) at 60 Hz, 230 Hz, 910 Hz,
/// 3.6 kHz and 14 kHz; other band frequencies are interpolated.
const Map<String, List<double>> eqPresets = {
  'عادي': [0, 0, 0, 0, 0],
  'طرب': [1, 2, 4, 2, 0],
  'صوت واضح': [-1, 0, 3, 4, 2],
  'بيس': [6, 4, 0, 0, 0],
  'سهرة': [3, 2, 0, -1, -2],
  'سيارة': [4, 1, 0, 2, 3],
};
const List<double> _anchorHz = [60, 230, 910, 3600, 14000];

double presetGainAt(List<double> preset, double hz) {
  final x = log(hz.clamp(_anchorHz.first, _anchorHz.last));
  for (var i = 1; i < _anchorHz.length; i++) {
    final a = log(_anchorHz[i - 1]), b = log(_anchorHz[i]);
    if (x <= b) return preset[i - 1] + (preset[i] - preset[i - 1]) * ((x - a) / (b - a));
  }
  return preset.last;
}

String _hzLabel(double hz) => hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)}k' : '${hz.round()}';

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  AndroidEqualizerParameters? _params;
  List<double> _gains = [];
  bool _enabled = false;
  String? _preset;
  bool _unavailable = false;

  MijwizAudioHandler get _handler => context.read<MijwizAudioHandler>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final params = await _handler.equalizer.parameters.timeout(const Duration(seconds: 4));
      final enabled = await _handler.savedEqualizerEnabled();
      final preset = await _handler.savedEqualizerPreset();
      if (!mounted) return;
      setState(() {
        _params = params;
        _gains = params.bands.map((b) => b.gain).toList();
        _enabled = enabled;
        _preset = preset;
      });
    } catch (_) {
      if (mounted) setState(() => _unavailable = true);
    }
  }

  Future<void> _save() async {
    await _handler.saveEqualizer(enabled: _enabled, gains: _gains, preset: _preset);
  }

  Future<void> _applyPreset(String name) async {
    final p = _params;
    if (p == null) return;
    final values = eqPresets[name]!;
    final gains = <double>[];
    for (final band in p.bands) {
      final g = presetGainAt(values, band.centerFrequency).clamp(p.minDecibels, p.maxDecibels).toDouble();
      gains.add(g);
      await band.setGain(g);
    }
    setState(() {
      _gains = gains;
      _preset = name;
      _enabled = true;
    });
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final p = _params;
    Widget body;
    if (_unavailable) {
      body = const EmptyView(
        icon: Icons.equalizer_rounded,
        message: 'شغّل أي أغنية أولاً، ثم افتح المعادل الصوتي.',
      );
    } else if (p == null) {
      body = const LoadingView();
    } else {
      body = ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SwitchListTile(
            title: const Text('تفعيل المعادل الصوتي'),
            value: _enabled,
            activeColor: t.accent,
            onChanged: (v) async {
              setState(() => _enabled = v);
              await _save();
            },
          ),
          const SectionHeader('إعدادات جاهزة'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in eqPresets.keys)
                  ChoiceChip(
                    label: Text(name),
                    selected: _preset == name,
                    selectedColor: t.accent,
                    labelStyle: TextStyle(color: _preset == name ? t.onAccent : t.text),
                    onSelected: (_) => _applyPreset(name),
                  ),
              ],
            ),
          ),
          const SectionHeader('يدوي'),
          Opacity(
            opacity: _enabled ? 1 : 0.45,
            child: Directionality(
              textDirection: TextDirection.ltr, // low frequencies on the left, as on every equalizer
              child: SizedBox(
                height: 260,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < p.bands.length; i++)
                      Column(
                        children: [
                          Text('${_gains[i] >= 0 ? '+' : ''}${_gains[i].toStringAsFixed(0)}',
                              style: TextStyle(color: t.muted, fontSize: 12)),
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                min: p.minDecibels,
                                max: p.maxDecibels,
                                value: _gains[i].clamp(p.minDecibels, p.maxDecibels).toDouble(),
                                onChanged: !_enabled
                                    ? null
                                    : (v) {
                                        setState(() {
                                          _gains[i] = v;
                                          _preset = null;
                                        });
                                        p.bands[i].setGain(v);
                                      },
                                onChangeEnd: (_) => _save(),
                              ),
                            ),
                          ),
                          Text(_hzLabel(p.bands[i].centerFrequency), style: TextStyle(color: t.muted, fontSize: 12)),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              'يعمل المعادل على كل ما يشغّله مِجوِز، في الهاتف والسيارة وسماعات البلوتوث.',
              style: TextStyle(color: t.muted, fontSize: 13),
            ),
          ),
        ],
      );
    }
    return PageScaffold(title: 'المعادل الصوتي', body: body);
  }
}
