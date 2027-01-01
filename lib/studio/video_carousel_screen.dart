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

import '../audio/audio_handler.dart';
import '../catalog/catalog_store.dart';
import '../data/catalog_api.dart';
import '../data/download_store.dart';
import '../data/library_store.dart';
import '../data/models.dart';
import '../theme/themes.dart';
import '../ui/widgets/common.dart';
import '../ui/widgets/mini_player.dart';
import '../ui/widgets/singer_picker.dart';
import '../update/app_channel.dart';
import '../video/video_export.dart';
import '../video/video_scene.dart';
import 'caption.dart';
import 'part_picker.dart';
import 'quiz_choices.dart';
import 'song_picker.dart';
import '../platform/desktop.dart';

/// One song of the carousel: its file, waveform, part and picture.
class _Item {
  _Item(this.song);

  final Song song;
  String? path;
  List<double>? wave;
  int? start; // set by you; otherwise the loudest part
  bool loading = false;
  bool failed = false;
  ui.Image? cover;
  Color? art;
  String? ownCover; // a picture for this video only

  // «تحدي أغاني»: the titles to choose from and the right one.
  List<String> choices = const [];
  int answer = 0;

  int get songLen => math.max(song.durationSec ?? 225, 10);
}

/// «كاروسيل»: a short video for each of several songs, all in the same look,
/// to post together as one carousel (swipe from song to song).
class VideoCarouselScreen extends StatefulWidget {
  const VideoCarouselScreen({super.key, this.songs = const [], this.quiz = false});

  final List<Song> songs;

  /// «تحدي أغاني»: the songs become «احزر الأغنية» rounds in one video.
  final bool quiz;

  @override
  State<VideoCarouselScreen> createState() => _VideoCarouselScreenState();
}

class _VideoCarouselScreenState extends State<VideoCarouselScreen>
    with SingleTickerProviderStateMixin, HidesMiniPlayer {
  static const _max = 10;

  late final List<_Item> _items = [for (final s in widget.songs.take(_max)) _Item(s)];
  late VideoLook _look = widget.quiz ? VideoLook.quiz : VideoLook.vinyl;
  late MijTheme _theme = context.read<ThemeController>().theme;
  late VideoShape _shape = widget.quiz ? VideoShape.story : VideoShape.post;

  /// Each video's length; in a challenge, each round's (guess + answer).
  late int _dur = widget.quiz ? 8 + _reveal : 15;
  static const _reveal = 3;
  bool _audio = true;
  String? _font;
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker;
  final _page = PageController(viewportFraction: .62);
  int _at = 0;
  bool _prepping = false;
  bool _exporting = false;

  LibraryStore get _lib => context.read<LibraryStore>();

  @override
  void initState() {
    super.initState();
    _font = GoogleFonts.getFont('IBM Plex Sans Arabic').fontFamily;
    _ticker = createTicker((d) => _time.value = (d.inMilliseconds / 1000) % _dur)..start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepAll());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _page.dispose();
    for (final it in _items) {
      it.cover?.dispose();
    }
    super.dispose();
  }

  int _startOf(_Item it) {
    final max = math.max(0, it.songLen - _dur);
    return (it.start ?? loudestStart(it.wave, it.songLen, _dur)).clamp(0, max);
  }

  /// Gets each song ready one after the other: file, waveform, picture.
  Future<void> _prepAll() async {
    if (_prepping) return;
    _prepping = true;
    try {
      while (mounted) {
        _Item? it;
        for (final x in _items) {
          if (x.path == null && !x.failed && !x.loading) {
            it = x;
            break;
          }
        }
        if (it == null) break;
        final item = it;
        _loadCover(item);
        setState(() => item.loading = true);
        String? path;
        try {
          path = await VideoExporter.songFile(
              item.song, context.read<CatalogApi>(), context.read<DownloadStore>().pathOf(item.song.id));
        } catch (_) {}
        final wave = path == null ? null : await VideoExporter.waveform(path, buckets: 120);
        if (!mounted) return;
        setState(() {
          item.loading = false;
          item.path = path;
          item.wave = wave;
          item.failed = path == null;
        });
      }
    } finally {
      _prepping = false;
    }
  }

  Future<void> _pickCover(_Item it, {bool clear = false}) async {
    final path = clear ? null : await AppChannel.pickImage();
    if ((!clear && path == null) || !mounted) return;
    setState(() {
      it.ownCover = path;
      it.cover?.dispose();
      it.cover = null;
      it.art = null;
    });
    _loadCover(it);
  }

  void _loadCover(_Item it) {
    final url =
        it.ownCover ?? CatalogApi.displayImage(context.read<CatalogStore>().imageForSong(_lib.display(it.song)));
    if (url == null) return;
    final ImageProvider p =
        isLocalPath(url) ? FileImage(File(url)) : CachedNetworkImageProvider(url, headers: CatalogApi.imageHeaders);
    final stream = p.resolve(ImageConfiguration.empty);
    late ImageStreamListener l;
    l = ImageStreamListener((info, _) {
      stream.removeListener(l);
      if (!mounted || !_items.contains(it)) return;
      final img = info.image.clone();
      setState(() => it.cover = img);
      VideoScene.artColorOf(img).then((c) {
        if (mounted) setState(() => it.art = c);
      }).catchError((_) {});
    }, onError: (_, __) => stream.removeListener(l));
    stream.addListener(l);
  }

  void _ensureChoices(_Item it, {bool again = false}) {
    if (!widget.quiz || (it.choices.isNotEmpty && !again)) return;
    final (choices, answer) = makeQuizChoices(context.read<CatalogStore>(), _lib.display(it.song));
    it.choices = choices;
    it.answer = answer;
  }

  VideoScene _sceneOf(_Item it) {
    final s = _lib.display(it.song);
    _ensureChoices(it);
    final i = _items.indexOf(it);
    return VideoScene(
      look: _look,
      theme: _theme,
      title: s.title,
      singer: s.singer,
      startSec: _startOf(it),
      durationSec: _dur,
      cover: it.cover,
      fontFamily: _font,
      artColor: it.art,
      quizChoices: it.choices,
      quizAnswer: it.answer,
      quizLabel: widget.quiz ? 'أغنية ${arabicDigits(i + 1)} من ${arabicDigits(_items.length)}' : null,
      quizRevealSec: widget.quiz ? _reveal.toDouble() : null,
    );
  }

  // ------------------------------------------------------------ the songs

  Future<void> _add() async {
    if (_items.length >= _max) return;
    final s = await pickStudioSong(context, title: 'أضف أغنية للكاروسيل');
    if (s == null || !mounted) return;
    if (_items.any((x) => x.song.id == s.id)) {
      showMessage(context, 'الأغنية موجودة بالكاروسيل');
      return;
    }
    setState(() => _items.add(_Item(s)));
    _prepAll();
  }

  Future<void> _fromSinger() async {
    final catalog = context.read<CatalogStore>();
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SingerPicker(catalog: catalog, minSongs: 3),
    );
    if (picked == null || !mounted) return;
    final songs = [
      for (final id in catalog.songIdsOfSinger(picked.$1))
        if (catalog.songById(id) case final s?) s
    ]..sort((a, b) => (b.listens ?? 0).compareTo(a.listens ?? 0));
    var added = 0;
    setState(() {
      for (final s in songs) {
        if (_items.length >= _max || added >= 5) break;
        if (_items.any((x) => x.song.id == s.id)) continue;
        _items.add(_Item(s));
        added++;
      }
    });
    _prepAll();
  }

  void _remove(_Item it) {
    setState(() {
      _items.remove(it);
      _at = _at.clamp(0, math.max(0, _items.length - 1));
    });
    it.cover?.dispose();
  }

  /// Choose the part of one song (its length is the same for all).
  Future<void> _editPart(_Item it) async {
    final handler = context.read<MijwizAudioHandler>();
    final player = AudioPlayer();
    var start = _startOf(it);
    var playing = false;
    var open = true;
    final name = _lib.display(it.song).title;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        void update(VoidCallback f) {
          if (open) set(f);
        }

        Future<void> play() async {
          if (playing) {
            await player.stop();
            update(() => playing = false);
            return;
          }
          final path = it.path;
          if (path == null) return;
          if (handler.playbackState.value.playing) await handler.pause();
          if (path.startsWith('content://')) {
            await player.setAudioSource(AudioSource.uri(Uri.parse(path)));
          } else {
            await player.setFilePath(path);
          }
          await player.setClip(start: Duration(seconds: start), end: Duration(seconds: start + _dur));
          update(() => playing = true);
          unawaited(player.play().whenComplete(() => update(() => playing = false)));
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('مقطع «$name»', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              PartPicker(
                wave: it.wave,
                loading: it.loading,
                songLen: it.songLen,
                start: start,
                dur: _dur,
                fixedLength: true,
                onChanged: (s, _) => update(() => start = s),
                onDragEnd: () {
                  if (playing) {
                    player.stop();
                    update(() => playing = false);
                  }
                },
                playing: playing,
                fetching: it.path == null,
                position: player.positionStream,
                onPlay: play,
              ),
              const SizedBox(height: 6),
              Text('اسحب المربع لتختار المقطع. طوله ($_dur ث) واحد لكل الفيديوهات.',
                  style: TextStyle(color: context.mij.muted, fontSize: 12)),
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.image_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(it.ownCover == null ? 'صورة الأغنية بالفيديو: الأصلية' : 'صورة الأغنية بالفيديو: صورتك',
                      style: const TextStyle(fontSize: 13.5)),
                ),
                TextButton(
                  onPressed: () async {
                    await _pickCover(it);
                    update(() {});
                  },
                  child: Text(it.ownCover == null ? 'غيّرها' : 'غيّر'),
                ),
                if (it.ownCover != null)
                  TextButton(
                    onPressed: () async {
                      await _pickCover(it, clear: true);
                      update(() {});
                    },
                    child: const Text('الأصلية'),
                  ),
              ]),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
            ]),
          ),
        );
      }),
    );
    open = false;
    await player.dispose();
    if (mounted) setState(() => it.start = start);
  }

  // ------------------------------------------------------------ export

  /// «تحدي أغاني»: every round in one video, then «كم وحدة عرفت؟».
  Future<void> _exportChallenge() async {
    if (_items.length < 2) {
      showMessage(context, 'ضيف أغنيتين على الأقل للتحدي');
      return;
    }
    if (_items.any((x) => x.loading)) {
      showMessage(context, 'استنى شوي، لسا عم تجهز الأغاني');
      return;
    }
    final missing = [for (final it in _items) if (it.path == null) _lib.display(it.song).title];
    if (_audio && missing.isNotEmpty) {
      showMessage(context, 'ما قدرنا نحمّل: ${missing.join('، ')}. شيلها أو جرّب كمان مرة.');
      return;
    }
    final songs = [for (final it in _items) _lib.display(it.song)];
    final scene = QuizChallengeScene(
      rounds: [for (final it in _items) _sceneOf(it)],
      roundSec: _dur,
      theme: _theme,
      fontFamily: _font,
      answers: [for (final s in songs) '${quizTitle(s.title)} — ${s.singer}'],
    );
    final parts = [
      for (final it in _items) AudioPart(it.path, _startOf(it) * 1000, _dur * 1000),
      const AudioPart(null, 0, QuizChallengeScene.outroSec * 1000),
    ];
    final progress = ValueNotifier<(double, String)>((0, 'تجهيز…'));
    final exporter = VideoExporter();
    var cancelled = false;
    setState(() => _exporting = true);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('جارٍ إنشاء فيديو التحدي'),
          content: ValueListenableBuilder<(double, String)>(
            valueListenable: progress,
            builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(v.$2),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: v.$1 <= 0 ? null : v.$1),
              const SizedBox(height: 8),
              Text('${(v.$1 * 100).round()}٪', textAlign: TextAlign.center),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                exporter.cancel();
              },
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    ));
    await AppChannel.keepScreenOn(true);
    _ticker.stop();
    VideoExportResult? result;
    Object? error;
    try {
      result = await exporter.run(
        scene: scene,
        shape: _shape,
        codec: VideoCodec.h264,
        withAudio: _audio,
        audioPath: _items.first.path,
        audioParts: parts,
        fileName: 'MijWiz-challenge-${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
        onProgress: (p, stage) => progress.value = (p, stage),
      );
    } catch (e) {
      error = e;
    } finally {
      await AppChannel.keepScreenOn(false);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _ticker.start();
        setState(() => _exporting = false);
      }
    }
    if (!mounted || cancelled || error is VideoExportCancelled) return;
    if (result == null) {
      showMessage(context, 'تعذر إنشاء الفيديو: $error');
      return;
    }
    final done = result;
    final n = arabicDigits(_items.length);
    // No titles or singers: that would give the answers away.
    var caption = 'تحدي: احزر $n أغاني 🎧\nكم وحدة عرفت؟ اكتب علامتك بالتعليقات 👇 والأجوبة بآخر الفيديو\n\n'
        '#احزر_الأغنية #تحدي #موسيقى_عربية #اغاني #MijWiz';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 12 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('فيديو التحدي جاهز ✓', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(done.inGallery ? 'انحفظ بالمعرض، بمجلد Movies/MijWiz.' : 'جاهز للمشاركة.'),
            const SizedBox(height: 12),
            CaptionBox(initial: caption, onChanged: (v) => caption = v),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('مشاركة أو نشر'),
              onPressed: () {
                Navigator.pop(ctx);
                Share.shareXFiles([XFile(done.path, mimeType: 'video/mp4')], text: caption);
              },
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
          ]),
        ),
      ),
    );
  }

  Future<void> _export() async {
    if (widget.quiz) return _exportChallenge();
    final ready = _items.where((x) => !x.loading).toList();
    if (ready.isEmpty) return;
    if (_items.any((x) => x.loading)) {
      showMessage(context, 'استنى شوي، لسا عم تجهز الأغاني');
      return;
    }
    final n = _items.length;
    final progress = ValueNotifier<(double, String)>((0, 'تجهيز…'));
    VideoExporter? current;
    var cancelled = false;
    setState(() => _exporting = true);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('جارٍ إنشاء $n فيديوهات'),
          content: ValueListenableBuilder<(double, String)>(
            valueListenable: progress,
            builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(v.$2),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: v.$1 <= 0 ? null : v.$1),
              const SizedBox(height: 8),
              Text('${(v.$1 * 100).round()}٪', textAlign: TextAlign.center),
              const SizedBox(height: 8),
              const Text('أبقِ التطبيق مفتوحاً حتى ينتهي.', style: TextStyle(fontSize: 12)),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                current?.cancel();
              },
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    ));
    await AppChannel.keepScreenOn(true);
    _ticker.stop();
    final files = <XFile>[];
    var inGallery = 0;
    final failed = <String>[];
    final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    try {
      for (var i = 0; i < n && !cancelled; i++) {
        final it = _items[i];
        final title = _lib.display(it.song).title;
        final path = it.path;
        if (path == null && _audio) {
          failed.add(title);
          continue;
        }
        final exporter = current = VideoExporter();
        final fadeIn = _audio ? math.min(1.5, _dur / 4) : 0.0;
        final fadeOut = _audio ? math.min(2.0, _dur / 3) : 0.0;
        try {
          final r = await exporter.run(
            scene: _sceneOf(it),
            shape: _shape,
            codec: VideoCodec.h264,
            withAudio: _audio,
            audioPath: path,
            fadeInSec: fadeIn,
            fadeOutSec: fadeOut,
            fileName: 'MijWiz-$stamp-${i + 1}',
            onProgress: (p, stage) => progress.value = ((i + p) / n, 'فيديو ${i + 1} من $n: $title\n$stage'),
          );
          files.add(XFile(r.path, mimeType: 'video/mp4'));
          if (r.inGallery) inGallery++;
        } on VideoExportCancelled {
          break;
        } catch (_) {
          failed.add(title);
        }
      }
    } finally {
      await AppChannel.keepScreenOn(false);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _ticker.start();
        setState(() => _exporting = false);
      }
    }
    if (!mounted || cancelled || files.isEmpty) {
      if (mounted && !cancelled && files.isEmpty) showMessage(context, 'تعذر إنشاء الفيديوهات');
      return;
    }
    final songs = [for (final it in _items) _lib.display(it.song)];
    final singers = songs.map((s) => s.singer).toSet();
    var caption = '${singers.length == 1 ? 'أحلى أغاني ${singers.first}' : 'أغاني بتستاهل تنسمع'} 🎧 اسحب ←\n'
        '${[for (var i = 0; i < songs.length; i++) '${i + 1}. ${songs[i].title}${singers.length == 1 ? '' : ' — ${songs[i].singer}'}'].join('\n')}'
        '\n\n${[for (final s in singers.take(3)) hashtag(s)].join(' ')} #موسيقى_عربية #اغاني #MijWiz';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 12 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${files.length} فيديوهات جاهزة ✓', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(inGallery > 0 ? 'انحفظت بالمعرض، بمجلد Movies/MijWiz، بنفس الترتيب.' : 'جاهزة للمشاركة.'),
            if (failed.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('ما زبطت: ${failed.join('، ')}', style: TextStyle(color: ctx.mij.muted, fontSize: 12.5)),
            ],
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

  // ------------------------------------------------------------ screen

  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
        child: ChoiceChip(label: Text(label), selected: on, showCheckmark: false, onSelected: (_) => onTap()),
      );

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  Widget _preview() {
    final t = context.mij;
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
              widget.quiz
                  ? 'ضيف الأغاني اللي بدك ياها بالتحدي (من ٢ لـ ١٠)، بالترتيب اللي بدك.\nكلها بتصير فيديو واحد: حزورة ورا حزورة، وبالآخر «كم وحدة عرفت؟».'
                  : 'ضيف أغاني، أو اختار مطرب وبنحطلك أشهر 5 أغاني إله.\nكل أغنية بتصير فيديو قصير بنفس الشكل.',
              textAlign: TextAlign.center, style: TextStyle(color: t.muted, height: 1.6)),
        ),
      );
    }
    return PageView.builder(
      controller: _page,
      itemCount: _items.length,
      onPageChanged: (i) => setState(() => _at = i),
      itemBuilder: (_, i) {
        final it = _items[i];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Center(
            child: AspectRatio(
              aspectRatio: _shape.width / _shape.height,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 14, offset: Offset(0, 5))],
                ),
                child: Stack(fit: StackFit.expand, children: [
                  FittedBox(
                    child: SizedBox(
                      width: _shape.width / 3,
                      height: _shape.height / 3,
                      child: RepaintBoundary(child: CustomPaint(painter: VideoScenePainter(_sceneOf(it), _time))),
                    ),
                  ),
                  PositionedDirectional(
                    top: 6,
                    start: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                      child: Text('${i + 1}/${_items.length}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _row(int i) {
    final t = context.mij;
    final it = _items[i];
    final s = _lib.display(it.song);
    final st = _startOf(it);
    return Material(
      key: ObjectKey(it),
      color: i == _at ? t.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 0),
        onTap: () {
          setState(() => _at = i);
          if (_page.hasClients) _page.animateToPage(i, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        },
        leading: ReorderableDragStartListener(
          index: i,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.drag_indicator, color: t.muted),
            const SizedBox(width: 2),
            Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: t.accent)),
          ]),
        ),
        title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Row(children: [
          Flexible(
            child: Text(s.singer, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 12)),
          ),
          const SizedBox(width: 8),
          if (it.loading)
            const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6))
          else if (it.failed && _audio)
            Text('ما قدرنا نحمّلها', style: TextStyle(color: Colors.redAccent.shade100, fontSize: 12))
          else
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text('${clockOf(st)} → ${clockOf(st + _dur)}',
                  style: TextStyle(color: t.accent, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (widget.quiz)
            IconButton(
              tooltip: 'خيارات تانية',
              icon: const Icon(Icons.shuffle),
              onPressed: () => setState(() => _ensureChoices(it, again: true)),
            ),
          IconButton(tooltip: 'المقطع والصورة', icon: const Icon(Icons.content_cut), onPressed: () => _editPart(it)),
          IconButton(tooltip: 'شيل', icon: const Icon(Icons.close), onPressed: () => _remove(it)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    context.watch<LibraryStore>();
    final themes = <MijTheme>[...mijThemes];
    return PageScaffold(
      title: widget.quiz ? 'تحدي أغاني' : 'كاروسيل فيديوهات',
      body: Column(children: [
        SizedBox(height: MediaQuery.sizeOf(context).height * .34, child: _preview()),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), children: [
            Row(children: [
              Text('الأغاني (${_items.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              TextButton.icon(onPressed: _fromSinger, icon: const Icon(Icons.person_outline, size: 18), label: const Text('مطرب')),
              TextButton.icon(
                onPressed: _items.length >= _max ? null : _add,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('أغنية'),
              ),
            ]),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorder: (from, to) => setState(() {
                if (to > from) to--;
                _items.insert(to, _items.removeAt(from));
              }),
              children: [for (var i = 0; i < _items.length; i++) _row(i)],
            ),
            if (_items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    widget.quiz
                        ? 'المقطع بيختار لحاله أقوى جزء، ومن ✂ بتغيّره. من 🔀 بتغيّر الخيارات. اسحب الرقم لترتّب.'
                        : 'المقطع بيختار لحاله أقوى جزء بالأغنية. من ✂ بتغيّره وبتسمعه، وبتغيّر صورة الأغنية. اسحب الرقم لترتّب.',
                    style: TextStyle(color: t.muted, fontSize: 12)),
              ),
            if (widget.quiz) ...[
              _title('وقت الحزر لكل أغنية'),
              Wrap(children: [
                for (final g in const [5, 8, 10])
                  _chip('$g ث', g + _reveal == _dur, () => setState(() => _dur = g + _reveal)),
              ]),
              Text(
                  'وبعدها $_reveal ثواني للجواب. الفيديو كله تقريباً ${_items.length * _dur + QuizChallengeScene.outroSec} ثانية.',
                  style: TextStyle(color: t.muted, fontSize: 12)),
            ] else ...[
              _title('الشكل (واحد لكل الفيديوهات)'),
              Wrap(children: [for (final l in VideoLook.values.where((l) => l != VideoLook.quiz)) _chip(l.label, l == _look, () => setState(() => _look = l))]),
              _title('طول كل فيديو'),
              Wrap(children: [
                for (final d in const [15, 30, 60])
                  _chip(d < 60 ? '$d ث' : 'دقيقة', d == _dur, () => setState(() => _dur = d)),
              ]),
            ],
            _title('المقاس'),
            Wrap(children: [
              for (final sh in const [VideoShape.post, VideoShape.square, VideoShape.story])
                _chip('${sh.ratio}${sh == VideoShape.post ? ' · بوست' : sh == VideoShape.story ? ' · ستوري' : ''}', sh == _shape,
                    () => setState(() => _shape = sh)),
            ]),
            if (!_look.usesArtColours) ...[
              _title('الثيم'),
              Wrap(children: [for (final th in themes) _chip(th.nameAr, th.id == _theme.id, () => setState(() => _theme = th))]),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('مع صوت الأغنية'),
              subtitle: Text('بدون صوت: بتضيف الأغنية من مكتبة المنصة عند النشر',
                  style: TextStyle(color: t.muted, fontSize: 12)),
              value: _audio,
              onChanged: (v) => setState(() => _audio = v),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _exporting || _items.isEmpty ? null : _export,
            icon: const Icon(Icons.download),
            label: Text(
                widget.quiz ? 'اعمل فيديو التحدي' : (_items.length > 1 ? 'اعمل ${_items.length} فيديوهات' : 'اعمل الفيديو'),
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    );
  }
}
