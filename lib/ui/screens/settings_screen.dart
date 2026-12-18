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

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool? _batteryOk;

  @override
  void initState() {
    super.initState();
    _checkBattery();
  }

  Future<void> _checkBattery() async {
    try {
      final ok = await Permission.ignoreBatteryOptimizations.isGranted;
      if (mounted) setState(() => _batteryOk = ok);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final t = context.mij;
    return PageScaffold(
      title: 'الإعدادات',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (FirebaseConfig.ready) ...[
            const SectionHeader('الحساب'),
            const AccountSection(),
          ],
          const SectionHeader('المظهر'),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: availableThemes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final th = availableThemes[i];
                final selected = th.id == controller.theme.id;
                return GestureDetector(
                  onTap: () => controller.select(th),
                  child: Container(
                    width: 120,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: th.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: selected ? th.accent : th.surface, width: selected ? 3 : 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 46,
                          decoration: BoxDecoration(color: th.surface, borderRadius: BorderRadius.circular(8)),
                          alignment: Alignment.center,
                          child: Icon(MijIcons.musicNote, color: th.accent),
                        ),
                        const SizedBox(height: 8),
                        Container(height: 4, width: 70, color: th.accent),
                        const Spacer(),
                        Text(th.nameAr,
                            style: TextStyle(color: th.text, fontWeight: FontWeight.w700, fontSize: 13)),
                        Text(th.nameEn, style: TextStyle(color: th.muted, fontSize: 11)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SectionHeader('التشغيل'),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('الذوق والخصوصية'),
            subtitle: Text(
                context.watch<LibraryStore>().privateSession
                    ? 'الجلسة الخاصة شغّالة'
                    : 'جلسة خاصة، المخفيّون من الاقتراحات، القوائم المستثناة',
                style: TextStyle(color: t.muted, fontSize: 12.5)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TasteScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.alarm),
            title: const Text('منبه بأغنية'),
            subtitle: Text('صحّي على موسيقاك، بصوت بيعلى بالتدريج', style: TextStyle(color: t.muted, fontSize: 12.5)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AlarmScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.directions_car_rounded),
            title: const Text('وضع السيارة'),
            subtitle: Text('للسيارات بدون أندرويد أوتو: أزرار كبيرة وشاشة شاعلة',
                style: TextStyle(color: t.muted, fontSize: 12.5)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CarSettingsScreen())),
          ),
          SwitchListTile(
            secondary: Icon(MijIcons.autoAwesome),
            title: const Text('أغانٍ مشابهة بعد انتهاء القائمة'),
            subtitle: Text('عندما تنتهي القائمة يكمل التشغيل بأغانٍ تشبهها، دون أن تختلط بها',
                style: TextStyle(color: t.muted, fontSize: 12.5)),
            value: context.watch<LibraryStore>().autoplay,
            activeColor: t.accent,
            onChanged: (v) => context.read<LibraryStore>().autoplay = v,
          ),
          Builder(builder: (context) {
            final lib = context.watch<LibraryStore>();
            final s = lib.fadeSeconds;
            return ListTile(
              leading: Icon(MijIcons.graphicEq),
              title: const Text('انتقال ناعم بين الأغاني'),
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
            );
          }),
          ListTile(
            leading: Icon(MijIcons.equalizer),
            title: const Text('المعادل الصوتي'),
            subtitle: Text('طرب، صوت واضح، بيس، سهرة، سيارة…', style: TextStyle(color: t.muted, fontSize: 12.5)),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EqualizerScreen())),
          ),
          const SectionHeader('التنزيلات'),
          Builder(builder: (context) {
            final dl = context.watch<DownloadStore>();
            return Column(
              children: [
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
                  subtitle: Text('${dl.count} أغنية • ${formatBytes(dl.totalBytes)}',
                      style: TextStyle(color: t.muted, fontSize: 12.5)),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const SongListScreen.downloads())),
                ),
              ],
            );
          }),
          const SectionHeader('التشغيل في الخلفية'),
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
              await _checkBattery();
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
          const SectionHeader('Android Auto'),
          ExpansionTile(
            leading: Icon(MijIcons.directionsCar),
            title: const Text('تفعيل MijWiz في السيارة'),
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
          if (context.watch<LibraryStore>().hiddenAlbums.isNotEmpty) ...[
            const SectionHeader('الألبومات المخفية'),
            for (final e in context.watch<LibraryStore>().hiddenAlbums.entries.toList())
              ListTile(
                leading: Icon(MijIcons.visibilityOff),
                title: Text(e.value),
                trailing: TextButton(
                  onPressed: () => context.read<LibraryStore>().unhideAlbum(e.key),
                  child: Text('إظهار', style: TextStyle(color: t.accent)),
                ),
              ),
          ],
          const SectionHeader('النسخة الاحتياطية'),
          const _BackupSection(),
          const SectionHeader('التحديثات'),
          UpdateSettingsSection(updater: context.read<Updater>()),
          const SectionHeader('حول التطبيق'),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: MijLockup(iconSize: 64)),
          ),
          Center(
            child: Text('الإصدار ${context.watch<Updater>().currentLabel}',
                style: TextStyle(color: t.muted, fontSize: 12)),
          ),
          Center(
            child: TextButton.icon(
              icon: const Icon(Icons.bug_report_outlined, size: 18),
              label: const Text('سجل مشاكل التشغيل'),
              onPressed: () => _showPlaybackLog(context),
            ),
          ),
        ],
      ),
    );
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
