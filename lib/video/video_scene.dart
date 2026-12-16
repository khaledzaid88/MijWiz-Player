import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/backdrop.dart';
import '../theme/themes.dart';
import '../ui/widgets/mij_logo.dart';

enum VideoLook { vinyl, wave, title, player }

extension VideoLookName on VideoLook {
  String get label => switch (this) {
        VideoLook.vinyl => 'أسطوانة',
        VideoLook.wave => 'موجة',
        VideoLook.title => 'عنوان كبير',
        VideoLook.player => 'مشغّل',
      };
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
