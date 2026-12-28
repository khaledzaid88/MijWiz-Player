import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../../platform/desktop.dart';
import '../../update/app_channel.dart';
import '../edit_song.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';

/// «أغانيي»: songs added from the phone or from a link. They play in the app
/// for this account only. Songs from the phone stay where they are (no copy)
/// and show on this phone only; links play over the internet (no space used).
class MySongsScreen extends StatelessWidget {
  const MySongsScreen({super.key});

  static int _n = 0;
  static String _newId() => 'u:${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_n++).toRadixString(36)}';

  static Future<void> addFromPhone(BuildContext context) async {
    final picked = await AppChannel.pickAudio();
    if (picked.isEmpty || !context.mounted) return;
    final songs = [
      for (final m in picked)
        Song(
          id: _newId(),
          title: (m['title'] as String?)?.trim().isNotEmpty == true ? m['title'] as String : 'أغنية',
          singer: (m['artist'] as String?)?.trim() ?? '',
          album: m['album'] as String?,
          image: m['art'] as String?,
          durationSec: ((m['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000,
          audioUrl: m['uri'] as String?,
        )
    ];
    context.read<LibraryStore>().addMySongs(songs, local: true);
    showMessage(context, songs.length == 1 ? 'انضافت «${songs.first.title}»' : 'انضافت ${songs.length} أغاني');
  }

  static Future<void> addFromLink(BuildContext context) async {
    final song = await showModalBottomSheet<Song>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _LinkSheet(),
    );
    if (song == null || !context.mounted) return;
    context.read<LibraryStore>().addMySongs([song]);
    showMessage(context, 'انضافت «${song.title}»');
  }

  static void showAdd(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(isDesktop ? Icons.computer : Icons.phone_android),
            title: Text(isDesktop ? 'من الكمبيوتر' : 'من التلفون'),
            subtitle: const Text('ملف أو أكثر، بتضل مكانها وما بتاخد مساحة زيادة'),
            onTap: () {
              Navigator.pop(ctx);
              addFromPhone(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('من رابط'),
            subtitle: const Text('رابط ملف صوتي، بيشتغل من النت بدون ما ينزل'),
            onTap: () {
              Navigator.pop(ctx);
              addFromLink(context);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final lib = context.watch<LibraryStore>();
    final handler = context.read<MijwizAudioHandler>();
    final songs = lib.mySongs;
    return PageScaffold(
      title: 'أغانيي',
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('إضافة'),
        onPressed: () => showAdd(context),
      ),
      body: songs.isEmpty
          ? EmptyView(
              icon: Icons.library_music_outlined,
              message: '${isDesktop ? 'ضيف أغاني من الكمبيوتر' : 'ضيف أغاني من تلفونك'} أو من رابط ملف صوتي.\nبتشتغل عندك بس، ومش بتنشر لحدا.',
            )
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              PlayShuffleRow(
                onPlay: () => handler.playSongs(songs),
                onShuffle: () => handler.playSongs(songs, shuffle: true),
              ),
              for (var i = 0; i < songs.length; i++)
                SongTile(
                  song: songs[i],
                  onTap: () => handler.playSongs(songs, startIndex: i),
                  onLongPress: () => _manage(context, songs[i]),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('اضغط مطوّل على أغنية لتعديلها أو حذفها.',
                    textAlign: TextAlign.center, style: TextStyle(color: t.muted, fontSize: 12)),
              ),
            ]),
    );
  }

  void _manage(BuildContext context, Song s) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('تعديل الاسم والمطرب والصورة'),
            onTap: () {
              Navigator.pop(ctx);
              showEditSong(context, s);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('حذف من أغانيي'),
            subtitle: s.audioUrl?.startsWith('content:') == true
                ? const Text('الملف بيضل على تلفونك')
                : (s.audioUrl?.startsWith('file:') == true ? const Text('الملف بيضل على الكمبيوتر') : null),
            onTap: () {
              Navigator.pop(ctx);
              context.read<LibraryStore>().removeMySong(s.id);
            },
          ),
        ]),
      ),
    );
  }
}

/// Add a song by a link to an audio file.
class _LinkSheet extends StatefulWidget {
  const _LinkSheet();

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  final _url = TextEditingController();
  final _title = TextEditingController();
  final _singer = TextEditingController();
  String? _image;

  @override
  void dispose() {
    _url.dispose();
    _title.dispose();
    _singer.dispose();
    super.dispose();
  }

  /// Drive and Dropbox share links, turned into direct file links.
  static String _direct(String u) {
    final drive = RegExp(r'drive\.google\.com/(?:file/d/|open\?id=|uc\?id=)([\w-]+)').firstMatch(u);
    if (drive != null) return 'https://drive.google.com/uc?export=download&id=${drive.group(1)}';
    if (u.contains('dropbox.com')) {
      return u.replaceAll(RegExp(r'[?&]dl=0'), '').replaceFirst(RegExp(r'\?$'), '') + (u.contains('?') ? '&dl=1' : '?dl=1');
    }
    return u;
  }

  void _add() {
    final raw = _url.text.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      showMessage(context, 'الصق رابط يبلش بـ https://');
      return;
    }
    var title = _title.text.trim();
    if (title.isEmpty) {
      final last = Uri.decodeComponent(uri.pathSegments.isEmpty ? '' : uri.pathSegments.last);
      title = last.contains('.') ? last.substring(0, last.lastIndexOf('.')) : (last.isEmpty ? 'أغنية' : last);
    }
    Navigator.pop(
      context,
      Song(
        id: MySongsScreen._newId(),
        title: title,
        singer: _singer.text.trim(),
        image: _image,
        audioUrl: _direct(raw),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    InputDecoration deco(String label, {String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          filled: true,
          // The sheet is the surface colour: fields in the page colour stand out.
          fillColor: t.bg,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('أغنية من رابط', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('رابط مباشر لملف صوتي (mp3، m4a…)، أو رابط مشاركة من Drive أو Dropbox. '
              'بتشتغل من النت بدون ما تاخد مساحة، وبتبيّن على حسابك بس.',
              style: TextStyle(color: t.muted, fontSize: 12.5, height: 1.5)),
          const SizedBox(height: 14),
          Directionality(
            textDirection: TextDirection.ltr,
            child: TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: deco('الرابط', hint: 'https://…'),
            ),
          ),
          const SizedBox(height: 10),
          TextField(controller: _title, decoration: deco('اسم الأغنية (اختياري)')),
          const SizedBox(height: 10),
          TextField(controller: _singer, decoration: deco('المطرب (اختياري)')),
          const SizedBox(height: 12),
          Row(children: [
            Artwork(url: _image, size: 56, radius: 10, label: _title.text),
            const SizedBox(width: 12),
            TextButton.icon(
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(_image == null ? 'صورة (اختياري)' : 'غيّر الصورة'),
              onPressed: () async {
                final p = await AppChannel.pickImage();
                if (p != null && mounted) setState(() => _image = p);
              },
            ),
            const Spacer(),
            FilledButton(onPressed: _add, child: const Text('إضافة')),
          ]),
        ]),
      ),
    );
  }
}
