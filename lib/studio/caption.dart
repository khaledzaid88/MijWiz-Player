import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../catalog/catalog_store.dart';
import '../catalog/taxonomy.dart';
import '../data/models.dart';
import '../theme/themes.dart';

/// A hashtag from any words: spaces become "_", punctuation goes.
String hashtag(String words) {
  final clean = words
      .trim()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s_]', unicode: true), '')
      .replaceAll(RegExp(r'\s+'), '_');
  return clean.isEmpty ? '' : '#$clean';
}

/// Ready-to-post text for a song: a line with the song, a line from its mood,
/// and hashtags from the singer, the song, its categories and MijWiz.
String captionFor(Song song, CatalogStore? catalog, {bool mark = true}) {
  final tags = catalog?.tagsOfId(song.id) ?? const <String>{};
  final cats = [for (final t in tags) if (categoryByTag(t) case final c?) c];
  final mood = cats.where((c) => c.tag.startsWith('m:')).map((c) => c.nameAr).take(2).toList();
  final lines = <String>[
    '🎧 «${song.title}»${song.singer.isEmpty ? '' : ' — ${song.singer}'}',
    if (mood.isNotEmpty) '${mood.join(' و')} ✨',
  ];
  final tagsOut = <String>{
    if (song.singer.isNotEmpty) hashtag(song.singer),
    hashtag(song.title),
    for (final c in cats.take(4)) hashtag(c.nameAr),
    '#موسيقى_عربية',
    '#اغاني',
    if (mark) '#MijWiz',
  }..remove('');
  return '${lines.join('\n')}\n\n${tagsOut.join(' ')}';
}

/// The post text, editable, with a copy button.
class CaptionBox extends StatefulWidget {
  const CaptionBox({super.key, required this.initial, this.onChanged});

  final String initial;
  final ValueChanged<String>? onChanged;

  @override
  State<CaptionBox> createState() => _CaptionBoxState();
}

class _CaptionBoxState extends State<CaptionBox> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Text('نص المنشور', style: TextStyle(fontWeight: FontWeight.w700)),
        const Spacer(),
        TextButton.icon(
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('نسخ'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: _c.text));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتسخ النص')));
          },
        ),
      ]),
      TextField(
        controller: _c,
        minLines: 3,
        maxLines: 6,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          filled: true,
          fillColor: t.bg,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
      ),
    ]);
  }
}
