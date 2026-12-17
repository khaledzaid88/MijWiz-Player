import 'dart:async';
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
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../../update/app_channel.dart';
import '../../video/video_export.dart';
import '../../video/video_scene.dart';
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
    _ticker = createTicker((d) => _time.value = (d.inMilliseconds / 1000) % _dur)..start();
    VideoExporter.hevcAvailable().then((v) {
      if (mounted) setState(() => _hevc = v);
    });
    _loadCover();
  }

  void _loadCover() {
    final url = CatalogApi.displayImage(context.read<CatalogStore>().imageForSong(widget.song));
    if (url == null) return;
    final stream = CachedNetworkImageProvider(url, headers: CatalogApi.imageHeaders).resolve(ImageConfiguration.empty);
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
        title: widget.song.title,
        singer: widget.song.singer,
        startSec: _start,
        durationSec: _dur,
        cover: _cover,
        fontFamily: _font,
        useLogo: _logo,
        artColor: _artColor,
      );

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
    setState(() => _previewing = true);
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

  Widget _chips<T>(List<T> items, T selected, String Function(T) label, void Function(T) pick,
      {Widget Function(T)? lead, String Function(T)? sub, int columns = 4}) {
    final t = context.mij;
    return GridView.count(
      crossAxisCount: columns,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: sub == null ? 2.4 : 1.15,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (final it in items)
          Material(
            color: it == selected ? t.accent : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(math.min(t.buttonRadius, 14)),
              side: BorderSide(color: it == selected ? t.accent : t.muted.withValues(alpha: .4), width: 1.4),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(math.min(t.buttonRadius, 14)),
              onTap: () => setState(() => pick(it)),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: it == selected ? t.onAccent : t.text),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (lead != null) lead(it),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(label(it),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                        ),
                      ],
                    ),
                    if (sub != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Text(sub(it),
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 9.5, height: 1.2)),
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
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(
        children: [
          Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const Spacer(),
          if (value != null)
            Text(value,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.accent)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final scene = _scene;
    final themes = <MijTheme>[...mijThemes, holidayTheme];
    final a = _start / _songLen, b = (_start + _dur) / _songLen;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('تصدير فيديو'),
            Text('${widget.song.title} · ${widget.song.singer}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.muted)),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Container(
              height: 300,
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(16)),
              alignment: Alignment.center,
              child: LayoutBuilder(builder: (context, c) {
                var fh = c.maxHeight - 20, fw = fh * _shape.aspect;
                if (fw > c.maxWidth - 20) {
                  fw = c.maxWidth - 20;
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
            ),
            _label('الشكل'),
            _chips<VideoLook>(VideoLook.values, _look, (l) => l.label, (l) => _look = l, columns: 3),
            _label('صورة الغلاف'),
            _chips<bool>(const [false, true], _logo, (v) => v ? 'شعار MijWiz' : 'صورة الأغنية', (v) => _logo = v,
                columns: 2),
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
                    height: 46,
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
                                        height: _wave[i].toDouble(),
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
            if (_look.usesArtColours && !_logo)
              _label('الألوان', 'من صورة الأغنية')
            else ...[
            _label('الثيم'),
            _chips<MijTheme>(themes, themes.firstWhere((x) => x.id == _theme.id, orElse: () => themes.first),
                (x) => x.nameAr, (x) => _theme = x,
                columns: 3,
                lead: (x) => Container(
                      width: 12,
                      height: 12,
                      margin: const EdgeInsets.only(bottom: 3),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: x.accent),
                    )),
            ],
            _label('المقاس'),
            _chips<VideoShape>(VideoShape.values, _shape, (s) => s.ratio, (s) => _shape = s,
                sub: (s) => s.use,
                lead: (s) => Container(
                      width: s.aspect >= 1 ? 22 : 22 * s.aspect,
                      height: s.aspect >= 1 ? 22 / s.aspect : 22,
                      margin: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        border: Border.all(color: t.text, width: 2),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    )),
            _label('صيغة الملف'),
            _chips<VideoCodec>(
              _hevc ? VideoCodec.values : const [VideoCodec.h264],
              _codec,
              (c) => c == VideoCodec.h264 ? 'MP4 · H.264' : 'MP4 · H.265',
              (c) => _codec = c,
              columns: 2,
              sub: (c) => c == VideoCodec.h264 ? 'الأنسب لكل المنصات' : 'ملف أصغر · إنستجرام وتيك توك وفيسبوك',
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('مع صوت الأغنية', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('بدون صوت تضيف الأغنية من مكتبة موسيقى المنصة عند النشر',
                  style: TextStyle(fontSize: 12, color: t.muted)),
              value: _audio,
              onChanged: (v) => setState(() => _audio = v),
            ),
            Text('30 إطاراً في الثانية · ${_shape.width}×${_shape.height}',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: t.muted)),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _fetching ? null : _export,
              icon: Icon(MijIcons.download),
              label: const Text('تصدير الفيديو', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}
