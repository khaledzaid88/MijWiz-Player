import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../theme/backdrop.dart';
import '../theme/themes.dart';
import '../ui/widgets/mij_logo.dart';

/// The picture posts the studio makes.
enum PostKind { songCard, top5, carousel }

/// Sizes for picture posts.
enum PostShape { post, square, story }

extension PostShapeInfo on PostShape {
  int get width => 1080;
  int get height => switch (this) {
        PostShape.post => 1350,
        PostShape.square => 1080,
        PostShape.story => 1920,
      };
  String get ratio => switch (this) {
        PostShape.post => '4:5',
        PostShape.square => '1:1',
        PostShape.story => '9:16',
      };
  double get aspect => width / height;
}

/// One picture (a slide of a carousel, or a single post).
class PostSlide {
  const PostSlide({
    required this.kind,
    this.song,
    this.songs = const [],
    this.heading,
    this.sub,
    this.index,
    this.total,
  });

  final PostKind kind;

  /// The song of a song card / a carousel slide.
  final Song? song;

  /// The list of a top-5 picture.
  final List<Song> songs;

  /// Big text (a carousel's first slide, the top-5 title).
  final String? heading;
  final String? sub;

  /// For carousel slides: "3 / 8".
  final int? index;
  final int? total;
}

/// Paints a [PostSlide] on a canvas of any size (the 1080-wide layouts are
/// scaled with k).
class PostPainter {
  PostPainter({
    required this.theme,
    required this.images,
    this.backdrop,
    this.showMark = true,
    this.fontFamily,
  });

  final MijTheme theme;

  /// Pictures by song id (and 'cover' for a carousel's first slide).
  final Map<String, ui.Image> images;
  final ui.Image? backdrop;
  final bool showMark;
  final String? fontFamily;

  void paint(Canvas c, Size size, PostSlide slide) {
    if (size.width < 8 || size.height < 8) return;
    final k = size.width / 1080;
    _background(c, size);
    switch (slide.kind) {
      case PostKind.songCard:
        _songCard(c, size, k, slide);
      case PostKind.top5:
        _top5(c, size, k, slide);
      case PostKind.carousel:
        if (slide.song == null) {
          _carouselCover(c, size, k, slide);
        } else {
          _songCard(c, size, k, slide);
        }
    }
    if (showMark) _mark(c, size, k);
  }

  void _background(Canvas c, Size size) {
    final img = backdrop;
    if (img != null) {
      paintImage(canvas: c, rect: Offset.zero & size, image: img, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
      c.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height),
                [Colors.black.withValues(alpha: .3), Colors.black.withValues(alpha: .6)]));
      return;
    }
    c.drawRect(Offset.zero & size, Paint()..color = theme.bg);
    MotifPainter(theme, cover: true).paint(c, size);
  }

  Color get _text => backdrop != null ? Colors.white : theme.text;
  Color get _muted => backdrop != null ? Colors.white.withValues(alpha: .75) : theme.muted;

  void _songCard(Canvas c, Size s, double k, PostSlide slide) {
    final song = slide.song!;
    final tall = s.height / s.width > 1.5;
    final side = math.min(s.width * .72, s.height * (tall ? .42 : .5));
    final top = tall ? s.height * .2 : (s.height - side - 330 * k) / 2;
    final r = Rect.fromLTWH((s.width - side) / 2, top, side, side);
    c.drawRRect(RRect.fromRectAndRadius(r.shift(Offset(0, 16 * k)), Radius.circular(36 * k)),
        Paint()..color = Colors.black.withValues(alpha: .35));
    _picture(c, r, song.id, radius: 36 * k);
    var y = r.bottom + 50 * k;
    if (slide.index != null) {
      _textAt(c, '${slide.index} / ${slide.total}', Offset(s.width / 2, top - 90 * k), 34 * k, theme.accent, FontWeight.w800,
          400 * k);
    }
    y += _textAt(c, song.title, Offset(s.width / 2, y), 70 * k, _text, FontWeight.w800, s.width * .84, maxLines: 2) +
        14 * k;
    _textAt(c, song.singer, Offset(s.width / 2, y), 46 * k, theme.accent, FontWeight.w700, s.width * .84);
    if (tall && slide.heading != null) {
      _textAt(c, slide.heading!, Offset(s.width / 2, s.height * .1), 44 * k, _muted, FontWeight.w700, s.width * .84);
    }
  }

  void _top5(Canvas c, Size s, double k, PostSlide slide) {
    final pad = 80 * k;
    var y = s.height / s.width > 1.5 ? s.height * .12 : 90 * k;
    y += _textAt(c, slide.heading ?? 'أكثر 5 سمعتهم', Offset(s.width - pad, y), 72 * k, _text, FontWeight.w800,
            s.width - 2 * pad,
            align: TextAlign.right, maxLines: 2) +
        8 * k;
    if (slide.sub != null) {
      y += _textAt(c, slide.sub!, Offset(s.width - pad, y), 36 * k, theme.accent, FontWeight.w700, s.width - 2 * pad,
          align: TextAlign.right);
    }
    y += 50 * k;
    final rows = slide.songs.take(5).toList();
    final avail = s.height - y - 160 * k;
    final rowH = math.min(190 * k, avail / math.max(1, rows.length));
    for (var i = 0; i < rows.length; i++) {
      final song = rows[i];
      final ry = y + i * rowH;
      final card = Rect.fromLTWH(pad, ry, s.width - 2 * pad, rowH - 22 * k);
      c.drawRRect(RRect.fromRectAndRadius(card, Radius.circular(28 * k)),
          Paint()..color = (backdrop != null ? Colors.black : theme.surface).withValues(alpha: backdrop != null ? .35 : 1));
      final pic = card.height - 30 * k;
      final pr = Rect.fromLTWH(card.right - 15 * k - pic, card.top + 15 * k, pic, pic);
      _picture(c, pr, song.id, radius: 18 * k);
      _textAt(c, '${i + 1}', Offset(card.left + 60 * k, card.center.dy - 50 * k), 80 * k, theme.accent, FontWeight.w900,
          120 * k);
      final tx = pr.left - 30 * k;
      final tw = tx - card.left - 130 * k;
      _textAt(c, song.title, Offset(tx, card.center.dy - 50 * k), 46 * k, _text, FontWeight.w800, tw, align: TextAlign.right);
      _textAt(c, song.singer, Offset(tx, card.center.dy + 8 * k), 34 * k, _muted, FontWeight.w600, tw, align: TextAlign.right);
    }
  }

  void _carouselCover(Canvas c, Size s, double k, PostSlide slide) {
    final side = math.min(s.width * .78, s.height * .5);
    final top = (s.height - side - 360 * k) / 2;
    final r = Rect.fromLTWH((s.width - side) / 2, top, side, side);
    // A stack of cards behind, like a carousel.
    for (var i = 2; i >= 1; i--) {
      final back = r.shift(Offset(-30.0 * i * k, 26.0 * i * k));
      c.drawRRect(RRect.fromRectAndRadius(back, Radius.circular(36 * k)),
          Paint()..color = theme.accent.withValues(alpha: .25 * (3 - i)));
    }
    _picture(c, r, 'cover', radius: 36 * k);
    var y = r.bottom + 70 * k;
    y += _textAt(c, slide.heading ?? '', Offset(s.width / 2, y), 74 * k, _text, FontWeight.w800, s.width * .84, maxLines: 2) +
        12 * k;
    if (slide.sub != null) {
      y += _textAt(c, slide.sub!, Offset(s.width / 2, y), 44 * k, theme.accent, FontWeight.w700, s.width * .84) + 30 * k;
    }
    _textAt(c, 'اسحب ←', Offset(s.width / 2, y), 34 * k, _muted, FontWeight.w600, 400 * k);
  }

  /// The song's picture (or the MijWiz mark on the accent colour).
  void _picture(Canvas c, Rect r, String id, {double radius = 0}) {
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));
    final img = images[id];
    if (img != null) {
      paintImage(canvas: c, rect: r, image: img, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    } else {
      c.drawRect(r, Paint()..color = theme.accent);
      final side = r.width * .7;
      c.save();
      c.translate(r.left + (r.width - side) / 2, r.top + (r.height - side) / 2);
      c.scale(side / 100);
      c.drawPath(
          MijIconPainter.markPath(),
          Paint()
            ..color = theme.onAccent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
      c.restore();
    }
    c.restore();
  }

  void _mark(Canvas c, Size s, double k) {
    final tp = _layout('MijWiz', 34 * k, _text.withValues(alpha: .85), FontWeight.w800, 400 * k, TextDirection.ltr,
        TextAlign.left, 1);
    final y = s.height - 80 * k;
    final bars = 3 * 8 * k + 2 * 5 * k;
    final total = tp.width + 14 * k + bars;
    final x = (s.width - total) / 2;
    tp.paint(c, Offset(x, y - tp.height / 2));
    var bx = x + tp.width + 14 * k;
    final p = Paint()..color = theme.accent;
    for (final hh in [20.0, 30.0, 15.0]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bx, y + 14 * k - hh * k, 8 * k, hh * k), Radius.circular(2 * k)), p);
      bx += 13 * k;
    }
  }

  TextPainter _layout(String text, double size, Color color, FontWeight weight, double maxWidth, TextDirection dir,
      TextAlign align, int maxLines) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: fontFamily, fontSize: size, color: color, fontWeight: weight, height: 1.3),
      ),
      textDirection: dir,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: '…',
      textWidthBasis: TextWidthBasis.longestLine,
    )..layout(maxWidth: maxWidth);
  }

  /// Text anchored at its right edge (right) or centre; returns its height.
  double _textAt(Canvas c, String text, Offset at, double size, Color color, FontWeight weight, double maxWidth,
      {TextAlign align = TextAlign.center, int maxLines = 1}) {
    final tp = _layout(text, size, color, weight, maxWidth, TextDirection.rtl, align, maxLines);
    final x = align == TextAlign.right ? at.dx - tp.width : at.dx - tp.width / 2;
    tp.paint(c, Offset(x, at.dy));
    return tp.height;
  }
}

/// Paints one slide in a widget (the preview).
class PostSlidePainter extends CustomPainter {
  PostSlidePainter(this.painter, this.slide);

  final PostPainter painter;
  final PostSlide slide;

  @override
  void paint(Canvas canvas, Size size) => painter.paint(canvas, size, slide);

  @override
  bool shouldRepaint(covariant PostSlidePainter old) => true;
}
