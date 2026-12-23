import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../catalog/catalog_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../update/app_channel.dart';
import 'widgets/artwork.dart';
import 'widgets/common.dart';

/// Change a song's title, singer and picture, for this account only: in the
/// app, the player, the lock screen and the share videos. Returns true if
/// something changed.
Future<bool> showEditSong(BuildContext context, Song song) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _EditSongSheet(song: song),
  );
  return changed ?? false;
}

class _EditSongSheet extends StatefulWidget {
  const _EditSongSheet({required this.song});

  final Song song;

  @override
  State<_EditSongSheet> createState() => _EditSongSheetState();
}

class _EditSongSheetState extends State<_EditSongSheet> {
  late final LibraryStore _lib = context.read<LibraryStore>();
  late final Song _shown = _lib.display(widget.song);
  late final _title = TextEditingController(text: _shown.title);
  late final _singer = TextEditingController(text: _shown.singer);
  late String? _image = _lib.songEdits[widget.song.id]?['img'] as String?;
  bool _clearImage = false;

  @override
  void dispose() {
    _title.dispose();
    _singer.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final path = await AppChannel.pickImage();
    if (path != null && mounted) {
      setState(() {
        _image = path;
        _clearImage = false;
      });
    }
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      showMessage(context, 'اكتب اسم الأغنية');
      return;
    }
    final id = widget.song.id;
    _lib.editSong(
      id,
      title: title,
      singer: _singer.text.trim(),
      image: _clearImage ? null : _image,
      clearImage: _clearImage,
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final base = LibraryStore.isMine(widget.song.id)
        ? widget.song
        : (context.read<CatalogStore>().songById(widget.song.id) ?? widget.song);
    final original = context.read<CatalogStore>().imageForSong(base);
    final shownImage = _clearImage ? original : (_image ?? original);
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          filled: true,
          // The sheet is the surface colour: fields in the page colour stand out.
          fillColor: t.bg,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('تعديل المعلومات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('بيبيّن عندك بالتطبيق وبالفيديوهات والمنشورات بس.', style: TextStyle(color: t.muted, fontSize: 12.5)),
          const SizedBox(height: 16),
          Row(children: [
            Artwork(url: shownImage, size: 96, radius: 14, label: _title.text),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('صورة من المعرض'),
                  onPressed: _pick,
                ),
                if (_image != null && !_clearImage)
                  TextButton(
                    onPressed: () => setState(() => _clearImage = true),
                    child: const Text('رجّع الصورة الأصلية'),
                  ),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          TextField(controller: _title, decoration: deco('اسم الأغنية'), onChanged: (_) => setState(() {})),
          const SizedBox(height: 10),
          TextField(controller: _singer, decoration: deco('المطرب')),
          const SizedBox(height: 16),
          Row(children: [
            if (_lib.isEdited(widget.song.id) && !LibraryStore.isMine(widget.song.id))
              TextButton(
                onPressed: () {
                  _lib.resetEdits(widget.song.id);
                  Navigator.pop(context, true);
                },
                child: const Text('رجّع الأصل'),
              ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ]),
        ]),
      ),
    );
  }
}
