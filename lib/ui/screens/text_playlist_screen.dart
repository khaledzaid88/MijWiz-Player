import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../catalog/discovery.dart';
import '../../catalog/taxonomy.dart';
import '../../data/library_store.dart';
import '../../theme/themes.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';

/// «قائمة من وصف»: type a few words ("طرب حزين تسعينات", "عمرو دياب للطريق")
/// and get a list. No AI: the words are matched to categories and singers.
class TextPlaylistScreen extends StatefulWidget {
  const TextPlaylistScreen({super.key});

  @override
  State<TextPlaylistScreen> createState() => _TextPlaylistScreenState();
}

class _TextPlaylistScreenState extends State<TextPlaylistScreen> {
  final _c = TextEditingController();
  ({List<String> tags, List<String> singers, MadeList? list})? _result;

  static const _examples = ['طرب حزين تسعينات', 'دبكة للأعراس', 'هادي للصبح', 'خليجي رومانسي', 'شامي للطريق'];

  void _go([String? text]) {
    final q = (text ?? _c.text).trim();
    if (q.isEmpty) return;
    if (text != null) _c.text = text;
    FocusScope.of(context).unfocus();
    setState(() => _result = Discovery(context.read<CatalogStore>(), context.read<LibraryStore>()).fromText(q));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final handler = context.read<MijwizAudioHandler>();
    final catalog = context.read<CatalogStore>();
    final r = _result;
    final list = r?.list;
    return PageScaffold(
      title: 'قائمة من وصف',
      body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _c,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: InputDecoration(
              hintText: 'مثلاً: طرب حزين تسعينات',
              filled: true,
              fillColor: t.surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              suffixIcon: IconButton(icon: const Icon(Icons.auto_awesome), onPressed: _go, tooltip: 'اعمل القائمة'),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _examples) ActionChip(label: Text(e), onPressed: () => _go(e)),
          ]),
        ),
        if (r != null && (r.tags.isNotEmpty || r.singers.isNotEmpty))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('فهمت: ', style: TextStyle(color: t.muted)),
              for (final tag in r.tags)
                Chip(
                  avatar: Icon(categoryByTag(tag)?.icon, size: 16, color: categoryByTag(tag)?.color),
                  label: Text(categoryByTag(tag)?.nameAr ?? tag),
                ),
              for (final id in r.singers) Chip(avatar: const Icon(Icons.person, size: 16), label: Text(catalog.singers[id]?.name ?? '')),
            ]),
          ),
        if (r != null && list == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
                r.tags.isEmpty && r.singers.isEmpty
                    ? 'ما فهمت الكلمات. جرّب مزاج أو نوع أو لهجة أو زمن أو اسم مطرب'
                    : 'ما لقيت أغاني بتجمع كل هالأشياء. شيل كلمة وجرّب',
                textAlign: TextAlign.center,
                style: TextStyle(color: t.muted)),
          ),
        if (list != null) ...[
          PlayShuffleRow(
            onPlay: () => handler.playSongs(list.songs),
            onShuffle: () => handler.playSongs(list.songs, shuffle: true),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.playlist_add),
              label: Text('احفظها بمكتبتك (${list.songs.length} أغنية)'),
              onPressed: () {
                final lib = context.read<LibraryStore>();
                final p = lib.createPlaylist(list.title);
                for (final s in list.songs) {
                  lib.addToPlaylist(p.id, s);
                }
                showMessage(context, 'انحفظت بمكتبتك: «${list.title}»');
              },
            ),
          ),
          for (var i = 0; i < list.songs.length; i++)
            SongTile(song: list.songs[i], onTap: () => handler.playSongs(list.songs, startIndex: i)),
        ],
      ]),
    );
  }
}
