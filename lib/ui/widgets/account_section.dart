import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../account/firebase_config.dart';
import '../../account/sync_service.dart';
import '../../theme/themes.dart';
import 'common.dart';

/// Settings → الحساب: sign in with Google so liked songs, playlists, history
/// and settings are the same on every phone.
class AccountSection extends StatefulWidget {
  const AccountSection({super.key});

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  bool _busy = false;

  Future<void> _signIn(SyncService sync) async {
    setState(() => _busy = true);
    final msg = await sync.signIn();
    if (!mounted) return;
    setState(() => _busy = false);
    if (msg == null) {
      showMessage(context, 'تم تسجيل الدخول. تجري المزامنة الآن.');
    } else if (msg.isNotEmpty) {
      showMessage(context, msg);
    }
  }

  Future<bool> _confirm(String title, String body, String action, {bool danger = false}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body, style: const TextStyle(height: 1.6)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  String _statusText(SyncService s) {
    String two(int n) => n.toString().padLeft(2, '0');
    final last = s.lastSync == null ? '' : ' · آخر مزامنة ${two(s.lastSync!.hour)}:${two(s.lastSync!.minute)}';
    return switch (s.status) {
      SyncStatus.syncing => 'جارٍ المزامنة…',
      SyncStatus.waiting => 'بانتظار الإنترنت، ستُرسل التغييرات تلقائياً',
      SyncStatus.error => 'تعذّرت المزامنة$last',
      SyncStatus.synced => 'متزامن$last',
      SyncStatus.off => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!FirebaseConfig.ready) return const SizedBox.shrink();
    final sync = context.watch<SyncService>();
    final t = context.mij;
    final sub = TextStyle(color: t.muted, fontSize: 12.5);
    final user = sync.user;

    if (user == null) {
      return Column(
        children: [
          ListTile(
            leading: _busy
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                : const Icon(Icons.account_circle_rounded),
            title: const Text('تسجيل الدخول بحساب Google'),
            subtitle: Text(
              sync.available
                  ? 'لتكون إعجاباتك وقوائمك وسجلّك وإعداداتك نفسها على كل هواتفك'
                  : 'الحسابات غير متاحة الآن${sync.lastError == null ? '' : ' (${sync.lastError})'}',
              style: sub,
            ),
            enabled: sync.available && !_busy,
            onTap: () => _signIn(sync),
          ),
        ],
      );
    }

    final name = (user.displayName ?? '').trim();
    final email = user.email ?? '';
    final photo = user.photoURL;
    return Column(
      children: [
        ListTile(
          leading: CircleAvatar(
            backgroundColor: t.accent,
            foregroundColor: t.onAccent,
            backgroundImage: photo == null ? null : NetworkImage(photo),
            child: photo == null ? Text((name.isNotEmpty ? name : email).characters.first.toUpperCase()) : null,
          ),
          title: Text(name.isNotEmpty ? name : email),
          subtitle: Text([if (name.isNotEmpty) email, _statusText(sync)].where((s) => s.isNotEmpty).join('\n'),
              style: sub),
          isThreeLine: name.isNotEmpty,
        ),
        if (sync.status == SyncStatus.error && sync.lastError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SelectableText(sync.lastError!, style: sub.copyWith(fontSize: 11)),
          ),
        ListTile(
          leading: const Icon(Icons.sync_rounded),
          title: const Text('مزامنة الآن'),
          onTap: sync.status == SyncStatus.syncing ? null : sync.syncNow,
        ),
        ListTile(
          leading: const Icon(Icons.logout_rounded),
          title: const Text('تسجيل الخروج'),
          subtitle: Text('يبقى كل شيء على هذا الهاتف، وتتوقف المزامنة', style: sub),
          onTap: () async {
            if (!await _confirm('تسجيل الخروج؟', 'تبقى إعجاباتك وقوائمك على هذا الهاتف، لكن تغييراتها لن تصل إلى هواتفك الأخرى حتى تسجّل الدخول من جديد.', 'خروج')) {
              return;
            }
            await sync.signOut();
            if (mounted) showMessage(context, 'تم تسجيل الخروج.');
          },
        ),
        ListTile(
          leading: Icon(Icons.delete_forever_rounded, color: Colors.red.shade400),
          title: const Text('حذف بياناتي من الحساب'),
          subtitle: Text('يحذف النسخة المحفوظة في الحساب فقط، ويبقى ما على هذا الهاتف', style: sub),
          onTap: () async {
            if (!await _confirm(
              'حذف بياناتك من الحساب؟',
              'ستُحذف نسخة إعجاباتك وقوائمك وسجلّك وإعداداتك المحفوظة في الحساب، ولا يمكن التراجع عن ذلك. ما على هذا الهاتف يبقى كما هو، وكذلك ما على هواتفك الأخرى.',
              'احذف',
              danger: true,
            )) {
              return;
            }
            final msg = await sync.deleteMyData();
            if (mounted) showMessage(context, msg ?? 'حُذفت بياناتك من الحساب وتم تسجيل الخروج.');
          },
        ),
      ],
    );
  }
}
