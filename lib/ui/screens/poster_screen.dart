import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../catalog/catalog_store.dart';
import '../../data/catalog_api.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../widgets/common.dart';
import '../widgets/mij_logo.dart';

/// Web link that opens a song in MijWiz (or offers to install it).
/// Carries only the song's number, title and singer, never the source site.
String songLink(Song s) {
  final q = <String, String>{'id': s.id, 't': s.title, if (s.singer.isNotEmpty) 'a': s.singer};
  return Uri.https('khaledzaid88.github.io', '/MijWiz-Player/s/', q).toString();
}

/// Text shared with a song: never a link to the source site.
String shareTextFor(Song s) {
  final singer = s.singer.isEmpty ? '' : ' لـ ${s.singer}';
  return '🎶 أستمع الآن إلى «${s.title}»$singer على مِجوِز\n${songLink(s)}';
}

Future<void> shareSongText(Song s) => Share.share(shareTextFor(s));

enum PosterLayout { cover, vinyl, minimal }

String _layoutName(PosterLayout l) => switch (l) {
      PosterLayout.cover => 'غلاف',
      PosterLayout.vinyl => 'أسطوانة',
      PosterLayout.minimal => 'بسيط',
    };

/// Story-sized (9:16) poster for a song, in MijWiz's themes.
class PosterScreen extends StatefulWidget {
  const PosterScreen({super.key, required this.song});

  final Song song;

  @override
  State<PosterScreen> createState() => _PosterScreenState();
}

class _PosterScreenState extends State<PosterScreen> {
  final _boundary = GlobalKey();
  PosterLayout _layout = PosterLayout.cover;
  late MijTheme _palette;
  ImageProvider? _image;
  bool _imageReady = false;
  bool _sharing = false;
  bool _qr = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_image != null || _imageReady) return;
    _palette = context.read<ThemeController>().theme;
    final url = CatalogApi.displayImage(context.read<CatalogStore>().imageForSong(widget.song));
    if (url == null) {
      _imageReady = true;
      return;
    }
    final provider = CachedNetworkImageProvider(url, headers: CatalogApi.imageHeaders);
    _image = provider;
    var failed = false;
    precacheImage(provider, context, onError: (_, __) => failed = true).whenComplete(() {
      if (!mounted) return;
      setState(() {
        if (failed) _image = null; // couldn't load: use the MijWiz mark
        _imageReady = true;
      });
    });
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary = _boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3); // 1080 × 1920
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/MijWiz-poster-${widget.song.id}.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
      await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')], text: shareTextFor(widget.song));
    } catch (_) {
      if (mounted) showMessage(context, 'تعذر إنشاء الصورة');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Scaffold(
      appBar: AppBar(title: const Text('صورة للمشاركة')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: FittedBox(
                      child: RepaintBoundary(
                        key: _boundary,
                        child: SizedBox(
                          width: 360,
                          height: 640,
                          child: _imageReady
                              ? _Poster(song: widget.song, layout: _layout, palette: _palette, image: _image, qr: _qr)
                              : ColoredBox(color: _palette.bg, child: const Center(child: CircularProgressIndicator())),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: FilterChip(
                      label: const Text('رمز QR'),
                      selected: _qr,
                      selectedColor: t.accent,
                      checkmarkColor: t.onAccent,
                      labelStyle: TextStyle(color: _qr ? t.onAccent : t.text),
                      onSelected: (v) => setState(() => _qr = v),
                    ),
                  ),
                  for (final l in PosterLayout.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(_layoutName(l)),
                        selected: _layout == l,
                        selectedColor: t.accent,
                        labelStyle: TextStyle(color: _layout == l ? t.onAccent : t.text),
                        onSelected: (_) => setState(() => _layout = l),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final p in mijThemes)
                    GestureDetector(
                      onTap: () => setState(() => _palette = p),
                      child: Container(
                        width: 44,
                        height: 44,
                        margin: const EdgeInsetsDirectional.only(end: 10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.bg,
                          border: Border.all(color: _palette.id == p.id ? t.accent : t.surface, width: 3),
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: (_imageReady && !_sharing) ? _share : null,
                      icon: _sharing
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: t.onAccent))
                          : const Icon(Icons.ios_share_rounded),
                      label: const Text('مشاركة الصورة'),
                      style: FilledButton.styleFrom(
                        backgroundColor: t.accent,
                        foregroundColor: t.onAccent,
                        minimumSize: const Size(0, 50),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.song, required this.layout, required this.palette, required this.image, required this.qr});

  final Song song;
  final PosterLayout layout;
  final MijTheme palette;
  final ImageProvider? image;
  final bool qr;

  /// Footer: the MijWiz brand, plus a QR code that opens the song.
  Widget _footer(Color text, Color accent, Color mark, Color markBg) {
    final brand = _brand(text, accent, mark, markBg);
    if (!qr) return brand;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                brand,
                const SizedBox(height: 6),
                Text('امسح الرمز للاستماع', style: TextStyle(color: text.withAlpha(180), fontSize: 12)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
            child: QrImageView(
              data: songLink(song),
              size: 74,
              padding: EdgeInsets.zero,
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF0B0B0B)),
              dataModuleStyle:
                  const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF0B0B0B)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _art(double size, {bool circle = false, double radius = 24}) {
    final p = palette;
    final child = image == null
        ? Container(
            color: p.surface,
            padding: EdgeInsets.all(size * 0.16),
            child: CustomPaint(painter: MijIconPainter(p.accent)),
          )
        : Image(image: image!, fit: BoxFit.cover, width: size, height: size);
    return ClipRRect(
      borderRadius: BorderRadius.circular(circle ? size / 2 : radius),
      child: SizedBox(width: size, height: size, child: child),
    );
  }

  Widget _brand(Color text, Color accent, Color mark, Color markBg) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: markBg, borderRadius: BorderRadius.circular(8)),
            child: CustomPaint(painter: MijIconPainter(mark)),
          ),
          const SizedBox(width: 8),
          Text('MijWiz', style: TextStyle(color: text, fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(width: 6),
          Text('مِجوِز', style: TextStyle(color: accent, fontSize: 14, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final title = Text(
      song.title,
      textAlign: TextAlign.center,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: p.text, fontSize: 26, fontWeight: FontWeight.w800, height: 1.35),
    );
    final singer = Text(
      song.singer,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: p.accent, fontSize: 18, fontWeight: FontWeight.w600),
    );
    switch (layout) {
      case PosterLayout.cover:
        return Container(
          color: p.bg,
          padding: const EdgeInsets.fromLTRB(28, 56, 28, 32),
          child: Column(
            children: [
              _art(304),
              const SizedBox(height: 28),
              title,
              const SizedBox(height: 8),
              singer,
              const Spacer(),
              _footer(p.text, p.accent, p.onAccent, p.accent),
            ],
          ),
        );
      case PosterLayout.vinyl:
        final onA = p.onAccent;
        return Container(
          color: p.accent,
          padding: const EdgeInsets.fromLTRB(28, 64, 28, 32),
          child: Column(
            children: [
              Container(
                width: 290,
                height: 290,
                decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF111111),
                    border: Border.all(color: onA.withAlpha(60), width: 2)),
                alignment: Alignment.center,
                child: Container(
                  width: 250,
                  height: 250,
                  decoration: BoxDecoration(shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withAlpha(25), width: 1)),
                  alignment: Alignment.center,
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withAlpha(25), width: 1)),
                    alignment: Alignment.center,
                    child: _art(150, circle: true),
                  ),
                ),
              ),
              const SizedBox(height: 36),
              Text(song.title,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: onA, fontSize: 28, fontWeight: FontWeight.w900, height: 1.35)),
              const SizedBox(height: 8),
              Text(song.singer,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(color: onA.withAlpha(200), fontSize: 18, fontWeight: FontWeight.w600)),
              const Spacer(),
              _footer(onA, onA, p.accent, onA),
            ],
          ),
        );
      case PosterLayout.minimal:
        return Container(
          color: p.surface,
          padding: const EdgeInsets.fromLTRB(32, 72, 32, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('”', style: TextStyle(color: p.accent, fontSize: 96, height: 0.8, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              Text(song.title,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.text, fontSize: 40, fontWeight: FontWeight.w900, height: 1.3)),
              const SizedBox(height: 28),
              Row(
                children: [
                  _art(64, circle: true),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(song.singer,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.accent, fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const Spacer(),
              qr ? _footer(p.text, p.accent, p.onAccent, p.accent) : Center(child: _brand(p.text, p.accent, p.onAccent, p.accent)),
            ],
          ),
        );
    }
  }
}
