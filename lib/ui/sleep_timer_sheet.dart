import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../theme/themes.dart';
import 'widgets/common.dart';

Future<void> showSleepTimerSheet(BuildContext context) {
  final handler = context.read<MijwizAudioHandler>();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final t = ctx.mij;
      void set({Duration? after, bool endOfSong = false, required String message}) {
        handler.setSleepTimer(after: after, endOfSong: endOfSong);
        Navigator.of(ctx).pop();
        showMessage(context, message);
      }

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('مؤقت النوم', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              for (final m in const [15, 30, 45, 60, 90])
                ListTile(
                  leading: const Icon(Icons.bedtime_outlined),
                  title: Text('$m دقيقة'),
                  onTap: () => set(after: Duration(minutes: m), message: 'ستتوقف الموسيقى بعد $m دقيقة'),
                ),
              ListTile(
                leading: const Icon(Icons.music_off_outlined),
                title: const Text('عند انتهاء هذه الأغنية'),
                onTap: () => set(endOfSong: true, message: 'ستتوقف الموسيقى عند انتهاء الأغنية'),
              ),
              if (handler.sleepActive)
                ListTile(
                  leading: Icon(Icons.close_rounded, color: t.accent),
                  title: Text('إيقاف المؤقت', style: TextStyle(color: t.accent)),
                  onTap: () => set(message: 'تم إيقاف مؤقت النوم'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// Moon button for the player: shows the time left when a timer is set.
class SleepTimerButton extends StatelessWidget {
  const SleepTimerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MijwizAudioHandler>();
    final t = context.mij;
    return StreamBuilder<void>(
      stream: handler.sleepChanges,
      builder: (context, _) => StreamBuilder<int>(
        // Ticks every 30 s so the remaining minutes stay current.
        stream: Stream<int>.periodic(const Duration(seconds: 30), (i) => i),
        builder: (context, __) {
          String? label;
          if (handler.sleepAfterSong) {
            label = 'نهاية الأغنية';
          } else if (handler.sleepAt != null) {
            final left = handler.sleepAt!.difference(DateTime.now());
            label = '${(left.inSeconds / 60).ceil().clamp(0, 999)} د';
          }
          return TextButton.icon(
            onPressed: () => showSleepTimerSheet(context),
            icon: Icon(handler.sleepActive ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                color: handler.sleepActive ? t.accent : t.text),
            label: Text(label ?? 'مؤقت النوم', style: TextStyle(color: handler.sleepActive ? t.accent : t.text)),
          );
        },
      ),
    );
  }
}
