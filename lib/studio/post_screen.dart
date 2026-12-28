import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../catalog/catalog_store.dart';
import '../data/catalog_api.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../ui/edit_song.dart';
import '../ui/widgets/common.dart';
import '../update/app_channel.dart';
import 'caption.dart';
import 'post_painter.dart';
import 'song_picker.dart';
import '../platform/desktop.dart';

/// Makes picture posts: a song card, the top five, or a carousel (a first
/// slide, then one per song). Saved to the gallery and shared with a caption.
class PostScreen extends StatefulWidget {
  const PostScreen.song({super.key, required Song this.song})
      : kind = PostKind.songCard,
        songs = const [],
        heading = null,
        sub = null,
        coverUrl = null;

  const PostScreen.top5({super.key, required this.songs, required String this.heading, this.sub})
      : kind = PostKind.top5,
        song = null,
        coverUrl = null;

  const PostScreen.carousel({super.key, required this.songs, required String this.heading, this.sub, this.coverUrl})
      : kind = PostKind.carousel,
        song = null;

  final PostKind kind;
  final Song? song;
  final List<Song> songs;
  final String? heading;
  final String? sub;
  final String? coverUrl;

  @override
  State<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends State<PostScreen> {
  late MijTheme _theme = context.read<ThemeController>().theme;
  PostShape _shape = PostShape.post;
  bool _mark = true;
  ui.Image? _backdrop;
  final Map<String, ui.Image> _images = {};
  final _page = PageController();
  int _at = 0;
  bool _saving = false;
  String? _font;

  // «أفضل 5»: your own list, order and heading.
  late final List<Song> _list = widget.songs.take(widget.kind == PostKind.carousel ? 9 : 5).toList();
  late final _heading = TextEditingController(text: widget.heading);
  late final _sub = TextEditingController(text: widget.sub);

  LibraryStore get _lib => context.read<LibraryStore>();

  List<Song> get _songs => [for (final s in _list) _lib.display(s)];

  String? get _headingText => _heading.text.trim().isEmpty ? widget.heading : _heading.text.trim();
  String? get _subText => _sub.text.trim().isEmpty ? null : _sub.text.trim();

  List<PostSlide> get _slides => switch (widget.kind) {
        PostKind.songCard => [PostSlide(kind: PostKind.songCard, song: _lib.display(widget.song!))],
        PostKind.top5 => [PostSlide(kind: PostKind.top5, songs: _songs, heading: _headingText, sub: _subText)],
        PostKind.carousel => [
            PostSlide(kind: PostKind.carousel, heading: widget.heading, sub: widget.sub),
            for (var i = 0; i < _songs.length; i++)
              PostSlide(kind: PostKind.carousel, song: _songs[i], index: i + 1, total: _songs.length),
          ],
      };

  @override
  void initState() {
    super.initState();
    _font = GoogleFonts.getFont('IBM Plex Sans Arabic').fontFamily;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadImages());
  }

  @override
  void dispose() {
    for (final i in _images.values) {
      i.dispose();
    }
    _backdrop?.dispose();
    _page.dispose();
    _heading.dispose();
    _sub.dispose();
    super.dispose();
  }

  Future<ui.Image?> _load(String? url) async {
    final u = CatalogApi.displayImage(url);
    if (u == null) return null;
    final ImageProvider p = isLocalPath(u) ? FileImage(File(u)) : CachedNetworkImageProvider(u, headers: CatalogApi.imageHeaders);
    final done = Completer<ui.Image?>();
    final stream = p.resolve(ImageConfiguration.empty);
    late ImageStreamListener l;
    l = ImageStreamListener((info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      stream.removeListener(l);
    }, onError: (_, __) {
      if (!done.isCompleted) done.complete(null);
      stream.removeListener(l);
    });
    stream.addListener(l);
    return done.future.timeout(const Duration(seconds: 20), onTimeout: () => null);
  }

  Future<void> _loadImages() async {
    final catalog = context.read<CatalogStore>();
    final songs = widget.kind == PostKind.songCard ? [_lib.display(widget.song!)] : _songs;
    if (widget.kind == PostKind.carousel) {
      final img = await _load(widget.coverUrl ?? (songs.isEmpty ? null : catalog.imageForSong(songs.first)));
      if (img != null && mounted) setState(() => _images['cover'] = img);
    }
    for (final s in songs) {
      if (_images.containsKey(s.id)) continue;
      final img = await _load(catalog.imageForSong(s));
      if (!mounted) {
        img?.dispose();
        return;
      }
      if (img != null) {
        _images[s.id]?.dispose();
        setState(() => _images[s.id] = img);
      }
    }
  }

  Future<void> _pickBackdrop() async {
    final path = await AppChannel.pickImage();
    if (path == null || !mounted) return;
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes(), targetWidth: 1080);
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    if (!mounted) return;
    final old = _backdrop;
    setState(() => _backdrop = img);
    old?.dispose();
  }

  PostPainter get _painter => PostPainter(theme: _theme, images: _images, backdrop: _backdrop, showMark: _mark, fontFamily: _font);

  Future<void> _export() async {
    setState(() => _saving = true);
    final files = <XFile>[];
    var saved = 0;
    try {
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final slides = _slides;
      for (var i = 0; i < slides.length; i++) {
        final w = _shape.width, h = _shape.height;
        final rec = ui.PictureRecorder();
        _painter.paint(Canvas(rec), Size(w.toDouble(), h.toDouble()), slides[i]);
        final pic = rec.endRecording();
        final img = await pic.toImage(w, h);
        pic.dispose();
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        final bytes = data!.buffer.asUint8List();
        final name = 'MijWiz-$stamp-${i + 1}';
        if (await AppChannel.saveImage(bytes, name)) saved++;
        final f = File('${dir.path}/$name.png');
        await f.writeAsBytes(bytes, flush: true);
        files.add(XFile(f.path, mimeType: 'image/png'));
      }
    } catch (_) {
      if (mounted) showMessage(context, 'تعذر إنشاء الصور');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (files.isEmpty || !mounted) return;
    final catalog = context.read<CatalogStore>();
    var caption = switch (widget.kind) {
      PostKind.songCard => captionFor(_lib.display(widget.song!), catalog, mark: _mark),
      PostKind.top5 => '$_headingText 🎧\n'
          '${[for (var i = 0; i < _songs.length; i++) '${i + 1}. ${_songs[i].title} — ${_songs[i].singer}'].join('\n')}'
          '\n\n#موسيقى_عربية #اغاني${_mark ? ' #MijWiz' : ''}',
      PostKind.carousel => '${widget.heading}${widget.sub == null ? '' : ' — ${widget.sub}'} 🎧\n'
          '${[for (final s in _songs) '• ${s.title}'].join('\n')}'
          '\n\n${hashtag(widget.sub ?? widget.heading!)} #موسيقى_عربية${_mark ? ' #MijWiz' : ''}',
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 12 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(files.length == 1 ? 'الصورة جاهزة ✓' : '${files.length} صور جاهزة ✓',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(saved > 0 ? 'انحفظت بالمعرض، بمجلد Pictures/MijWiz.' : 'جاهزة للمشاركة.'),
            const SizedBox(height: 12),
            CaptionBox(initial: caption, onChanged: (v) => caption = v),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('مشاركة أو نشر'),
              onPressed: () {
                Navigator.pop(ctx);
                Share.shareXFiles(files, text: caption);
              },
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
          ]),
        ),
      ),
    );
  }

  Future<void> _pickInto(int? index) async {
    final s = await pickStudioSong(context, title: index == null ? 'أضف أغنية للقائمة' : 'بدّل الأغنية رقم ${index + 1}');
    if (s == null || !mounted) return;
    setState(() {
      _list.removeWhere((x) => x.id == s.id);
      if (index == null || index >= _list.length) {
        _list.add(s);
      } else {
        _list[index] = s;
      }
    });
    _loadImages();
  }

  List<Widget> _top5Editor(MijTheme t) {
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: t.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        );
    return [
      Row(children: [
        const Text('الأغاني', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        Expanded(
          child: Text('من اللي سمعته هالأسبوع. بدّل، رتّب بالسحب، أو أضف بإيدك.',
              style: TextStyle(color: t.muted, fontSize: 12)),
        ),
      ]),
      const SizedBox(height: 6),
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorder: (from, to) => setState(() {
          if (to > from) to--;
          _list.insert(to, _list.removeAt(from));
        }),
        children: [
          for (var i = 0; i < _list.length; i++)
            Material(
              key: ValueKey(_list[i].id),
              color: Colors.transparent,
              child: Builder(builder: (context) {
                final s = _lib.display(_list[i]);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ReorderableDragStartListener(
                    index: i,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.drag_indicator, color: t.muted),
                      const SizedBox(width: 4),
                      Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: t.accent)),
                    ]),
                  ),
                  title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(s.singer, maxLines: 1, style: TextStyle(color: t.muted, fontSize: 12)),
                  onTap: () => _pickInto(i),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'بدّل', icon: const Icon(Icons.swap_horiz), onPressed: () => _pickInto(i)),
                    IconButton(
                      tooltip: 'شيل',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _list.removeAt(i)),
                    ),
                  ]),
                );
              }),
            ),
        ],
      ),
      if (_list.length < 5)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => _pickInto(null),
            icon: const Icon(Icons.add),
            label: Text(_list.isEmpty ? 'أضف أغنية' : 'أضف أغنية (${_list.length} من 5)'),
          ),
        ),
      const SizedBox(height: 8),
      TextField(controller: _heading, decoration: deco('العنوان'), onChanged: (_) => setState(() {})),
      const SizedBox(height: 8),
      TextField(controller: _sub, decoration: deco('تحت العنوان (مثلاً التاريخ)'), onChanged: (_) => setState(() {})),
      const SizedBox(height: 12),
    ];
  }

  Widget _chip(String label, bool on, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
      child: ChoiceChip(label: Text(label), selected: on, showCheckmark: false, onSelected: (_) => onTap()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    context.watch<LibraryStore>(); // names or pictures edited
    final slides = _slides;
    final painter = _painter;
    final themes = <MijTheme>[...mijThemes, holidayTheme];
    final title = switch (widget.kind) {
      PostKind.songCard => 'صورة للأغنية',
      PostKind.top5 => 'أفضل 5',
      PostKind.carousel => 'كاروسيل',
    };
    return PageScaffold(
      title: title,
      actions: [
        if (widget.kind == PostKind.songCard)
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('الاسم والصورة'),
            onPressed: () async {
              if (await showEditSong(context, widget.song!) && mounted) {
                for (final i in _images.values) {
                  i.dispose();
                }
                _images.clear();
                _loadImages();
              }
            },
          ),
      ],
      body: Column(children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * .42,
          child: PageView.builder(
            controller: _page,
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _at = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: AspectRatio(
                  aspectRatio: _shape.aspect,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 16, offset: Offset(0, 6))],
                    ),
                    child: FittedBox(
                      child: SizedBox(
                        width: _shape.width / 3,
                        height: _shape.height / 3,
                        child: CustomPaint(painter: PostSlidePainter(painter, slides[i])),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (slides.length > 1)
          Text('${_at + 1} / ${slides.length} · اسحب لتشوف باقي الصور', style: TextStyle(color: t.muted, fontSize: 12)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), children: [
            if (widget.kind == PostKind.top5) ..._top5Editor(t),
            const Text('المقاس', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(children: [
              for (final sh in PostShape.values)
                _chip('${sh.ratio}${sh == PostShape.post ? ' · بوست' : sh == PostShape.story ? ' · ستوري' : ''}', sh == _shape,
                    () => setState(() => _shape = sh)),
            ]),
            const SizedBox(height: 8),
            const Text('الخلفية', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(children: [
              _chip('الثيم', _backdrop == null, () {
                final old = _backdrop;
                setState(() => _backdrop = null);
                old?.dispose();
              }),
              _chip(_backdrop == null ? 'صورة من المعرض' : 'صورة أخرى', _backdrop != null, _pickBackdrop),
            ]),
            if (_backdrop == null) ...[
              const SizedBox(height: 8),
              const Text('الثيم', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(children: [
                for (final th in themes) _chip(th.nameAr, th.id == _theme.id, () => setState(() => _theme = th)),
              ]),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('علامة MijWiz'),
              value: _mark,
              onChanged: (v) => setState(() => _mark = v),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _saving || (widget.kind == PostKind.top5 && _list.isEmpty) ? null : _export,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download),
            label: Text(slides.length > 1 ? 'احفظ ${slides.length} صور' : 'احفظ الصورة',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    );
  }
}
