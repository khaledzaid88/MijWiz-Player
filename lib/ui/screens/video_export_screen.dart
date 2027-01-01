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
import '../../data/arabic_search.dart';
import '../../data/catalog_api.dart';
import '../../data/download_store.dart';
import '../../data/library_store.dart';
import '../../data/models.dart';
import '../../theme/themes.dart';
import '../../update/app_channel.dart';
import '../../video/video_export.dart';
import '../../video/video_scene.dart';
import '../../studio/caption.dart';
import '../../platform/desktop.dart';
import '../../studio/part_picker.dart';
import '../edit_song.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';

/// Makes a video of part of a song for social media: look, length, the
/// part of the song, theme, shape, file type, with or without the sound.
class VideoExportScreen extends StatefulWidget {
  const VideoExportScreen({super.key, required this.song, this.look});

  final Song song;

  /// The look to start with (the studio's «احزر الأغنية» opens the quiz).
  final VideoLook? look;

  @override
  State<VideoExportScreen> createState() => _VideoExportScreenState();
}

class _VideoExportScreenState extends State<VideoExportScreen> with TickerProviderStateMixin, HidesMiniPlayer {
  VideoLook _look = VideoLook.vinyl;
  late MijTheme _theme;
  VideoShape _shape = VideoShape.story;
  VideoCodec _codec = VideoCodec.h264;
  bool _hevc = false;
  bool _audio = false;
  bool _logo = false;

  /// A picture chosen for this video only (path in the app's files), instead
  /// of the one the song comes with.
  String? _ownCover;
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

  // «احزر الأغنية»: three titles (this song's and two others) and the right one.
  List<String> _quizChoices = const [];
  int _quizAnswer = 0;

  // The studio's additions.
  late final TabController _tabs = TabController(length: 5, vsync: this);
  final List<VideoText> _texts = [];
  ui.Image? _bgImage; // a photo behind the look
  String? _bgVideo; // or a video (content link)
  ui.Image? _bgFrame; // the video's frame shown in the preview
  int _bgLen = 0;
  Timer? _bgTimer;
  bool _bgBusy = false;
  List<double>? _waveform;
  bool _waveLoading = false;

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
    if (widget.look != null) _pickLook(widget.look!);
    // The real shape of the song for picking the part (loads the song once).
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadWaveform());
  }

  Future<void> _loadWaveform() async {
    if (_waveLoading || _waveform != null) return;
    setState(() => _waveLoading = true);
    final path = await _songFile();
    final w = path == null ? null : await VideoExporter.waveform(path, buckets: 120);
    if (!mounted) return;
    setState(() {
      _waveLoading = false;
      _waveform = w;
    });
  }

  // ------------------------------------------------------------ background

  Future<void> _pickBgPhoto() async {
    final path = await AppChannel.pickImage();
    if (path == null || !mounted) return;
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1080);
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    if (!mounted) return;
    _clearBg();
    setState(() => _bgImage = img);
  }

  Future<void> _pickBgVideo() async {
    final uri = await AppChannel.pickVideo();
    if (uri == null || !mounted) return;
    _clearBg();
    setState(() {
      _bgVideo = uri;
      _bgBusy = true;
    });
    _bgLen = await VideoExporter.videoLength(uri);
    // The preview shows a new frame of the video a few times a second.
    _bgTimer = Timer.periodic(const Duration(milliseconds: 300), (_) => _nextBgFrame());
    await _nextBgFrame();
    if (mounted) setState(() => _bgBusy = false);
  }

  bool _frameLoading = false;

  Future<void> _nextBgFrame() async {
    final v = _bgVideo;
    if (v == null || _frameLoading) return;
    _frameLoading = true;
    var ms = (_time.value * 1000).round();
    if (_bgLen > 0) ms %= _bgLen;
    final img = await VideoExporter.videoFrame(v, ms, maxW: 480);
    _frameLoading = false;
    if (!mounted || _bgVideo != v || img == null) {
      img?.dispose();
      return;
    }
    final old = _bgFrame;
    setState(() => _bgFrame = img);
    old?.dispose();
  }

  void _clearBg() {
    _bgTimer?.cancel();
    _bgTimer = null;
    final a = _bgImage, b = _bgFrame;
    setState(() {
      _bgImage = null;
      _bgFrame = null;
      _bgVideo = null;
    });
    a?.dispose();
    b?.dispose();
  }

  // ------------------------------------------------------------------ text

  Future<void> _editText([int? index]) async {
    final old = index == null ? null : _texts[index];
    final r = await showModalBottomSheet<VideoText>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TextSheet(initial: old, duration: _dur.toDouble()),
    );
    if (r == null || !mounted) return;
    setState(() {
      if (index == null) {
        _texts.add(r);
      } else {
        _texts[index] = r;
      }
    });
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

  String get _coverSource => _logo ? 'logo' : (_ownCover != null ? 'photo' : 'song');

  Future<void> _pickCover() async {
    final path = await AppChannel.pickImage();
    if (path == null || !mounted) return;
    setState(() {
      _logo = false;
      _ownCover = path;
      _cover = null;
      _artColor = null;
    });
    _loadCover();
  }

  void _useSongCover() {
    if (_ownCover == null) return;
    setState(() {
      _ownCover = null;
      _cover = null;
      _artColor = null;
    });
    _loadCover();
  }

  /// Keep the chosen picture as the song's own, everywhere in MijWiz.
  void _keepCover() {
    final path = _ownCover;
    if (path == null) return;
    context.read<LibraryStore>().editSong(widget.song.id, image: path);
    setState(() => _ownCover = null);
    showMessage(context, 'صارت صورة الأغنية بكل التطبيق');
  }

  void _loadCover() {
    final url = _ownCover ?? CatalogApi.displayImage(context.read<CatalogStore>().imageForSong(_song));
    if (url == null) return;
    final ImageProvider provider = isLocalPath(url)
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
    _bgTimer?.cancel();
    _bgImage?.dispose();
    _bgFrame?.dispose();
    _tabs.dispose();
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
        texts: List.of(_texts),
        backdrop: _bgImage ?? _bgFrame,
        quizChoices: _quizChoices,
        quizAnswer: _quizAnswer,
      );

  static String _shortTitle(String t) => t.split(' - ').first.trim();

  /// Two other songs close to this one (same style or era, other singers,
  /// known enough to be fair guesses), mixed with this song's title.
  void _makeQuiz() {
    final catalog = context.read<CatalogStore>();
    final me = _song;
    final mine = normalizeArabic(_shortTitle(me.title));
    final meSinger = me.singerId ?? me.singer;
    final rnd = math.Random();
    final pool = <Song>[];
    if (catalog.ready) {
      for (final tag in catalog.tagsOfId(me.id)) {
        if (tag.startsWith('c:')) continue;
        pool.addAll(catalog.songsInTag(tag));
      }
      if (pool.length < 40) pool.addAll(catalog.songsFor('c:top'));
    }
    pool.shuffle(rnd);
    final picked = <String>[];
    final seen = {mine};
    for (final s in pool) {
      if (picked.length == 2) break;
      if ((s.singerId ?? s.singer) == meSinger || (s.listens ?? 0) < 20000) continue;
      final title = _shortTitle(s.title);
      if (title.isEmpty || title.length > 28 || !seen.add(normalizeArabic(title))) continue;
      picked.add(title);
    }
    final all = [_shortTitle(me.title), ...picked]..shuffle(rnd);
    _quizChoices = all;
    _quizAnswer = all.indexOf(_shortTitle(me.title));
  }

  void _pickLook(VideoLook l) {
    if (l == VideoLook.quiz && _look != VideoLook.quiz) {
      if (_quizChoices.isEmpty) _makeQuiz();
      // Short: guess for ten seconds, then the answer.
      _dur = math.min(15, _maxDur);
      _start = _start.clamp(0, _songLen - _dur);
    }
    _look = l;
  }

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
        scene: _bgVideo != null ? _scene.withBackdrop(null) : _scene,
        backgroundVideo: _bgVideo,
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
    // A quiz caption mustn't give the answer away.
    var caption = _look == VideoLook.quiz
        ? 'احزر الأغنية 🎧\nاكتب رقم جوابك بالتعليقات 👇 والجواب بآخر الفيديو\n\n#احزر_الأغنية #موسيقى_عربية #اغاني #MijWiz'
        : captionFor(_song, context.read<CatalogStore>());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 12 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('الفيديو جاهز ✓', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(isDesktop
                  ? 'انحفظ بمجلد Videos\\MijWiz ($mb ميغابايت).'
                  : done.inGallery
                      ? 'حُفظ في المعرض، في مجلد Movies/MijWiz ($mb ميغابايت).'
                      : 'جاهز للمشاركة ($mb ميغابايت).'),
              const SizedBox(height: 12),
              CaptionBox(initial: caption, onChanged: (v) => caption = v),
              const SizedBox(height: 12),
              if (isDesktop) ...[
                // On the computer: the file is what you upload; the post text is copied from above.
                FilledButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: const Text('افتح المجلد'),
                  onPressed: () => Desktop.reveal(done.path),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('شغّل الفيديو'),
                  onPressed: () => Desktop.open(done.path),
                ),
              ] else
                FilledButton.icon(
                  icon: Icon(MijIcons.share),
                  label: const Text('مشاركة أو نشر'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Share.shareXFiles([XFile(done.path, mimeType: 'video/mp4')], text: caption);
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

  Widget _tabPart() {
    final t = context.mij;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
      PartPicker(
        wave: _waveform,
        loading: _waveLoading,
        songLen: _songLen,
        start: _start,
        dur: _dur,
        maxDur: _maxDur,
        onChanged: (s, d) => setState(() {
          _start = s;
          _dur = d;
        }),
        onDragEnd: () {
          if (_previewing) {
            _preview?.stop();
            setState(() => _previewing = false);
          }
        },
        playing: _previewing,
        fetching: _fetching,
        position: _preview?.positionStream,
        onPlay: _togglePreview,
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
            _waveform == null && !_waveLoading
                ? 'اسحب المربع لتحرّكه، أو أطرافه لتطوّله أو تقصّره.'
                : 'الموجة هي شكل الأغنية الحقيقي: الأعلى أقوى. اسحب المربع أو أطرافه.',
            style: TextStyle(color: t.muted, fontSize: 12)),
      ),
      const SizedBox(height: 8),
      _chips<int>(const [15, 30, 60, 90], _dur, (d) => d < 60 ? '$d ث' : '${d ~/ 60} د${d % 60 == 0 ? '' : ' ونص'}',
          (d) {
        _dur = math.min(d, _maxDur);
        _start = _start.clamp(0, _songLen - _dur);
      }),
    ]);
  }

  Widget _tabLook() {
    final t = context.mij;
    final themes = <MijTheme>[...mijThemes];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [
      _label('الشكل', _look.label),
      _chips<VideoLook>(VideoLook.values, _look, (l) => l.label, _pickLook),
      if (_look == VideoLook.quiz) ...[
        _label('الخيارات', 'الجواب بيبيّن بآخر ${(_dur - _scene.quizRevealAt).round()} ثواني'),
        for (var i = 0; i < _quizChoices.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Icon(i == _quizAnswer ? Icons.check_circle : Icons.circle_outlined,
                  size: 18, color: i == _quizAnswer ? t.accent : t.muted),
              const SizedBox(width: 8),
              Expanded(child: Text('${i + 1}. ${_quizChoices[i]}', maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(Icons.shuffle, size: 18),
            label: const Text('خيارات تانية'),
            onPressed: () => setState(_makeQuiz),
          ),
        ),
      ],
      _label('صورة الأغنية', 'بالفيديو، مش الخلفية'),
      _chips<String>(
          const ['song', 'photo', 'logo'],
          _coverSource,
          (v) => switch (v) { 'song' => 'الأصلية', 'photo' => _ownCover == null ? 'من المعرض' : 'صورتك', _ => 'شعار MijWiz' },
          (v) {
        if (v == 'photo') {
          Future.microtask(_pickCover);
        } else {
          _logo = v == 'logo';
          if (v == 'song') Future.microtask(_useSongCover);
        }
      }, columns: 3),
      if (_ownCover != null && !_logo)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(File(_ownCover!), width: 52, height: 52, fit: BoxFit.cover),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('هالصورة لهالفيديو بس.', style: TextStyle(color: t.muted, fontSize: 12.5)),
                Wrap(children: [
                  TextButton(onPressed: _pickCover, child: const Text('غيّر')),
                  TextButton(onPressed: _keepCover, child: const Text('خليها للأغنية دايماً')),
                ]),
              ]),
            ),
          ]),
        ),
      if (_look.usesArtColours && !_logo)
        _label('الألوان', 'من صورة الأغنية')
      else ...[
        _label('الثيم', _theme.nameAr),
        _chips<MijTheme>(themes, themes.firstWhere((x) => x.id == _theme.id, orElse: () => themes.first), (x) => x.nameAr,
            (x) => _theme = x,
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
    ]);
  }

  Widget _tabText() {
    final t = context.mij;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), children: [
      if (_texts.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('اكتب عنوان، سؤال للمتابعين، أو كلام بيطلع سطر ورا سطر بأوقات بتحددها.',
              style: TextStyle(color: t.muted)),
        ),
      for (var i = 0; i < _texts.length; i++)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text(_texts[i].text, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                '${const ['فوق', 'بالنص', 'تحت'][_texts[i].spot.index]} · '
                '${_texts[i].from.round()}–${math.min(_texts[i].to, _dur.toDouble()).round()} ث',
                style: TextStyle(color: t.muted, fontSize: 12)),
            onTap: () => _editText(i),
            trailing: IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() => _texts.removeAt(i)),
            ),
          ),
        ),
      FilledButton.tonalIcon(
        icon: const Icon(Icons.text_fields),
        label: const Text('إضافة نص'),
        onPressed: () => _editText(),
      ),
    ]);
  }

  Widget _tabBackground() {
    final t = context.mij;
    final kind = _bgVideo != null ? 2 : (_bgImage != null ? 1 : 0);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), children: [
      _chips<int>(const [0, 1, 2], kind, (k) => const ['الثيم', 'صورة', 'فيديو'][k], (k) {
        if (k == 0) _clearBg();
        if (k == 1) _pickBgPhoto();
        if (k == 2) _pickBgVideo();
      }, columns: 3),
      const SizedBox(height: 10),
      if (_bgBusy) const LinearProgressIndicator(),
      Text(
        switch (kind) {
          1 => 'صورتك ورا الشكل، مغمّقة شوي حتى يبيّن الكلام. اضغط «صورة» لتختار غيرها.',
          2 => 'الفيديو بيلعب ورا الشكل بدون صوته، وبيعيد إذا كان أقصر من المقطع.',
          _ => 'خلفية الثيم. بتقدر تحط صورة من معرضك أو فيديو من تلفونك.',
        },
        style: TextStyle(color: t.muted, fontSize: 12.5, height: 1.5),
      ),
      if (kind != 0 && (_look == VideoLook.auto || _look == VideoLook.carplay))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('شكلَي «أندرويد أوتو» و«كار بلاي» بياخدوا خلفيتهم من صورة الأغنية؛ جرّب شكل ثاني.',
              style: TextStyle(color: t.accent, fontSize: 12.5)),
        ),
    ]);
  }

  Widget _tabFile() {
    final t = context.mij;
    String secs(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: const Text('مع صوت الأغنية', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
        subtitle: Text('بدون صوت تضيف الأغنية من مكتبة المنصة عند النشر', style: TextStyle(fontSize: 11.5, color: t.muted)),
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
        _chips<int>(const [0, 1, 2, 3], _fade, (f) => const ['بدون', 'بالبداية', 'بالنهاية', 'الاثنين'][f], (f) => _fade = f),
      ],
      _label('صيغة الملف', _codec == VideoCodec.h264 ? 'الأنسب لكل المنصات' : 'ملف أصغر'),
      _chips<VideoCodec>(
        _hevc ? VideoCodec.values : const [VideoCodec.h264],
        _codec,
        (c) => c == VideoCodec.h264 ? 'H.264' : 'H.265',
        (c) => _codec = c,
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final scene = _scene;
    final screenH = MediaQuery.sizeOf(context).height;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('فيديو', style: TextStyle(fontSize: 17)),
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
        child: LayoutBuilder(builder: (context, c) {
          final tabBar = TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700),
            tabs: const [
              Tab(text: 'المقطع'),
              Tab(text: 'الشكل'),
              Tab(text: 'النص'),
              Tab(text: 'الخلفية'),
              Tab(text: 'الصوت والملف'),
            ],
          );
          final tabViews = TabBarView(controller: _tabs, children: [
            _tabPart(),
            _tabLook(),
            _tabText(),
            _tabBackground(),
            _tabFile(),
          ]);
          // Export stays at the bottom.
          final exportBar = Padding(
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
          );
          // A computer or a tablet: the choices on one side, a big preview on the other.
          if (c.maxWidth >= 900) {
            return Row(children: [
              SizedBox(
                width: (c.maxWidth * .42).clamp(420.0, 560.0),
                child: Column(children: [tabBar, Expanded(child: tabViews), exportBar]),
              ),
              VerticalDivider(width: 1, color: t.muted.withValues(alpha: .2)),
              Expanded(child: Padding(padding: const EdgeInsets.all(20), child: _previewBox(scene))),
            ]);
          }
          return Column(children: [
            // The preview stays in view while the choices change under it.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: SizedBox(height: (screenH * .3).clamp(170.0, 280.0), child: _previewBox(scene)),
            ),
            tabBar,
            Expanded(child: tabViews),
            exportBar,
          ]);
        }),
      ),
    );
  }
}

/// Write a line of text for the video: where, how big, and when.
class _TextSheet extends StatefulWidget {
  const _TextSheet({this.initial, required this.duration});

  final VideoText? initial;
  final double duration;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _c = TextEditingController(text: widget.initial?.text ?? '');
  late TextSpot _spot = widget.initial?.spot ?? TextSpot.top;
  late double _size = widget.initial?.size ?? 1;
  late bool _boxed = widget.initial?.boxed ?? false;
  late RangeValues _range = RangeValues(
    (widget.initial?.from ?? 0).clamp(0, widget.duration),
    (widget.initial?.to ?? widget.duration).clamp(0, widget.duration),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    Widget seg<T>(List<(T, String)> items, T value, void Function(T) pick) => SegmentedButton<T>(
          showSelectedIcon: false,
          segments: [for (final (v, l) in items) ButtonSegment(value: v, label: Text(l))],
          selected: {value},
          onSelectionChanged: (v) => setState(() => pick(v.first)),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('نص على الفيديو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: widget.initial == null,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'مثلاً: مين بيتذكر هالأغنية؟',
              filled: true,
              fillColor: t.bg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
          seg<TextSpot>(const [(TextSpot.top, 'فوق'), (TextSpot.middle, 'بالنص'), (TextSpot.bottom, 'تحت')], _spot,
              (v) => _spot = v),
          const SizedBox(height: 8),
          seg<double>(const [(0.75, 'صغير'), (1.0, 'عادي'), (1.4, 'كبير')], _size, (v) => _size = v),
          const SizedBox(height: 8),
          seg<bool>(const [(false, 'أبيض'), (true, 'بمربع ملوّن')], _boxed, (v) => _boxed = v),
          const SizedBox(height: 12),
          Text('بيبيّن من ${_range.start.round()} ث لـ ${_range.end.round()} ث', style: TextStyle(color: t.muted)),
          Directionality(
            textDirection: TextDirection.ltr,
            child: RangeSlider(
              values: _range,
              min: 0,
              max: widget.duration,
              divisions: widget.duration.round().clamp(1, 600),
              onChanged: (v) => setState(() => _range = v),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () {
              if (_c.text.trim().isEmpty) return Navigator.pop(context);
              Navigator.pop(
                context,
                VideoText(
                  text: _c.text.trim(),
                  spot: _spot,
                  size: _size,
                  boxed: _boxed,
                  from: _range.start,
                  to: _range.end >= widget.duration ? 9999 : _range.end,
                ),
              );
            },
            child: const Text('تم'),
          ),
        ]),
      ),
    );
  }
}
