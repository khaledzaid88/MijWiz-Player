import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../audio/audio_handler.dart';
import '../../catalog/catalog_store.dart';
import '../../data/catalog_api.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../../update/app_channel.dart';
import '../../video/video_export.dart';
import '../../video/video_scene.dart';
import '../edit_song.dart';
import '../widgets/common.dart';

/// Makes a video of part of a song for social media: look, length, the
/// part of the song, theme, shape, file type, with or without the sound.
class VideoExportScreen extends StatefulWidget {
  const VideoExportScreen({super.key, required this.song});

  final Song song;

  @override
  State<VideoExportScreen> createState() => _VideoExportScreenState();
}

class _VideoExportScreenState extends State<VideoExportScreen> with SingleTickerProviderStateMixin {
  VideoLook _look = VideoLook.vinyl;
  late MijTheme _theme;
  VideoShape _shape = VideoShape.story;
  VideoCodec _codec = VideoCodec.h264;
  bool _hevc = false;
  bool _audio = false;
  bool _logo = false;
  int _fade = 3; // 0 none, 1 start, 2 end, 3 both
  double _previewVol = 1;
  int _dur = 30;
  int _start = 0;
  ui.Image? _cover;
  Color? _artColor;
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker;
  AudioPlayer? _preview;
  bool _previewing = false;
  bool _fetching = false;
  String? _font;

  static final List<int> _wave = () {
    final r = math.Random(11);
    return List.generate(60, (_) => 8 + r.nextInt(27));
  }();

  int get _songLen => math.max(widget.song.durationSec ?? 225, 10);
  int get _maxDur => math.min(180, _songLen);

  @override
  void initState() {
    super.initState();
    _theme = context.read<ThemeController>().theme;
    _dur = math.min(30, _maxDur);
    // Start at about a third of the song, where the chorus often is.
    _start = (((_songLen - _dur) / 3).round()).clamp(0, _songLen - _dur);
    _font = GoogleFonts.getFont('IBM Plex Sans Arabic').fontFamily;
    _ticker = createTicker((d) {
      _time.value = (d.inMilliseconds / 1000) % _dur;
      if (_previewing) _fadePreview();
    })
      ..start();
    VideoExporter.hevcAvailable().then((v) {
      if (mounted) setState(() => _hevc = v);
    });
    _loadCover();
  }

  /// The song as Khaled named it (his own title, singer and picture).
  Song get _song => context.read<LibraryStore>().display(widget.song);

  Future<void> _edit() async {
    if (await showEditSong(context, widget.song) && mounted) {
      setState(() {
        _cover = null;
        _artColor = null;
      });
      _loadCover();
    }
  }

  void _loadCover() {
    final url = CatalogApi.displayImage(context.read<CatalogStore>().imageForSong(_song));
    if (url == null) return;
    final ImageProvider provider = url.startsWith('/')
        ? FileImage(File(url))
        : CachedNetworkImageProvider(url, headers: CatalogApi.imageHeaders);
    final stream = provider.resolve(ImageConfiguration.empty);
    late ImageStreamListener l;
    l = ImageStreamListener((info, _) {
      if (!mounted) return;
      final img = info.image.clone();
      setState(() => _cover = img);
      VideoScene.artColorOf(img).then((c) {
        if (mounted) setState(() => _artColor = c);
      }).catchError((_) {});
      stream.removeListener(l);
    }, onError: (_, __) => stream.removeListener(l));
    stream.addListener(l);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _preview?.dispose();
    super.dispose();
  }

  VideoScene get _scene => VideoScene(
        look: _look,
        theme: _theme,
        title: _song.title,
        singer: _song.singer,
        startSec: _start,
        durationSec: _dur,
        cover: _cover,
        fontFamily: _font,
        useLogo: _logo,
        artColor: _artColor,
      );

  /// Fade lengths in seconds for the chosen fade (none, start, end, both).
  double get _fadeIn => (_fade == 1 || _fade == 3) ? math.min(2.0, _dur / 4) : 0;
  double get _fadeOut => _fade >= 2 ? math.min(3.0, _dur / 3) : 0;

  /// While listening to the part, fade the sound the way the video will.
  void _fadePreview() {
    final t = _time.value;
    var g = 1.0;
    if (_audio) {
      if (_fadeIn > 0 && t < _fadeIn) g = math.pow(t / _fadeIn, 2).toDouble();
      if (_fadeOut > 0 && t > _dur - _fadeOut) g = math.min(g, math.pow((_dur - t) / _fadeOut, 2).toDouble());
    }
    if ((g - _previewVol).abs() > .02 || (g == 1 && _previewVol != 1)) {
      _previewVol = g;
      _preview?.setVolume(g.clamp(0.0, 1.0));
    }
  }

  String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Future<String?> _songFile() async {
    setState(() => _fetching = true);
    try {
      return await VideoExporter.songFile(
          widget.song, context.read<CatalogApi>(), context.read<DownloadStore>().pathOf(widget.song.id));
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _togglePreview() async {
    if (_previewing) {
      await _preview?.stop();
      setState(() => _previewing = false);
      return;
    }
    final path = await _songFile();
    if (!mounted) return;
    if (path == null) {
      showMessage(context, 'تعذر تحميل الأغنية. تأكد من الاتصال.');
      return;
    }
    final handler = context.read<MijwizAudioHandler>();
    if (handler.playbackState.value.playing) await handler.pause();
    final p = _preview ??= AudioPlayer();
    await p.setFilePath(path);
    await p.setClip(start: Duration(seconds: _start), end: Duration(seconds: _start + _dur));
    _previewVol = -1;
    setState(() => _previewing = true);
    _fadePreview();
    _ticker
      ..stop()
      ..start();
    unawaited(p.play().whenComplete(() {
      if (mounted) setState(() => _previewing = false);
    }));
  }

  Future<void> _export() async {
    await _preview?.stop();
    setState(() => _previewing = false);
    final path = await _songFile();
    if (!mounted) return;
    if (path == null && _audio) {
      showMessage(context, 'تعذر تحميل الأغنية، فلا يمكن إضافة الصوت. جرّب بدون صوت أو تأكد من الاتصال.');
      return;
    }
    final exporter = VideoExporter();
    final progress = ValueNotifier<(double, String)>((0, 'تجهيز…'));
    final name = 'MijWiz-${widget.song.id}-${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('جارٍ إنشاء الفيديو'),
          content: ValueListenableBuilder<(double, String)>(
            valueListenable: progress,
            builder: (_, v, __) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(v.$2),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: v.$1 <= 0 ? null : v.$1),
                const SizedBox(height: 8),
                Text('${(v.$1 * 100).round()}٪', textAlign: TextAlign.center),
                const SizedBox(height: 8),
                const Text('أبقِ التطبيق مفتوحاً حتى ينتهي.', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          actions: [TextButton(onPressed: exporter.cancel, child: const Text('إلغاء'))],
        ),
      ),
    ));
    await AppChannel.keepScreenOn(true);
    _ticker.stop();
    VideoExportResult? result;
    Object? error;
    try {
      result = await exporter.run(
        scene: _scene,
        shape: _shape,
        codec: _codec,
        withAudio: _audio,
        audioPath: path,
        fadeInSec: _audio ? _fadeIn : 0,
        fadeOutSec: _audio ? _fadeOut : 0,
        fileName: name,
        onProgress: (p, stage) => progress.value = (p, stage),
      );
    } catch (e) {
      error = e;
    } finally {
      await AppChannel.keepScreenOn(false);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _ticker.start();
      }
    }
    if (!mounted) return;
    if (error is VideoExportCancelled) return;
    if (result == null) {
      showMessage(context, 'تعذر إنشاء الفيديو: $error');
      return;
    }
    final mb = (result.bytes / (1024 * 1024)).toStringAsFixed(1);
    final done = result;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('الفيديو جاهز ✓', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(done.inGallery
                  ? 'حُفظ في المعرض، في مجلد Movies/MijWiz ($mb ميغابايت).'
                  : 'جاهز للمشاركة ($mb ميغابايت).'),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: Icon(MijIcons.share),
                label: const Text('مشاركة أو نشر'),
                onPressed: () {
                  Navigator.pop(ctx);
                  Share.shareXFiles([XFile(done.path, mimeType: 'video/mp4')]);
                },
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
            ],
          ),
        ),
      ),
    );
  }

  /// Choices as a grid of small buttons, all the same size.
  Widget _chips<T>(List<T> items, T selected, String Function(T) label, void Function(T) pick,
      {Widget Function(T)? lead, int columns = 4}) {
    final t = context.mij;
    final r = BorderRadius.circular(math.min(t.buttonRadius, 10));
    return GridView(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        mainAxisExtent: 36,
      ),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        for (final it in items)
          Material(
            color: it == selected ? t.accent : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: r,
              side: BorderSide(color: it == selected ? t.accent : t.muted.withValues(alpha: .4), width: 1.2),
            ),
            child: InkWell(
              borderRadius: r,
              onTap: () => setState(() => pick(it)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (lead != null) ...[lead(it), const SizedBox(width: 5)],
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label(it),
                            maxLines: 1,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                                color: it == selected ? t.onAccent : t.text)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _label(String text, [String? value]) {
    final t = context.mij;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Row(
        children: [
          Text(text, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          const Spacer(),
          if (value != null)
            Flexible(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: t.accent)),
            ),
        ],
      ),
    );
  }

  Widget _previewBox(VideoScene scene) {
    final t = context.mij;
    return Container(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(16)),
      alignment: Alignment.center,
      child: LayoutBuilder(builder: (context, c) {
        var fh = c.maxHeight - 16, fw = fh * _shape.aspect;
        if (fw > c.maxWidth - 16) {
          fw = c.maxWidth - 16;
          fh = fw / _shape.aspect;
        }
        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: fw,
          height: fh,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 18, offset: Offset(0, 6))],
          ),
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: _shape.width / 3,
              height: _shape.height / 3,
              child: RepaintBoundary(child: CustomPaint(painter: VideoScenePainter(scene, _time))),
            ),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final scene = _scene;
    final themes = <MijTheme>[...mijThemes, holidayTheme];
    final a = _start / _songLen, b = (_start + _dur) / _songLen;
    final screenH = MediaQuery.sizeOf(context).height;
    String secs(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('تصدير فيديو', style: TextStyle(fontSize: 17)),
            Text('${_song.title} · ${_song.singer}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.muted)),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('الاسم والصورة'),
            onPressed: _edit,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // The preview stays in view while the choices scroll under it.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
              child: SizedBox(height: (screenH * .3).clamp(170.0, 280.0), child: _previewBox(scene)),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  _label('الشكل', _look.label),
                  _chips<VideoLook>(VideoLook.values, _look, (l) => l.label, (l) => _look = l),
                  _label('صورة الغلاف'),
                  _chips<bool>(const [false, true], _logo, (v) => v ? 'شعار MijWiz' : 'صورة الأغنية', (v) => _logo = v),
                  if (_look.usesArtColours && !_logo)
                    _label('الألوان', 'من صورة الأغنية')
                  else ...[
                    _label('الثيم', _theme.nameAr),
                    _chips<MijTheme>(themes, themes.firstWhere((x) => x.id == _theme.id, orElse: () => themes.first),
                        (x) => x.nameAr, (x) => _theme = x,
                        lead: (x) => Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: x.accent),
                            )),
                  ],
                  _label('المقاس', '${_shape.ratio} · ${_shape.use}'),
                  _chips<VideoShape>(VideoShape.values, _shape, (s) => s.ratio, (s) => _shape = s,
                      lead: (s) => Container(
                            width: s.aspect >= 1 ? 14 : 14 * s.aspect,
                            height: s.aspect >= 1 ? 14 / s.aspect : 14,
                            decoration: BoxDecoration(
                              border: Border.all(color: s == _shape ? t.onAccent : t.text, width: 1.6),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          )),
                  _label('المدة', _dur < 60 ? '$_dur ث' : '${_clock(_dur)} د'),
                  Slider(
                    value: _dur.toDouble(),
                    min: math.min(5, _maxDur).toDouble(),
                    max: _maxDur.toDouble(),
                    divisions: math.max(1, _maxDur - 5),
                    label: _clock(_dur),
                    onChanged: (v) => setState(() {
                      _dur = v.round();
                      _start = _start.clamp(0, _songLen - _dur);
                    }),
                  ),
                  _label('المقطع', '${_clock(_start)} – ${_clock(_start + _dur)}'),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 40,
                          child: LayoutBuilder(
                            builder: (context, c) => Stack(
                              children: [
                                Container(
                                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(8)),
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Row(
                                    children: [
                                      for (var i = 0; i < _wave.length; i++)
                                        Expanded(
                                          child: Center(
                                            child: Container(
                                              height: _wave[i] * .85,
                                              margin: const EdgeInsets.symmetric(horizontal: 1),
                                              decoration: BoxDecoration(
                                                borderRadius: BorderRadius.circular(1),
                                                color: ((i + .5) / _wave.length >= a && (i + .5) / _wave.length <= b)
                                                    ? t.accent
                                                    : t.muted.withValues(alpha: .4),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Positioned(
                                  left: c.maxWidth * a,
                                  width: math.max(6, c.maxWidth * (b - a)),
                                  top: 0,
                                  bottom: 0,
                                  child: IgnorePointer(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(color: t.accent, width: 2),
                                        borderRadius: BorderRadius.circular(6),
                                        color: t.accent.withValues(alpha: .12),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Slider(
                          value: _start.toDouble(),
                          min: 0,
                          max: math.max(1, _songLen - _dur).toDouble(),
                          onChanged: _songLen - _dur <= 0 ? null : (v) => setState(() => _start = v.round()),
                          onChangeEnd: (_) {
                            if (_previewing) {
                              _preview?.stop();
                              setState(() => _previewing = false);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _fetching ? null : _togglePreview,
                      icon: _fetching
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(_previewing ? MijIcons.pause : MijIcons.playArrow),
                      label: Text(_previewing ? 'إيقاف الاستماع' : 'استمع إلى المقطع'),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('مع صوت الأغنية', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                    subtitle: Text('بدون صوت تضيف الأغنية من مكتبة المنصة عند النشر',
                        style: TextStyle(fontSize: 11.5, color: t.muted)),
                    value: _audio,
                    onChanged: (v) => setState(() => _audio = v),
                  ),
                  if (_audio) ...[
                    _label(
                        'تلاشي الصوت',
                        switch (_fade) {
                          1 => 'دخول ${secs(_fadeIn)} ث',
                          2 => 'خروج ${secs(_fadeOut)} ث',
                          3 => 'دخول ${secs(_fadeIn)} ث · خروج ${secs(_fadeOut)} ث',
                          _ => 'بدون',
                        }),
                    _chips<int>(const [0, 1, 2, 3], _fade,
                        (f) => const ['بدون', 'بالبداية', 'بالنهاية', 'الاثنين'][f], (f) => _fade = f),
                  ],
                  _label('صيغة الملف', _codec == VideoCodec.h264 ? 'الأنسب لكل المنصات' : 'ملف أصغر'),
                  _chips<VideoCodec>(
                    _hevc ? VideoCodec.values : const [VideoCodec.h264],
                    _codec,
                    (c) => c == VideoCodec.h264 ? 'H.264' : 'H.265',
                    (c) => _codec = c,
                  ),
                ],
              ),
            ),
            // Export stays at the bottom.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('MP4 · 30 إطاراً في الثانية · ${_shape.width}×${_shape.height}',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: t.muted)),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: _fetching ? null : _export,
                    icon: Icon(MijIcons.download),
                    label: const Text('تصدير الفيديو', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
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
