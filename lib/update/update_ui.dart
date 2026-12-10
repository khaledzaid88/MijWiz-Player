import 'package:flutter/material.dart';

import '../theme/themes.dart';
import '../ui/widgets/common.dart';
import 'updater.dart';

/// "New version available" dialog with a download progress bar.
Future<void> showUpdateDialog(BuildContext context, Updater updater, UpdateInfo info) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: updater,
      builder: (ctx, _) {
        final t = ctx.mij;
        final downloading = updater.progress != null;
        final sizeMb = info.size > 0 ? ' (${(info.size / 1048576).toStringAsFixed(0)} MB)' : '';
        return AlertDialog(
          title: const Text('تحديث جديد متاح'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الإصدار ${info.build}$sizeMb جاهز للتثبيت. ستبقى أغانيك المفضلة وقوائمك كما هي.',
                  style: TextStyle(color: t.muted, height: 1.6)),
              if (downloading) ...[
                const SizedBox(height: 16),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: LinearProgressIndicator(value: updater.progress),
                ),
                const SizedBox(height: 6),
                Text('جاري التنزيل… ${((updater.progress ?? 0) * 100).round()}%',
                    style: TextStyle(color: t.muted, fontSize: 12)),
              ],
              if (updater.error != null) ...[
                const SizedBox(height: 12),
                Text(updater.error!, style: const TextStyle(color: Color(0xFFE5484D))),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: downloading ? null : () => Navigator.of(ctx).pop(),
              child: const Text('لاحقاً'),
            ),
            FilledButton(
              onPressed: downloading
                  ? null
                  : () async {
                      final ok = await updater.downloadAndInstall(info);
                      if (ok && ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: const Text('تحديث الآن'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showTokenDialog(BuildContext context, Updater updater) async {
  final controller = TextEditingController();
  final token = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('ربط التحديثات بـ GitHub'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'الصق مفتاح الوصول (Fine-grained token) الذي أنشأته على GitHub بصلاحية القراءة فقط لمستودع MijWiz-Player.',
            style: TextStyle(color: ctx.mij.muted, height: 1.6),
          ),
          const SizedBox(height: 12),
          Directionality(
            textDirection: TextDirection.ltr,
            child: TextField(
              controller: controller,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(hintText: 'github_pat_…'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: const Text('حفظ'),
        ),
      ],
    ),
  );
  if (token == null || token.isEmpty) return;
  await updater.setToken(token);
  if (!context.mounted) return;
  final info = await updater.check();
  if (!context.mounted) return;
  if (updater.error != null) {
    showMessage(context, updater.error!);
  } else if (info != null) {
    await showUpdateDialog(context, updater, info);
  } else {
    showMessage(context, 'تم الربط. لديك أحدث إصدار.');
  }
}

/// Settings section: version, GitHub link and "check for updates".
class UpdateSettingsSection extends StatelessWidget {
  const UpdateSettingsSection({super.key, required this.updater});

  final Updater updater;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final t = context.mij;
        return Column(
          children: [
            ListTile(
              leading: const Icon(Icons.system_update_rounded),
              title: const Text('التحقق من التحديثات'),
              subtitle: Text(
                'الإصدار الحالي ${updater.currentBuild}${updater.available != null ? ' • يتوفر الإصدار ${updater.available!.build}' : ' • يتحقق تلقائياً مرتين يومياً'}',
                style: TextStyle(color: t.muted, fontSize: 12.5),
              ),
              trailing: updater.checking
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : null,
              onTap: () async {
                final info = await updater.check();
                if (!context.mounted) return;
                if (updater.error != null) {
                  showMessage(context, updater.error!);
                } else if (info != null) {
                  await showUpdateDialog(context, updater, info);
                } else {
                  showMessage(context, 'لديك أحدث إصدار');
                }
              },
            ),
            // Only needed if the repository is made private again.
            ExpansionTile(
              leading: const Icon(Icons.key_rounded),
              title: const Text('متقدم'),
              children: [
                ListTile(
                  title: Text(updater.hasToken ? 'تغيير مفتاح GitHub' : 'إضافة مفتاح GitHub (للمستودع الخاص فقط)'),
                  onTap: () => showTokenDialog(context, updater),
                ),
                if (updater.hasToken)
                  ListTile(title: const Text('حذف المفتاح'), onTap: updater.clearToken),
              ],
            ),
          ],
        );
      },
    );
  }
}
