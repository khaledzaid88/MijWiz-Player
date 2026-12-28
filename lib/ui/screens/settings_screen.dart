import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import 'equalizer_screen.dart';
import 'alarm_screen.dart';
import 'car_settings_screen.dart';
import 'taste_screen.dart';
import 'song_list_screen.dart';
import '../../data/backup.dart';
import '../../theme/themes.dart';
import '../../update/app_channel.dart';
import '../../update/update_ui.dart';
import '../../update/updater.dart';
import '../../account/firebase_config.dart';
import '../widgets/account_section.dart';
import '../widgets/common.dart';
import '../widgets/mij_logo.dart';
import '../../platform/desktop.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final lib = context.watch<LibraryStore>();
    final dl = context.watch<DownloadStore>();
    final theme = context.watch<ThemeController>().theme;
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    final fade = lib.fadeSeconds;
    return PageScaffold(
      title: 'الإعدادات',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (FirebaseConfig.ready && !isDesktop) const AccountSection(),
          const SizedBox(height: 8),
          _Group(
            icon: Icons.palette_outlined,
            color: const Color(0xFFE66BB5),
            title: 'المظهر',
            subtitle: theme.nameAr,
            onTap: () => open(const _AppearancePage()),
          ),
          _Group(
            icon: Icons.graphic_eq_rounded,
            color: const Color(0xFF34C3A0),
            title: 'التشغيل والصوت',
            subtitle: [
              fade == 0 ? 'بدون فراغ' : '${lib.crossfade ? 'تداخل' : 'تلاشي'} $fade ث',
              'المعادل',
              if (lib.autoplay) 'أغاني مشابهة بعد القائمة',
            ].join(' · '),
            onTap: () => open(const _PlaybackPage()),
          ),
          _Group(
            icon: Icons.favorite_outline,
            color: const Color(0xFFE5484D),
            title: 'الذوق والخصوصية',
            subtitle: lib.privateSession ? 'الجلسة الخاصة شغّالة' : 'جلسة خاصة · المخفي من الاقتراحات',
            onTap: () => open(const TasteScreen()),
          ),
          _Group(
            icon: Icons.download_outlined,
            color: const Color(0xFF3E8BFF),
            title: 'التنزيلات والمساحة',
            subtitle: '${dl.wifiOnly ? 'Wi-Fi فقط · ' : ''}${dl.count} أغنية · ${formatBytes(dl.totalBytes)}',
            onTap: () => open(const _DownloadsPage()),
          ),
          if (!isDesktop) _Group(
            icon: Icons.directions_car_rounded,
            color: const Color(0xFFF5A524),
            title: 'السيارة',
            subtitle: 'وضع السيارة · Android Auto',
            onTap: () => open(const _CarPage()),
          ),
          if (!isDesktop) const _AlarmGroup(),
          if (!isDesktop) _Group(
            icon: Icons.battery_charging_full_rounded,
            color: const Color(0xFF8BC34A),
            title: 'العمل بالخلفية',
            subtitle: 'حتى ما توقف الموسيقى لما تقفل الشاشة',
            onTap: () => open(const _BackgroundPage()),
          ),
          _Group(
            icon: Icons.backup_outlined,
            color: const Color(0xFF7C6CF2),
            title: 'النسخة الاحتياطية',
            subtitle: 'حفظ وإرسال واستعادة',
            onTap: () => open(const _SubPage(title: 'النسخة الاحتياطية', children: [_BackupSection()])),
          ),
          _Group(
            icon: Icons.system_update_outlined,
            color: const Color(0xFF26A69A),
            title: 'التحديثات',
            subtitle: 'الإصدار ${context.watch<Updater>().currentLabel}',
            onTap: () => open(_SubPage(
                title: 'التحديثات', children: [UpdateSettingsSection(updater: context.read<Updater>())])),
          ),
          _Group(
            icon: Icons.info_outline,
            color: t.muted,
            title: 'حول التطبيق',
            subtitle: 'سجل مشاكل التشغيل',
            onTap: () => open(const _AboutPage()),
          ),
        ],
      ),
    );
  }
}

/// One row of the settings page: an icon, a name, what's set now, and ›.
class _Group extends StatelessWidget {
  const _Group({required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(11)),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 12.5)),
      trailing: Icon(Icons.chevron_left_rounded, color: t.muted),
      onTap: onTap,
    );
  }
}

/// A settings sub-page.
class _SubPage extends StatelessWidget {
  const _SubPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PageScaffold(
        title: title,
        body: ListView(padding: const EdgeInsets.only(top: 8, bottom: 24), children: children),
      );
}

/// The alarm row shows when it rings.
class _AlarmGroup extends StatefulWidget {
  const _AlarmGroup();

  @override
  State<_AlarmGroup> createState() => _AlarmGroupState();
}

class _AlarmGroupState extends State<_AlarmGroup> {
  String _text = 'صحّي على موسيقاك';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await AppChannel.getAlarm();
    if (!mounted || a.isEmpty) return;
    String two(Object? n) => '${(n as num?)?.toInt() ?? 0}'.padLeft(2, '0');
    final days = (a['days'] as num?)?.toInt() ?? 0;
    setState(() => _text = a['on'] == true
        ? '${two(a['hour'])}:${two(a['minute'])} · ${days == 0 ? 'مرة وحدة' : days == 127 ? 'كل يوم' : 'أيام مختارة'}'
        : 'مطفي');
  }

  @override
  Widget build(BuildContext context) => _Group(
        icon: Icons.alarm_rounded,
        color: const Color(0xFFFF7043),
        title: 'منبه بأغنية',
        subtitle: _text,
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AlarmScreen()));
          _load();
        },
      );
}

class _AppearancePage extends StatelessWidget {
  const _AppearancePage();

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    return PageScaffold(
      title: 'المظهر',
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        itemCount: availableThemes.length,
        itemBuilder: (context, i) {
          final th = availableThemes[i];
          final selected = th.id == controller.theme.id;
          return GestureDetector(
            onTap: () => controller.select(th),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: th.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: selected ? th.accent : th.surface, width: selected ? 3 : 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(color: th.surface, borderRadius: BorderRadius.circular(8)),
                      alignment: Alignment.center,
                      child: Icon(MijIcons.musicNote, color: th.accent, size: 32),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(height: 4, width: 70, color: th.accent),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(th.nameAr, style: TextStyle(color: th.text, fontWeight: FontWeight.w700, fontSize: 13)),
                        Text(th.nameEn, style: TextStyle(color: th.muted, fontSize: 11)),
                      ]),
                    ),
                    if (selected) Icon(Icons.check_circle, color: th.accent, size: 20),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PlaybackPage extends StatelessWidget {
  const _PlaybackPage();

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final lib = context.watch<LibraryStore>();
    final s = lib.fadeSeconds;
    return _SubPage(title: 'التشغيل والصوت', children: [
      ListTile(
        leading: Icon(MijIcons.graphicEq),
        title: const Text('الانتقال بين الأغاني'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                s == 0
                    ? 'متوقف · الأغاني تتتابع بدون فراغ بينها'
                    : lib.crossfade
                        ? 'التالية تبدأ تحت آخر $s ثوانٍ من الأغنية، زي الدي جي'
                        : 'تخفت الأغنية في آخر $s ثوانٍ وتبدأ التالية تدريجياً',
                style: TextStyle(color: t.muted, fontSize: 12.5)),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Slider(
                min: 0,
                max: 12,
                divisions: 12,
                value: s.clamp(0, 12).toDouble(),
                label: s == 0 ? 'متوقف' : '$s ث',
                onChanged: (v) => lib.fadeSeconds = v.round(),
              ),
            ),
            if (s > 0)
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('تداخل')),
                  ButtonSegment(value: false, label: Text('تلاشي')),
                ],
                selected: {lib.crossfade},
                onSelectionChanged: (v) => lib.crossfade = v.first,
              ),
          ],
        ),
      ),
      if (!isDesktop) ListTile(
        leading: Icon(MijIcons.equalizer),
        title: const Text('المعادل الصوتي'),
        subtitle: Text('طرب، صوت واضح، بيس، سهرة، سيارة…', style: TextStyle(color: t.muted, fontSize: 12.5)),
        trailing: Icon(Icons.chevron_left_rounded, color: t.muted),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EqualizerScreen())),
      ),
      SwitchListTile(
        secondary: Icon(MijIcons.autoAwesome),
        title: const Text('أغانٍ مشابهة بعد انتهاء القائمة'),
        subtitle: Text('لما تخلص القائمة بيكمّل بأغاني بتشبهها، بدون ما تختلط فيها',
            style: TextStyle(color: t.muted, fontSize: 12.5)),
        value: lib.autoplay,
        activeColor: t.accent,
        onChanged: (v) => lib.autoplay = v,
      ),
    ]);
  }
}

class _DownloadsPage extends StatelessWidget {
  const _DownloadsPage();

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final dl = context.watch<DownloadStore>();
    return _SubPage(title: 'التنزيلات والمساحة', children: [
      SwitchListTile(
        secondary: Icon(MijIcons.wifi),
        title: const Text('التنزيل عبر Wi-Fi فقط'),
        subtitle: Text('لحماية باقة الإنترنت في الهاتف', style: TextStyle(color: t.muted, fontSize: 12.5)),
        value: dl.wifiOnly,
        activeColor: t.accent,
        onChanged: (v) => dl.wifiOnly = v,
      ),
      ListTile(
        leading: Icon(MijIcons.sdStorage),
        title: const Text('المساحة المستخدمة'),
        subtitle: Text('${dl.count} أغنية • ${formatBytes(dl.totalBytes)}', style: TextStyle(color: t.muted, fontSize: 12.5)),
        trailing: Icon(Icons.chevron_left_rounded, color: t.muted),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.downloads())),
      ),
    ]);
  }
}

class _CarPage extends StatelessWidget {
  const _CarPage();

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return _SubPage(title: 'السيارة', children: [
      ListTile(
        leading: const Icon(Icons.directions_car_rounded),
        title: const Text('وضع السيارة'),
        subtitle: Text('للسيارات بدون أندرويد أوتو: أزرار كبيرة وشاشة شاعلة',
            style: TextStyle(color: t.muted, fontSize: 12.5)),
        trailing: Icon(Icons.chevron_left_rounded, color: t.muted),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CarSettingsScreen())),
      ),
      ExpansionTile(
        leading: Icon(MijIcons.directionsCar),
        title: const Text('تفعيل MijWiz في Android Auto'),
        subtitle: Text('مرة واحدة فقط', style: TextStyle(color: t.muted, fontSize: 12)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          Text(
            '1. افتح إعدادات Android Auto على الهاتف (الإعدادات ← التطبيقات ← Android Auto).\n'
            '2. اضغط على "الإصدار" عشر مرات حتى تظهر رسالة تفعيل وضع المطوّر.\n'
            '3. من القائمة (⋮) اختر "إعدادات المطوّر".\n'
            '4. فعّل "مصادر غير معروفة" (Unknown sources).\n'
            '5. أعد توصيل الهاتف بالسيارة، وسيظهر MijWiz مع تطبيقات الموسيقى.',
            style: TextStyle(color: t.muted, height: 1.7),
          ),
        ],
      ),
    ]);
  }
}

class _BackgroundPage extends StatefulWidget {
  const _BackgroundPage();

  @override
  State<_BackgroundPage> createState() => _BackgroundPageState();
}

class _BackgroundPageState extends State<_BackgroundPage> {
  bool? _batteryOk;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final ok = await Permission.ignoreBatteryOptimizations.isGranted;
      if (mounted) setState(() => _batteryOk = ok);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return _SubPage(title: 'العمل بالخلفية', children: [
      ListTile(
        leading: Icon(
          _batteryOk == true ? MijIcons.batteryFull : MijIcons.batteryAlert,
          color: _batteryOk == true ? t.accent : t.muted,
        ),
        title: const Text('السماح بالعمل دون قيود البطارية'),
        subtitle: Text(
          _batteryOk == true
              ? 'مفعّل: لن يوقف الهاتف الموسيقى عند قفل الشاشة.'
              : 'مهم لهواتف سامسونج حتى لا تتوقف الموسيقى عند قفل الشاشة.',
          style: TextStyle(color: t.muted, fontSize: 12.5),
        ),
        onTap: () async {
          await Permission.ignoreBatteryOptimizations.request();
          await _check();
        },
      ),
      ExpansionTile(
        leading: Icon(MijIcons.phoneAndroid),
        title: const Text('نصيحة لهواتف سامسونج'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          Text(
            'الإعدادات ← البطارية ← حدود الاستخدام في الخلفية ← التطبيقات التي لا تدخل في وضع السكون أبداً ← أضف MijWiz.',
            style: TextStyle(color: t.muted, height: 1.6),
          ),
        ],
      ),
    ]);
  }
}

class _AboutPage extends StatelessWidget {
  const _AboutPage();

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return _SubPage(title: 'حول التطبيق', children: [
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: MijLockup(iconSize: 72)),
      ),
      Center(
        child: Text('الإصدار ${context.watch<Updater>().currentLabel}', style: TextStyle(color: t.muted, fontSize: 13)),
      ),
      const SizedBox(height: 16),
      ListTile(
        leading: const Icon(Icons.bug_report_outlined),
        title: const Text('سجل مشاكل التشغيل'),
        subtitle: Text('إذا أغنية ما اشتغلت: انسخه وابعته', style: TextStyle(color: t.muted, fontSize: 12.5)),
        onTap: () => _showPlaybackLog(context),
      ),
    ]);
  }
}

/// What went wrong while playing (since the app opened), to copy and send.
void _showPlaybackLog(BuildContext context) {
  final log = context.read<MijwizAudioHandler>().debugLog;
  final text = log.isEmpty ? 'ما في مشاكل مسجّلة من وقت ما فتحت التطبيق.' : log.join('\n');
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('سجل مشاكل التشغيل'),
      content: SingleChildScrollView(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SelectableText(text, style: const TextStyle(fontSize: 12)),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
        FilledButton.icon(
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('نسخ'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: text));
            Navigator.pop(ctx);
            showMessage(context, 'انتسخ السجل');
          },
        ),
      ],
    ),
  );
}

/// Save, send or restore a backup file of the listener's own data.
class _BackupSection extends StatelessWidget {
  const _BackupSection();

  Future<void> _restore(BuildContext context) async {
    String? text;
    try {
      text = await AppChannel.openFile();
    } catch (_) {
      if (context.mounted) showMessage(context, 'تعذّر فتح الملف.');
      return;
    }
    if (text == null || !context.mounted) return;
    final backup = Backup.decode(text);
    if (backup == null) {
      showMessage(context, 'هذا الملف ليس نسخة احتياطية من MijWiz.');
      return;
    }
    final s = Backup.summarize(backup);
    final c = s.created;
    final when = c == null ? '' : ' من ${c.day}/${c.month}/${c.year}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('استعادة النسخة$when؟'),
        content: Text(
          'فيها ${s.liked} أغنية معجب بها، و${s.playlists} قائمة، و${s.history} أغنية في السجل.\n\n'
          'ستُضاف إلى ما على هذا الهاتف، ولن يُحذف شيء.',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('استعادة')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final library = context.read<LibraryStore>();
    final theme = context.read<ThemeController>();
    await Backup.restore(backup);
    await library.reload();
    await theme.reload();
    if (context.mounted) showMessage(context, 'تمت الاستعادة. بعض تصحيحات التصنيف تظهر بعد إعادة فتح التطبيق.');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final sub = TextStyle(color: t.muted, fontSize: 12.5);
    return Column(
      children: [
        ListTile(
          leading: Icon(MijIcons.saveAlt),
          title: const Text('حفظ نسخة احتياطية'),
          subtitle: Text('ملف فيه إعجاباتك وقوائمك وسجل استماعك وإعداداتك', style: sub),
          onTap: () async {
            try {
              final saved = await Backup.saveAs();
              if (saved && context.mounted) showMessage(context, 'حُفظت النسخة الاحتياطية.');
            } catch (_) {
              if (context.mounted) showMessage(context, 'تعذّر حفظ الملف.');
            }
          },
        ),
        ListTile(
          leading: Icon(MijIcons.iosShare),
          title: const Text('إرسال النسخة'),
          subtitle: Text('إلى واتساب أو Drive أو البريد', style: sub),
          onTap: Backup.share,
        ),
        ListTile(
          leading: Icon(MijIcons.restore),
          title: const Text('استعادة من نسخة'),
          subtitle: Text('تُدمج مع ما على هذا الهاتف، ولا يُحذف شيء', style: sub),
          onTap: () => _restore(context),
        ),
      ],
    );
  }
}
