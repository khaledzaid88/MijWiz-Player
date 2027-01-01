import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/backdrop.dart';
import '../theme/themes.dart';
import '../ui/widgets/mij_logo.dart';

enum VideoLook { vinyl, wave, title, player, auto, carplay, cassette, polaroid, nowPlaying, radio, quiz }

extension VideoLookName on VideoLook {
  String get label => switch (this) {
        VideoLook.vinyl => 'أسطوانة',
        VideoLook.wave => 'موجة',
        VideoLook.title => 'عنوان كبير',
        VideoLook.player => 'مشغّل',
        VideoLook.auto => 'أندرويد أوتو',
        VideoLook.carplay => 'كار بلاي',
        VideoLook.cassette => 'كاسيت',
        VideoLook.polaroid => 'بولارويد',
        VideoLook.nowPlaying => 'عم بسمع هلأ',
        VideoLook.radio => 'راديو قديم',
        VideoLook.quiz => 'احزر الأغنية',
      };

  /// Looks drawn in the song picture's own colours (the theme is used only
  /// with the MijWiz logo as the cover).
  bool get usesArtColours => this == VideoLook.auto || this == VideoLook.carplay;
}

/// One frame of a social-media video, drawn straight onto a canvas so the
/// same code paints the live preview and every exported frame.
///
/// Layouts are made for a 1080 × 1350 area (k = 1) and centred, so they fit
/// 9:16, 4:5, 1:1 and 16:9 alike; the theme's drawings fill the whole frame.
/// Where a line of text sits on the video.
enum TextSpot { top, middle, bottom }

/// A line of text written over the video, shown from [from] to [to] seconds.
class VideoText {
  const VideoText({required this.text, this.from = 0, this.to = 9999, this.spot = TextSpot.top, this.size = 1, this.boxed = false});

  final String text;
  final double from;
  final double to;
  final TextSpot spot;

  /// 0.75 small, 1 normal, 1.4 big.
  final double size;

  /// On a coloured box (else white with a shadow).
  final bool boxed;

  VideoText copyWith({String? text, double? from, double? to, TextSpot? spot, double? size, bool? boxed}) => VideoText(
        text: text ?? this.text,
        from: from ?? this.from,
        to: to ?? this.to,
        spot: spot ?? this.spot,
        size: size ?? this.size,
        boxed: boxed ?? this.boxed,
      );
}

class VideoScene {
  VideoScene({
    required this.look,
    required this.theme,
    required this.title,
    required this.singer,
    required this.startSec,
    required this.durationSec,
    this.cover,
    this.fontFamily,
    this.useLogo = false,
    this.artColor,
    this.texts = const [],
    this.backdrop,
    this.quizChoices = const [],
    this.quizAnswer = 0,
    this.quizLabel,
    this.quizRevealSec,
  });

  /// The heading instead of «احزر الأغنية 🎧» (a challenge: «أغنية ٢ من ٥»).
  final String? quizLabel;

  /// How long the answer shows at the end (default: up to 5 s).
  final double? quizRevealSec;

  /// «احزر الأغنية»: the titles to choose from and which one is right.
  final List<String> quizChoices;
  final int quizAnswer;

  /// Lines of text over the video.
  final List<VideoText> texts;

  /// A photo (or the current frame of a video) behind the look, instead of
  /// the theme's background.
  final ui.Image? backdrop;

  /// The small «MijWiz» mark at the bottom.

  /// The same scene with another background picture (each frame of a video).
  VideoScene withBackdrop(ui.Image? img) => VideoScene(
        look: look,
        theme: theme,
        title: title,
        singer: singer,
        startSec: startSec,
        durationSec: durationSec,
        cover: cover,
        fontFamily: fontFamily,
        useLogo: useLogo,
        artColor: artColor,
        texts: texts,
        backdrop: img,
        quizChoices: quizChoices,
        quizAnswer: quizAnswer,
        quizLabel: quizLabel,
        quizRevealSec: quizRevealSec,
      ).._blurred = _blurred;

  final VideoLook look;
  final MijTheme theme;
  final String title;
  final String singer;
  final int startSec;
  final int durationSec;
  final ui.Image? cover;
  final String? fontFamily;

  /// Show the MijWiz mark instead of the song's picture.
  final bool useLogo;

  /// The song picture's main colour (see [artColorOf]); the car looks take
  /// all their colours from it.
  final Color? artColor;

  /// The picture's main colour: the most common colourful hue, weighted by
  /// how colourful and bright each pixel is.
  static Future<Color?> artColorOf(ui.Image img) async {
    const n = 24;
    final rec = ui.PictureRecorder();
    paintImage(
        canvas: Canvas(rec),
        rect: const Rect.fromLTWH(0, 0, n * 1.0, n * 1.0),
        image: img,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium);
    final pic = rec.endRecording();
    final small = await pic.toImage(n, n);
    pic.dispose();
    final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
    small.dispose();
    if (data == null) return null;
    final bins = List<double>.filled(24, 0);
    final hx = List<double>.filled(24, 0), hy = List<double>.filled(24, 0);
    var satSum = 0.0, wSum = 0.0, lightSum = 0.0, all = 0.0;
    for (var i = 0; i < n * n; i++) {
      final c = Color.fromARGB(255, data.getUint8(i * 4), data.getUint8(i * 4 + 1), data.getUint8(i * 4 + 2));
      final hsv = HSVColor.fromColor(c);
      final w = hsv.saturation * hsv.value * (hsv.value > .12 ? 1 : 0);
      all += 1;
      lightSum += hsv.value;
      if (w <= 0) continue;
      final b = (hsv.hue / 15).floor() % 24;
      final a = hsv.hue * math.pi / 180;
      bins[b] += w;
      hx[b] += math.cos(a) * w;
      hy[b] += math.sin(a) * w;
      satSum += HSLColor.fromColor(c).saturation * w;
      wSum += w;
    }
    if (wSum < n * n * .02) {
      // Black-and-white picture: a quiet grey-blue.
      return HSLColor.fromAHSL(1, 220, .1, (lightSum / all).clamp(.3, .6)).toColor();
    }
    var best = 0;
    for (var b = 1; b < 24; b++) {
      // Neighbouring bins count too, so one hue split over two bins wins.
      double around(int i) => bins[i] + .5 * bins[(i + 23) % 24] + .5 * bins[(i + 1) % 24];
      if (around(b) > around(best)) best = b;
    }
    var x = 0.0, y = 0.0;
    for (final b in [(best + 23) % 24, best, (best + 1) % 24]) {
      x += hx[b];
      y += hy[b];
    }
    final hue = (math.atan2(y, x) * 180 / math.pi + 360) % 360;
    return HSLColor.fromAHSL(1, hue, (satSum / wSum).clamp(.25, .85), .5).toColor();
  }

  ui.Image? _blurred;

  static final List<(double, double, double)> _bars = () {
    final r = math.Random(7);
    return List.generate(48, (_) => (0.45 + r.nextDouble() * 0.55, 5 + r.nextDouble() * 9, r.nextDouble() * math.pi * 2));
  }();

  /// How lively bar [i] is at time [t] for loudness [level] (0–1).
  double _act(int i, double t, double level) {
    final b = _bars[i % _bars.length];
    final wobble = 0.5 + 0.5 * math.sin(t * b.$2 + b.$3);
    return (0.18 + level * (0.45 + 0.55 * wobble) * b.$1).clamp(0.18, 1.0);
  }

  /// Loudness when the song couldn't be analysed: a gentle made-up pulse.
  static double syntheticLevel(double t) =>
      (0.55 + 0.3 * math.sin(t * 3.1) * math.sin(t * 1.7 + 1) + 0.1 * math.sin(t * 7.3)).clamp(0.0, 1.0);

  void paint(Canvas c, Size size, double t, double level) {
    // A zero-size canvas (first layout, hidden tab) would make k = 0 and loops that step by k never end.
    if (size.width < 8 || size.height < 8) return;
    _paintLook(c, size, t, level);
    _paintTexts(c, size, t);
  }

  /// The photo or video frame behind everything, darkened so text reads.
  bool _paintBackdrop(Canvas c, Size size, {double dim = .45}) {
    final img = backdrop;
    if (img == null) return false;
    paintImage(canvas: c, rect: Offset.zero & size, image: img, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    c.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
            Colors.black.withValues(alpha: dim * .7),
            Colors.black.withValues(alpha: dim),
            Colors.black.withValues(alpha: dim * 1.4 > 1 ? 1 : dim * 1.4),
          ], const [0, .5, 1]));
    return true;
  }

  void _paintLook(Canvas c, Size size, double t, double level) {
    if (look == VideoLook.auto || look == VideoLook.carplay) {
      look == VideoLook.auto ? _auto(c, size, t, level) : _carplay(c, size, t, level);
      // The car screens fill the frame: the mark sits at the top, on a dark pill.
      final k = math.min(size.width, size.height) / 1080;
      final th = theme;
      paintMijLockup(c, Offset(size.width / 2, 48 * k), 40 * k,
          accent: th.accent, onAccent: th.onAccent, text: Colors.white, fontFamily: fontFamily, pill: true);
      return;
    }
    if (look == VideoLook.nowPlaying) return _nowPlaying(c, size, t, level);
    if (look == VideoLook.quiz) return _quiz(c, size, t, level);
    final w = size.width, h = size.height;
    final th = theme;
    if (!_paintBackdrop(c, size)) {
      c.drawRect(Offset.zero & size, Paint()..color = th.bg);
      MotifPainter(th, cover: true).paint(c, size);
    }
    // Each look is laid out for a block 1080 wide; k fits it (and the name
    // under it) into this frame.
    final block = switch (look) {
      VideoLook.vinyl => 1280.0,
      VideoLook.wave => 1330.0,
      VideoLook.title => 1350.0,
      VideoLook.player => 1500.0,
      VideoLook.cassette => 1250.0,
      VideoLook.polaroid => 1450.0,
      VideoLook.radio => 1250.0,
      _ => 1350.0,
    };
    final k = math.min(w / 1080, h / block);
    switch (look) {
      case VideoLook.vinyl:
        _vinyl(c, size, k, t, level);
      case VideoLook.wave:
        _wave(c, size, k, t, level);
      case VideoLook.title:
        _title(c, size, k, t, level);
      case VideoLook.player:
        _player(c, size, k, t, level);
      case VideoLook.cassette:
        _cassette(c, size, k, t, level);
      case VideoLook.polaroid:
        _polaroid(c, size, k, t, level);
      case VideoLook.radio:
        _radio(c, size, k, t, level);
      default:
        break;
    }
    _mark(c, size, k);
  }

  // ------------------------------------------------------------ text lines

  void _paintTexts(Canvas c, Size size, double t) {
    if (texts.isEmpty) return;
    final k = size.width / 1080;
    for (final x in texts) {
      if (x.text.trim().isEmpty || t < x.from || t > x.to) continue;
      // A short fade in and out.
      final a = math.min(1.0, math.min((t - x.from) / .35, (x.to - t) / .35)).clamp(0.0, 1.0);
      if (a <= 0) continue;
      final fs = 64 * k * x.size;
      final maxW = size.width * .84;
      final tp = _layout(x.text, fs, x.boxed ? theme.onAccent : Colors.white, FontWeight.w800, maxW, TextDirection.rtl,
          TextAlign.center, 4, 1.25);
      final y = switch (x.spot) {
        TextSpot.top => size.height * .08,
        TextSpot.middle => (size.height - tp.height) / 2,
        TextSpot.bottom => size.height * .86 - tp.height,
      };
      final left = (size.width - tp.width) / 2;
      c.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: a));
      if (x.boxed) {
        final pad = 26 * k * x.size;
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(left - pad, y - pad * .6, tp.width + 2 * pad, tp.height + pad * 1.2), Radius.circular(18 * k)),
            Paint()..color = theme.accent);
      } else {
        final sh = _layout(x.text, fs, Colors.black.withValues(alpha: .55), FontWeight.w800, maxW, TextDirection.rtl,
            TextAlign.center, 4, 1.25);
        sh.paint(c, Offset(left + 3 * k, y + 4 * k));
      }
      tp.paint(c, Offset(left, y));
      c.restore();
    }
  }

  // --------------------------------------------------------- the new looks

  /// A cassette: two turning reels, the song on its label.
  void _cassette(Canvas c, Size s, double k, double t, double level) {
    final th = theme;
    final bw = 940 * k, bh = 600 * k;
    final top = (s.height - 1180 * k) / 2;
    final body = Rect.fromLTWH((s.width - bw) / 2, top, bw, bh);
    c.drawRRect(RRect.fromRectAndRadius(body.shift(Offset(0, 14 * k)), Radius.circular(40 * k)),
        Paint()..color = Colors.black.withValues(alpha: .35));
    c.drawRRect(RRect.fromRectAndRadius(body, Radius.circular(40 * k)), Paint()..color = th.surface);
    c.drawRRect(
        RRect.fromRectAndRadius(body.deflate(5 * k), Radius.circular(36 * k)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4 * k
          ..color = th.muted.withValues(alpha: .4));
    // The label.
    final label = Rect.fromLTWH(body.left + 60 * k, body.top + 50 * k, bw - 120 * k, 300 * k);
    c.drawRRect(RRect.fromRectAndRadius(label, Radius.circular(18 * k)), Paint()..color = th.accent);
    _text(c, title, Offset(label.right - 34 * k, label.top + 24 * k), 62 * k, th.onAccent, FontWeight.w800,
        label.width - 68 * k,
        align: TextAlign.right);
    _text(c, singer, Offset(label.right - 34 * k, label.top + 108 * k), 40 * k, th.onAccent.withValues(alpha: .8),
        FontWeight.w600, label.width - 68 * k,
        align: TextAlign.right);
    // The window with the two reels.
    final win = Rect.fromLTWH(label.left + 120 * k, label.top + 170 * k, label.width - 240 * k, 110 * k);
    c.drawRRect(RRect.fromRectAndRadius(win, Radius.circular(55 * k)), Paint()..color = th.bg);
    // The tape moves from one reel to the other as the clip plays.
    final f = durationSec <= 0 ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    for (final (i, cx) in [(0, win.left + 90 * k), (1, win.right - 90 * k)]) {
      final center = Offset(cx, win.center.dy);
      final tape = (i == 0 ? 1 - f : f) * 30 * k + 46 * k;
      c.drawCircle(center, tape, Paint()..color = const Color(0xFF3A2A20));
      c.drawCircle(center, 34 * k, Paint()..color = th.surface);
      c.save();
      c.translate(center.dx, center.dy);
      c.rotate(-t * 2.4);
      final spoke = Paint()
        ..color = th.text
        ..strokeWidth = 7 * k
        ..strokeCap = StrokeCap.round;
      for (var j = 0; j < 6; j++) {
        final a = j * math.pi / 3;
        c.drawLine(Offset(math.cos(a), math.sin(a)) * 12 * k, Offset(math.cos(a), math.sin(a)) * 28 * k, spoke);
      }
      c.restore();
    }
    // The bottom of the shell, with its screw holes.
    final base = Path()
      ..moveTo(body.left + 170 * k, body.bottom)
      ..lineTo(body.left + 210 * k, body.bottom - 140 * k)
      ..lineTo(body.right - 210 * k, body.bottom - 140 * k)
      ..lineTo(body.right - 170 * k, body.bottom)
      ..close();
    c.drawPath(base, Paint()..color = th.muted.withValues(alpha: .18));
    for (final p in [
      body.topLeft + Offset(30 * k, 30 * k),
      body.topRight + Offset(-30 * k, 30 * k),
      body.bottomLeft + Offset(30 * k, -30 * k),
      body.bottomRight + Offset(-30 * k, -30 * k),
    ]) {
      c.drawCircle(p, 10 * k, Paint()..color = th.muted.withValues(alpha: .5));
    }
    // Level bars under the tape.
    const n = 30;
    final bwid = 12 * k, gap = 14 * k;
    final total = n * bwid + (n - 1) * gap;
    final baseY = top + bh + 300 * k;
    final p = Paint()..color = th.accent;
    for (var i = 0; i < n; i++) {
      final x = (s.width - total) / 2 + i * (bwid + gap);
      final hh = 170 * k * _act(i, t, level);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, baseY - hh, bwid, hh), Radius.circular(bwid / 2)), p);
    }
    _progress(c, Offset(s.width / 2, baseY + 50 * k), 820 * k, k, t);
  }

  /// A polaroid photo, gently swaying, the song written under the picture.
  void _polaroid(Canvas c, Size s, double k, double t, double level) {
    final pw = 820 * k, ph = 1000 * k;
    final center = Offset(s.width / 2, s.height / 2 - 40 * k);
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate((-3 + 1.2 * math.sin(t * .9)) * math.pi / 180);
    final card = Rect.fromCenter(center: Offset.zero, width: pw, height: ph);
    c.drawRect(card.shift(Offset(10 * k, 22 * k)), Paint()..color = Colors.black.withValues(alpha: .35));
    c.drawRect(card, Paint()..color = const Color(0xFFF7F5F0));
    final photo = Rect.fromLTWH(card.left + 50 * k, card.top + 50 * k, pw - 100 * k, pw - 100 * k);
    final grow = 1 + .015 * level;
    _cover(c, Rect.fromCenter(center: photo.center, width: photo.width * grow, height: photo.height * grow));
    // Slight paper shine.
    c.drawRect(
        photo,
        Paint()
          ..shader = ui.Gradient.linear(photo.topLeft, photo.bottomRight,
              [Colors.white.withValues(alpha: .10), Colors.transparent, Colors.black.withValues(alpha: .08)], const [0, .5, 1]));
    const ink = Color(0xFF2B2B2B);
    _text(c, title, Offset(0, photo.bottom + 34 * k), 64 * k, ink, FontWeight.w800, pw - 120 * k);
    _text(c, singer, Offset(0, photo.bottom + 120 * k), 42 * k, ink.withValues(alpha: .7), FontWeight.w600, pw - 120 * k);
    c.restore();
    // A short line of bars under the photo.
    const n = 24;
    final bw = 10 * k, gap = 12 * k;
    final total = n * bw + (n - 1) * gap;
    final baseY = center.dy + ph / 2 + 190 * k;
    final p = Paint()..color = theme.accent;
    for (var i = 0; i < n; i++) {
      final x = (s.width - total) / 2 + i * (bw + gap);
      final hh = 120 * k * _act(i, t, level);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, baseY - hh, bw, hh), Radius.circular(bw / 2)), p);
    }
  }

  /// When «احزر الأغنية» shows the answer: the last few seconds.
  double get quizRevealAt => durationSec - (quizRevealSec ?? math.min(5.0, durationSec / 3));

  /// «احزر الأغنية»: the picture hidden behind a blur and a countdown, three
  /// titles to choose from; in the last seconds the picture, the song and the
  /// right answer show.
  void _quiz(Canvas c, Size size, double t, double level) {
    final th = theme;
    final photo = _paintBackdrop(c, size);
    if (!photo) {
      c.drawRect(Offset.zero & size, Paint()..color = th.bg);
      MotifPainter(th, cover: true).paint(c, size);
    }
    final ink = photo ? Colors.white : th.text;
    final soft = photo ? Colors.white.withValues(alpha: .8) : th.muted;
    final k = math.min(size.width / 1080, size.height / 1640);
    final cx = size.width / 2;
    final top = (size.height - 1500 * k) / 2;
    final reveal = quizRevealAt;
    // 0 while guessing, 1 once the answer is out (a short pop between).
    final r = ((t - reveal) / .45).clamp(0.0, 1.0);
    final ease = Curves.easeOutBack.transform(r);

    // Heading.
    final pill = Rect.fromCenter(center: Offset(cx, top + 50 * k), width: 620 * k, height: 100 * k);
    c.drawRRect(RRect.fromRectAndRadius(pill, Radius.circular(50 * k)), Paint()..color = th.accent);
    _text(c, quizLabel ?? 'احزر الأغنية 🎧', Offset(cx, pill.top + 14 * k), 56 * k, th.onAccent, FontWeight.w800, 600 * k);
    _text(c, r < 1 ? 'اكتب رقم جوابك بالتعليقات 👇' : 'الجواب الصح…', Offset(cx, pill.bottom + 24 * k), 38 * k, soft,
        FontWeight.w600, 900 * k);

    // The picture: blurred with a countdown, then clear.
    final side = 560 * k * (1 + .03 * level * (1 - r) + .04 * ease * (1 - r));
    final pic = Rect.fromCenter(center: Offset(cx, top + 520 * k), width: side, height: side);
    final rr = RRect.fromRectAndRadius(pic, Radius.circular(36 * k));
    c.drawRRect(rr.shift(Offset(0, 14 * k)), Paint()..color = Colors.black.withValues(alpha: .25));
    if (r < 1) {
      c.saveLayer(pic.inflate(2), Paint());
      c.clipRRect(rr);
      c.saveLayer(pic, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 34 * k, sigmaY: 34 * k));
      _cover(c, pic.inflate(60 * k));
      c.restore();
      c.drawRRect(rr, Paint()..color = Colors.black.withValues(alpha: .35 * (1 - r)));
      c.restore();
      // Countdown ring with the seconds left.
      final left = math.max(0.0, reveal - t);
      final ring = Rect.fromCenter(center: pic.center, width: 230 * k, height: 230 * k);
      c.drawCircle(ring.center, 115 * k, Paint()..color = Colors.black.withValues(alpha: .45 * (1 - r)));
      c.drawArc(
          ring.deflate(10 * k),
          -math.pi / 2,
          -2 * math.pi * (reveal <= 0 ? 0 : left / reveal),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 14 * k
            ..strokeCap = StrokeCap.round
            ..color = th.accent.withValues(alpha: 1 - r));
      _text(c, left > 0 ? '${left.ceil()}' : '؟', Offset(ring.center.dx, ring.center.dy - 62 * k), 96 * k,
          Colors.white.withValues(alpha: 1 - r), FontWeight.w800, 200 * k);
    }
    if (r > 0) {
      c.saveLayer(pic.inflate(20 * k), Paint()..color = Colors.white.withValues(alpha: r));
      _cover(c, pic, radius: 36 * k);
      c.restore();
    }

    // The three choices.
    const digits = ['١', '٢', '٣', '٤'];
    final rowW = 880 * k, rowH = 112 * k;
    var y = pic.bottom + 60 * k;
    for (var i = 0; i < quizChoices.length && i < 4; i++) {
      final right = i == quizAnswer;
      final row = Rect.fromCenter(center: Offset(cx, y + rowH / 2), width: rowW, height: rowH);
      final rrow = RRect.fromRectAndRadius(row, Radius.circular(rowH / 2));
      final base = photo ? Colors.black.withValues(alpha: .4) : th.surface;
      final fill = right ? Color.lerp(base, th.accent, r)! : base.withValues(alpha: base.a * (1 - .45 * r));
      c.drawRRect(rrow, Paint()..color = fill);
      final fg = right ? Color.lerp(ink, th.onAccent, r)! : ink.withValues(alpha: 1 - .55 * r);
      // Number badge on the right (Arabic reads from the right).
      final badge = Offset(row.right - rowH / 2, row.center.dy);
      c.drawCircle(badge, rowH * .36,
          Paint()..color = right ? Color.lerp(th.accent, th.onAccent, r)! : th.accent.withValues(alpha: 1 - .5 * r));
      _text(c, right && r >= 1 ? '✓' : digits[i], Offset(badge.dx, badge.dy - 30 * k), 44 * k,
          right ? Color.lerp(th.onAccent, th.accent, r)! : th.onAccent, FontWeight.w800, rowH);
      _text(c, quizChoices[i], Offset(row.right - rowH - 14 * k, row.center.dy - 30 * k), 44 * k, fg, FontWeight.w700,
          rowW - rowH - 60 * k,
          align: TextAlign.right);
      y += rowH + 24 * k;
    }
    // The singer, once it's out.
    if (r > 0) {
      _text(c, singer, Offset(cx, y + 6 * k), 40 * k, soft.withValues(alpha: soft.a * r), FontWeight.w600, 900 * k);
    }
    _mark(c, size, k);
  }

  /// «عم بسمع هلأ»: the song's picture blurred behind a story card.
  void _nowPlaying(Canvas c, Size size, double t, double level) {
    final th = theme;
    if (!_paintBackdrop(c, size, dim: .35)) _softBackground(c, size, .45);
    final k = math.min(size.width / 1080, size.height / 1500);
    final cw = 860 * k, chh = 1200 * k;
    final card = Rect.fromCenter(center: Offset(size.width / 2, size.height / 2 - 20 * k), width: cw, height: chh);
    final rr = RRect.fromRectAndRadius(card, Radius.circular(48 * k));
    c.drawRRect(rr.shift(Offset(0, 18 * k)), Paint()..color = Colors.black.withValues(alpha: .3));
    c.drawRRect(rr, Paint()..color = Colors.white.withValues(alpha: .14));
    c.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * k
          ..color = Colors.white.withValues(alpha: .35));
    // A little "live" pill at the top.
    final pill = Rect.fromCenter(center: Offset(card.center.dx, card.top + 80 * k), width: 340 * k, height: 70 * k);
    c.drawRRect(RRect.fromRectAndRadius(pill, Radius.circular(35 * k)), Paint()..color = th.accent);
    _text(c, 'عم بسمع هلأ', Offset(pill.center.dx, pill.top + 12 * k), 34 * k, th.onAccent, FontWeight.w800, 320 * k);
    final side = 620 * k * (1 + .02 * level);
    final photo = Rect.fromCenter(center: Offset(card.center.dx, card.top + 180 * k + 310 * k), width: side, height: side);
    _cover(c, photo, radius: 30 * k);
    final ty = card.top + 860 * k;
    _text(c, title, Offset(card.center.dx, ty), 66 * k, Colors.white, FontWeight.w800, cw - 100 * k);
    _text(c, singer, Offset(card.center.dx, ty + 90 * k), 42 * k, Colors.white.withValues(alpha: .8), FontWeight.w600,
        cw - 100 * k);
    // Progress line.
    final f = durationSec <= 0 ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    final bar = Rect.fromLTWH(card.left + 80 * k, card.bottom - 110 * k, cw - 160 * k, 10 * k);
    c.drawRRect(RRect.fromRectAndRadius(bar, Radius.circular(5 * k)), Paint()..color = Colors.white.withValues(alpha: .3));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bar.left, bar.top, bar.width * f, bar.height), Radius.circular(5 * k)),
        Paint()..color = th.accent);
    paintMijLockup(c, Offset(size.width / 2, card.bottom + 72 * k), 44 * k,
        accent: th.accent, onAccent: th.onAccent, text: Colors.white, fontFamily: fontFamily, pill: true);
  }

  /// An old radio: speaker grille, a lit dial with a moving needle.
  void _radio(Canvas c, Size s, double k, double t, double level) {
    final th = theme;
    final bw = 960 * k, bh = 620 * k;
    final top = (s.height - 1150 * k) / 2;
    final body = Rect.fromLTWH((s.width - bw) / 2, top, bw, bh);
    const wood = Color(0xFF6B4226);
    c.drawRRect(RRect.fromRectAndRadius(body.shift(Offset(0, 16 * k)), Radius.circular(60 * k)),
        Paint()..color = Colors.black.withValues(alpha: .35));
    c.drawRRect(
        RRect.fromRectAndRadius(body, Radius.circular(60 * k)),
        Paint()
          ..shader = ui.Gradient.linear(
              body.topLeft, body.bottomRight, const [Color(0xFF8A5A36), wood, Color(0xFF4E2F1A)], const [0, .5, 1]));
    final face = body.deflate(36 * k);
    c.drawRRect(RRect.fromRectAndRadius(face, Radius.circular(36 * k)), Paint()..color = const Color(0xFFE9DCC3));
    // Speaker grille on the left (dots), shaking a little with the sound.
    final grille = Rect.fromLTWH(face.left + 40 * k, face.top + 40 * k, 330 * k, face.height - 80 * k);
    final dot = Paint()..color = const Color(0xFF5A4636);
    final bump = 1 + .25 * level;
    final step = math.max(34 * k, 2.0);
    for (var y = grille.top + 20 * k; y < grille.bottom - 10 * k; y += step) {
      for (var x = grille.left + 20 * k; x < grille.right - 10 * k; x += step) {
        c.drawCircle(Offset(x, y), 7 * k * bump, dot);
      }
    }
    // The dial: a lit window with the song on it and a needle.
    final dial = Rect.fromLTWH(grille.right + 40 * k, face.top + 40 * k, face.right - grille.right - 80 * k, 250 * k);
    c.drawRRect(RRect.fromRectAndRadius(dial, Radius.circular(20 * k)), Paint()..color = const Color(0xFF2A2118));
    c.drawRRect(RRect.fromRectAndRadius(dial.deflate(8 * k), Radius.circular(14 * k)),
        Paint()..color = th.accent.withValues(alpha: .22));
    final tick = Paint()
      ..color = th.accent
      ..strokeWidth = 3 * k;
    for (var i = 0; i <= 20; i++) {
      final x = dial.left + 30 * k + i * (dial.width - 60 * k) / 20;
      c.drawLine(Offset(x, dial.bottom - 30 * k), Offset(x, dial.bottom - (i % 5 == 0 ? 70 : 50) * k), tick);
    }
    _text(c, title, Offset(dial.right - 30 * k, dial.top + 24 * k), 50 * k, const Color(0xFFFFF4D6), FontWeight.w800,
        dial.width - 60 * k,
        align: TextAlign.right);
    _text(c, singer, Offset(dial.right - 30 * k, dial.top + 92 * k), 34 * k, const Color(0xFFFFE7A8), FontWeight.w600,
        dial.width - 60 * k,
        align: TextAlign.right);
    final f = durationSec <= 0 ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    final nx = dial.left + 30 * k + f * (dial.width - 60 * k);
    c.drawLine(Offset(nx, dial.top + 150 * k), Offset(nx, dial.bottom - 14 * k),
        Paint()
          ..color = const Color(0xFFE5484D)
          ..strokeWidth = 5 * k);
    // Two knobs.
    for (final (i, cx) in [(0, dial.left + 110 * k), (1, dial.right - 110 * k)]) {
      final center = Offset(cx, face.bottom - 120 * k);
      c.drawCircle(center, 70 * k, Paint()..color = const Color(0xFF3A2A20));
      c.drawCircle(center, 58 * k, Paint()..color = const Color(0xFF5A4636));
      final a = (i == 0 ? t * .8 : -t * .5);
      c.drawLine(center, center + Offset(math.cos(a), math.sin(a)) * 50 * k,
          Paint()
            ..color = const Color(0xFFE9DCC3)
            ..strokeWidth = 8 * k
            ..strokeCap = StrokeCap.round);
    }
    // Feet.
    for (final x in [body.left + 120 * k, body.right - 220 * k]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, body.bottom, 100 * k, 34 * k), Radius.circular(10 * k)),
          Paint()..color = const Color(0xFF3A2A20));
    }
    _progress(c, Offset(s.width / 2, top + bh + 160 * k), 820 * k, k, t);
  }

  // ------------------------------------------------------------------ looks

  void _vinyl(Canvas c, Size s, double k, double t, double level) {
    final th = theme;
    final top = (s.height - 1120 * k) / 2 - 20 * k;
    final center = Offset(s.width / 2, top + 380 * k);
    final bar = Paint()
      ..color = th.accent
      ..strokeWidth = 11 * k
      ..strokeCap = StrokeCap.round;
    const n = 44;
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n - math.pi / 2;
      final len = (28 + 62 * _act(i, t, level)) * k;
      final dir = Offset(math.cos(a), math.sin(a));
      c.drawLine(center + dir * (318 * k), center + dir * (318 * k + len), bar);
    }
    c.drawCircle(center, 270 * k, Paint()..color = th.surface);
    c.drawCircle(
        center,
        270 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8 * k
          ..color = th.accent);
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5 * k
      ..color = th.muted.withValues(alpha: .35);
    c.drawCircle(center, 228 * k, groove);
    c.drawCircle(center, 186 * k, groove);
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(t * 2 * math.pi / 9);
    _cover(c, Rect.fromCircle(center: Offset.zero, radius: 128 * k), circle: true);
    c.restore();
    _titles(c, s, top + 790 * k, 80 * k, 54 * k);
    _progress(c, Offset(s.width / 2, top + 1040 * k), 740 * k, k, t);
  }

  void _wave(Canvas c, Size s, double k, double t, double level) {
    final th = theme;
    final top = (s.height - 1170 * k) / 2 - 20 * k;
    final side = 620 * k;
    _cover(c, Rect.fromLTWH((s.width - side) / 2, top, side, side), radius: th.cardRadius * 2.6 * k);
    _titles(c, s, top + side + 50 * k, 76 * k, 50 * k);
    const n = 34;
    final bw = 11 * k, gap = 12 * k;
    final total = n * bw + (n - 1) * gap;
    final base = top + 1060 * k;
    final p = Paint()..color = th.accent;
    for (var i = 0; i < n; i++) {
      final x = (s.width - total) / 2 + i * (bw + gap);
      final hh = 150 * k * _act(i, t, level);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, base - hh, bw, hh), Radius.circular(bw / 2)), p);
    }
    _progress(c, Offset(s.width / 2, top + 1110 * k), 780 * k, k, t);
  }

  void _title(Canvas c, Size s, double k, double t, double level) {
    final th = theme;
    final pad = 96 * k;
    var y = s.height * 0.1;
    y += _text(c, 'يُعزف الآن', Offset(s.width - pad, y), 40 * k, th.accent, FontWeight.w700, s.width - 2 * pad,
            align: TextAlign.right) +
        24 * k;
    y += _text(c, title, Offset(s.width - pad, y), 168 * k, th.text, FontWeight.w700, s.width - 2 * pad,
            align: TextAlign.right, maxLines: 3, height: 1.15) +
        20 * k;
    _text(c, singer, Offset(s.width - pad, y), 80 * k, th.accent, FontWeight.w600, s.width - 2 * pad,
        align: TextAlign.right, maxLines: 2);
    // Bottom row: a turning cover at the start (right), beat bars beside it.
    final cy = s.height - 300 * k;
    final center = Offset(s.width - pad - 100 * k, cy);
    c.drawCircle(
        center,
        104 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7 * k
          ..color = th.accent);
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(t * 2 * math.pi / 9);
    _cover(c, Rect.fromCircle(center: Offset.zero, radius: 88 * k), circle: true);
    c.restore();
    const n = 22;
    final right = s.width - pad - 240 * k;
    final bw = 13 * k;
    final gap = ((right - pad) - n * bw) / (n - 1);
    final p = Paint()..color = th.accent;
    for (var i = 0; i < n; i++) {
      final x = pad + i * (bw + gap);
      final hh = 190 * k * _act(i, t, level);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, cy + 100 * k - hh, bw, hh), Radius.circular(bw / 2)), p);
    }
  }

  void _player(Canvas c, Size s, double k, double t, double level) {
    final th = theme;
    final top = (s.height - 1320 * k) / 2 - 20 * k;
    final x0 = (s.width - 900 * k) / 2, x1 = x0 + 900 * k;
    _icon(c, Icons.keyboard_arrow_down_rounded, Offset(x1 - 30 * k, top + 30 * k), 64 * k, th.text);
    _icon(c, Icons.more_vert_rounded, Offset(x0 + 30 * k, top + 30 * k), 56 * k, th.text);
    _text(c, 'يُشغّل الآن', Offset(s.width / 2, top + 10 * k), 36 * k, th.muted, FontWeight.w600, 600 * k,
        align: TextAlign.center);
    final side = 700 * k;
    // The cover breathes a little with the music.
    final grow = 1 + 0.02 * level;
    final cr = Rect.fromCenter(
        center: Offset(s.width / 2, top + 110 * k + side / 2), width: side * grow, height: side * grow);
    _cover(c, cr, radius: th.cardRadius * 2.6 * k);
    final ty = top + 860 * k;
    _text(c, title, Offset(x1, ty), 70 * k, th.text, FontWeight.w700, 760 * k, align: TextAlign.right);
    _text(c, singer, Offset(x1, ty + 92 * k), 46 * k, th.muted, FontWeight.w400, 760 * k, align: TextAlign.right);
    _icon(c, Icons.favorite_rounded, Offset(x0 + 36 * k, ty + 60 * k), 76 * k, th.accent);
    _progress(c, Offset(s.width / 2, top + 1060 * k), 900 * k, k, t);
    final cy = top + 1230 * k;
    _icon(c, Icons.shuffle_rounded, Offset(x0 + 30 * k, cy), 60 * k, th.muted);
    _icon(c, Icons.skip_previous_rounded, Offset(x0 + 230 * k, cy), 96 * k, th.text);
    c.drawCircle(Offset(s.width / 2, cy), 100 * k, Paint()..color = th.accent);
    _icon(c, Icons.pause_rounded, Offset(s.width / 2, cy), 96 * k, th.onAccent);
    _icon(c, Icons.skip_next_rounded, Offset(x1 - 230 * k, cy), 96 * k, th.text);
    _icon(c, Icons.repeat_rounded, Offset(x1 - 30 * k, cy), 60 * k, th.muted);
  }

  // ------------------------------------------------------- car-screen looks

  /// Hue (degrees) and saturation (0–1) everything in the car looks is
  /// derived from: the picture's colour, or the theme's with the logo.
  (double, double) get _hs {
    final base = (useLogo || cover == null) ? theme.accent : (artColor ?? theme.accent);
    final hsl = HSLColor.fromColor(base);
    return (hsl.hue, hsl.saturation);
  }

  Color _hsl(double h, double s, double l, [double a = 1]) =>
      HSLColor.fromAHSL(a, h % 360, s.clamp(0.0, 1.0), l.clamp(0.0, 1.0)).toColor();

  /// The song picture (or the logo on a gradient) filling [r].
  void _carCover(Canvas c, Rect r, {double radius = 0, bool logoHigh = false}) {
    final (h, s) = _hs;
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));
    if (!useLogo && cover != null) {
      paintImage(canvas: c, rect: r, image: cover!, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    } else {
      c.drawRect(
          r,
          Paint()
            ..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [_hsl(h, s, .46), _hsl(h, s * .6, .18)]));
      final side = r.shortestSide * (logoHigh ? .56 : .6);
      final top = logoHigh ? r.top + r.height * .12 : r.center.dy - side / 2;
      _logoMark(c, Offset(r.center.dx - side / 2, top), side, _hsl(h, s + .1, .86), stroke: 7);
    }
    c.restore();
  }

  void _logoMark(Canvas c, Offset topLeft, double side, Color color, {double stroke = 10}) {
    c.save();
    c.translate(topLeft.dx, topLeft.dy);
    c.scale(side / 100);
    c.drawPath(
        MijIconPainter.markPath(),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    c.restore();
  }

  /// The picture, very soft, filling the frame (made once, then reused).
  void _softBackground(Canvas c, Size size, double dim) {
    final (h, s) = _hs;
    c.drawRect(Offset.zero & size, Paint()..color = _hsl(h, s * .35, .07));
    if (_blurred == null) {
      const sw = 40.0;
      final sh = (sw * size.height / size.width).roundToDouble().clamp(10.0, 120.0);
      final rec = ui.PictureRecorder();
      final pc = Canvas(rec);
      pc.saveLayer(Rect.fromLTWH(0, 0, sw, sh), Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5));
      _carCover(pc, Rect.fromLTWH(-sw * .15, -sh * .15, sw * 1.3, sh * 1.3));
      pc.restore();
      final pic = rec.endRecording();
      _blurred = pic.toImageSync(sw.toInt(), sh.toInt());
      pic.dispose();
    }
    paintImage(canvas: c, rect: Offset.zero & size, image: _blurred!, fit: BoxFit.fill, filterQuality: FilterQuality.high);
    c.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: dim));
  }

  /// Android Auto's media card: the picture fills a rounded card under a
  /// tinted shade; logo, title, a wavy progress line and a pill button.
  void _auto(Canvas c, Size size, double t, double level) {
    final (h, s) = _hs;
    final w = size.width, hh = size.height;
    _softBackground(c, size, .5);
    final cw = math.min(w * .89, hh * .88 / 1.33);
    final ch = cw * 1.33;
    final u = cw / 100;
    final card = Rect.fromCenter(center: Offset(w / 2, hh / 2), width: cw, height: ch);
    final rr = RRect.fromRectAndRadius(card, Radius.circular(6.5 * u));
    c.drawShadow(Path()..addRRect(rr), Colors.black, 5 * u, false);
    c.save();
    c.clipRRect(rr);
    _carCover(c, card, logoHigh: true);
    c.drawRect(
        card,
        Paint()
          ..shader = ui.Gradient.linear(card.bottomCenter, card.topCenter, [
            _hsl(h, s * .5, .09, .94),
            _hsl(h, s * .45, .12, .6),
            _hsl(h, s * .4, .2, .12),
          ], [
            0,
            .42,
            1
          ]));
    c.restore();
    final pad = 6 * u;
    final left = card.left + pad, right = card.right - pad;
    final light = _hsl(h, math.min(.9, s), .86);
    // Top: tinted logo (left) and page dots (right).
    _logoMark(c, Offset(left, card.top + pad), 10 * u, _hsl(h, s + .1, .8));
    for (var i = 0; i < 3; i++) {
      c.drawCircle(Offset(right - 1.2 * u - i * 4 * u, card.top + pad + 5 * u), 1.2 * u,
          Paint()..color = Colors.white.withValues(alpha: i == 2 ? 1 : .45));
    }
    // Bottom, upwards: buttons, wavy progress, singer, title.
    final rowH = 17 * u;
    final rowTop = card.bottom - pad - rowH;
    final pill = RRect.fromRectAndRadius(Rect.fromLTWH(left, rowTop, 46 * u, rowH), Radius.circular(rowH / 2));
    c.drawRRect(pill, Paint()..color = light);
    _icon(c, Icons.pause_rounded, pill.center, 10 * u, _hsl(h, .45, .14));
    _icon(c, Icons.replay_10_rounded, Offset(left + 46 * u + 6 * u + 7.5 * u, rowTop + rowH / 2), 11 * u, Colors.white);
    _icon(c, Icons.forward_10_rounded, Offset(left + 46 * u + 12 * u + 22.5 * u, rowTop + rowH / 2), 11 * u,
        Colors.white);
    final waveY = rowTop - 3.5 * u - 2.2 * u;
    final f = durationSec <= 0 ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    final width = right - left;
    final sw = math.max(2.0, 1.1 * u);
    final played = math.max(width * .06, width * (.08 + .84 * f));
    final amp = 1.6 * u * (.75 + .25 * level), wl = 5.5 * u;
    final wave = Path()..moveTo(left, waveY + amp * math.sin(-t * 6));
    for (var x = 2.0; x <= played; x += 2) {
      wave.lineTo(left + x, waveY + amp * math.sin(2 * math.pi * x / wl - t * 6));
    }
    c.drawPath(
        wave,
        Paint()
          ..color = light
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    c.drawLine(
        Offset(left + played + sw * 2.5, waveY),
        Offset(right - sw * 1.6, waveY),
        Paint()
          ..color = Colors.white.withValues(alpha: .45)
          ..strokeWidth = sw * .8
          ..strokeCap = StrokeCap.round);
    c.drawCircle(Offset(right - sw * .9, waveY), sw * .9, Paint()..color = light);
    final singerTop = waveY - 3.5 * u - 2.2 * u - 7.2 * u * 1.25;
    _text(c, singer, Offset(right, singerTop), 7.2 * u, Colors.white.withValues(alpha: .92), FontWeight.w400, width,
        align: TextAlign.right, height: 1.25);
    final titleH = _layout(title, 8.6 * u, Colors.white, FontWeight.w600, width, TextDirection.rtl, TextAlign.right, 2,
            1.25)
        .height;
    _text(c, title, Offset(right, singerTop - 1.2 * u - titleH), 8.6 * u, Colors.white, FontWeight.w600, width,
        align: TextAlign.right, maxLines: 2, height: 1.25);
  }

  /// CarPlay's Now Playing: the picture soft behind everything, the cover,
  /// white title and controls. Wide frames get the car's side dock too.
  void _carplay(Canvas c, Size size, double t, double level) {
    final (h, s) = _hs;
    final w = size.width, hh = size.height;
    final accent = _hsl(h, s + .05, .66);
    final muted = Colors.white.withValues(alpha: .64);
    final f = durationSec <= 0 ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    String clock(int x) => '${x ~/ 60}:${(x % 60).toString().padLeft(2, '0')}';
    final now = startSec + t.floor();
    final end = startSec + durationSec;

    void bar(double left, double right, double y, double thick, double timeSize) {
      final r = RRect.fromRectAndRadius(Rect.fromLTRB(left, y, right, y + thick), Radius.circular(thick / 2));
      c.drawRRect(r, Paint()..color = Colors.white.withValues(alpha: .25));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left, y, (right - left) * f, thick), Radius.circular(thick / 2)),
          Paint()..color = Colors.white);
      _text(c, clock(now), Offset(left, y + thick + timeSize * .5), timeSize, muted, FontWeight.w400, 300,
          align: TextAlign.left, dir: TextDirection.ltr);
      _text(c, '-${clock(math.max(0, end - now))}', Offset(right, y + thick + timeSize * .5), timeSize, muted,
          FontWeight.w400, 300,
          align: TextAlign.right, dir: TextDirection.ltr);
    }

    if (w / hh > 1.3) {
      // Landscape, like the car's own screen: dock on the right (RTL).
      c.drawRect(Offset.zero & size, Paint()..color = Colors.black);
      final u = hh / 100;
      final dockW = 19 * u;
      c.save();
      c.clipRect(Rect.fromLTWH(0, 0, w - dockW, hh));
      _softBackground(c, Size(w - dockW, hh), .5);
      c.restore();
      c.drawRect(Rect.fromLTWH(w - dockW, 0, dockW, hh), Paint()..color = const Color(0xFF111113));
      final dx = w - dockW / 2;
      final hm = DateTime.now();
      _text(c, '${hm.hour}:${hm.minute.toString().padLeft(2, '0')}', Offset(dx, 6 * u), 5.4 * u, Colors.white,
          FontWeight.w600, dockW,
          dir: TextDirection.ltr);
      final tile = 12 * u;
      var ty = hh / 2 - (4 * tile + 3 * 3.5 * u) / 2;
      for (final icon in [Icons.place_outlined, Icons.call_outlined, null, Icons.grid_view_rounded]) {
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(dx - tile / 2, ty, tile, tile), Radius.circular(3 * u));
        if (icon == null) {
          c.drawRRect(
              r,
              Paint()
                ..shader = ui.Gradient.linear(r.outerRect.topLeft, r.outerRect.bottomRight,
                    [_hsl(h, s, .46), _hsl(h, s * .6, .18)]));
          _logoMark(c, Offset(dx - 4.5 * u, ty + 1.5 * u), 9 * u, Colors.white, stroke: 9);
        } else {
          c.drawRRect(r, Paint()..color = const Color(0xFF3A3A3C));
          _icon(c, icon, Offset(dx, ty + tile / 2), 7 * u, Colors.white);
        }
        ty += tile + 3.5 * u;
      }
      c.drawCircle(Offset(dx, hh - 9 * u), 3 * u,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .5 * u
            ..color = Colors.white54);
      final art = 62 * u;
      final artRect = Rect.fromLTWH(w - dockW - 9 * u - art, (hh - art) / 2, art, art);
      final rr = RRect.fromRectAndRadius(artRect, Radius.circular(3 * u));
      c.drawShadow(Path()..addRRect(rr), Colors.black, 3 * u, false);
      _carCover(c, artRect, radius: 3 * u);
      final left = 9 * u, right = artRect.left - 9 * u;
      final top = artRect.top + 3 * u;
      _logoMark(c, Offset(left, top), 9 * u, accent);
      final th = _text(c, title, Offset(right, top), 8 * u, Colors.white, FontWeight.w700, right - left - 12 * u,
          align: TextAlign.right, height: 1.25);
      _text(c, singer, Offset(right, top + th + u), 6 * u, muted, FontWeight.w400, right - left - 12 * u,
          align: TextAlign.right);
      bar(left, right, artRect.center.dy + 2 * u, 1.6 * u, 4.2 * u);
      final cy = artRect.bottom - 8 * u;
      final span = right - left - 4 * u;
      final xs = [for (var i = 0; i < 5; i++) left + 2 * u + span * i / 4];
      _icon(c, Icons.shuffle_rounded, Offset(xs[0], cy), 7 * u, Colors.white);
      _icon(c, Icons.skip_previous_rounded, Offset(xs[1], cy), 15 * u, Colors.white);
      _icon(c, Icons.pause_rounded, Offset(xs[2], cy), 19 * u, Colors.white);
      _icon(c, Icons.skip_next_rounded, Offset(xs[3], cy), 15 * u, Colors.white);
      _icon(c, Icons.favorite_rounded, Offset(xs[4], cy), 7 * u, accent);
      return;
    }

    // Portrait and square.
    _softBackground(c, size, .45);
    c.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, Offset(0, hh),
              [Colors.black.withValues(alpha: .15), Colors.black.withValues(alpha: .55)]));
    final u = math.min(w, hh * .5625) / 100;
    final left = w * .12, right = w - w * .12;
    final art = 76 * u;
    final titleH = 6.8 * u * 1.25 + u + 5.2 * u * 1.3;
    final sizes = [8 * u, art, titleH, 1.4 * u + 1.6 * u + 3.4 * u * 1.3, 16 * u, 6 * u];
    final avail = hh - 21 * u;
    final gap = math.max(0.0, (avail - sizes.reduce((a, b) => a + b)) / (sizes.length - 1));
    var y = 11 * u;
    // Header: logo left, "now playing" right.
    _logoMark(c, Offset(left, y), 8 * u, accent);
    _text(c, 'يُشغّل الآن', Offset(right, y + 1.2 * u), 4 * u, Colors.white.withValues(alpha: .7), FontWeight.w400,
        right - left,
        align: TextAlign.right);
    y += sizes[0] + gap;
    final grow = 1 + .015 * level;
    final artRect = Rect.fromCenter(center: Offset(w / 2, y + art / 2), width: art * grow, height: art * grow);
    final rr = RRect.fromRectAndRadius(artRect, Radius.circular(3.5 * u));
    c.drawShadow(Path()..addRRect(rr), Colors.black, 4 * u, false);
    _carCover(c, artRect, radius: 3.5 * u);
    y += art + gap;
    final th = _text(c, title, Offset(right, y), 6.8 * u, Colors.white, FontWeight.w700, right - left,
        align: TextAlign.right, height: 1.25);
    _text(c, singer, Offset(right, y + th + u), 5.2 * u, muted, FontWeight.w400, right - left, align: TextAlign.right);
    y += titleH + gap;
    bar(left, right, y, 1.4 * u, 3.4 * u);
    y += sizes[3] + gap;
    final cy = y + 8 * u;
    _icon(c, Icons.skip_previous_rounded, Offset(w / 2 - 26 * u, cy), 14 * u, Colors.white);
    _icon(c, Icons.pause_rounded, Offset(w / 2, cy), 18 * u, Colors.white);
    _icon(c, Icons.skip_next_rounded, Offset(w / 2 + 26 * u, cy), 14 * u, Colors.white);
    y += sizes[4] + gap;
    final by = y + 3 * u;
    _icon(c, Icons.shuffle_rounded, Offset(left + 4 * u, by), 6.5 * u, Colors.white.withValues(alpha: .75));
    _icon(c, Icons.favorite_rounded, Offset(w / 2, by), 6.5 * u, accent);
    _icon(c, Icons.format_list_bulleted_rounded, Offset(right - 4 * u, by), 6.5 * u,
        Colors.white.withValues(alpha: .75));
  }

  // ------------------------------------------------------------------ pieces

  void _titles(Canvas c, Size s, double y, double big, double small) {
    final width = s.width * 0.86;
    final h1 = _text(c, title, Offset(s.width / 2, y), big, theme.text, FontWeight.w700, width, align: TextAlign.center);
    _text(c, singer, Offset(s.width / 2, y + h1 + 12 * big / 80), small, theme.accent, FontWeight.w600, width,
        align: TextAlign.center);
  }

  void _progress(Canvas c, Offset center, double width, double k, double t) {
    final th = theme;
    final f = durationSec <= 0 ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    final r = Rect.fromLTWH(center.dx - width / 2, center.dy, width, 10 * k);
    c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(5 * k)), Paint()..color = th.muted.withValues(alpha: .3));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(r.left, r.top, r.width * f, r.height), Radius.circular(5 * k)),
        Paint()..color = th.accent);
    String clock(int x) => '${x ~/ 60}:${(x % 60).toString().padLeft(2, '0')}';
    final now = startSec + t.floor();
    // Times read left to right, like the bar.
    _text(c, clock(now), Offset(r.left, r.bottom + 16 * k), 30 * k, th.muted, FontWeight.w400, 200 * k,
        align: TextAlign.left, dir: TextDirection.ltr);
    _text(c, clock(startSec + durationSec), Offset(r.right, r.bottom + 16 * k), 30 * k, th.muted, FontWeight.w400,
        200 * k,
        align: TextAlign.right, dir: TextDirection.ltr);
  }

  void _cover(Canvas c, Rect r, {bool circle = false, double radius = 0}) {
    final th = theme;
    c.save();
    final clip = circle ? (Path()..addOval(r)) : (Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(radius))));
    c.clipPath(clip);
    final img = useLogo ? null : cover;
    if (useLogo) {
      c.drawRect(r, Paint()..color = th.accent);
      final inset = circle ? .2 : .12;
      final side = r.width * (1 - 2 * inset);
      c.save();
      c.translate(r.left + r.width * inset, r.top + r.height * inset);
      c.scale(side / 100);
      c.drawPath(
          MijIconPainter.markPath(),
          Paint()
            ..color = th.onAccent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
      c.restore();
    } else if (img != null) {
      paintImage(canvas: c, rect: r, image: img, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    } else {
      c.drawRect(r, Paint()..color = th.accent);
      c.drawCircle(
          r.topRight + Offset(-r.width * .2, r.height * .15),
          r.width * .45,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r.width * .012
            ..color = th.onAccent.withValues(alpha: .18));
      c.drawCircle(r.bottomLeft + Offset(r.width * .18, -r.height * .12), r.width * .3,
          Paint()..color = th.onAccent.withValues(alpha: .1));
      _icon(c, Icons.music_note_rounded, r.center, r.width * .42, th.onAccent);
    }
    c.restore();
  }

  /// The MijWiz logo and name under the look. Always drawn: videos made in
  /// MijWiz carry its mark.
  void _mark(Canvas c, Size s, double k, {bool pill = false}) {
    final th = theme;
    paintMijLockup(c, Offset(s.width / 2, s.height - 70 * k), 46 * k,
        accent: th.accent, onAccent: th.onAccent, text: pill ? Colors.white : th.text.withValues(alpha: .9),
        fontFamily: fontFamily, pill: pill);
  }

  void _icon(Canvas c, IconData icon, Offset center, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
  }

  TextPainter _layout(String text, double size, Color color, FontWeight weight, double maxWidth, TextDirection dir,
      TextAlign align, int maxLines, double height) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: fontFamily, fontSize: size, color: color, fontWeight: weight, height: height),
      ),
      textDirection: dir,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: '…',
      textWidthBasis: TextWidthBasis.longestLine,
    )..layout(maxWidth: maxWidth);
  }

  /// Draws text anchored at [at]: its right edge (right), centre (center) or
  /// left edge (left); returns its height.
  double _text(Canvas c, String text, Offset at, double size, Color color, FontWeight weight, double maxWidth,
      {TextAlign align = TextAlign.center,
      TextDirection dir = TextDirection.rtl,
      int maxLines = 1,
      double height = 1.3}) {
    final tp = _layout(text, size, color, weight, maxWidth, dir, align, maxLines, height);
    final x = switch (align) {
      TextAlign.right => at.dx - tp.width,
      TextAlign.left => at.dx,
      _ => at.dx - tp.width / 2,
    };
    tp.paint(c, Offset(x, at.dy));
    return tp.height;
  }
}

/// Paints a [VideoScene] in a widget (the live preview).
class VideoScenePainter extends CustomPainter {
  VideoScenePainter(this.scene, this.time) : super(repaint: time);

  final VideoScene scene;
  final ValueNotifier<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    scene.paint(canvas, size, t, VideoScene.syntheticLevel(t));
  }

  @override
  bool shouldRepaint(covariant VideoScenePainter old) => old.scene != scene;
}

/// Arabic-Indic digits for counts on screen («٣ من ٥»).
String arabicDigits(int n) => n.toString().split('').map((d) => '٠١٢٣٤٥٦٧٨٩'[int.parse(d)]).join();

/// «تحدي أغاني»: several «احزر الأغنية» rounds in one video, one after the
/// other, then a screen asking how many you got, with all the answers.
class QuizChallengeScene extends VideoScene {
  QuizChallengeScene({
    required this.rounds,
    required this.roundSec,
    required super.theme,
    super.fontFamily,
    this.answers = const [],
  }) : super(
          look: VideoLook.quiz,
          title: '',
          singer: '',
          startSec: 0,
          durationSec: rounds.length * roundSec + outroSec,
        );

  static const outroSec = 5;

  /// One «احزر الأغنية» scene per song, each [roundSec] long.
  final List<VideoScene> rounds;
  final int roundSec;

  /// «title — singer» for each round, shown on the last screen.
  final List<String> answers;

  @override
  void paint(Canvas c, Size size, double t, double level) {
    if (size.width < 8 || size.height < 8) return;
    final i = t ~/ roundSec;
    if (i < rounds.length) {
      rounds[i].paint(c, size, t - i * roundSec, level);
      return;
    }
    _outro(c, size, t - rounds.length * roundSec);
  }

  void _outro(Canvas c, Size size, double t) {
    final th = theme;
    c.drawRect(Offset.zero & size, Paint()..color = th.bg);
    MotifPainter(th, cover: true).paint(c, size);
    final k = math.min(size.width / 1080, size.height / 1640);
    final cx = size.width / 2;
    final a = (t / .5).clamp(0.0, 1.0);
    final n = rounds.length;
    var y = (size.height - (420 + 70 * answers.length) * k) / 2;
    final pill = Rect.fromCenter(center: Offset(cx, y + 60 * k), width: 860 * k, height: 120 * k);
    c.drawRRect(RRect.fromRectAndRadius(pill, Radius.circular(60 * k)), Paint()..color = th.accent.withValues(alpha: a));
    _text(c, 'كم وحدة عرفت من ${arabicDigits(n)}؟', Offset(cx, pill.top + 20 * k), 62 * k,
        th.onAccent.withValues(alpha: a), FontWeight.w800, 820 * k);
    y = pill.bottom + 30 * k;
    y += _text(c, 'اكتب علامتك بالتعليقات 👇', Offset(cx, y), 42 * k, th.text.withValues(alpha: a), FontWeight.w700, 960 * k);
    y += 40 * k;
    for (var i = 0; i < answers.length; i++) {
      final show = ((t - .4 - i * .25) / .3).clamp(0.0, 1.0);
      _text(c, '${arabicDigits(i + 1)}. ${answers[i]}', Offset(cx, y), 38 * k, th.muted.withValues(alpha: show),
          FontWeight.w600, 960 * k);
      y += 70 * k;
    }
    _mark(c, size, k);
  }
}

