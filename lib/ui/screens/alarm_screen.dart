import 'package:flutter/material.dart';

import '../../theme/themes.dart';
import '../../update/app_channel.dart';
import '../widgets/common.dart';

/// «منبه بأغنية»: wake up to your music. Starts quietly and rises; works with
/// the app closed (the alarm lives on the Android side).
class AlarmScreen extends StatefulWidget {
  const AlarmScreen({super.key});

  @override
  State<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends State<AlarmScreen> {
  Map<String, dynamic> _a = const {};
  bool _loaded = false;

  static const _days = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح']; // Monday first
  static const _dayNames = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  static const _sources = <(String, String, IconData)>[
    ('liked', 'مفضلتي (عشوائي)', Icons.favorite),
    ('daylist', 'قائمة الصبح حسب ذوقي', Icons.wb_twilight),
    ('downloads', 'التنزيلات (بدون إنترنت)', Icons.download_done),
    ('last', 'كمّل آخر أغنية', Icons.history),
  ];

  @override
  void initState() {
    super.initState();
    AppChannel.getAlarm().then((a) {
      if (mounted) {
        setState(() {
          _a = a;
          _loaded = true;
        });
      }
    });
  }

  Future<void> _set(Map<String, dynamic> m) async {
    final a = await AppChannel.setAlarm(m);
    if (mounted) setState(() => _a = a.isEmpty ? {..._a, ...m} : a);
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String _nextText() {
    final next = (_a['next'] as num?)?.toInt() ?? 0;
    if (_a['on'] != true || next == 0) return 'المنبه مطفي';
    final at = DateTime.fromMillisecondsSinceEpoch(next);
    final now = DateTime.now();
    final diff = at.difference(now);
    final h = diff.inHours;
    final m = diff.inMinutes % 60;
    final day = at.day == now.day ? 'اليوم' : (at.difference(DateTime(now.year, now.month, now.day)).inDays == 1 ? 'بكرا' : _dayNames[at.weekday - 1]);
    return 'برن $day الساعة ${_two(at.hour)}:${_two(at.minute)} · بعد ${h > 0 ? '$h ساعة و' : ''}$m دقيقة';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    if (!_loaded) return const PageScaffold(title: 'منبه بأغنية', body: Center(child: CircularProgressIndicator()));
    final on = _a['on'] == true;
    final hour = (_a['hour'] as num?)?.toInt() ?? 7;
    final minute = (_a['minute'] as num?)?.toInt() ?? 0;
    final days = (_a['days'] as num?)?.toInt() ?? 0;
    final source = _a['source'] as String? ?? 'liked';
    final volume = (_a['volume'] as num?)?.toInt() ?? 60;
    return PageScaffold(
      title: 'منبه بأغنية',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () async {
              final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: hour, minute: minute));
              if (picked != null) await _set({'hour': picked.hour, 'minute': picked.minute, 'on': true});
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text('${_two(hour)}:${_two(minute)}',
                    style: TextStyle(fontSize: 72, fontWeight: FontWeight.w300, color: on ? t.text : t.muted)),
              ),
            ),
          ),
        ),
        SwitchListTile(
          title: Text(on ? 'شغّال' : 'مطفي', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(_nextText()),
          value: on,
          onChanged: (v) => _set({'on': v}),
        ),
        const SizedBox(height: 8),
        Text('الأيام', style: TextStyle(color: t.muted)),
        const SizedBox(height: 6),
        Row(children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Material(
                    color: (days >> i) & 1 == 1 ? t.accent : t.surface,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _set({'days': days ^ (1 << i), 'on': true}),
                      child: Center(
                        child: Text(_days[i],
                            semanticsLabel: _dayNames[i],
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: (days >> i) & 1 == 1 ? Colors.black : t.text)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(days == 0 ? 'مرة وحدة' : (days == 127 ? 'كل يوم' : 'بيتكرر بالأيام المختارة'),
              style: TextStyle(color: t.muted, fontSize: 12.5)),
        ),
        const SizedBox(height: 16),
        Text('شو يشغّل', style: TextStyle(color: t.muted)),
        for (final s in _sources)
          RadioListTile<String>(
            value: s.$1,
            groupValue: source,
            secondary: Icon(s.$3),
            title: Text(s.$2),
            onChanged: (v) => _set({'source': v}),
          ),
        const SizedBox(height: 8),
        Text('أقل صوت للمنبه: $volume%', style: TextStyle(color: t.muted)),
        Slider(
          value: volume.toDouble(),
          min: 20,
          max: 100,
          divisions: 8,
          label: '$volume%',
          onChanged: (v) => setState(() => _a = {..._a, 'volume': v.round()}),
          onChangeEnd: (v) => _set({'volume': v.round()}),
        ),
        Text(
          'بيبلش الصوت واطي وبيعلى بالتدريج خلال دقيقة. إذا صوت الموسيقى بالتلفون أوطى من هالحد بنرفعه. '
          'إذا ما في إنترنت بيشغّل من التنزيلات.',
          style: TextStyle(color: t.muted, fontSize: 12.5, height: 1.6),
        ),
      ]),
    );
  }
}
