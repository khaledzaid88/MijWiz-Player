import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/library_store.dart';
import '../../theme/themes.dart';
import '../widgets/common.dart';

/// «الذوق والخصوصية»: private session, hidden songs and singers, and
/// playlists kept out of your taste.
class TasteScreen extends StatelessWidget {
  const TasteScreen({super.key});

  String _left(int until) {
    if (until == 0) return 'للأبد';
    final d = DateTime.fromMillisecondsSinceEpoch(until).difference(DateTime.now());
    if (d.isNegative) return 'انتهت';
    return 'باقي ${d.inDays + 1} يوم';
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryStore>();
    final t = context.mij;
    final songs = lib.hiddenSongs.entries.toList();
    final singers = lib.hiddenSingers.entries.toList();
    final excluded = [for (final id in lib.excludedPlaylists) if (lib.playlistById(id) != null) lib.playlistById(id)!];
    final until = lib.privateUntil;
    return PageScaffold(
      title: 'الذوق والخصوصية',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.visibility_off_outlined),
            title: const Text('جلسة خاصة'),
            subtitle: Text(
                until == null
                    ? 'اللي بتسمعه ما بيدخل بالسجل ولا بذوقك. بتنطفي لحالها بعد 6 ساعات'
                    : 'شغّالة لحد الساعة ${TimeOfDay.fromDateTime(until).format(context)}',
                style: TextStyle(color: t.muted, fontSize: 12.5)),
            value: lib.privateSession,
            onChanged: (v) => lib.privateSession = v,
          ),
          const SectionHeader('أغانٍ مخفية من الاقتراحات'),
          if (songs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text('من قائمة أي أغنية: «مش عاجبتني»', style: TextStyle(color: t.muted)),
            ),
          for (final e in songs)
            ListTile(
              leading: const Icon(Icons.music_off_outlined),
              title: Text('${e.value['t'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${e.value['s'] ?? ''} · ${_left((e.value['u'] as num?)?.toInt() ?? 0)}',
                  style: TextStyle(color: t.muted, fontSize: 12.5)),
              trailing: TextButton(onPressed: () => lib.unhideSong(e.key), child: const Text('رجّعها')),
            ),
          const SectionHeader('مطربون مخفيون'),
          if (singers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text('ما في حدا', style: TextStyle(color: t.muted)),
            ),
          for (final e in singers)
            ListTile(
              leading: const Icon(Icons.person_off_outlined),
              title: Text('${e.value['n'] ?? e.key}'),
              trailing: TextButton(onPressed: () => lib.unhideSinger(e.key), child: const Text('رجّعه')),
            ),
          const SectionHeader('قوائم ما بتأثر على ذوقك'),
          if (excluded.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text('من قائمة أي قائمة تشغيل: «استثناء من ذوقي»', style: TextStyle(color: t.muted)),
            ),
          for (final p in excluded)
            ListTile(
              leading: const Icon(Icons.filter_alt_off_outlined),
              title: Text(p.name),
              trailing: TextButton(onPressed: () => lib.setExcluded(p.id, false), child: const Text('شيلها')),
            ),
          if (lib.hiddenAlbums.isNotEmpty) ...[
            const SectionHeader('ألبومات مخفية'),
            for (final e in lib.hiddenAlbums.entries.toList())
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: Text(e.value),
                trailing: TextButton(onPressed: () => lib.unhideAlbum(e.key), child: const Text('إظهار')),
              ),
          ],
        ],
      ),
    );
  }
}
