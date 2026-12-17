import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/backdrop.dart';
import '../theme/themes.dart';
import '../ui/widgets/mij_logo.dart';

enum VideoLook { vinyl, wave, title, player, auto, carplay }

extension VideoLookName on VideoLook {
  String get label => switch (this) {
        VideoLook.vinyl => 'أسطوانة',
        VideoLook.wave => 'موجة',
        VideoLook.title => 'عنوان كبير',
        VideoLook.player => 'مشغّل',
        VideoLook.auto => 'أندرويد أوتو',
        VideoLook.carplay => 'كار بلاي',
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
  });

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

  static final List<(double, double, double, double)> _flakes = () {
    final r = math.Random(3);
    return List.generate(26, (_) => (r.nextDouble(), 2.0 + r.nextInt(3), r.nextDouble(), 0.6 + r.nextDouble() * 0.8));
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
    if (look == VideoLook.auto) return _auto(c, size, t, level);
    if (look == VideoLook.carplay) return _carplay(c, size, t, level);
    final w = size.width, h = size.height;
    final th = theme;
    c.drawRect(Offset.zero & size, Paint()..color = th.bg);
    MotifPainter(th, cover: true).paint(c, size);
    if (th.id == 'holiday') _snow(c, size, t);
    // Each look is laid out for a block 1080 wide; k fits it (and the name
    // under it) into this frame.
    final block = switch (look) {
      VideoLook.vinyl => 1280.0,
      VideoLook.wave => 1330.0,
      VideoLook.title => 1350.0,
      VideoLook.player => 1500.0,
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
      default:
        break;
    }
    _mark(c, size, k);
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

  void _mark(Canvas c, Size s, double k) {
    final th = theme;
    final y = s.height - 70 * k;
    final tp = _layout('MijWiz', 36 * k, th.text.withValues(alpha: .8), FontWeight.w700, 400 * k, TextDirection.ltr,
        TextAlign.left, 1, 1.2);
    final bars = 3 * 8 * k + 2 * 5 * k;
    final total = tp.width + 14 * k + bars;
    final x = (s.width - total) / 2;
    tp.paint(c, Offset(x, y - tp.height / 2));
    final p = Paint()..color = th.accent;
    var bx = x + tp.width + 14 * k;
    for (final hh in [20.0, 30.0, 15.0]) {
      c.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(bx, y + 14 * k - hh * k, 8 * k, hh * k), Radius.circular(2 * k)), p);
      bx += 13 * k;
    }
  }

  void _snow(Canvas c, Size s, double t) {
    final p = Paint()..color = theme.text.withValues(alpha: .45);
    final scale = s.width / 390;
    for (final (x, speed, phase, r) in _flakes) {
      final f = (t / 30 * speed + phase) % 1.0;
      final y = -10 + f * (s.height + 20);
      final dx = math.sin((f + phase) * math.pi * 4) * 6 * scale;
      c.drawCircle(Offset(x * s.width + dx, y), r * 2 * scale, p);
    }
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
