import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'themes.dart';

/// Puts every page on the theme's backdrop (its colour and faint line
/// drawings) by wrapping the normal page transition.
class BackdropPageTransitions extends PageTransitionsBuilder {
  const BackdropPageTransitions(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      inner.buildTransitions(route, context, animation, secondaryAnimation, ThemeBackdrop(child: child));
}

/// The theme's background colour with its drawings behind [child].
class ThemeBackdrop extends StatelessWidget {
  const ThemeBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ColoredBox(
      color: t.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(child: CustomPaint(painter: MotifPainter(t))),
          ),
          // Tap ripples of list rows paint here, above the colour.
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
    );
  }
}

/// Each theme's drawings, laid out on a 390 × 844 phone and scaled to the
/// screen's width.
class MotifPainter extends CustomPainter {
  MotifPainter(this.t, {this.cover = false});

  final MijTheme t;

  /// Fill any frame shape (videos): scale to cover it, centred.
  final bool cover;

  static double opacityFor(String id) => switch (id) {
        'calm' => .12,
        'morning' => .16,
        'nineties' => .16,
        'mahragan' => .09,
        'tarab' => .16,
        'oud' => .12,
        'andalus' => .13,
        'dusk' => .14,
        _ => .1,
      };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (cover) {
      final s = math.max(size.width / 390, size.height / 844);
      canvas.translate((size.width - 390 * s) / 2, (size.height - 844 * s) / 2);
      canvas.scale(s);
    } else {
      canvas.scale(size.width / 390);
    }
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = t.accent.withValues(alpha: opacityFor(t.id));
    switch (t.id) {
      case 'calm':
        // A quiet moon, a few stars and slow water.
        canvas.drawCircle(const Offset(300, 120), 38, p);
        canvas.drawArc(Rect.fromCircle(center: const Offset(300, 120), radius: 54), -2.4, 1.6, false, p);
        final dot = Paint()..color = p.color;
        for (final (x, y, r) in const [(70.0, 70.0, 1.8), (160.0, 130.0, 1.4), (40.0, 210.0, 1.6), (210.0, 60.0, 1.2), (360.0, 230.0, 1.5), (120.0, 300.0, 1.2)]) {
          canvas.drawCircle(Offset(x, y), r, dot);
        }
        for (var k = 0; k < 5; k++) {
          final y = 600.0 + k * 38;
          final path = Path()..moveTo(-10, y);
          for (var x = -10.0; x < 410; x += 100) {
            path.quadraticBezierTo(x + 25, y - 8, x + 50, y);
            path.quadraticBezierTo(x + 75, y + 8, x + 100, y);
          }
          canvas.drawPath(path, p);
        }
      case 'morning':
        // Sun over a soft hill, clouds and two birds.
        const sun = Offset(90, 150);
        canvas.drawCircle(sun, 30, p);
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6;
          canvas.drawLine(sun + Offset(42 * math.cos(a), 42 * math.sin(a)), sun + Offset(54 * math.cos(a), 54 * math.sin(a)), p);
        }
        for (final (x, y, w) in const [(250.0, 110.0, 1.0), (300.0, 260.0, .8), (60.0, 360.0, .7)]) {
          _cloud(canvas, p, x, y, w);
        }
        for (final (x, y) in const [(220.0, 190.0), (250.0, 205.0)]) {
          canvas.drawPath(
              Path()
                ..moveTo(x - 9, y - 4)
                ..quadraticBezierTo(x - 4, y - 7, x, y)
                ..quadraticBezierTo(x + 4, y - 7, x + 9, y - 4),
              p);
        }
        for (var k = 0; k < 3; k++) {
          final y = 700.0 + k * 40;
          canvas.drawPath(
              Path()
                ..moveTo(-10, y)
                ..cubicTo(100, y - 60, 220, y - 60, 410, y - 10),
              p);
        }
      case 'nineties':
        // Shapes of 90s print: zigzags, triangles, squiggles and a cassette.
        for (final (x, y) in const [(30.0, 90.0), (230.0, 300.0), (60.0, 560.0)]) {
          final z = Path()..moveTo(x, y);
          for (var i = 1; i <= 6; i++) {
            z.lineTo(x + i * 14, y + (i.isOdd ? -12 : 0));
          }
          canvas.drawPath(z, p);
        }
        for (final (x, y, r) in const [(320.0, 80.0, 18.0), (90.0, 250.0, 14.0), (340.0, 470.0, 16.0), (180.0, 680.0, 12.0)]) {
          canvas.drawPath(
              Path()
                ..moveTo(x, y - r)
                ..lineTo(x + r, y + r * .8)
                ..lineTo(x - r, y + r * .8)
                ..close(),
              p);
        }
        for (final (x, y) in const [(220.0, 140.0), (40.0, 420.0), (300.0, 640.0)]) {
          final w = Path()..moveTo(x, y);
          for (var i = 0; i < 4; i++) {
            w.quadraticBezierTo(x + i * 20 + 10, y + (i.isEven ? -10 : 10), x + i * 20 + 20, y);
          }
          canvas.drawPath(w, p);
        }
        for (final (x, y, r) in const [(170.0, 40.0, 8.0), (370.0, 330.0, 6.0), (140.0, 470.0, 7.0), (30.0, 700.0, 9.0)]) {
          canvas.drawCircle(Offset(x, y), r, p);
        }
        // Cassette.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(150, 380, 90, 56), const Radius.circular(6)), p);
        canvas.drawRect(const Rect.fromLTWH(166, 392, 58, 22), p);
        canvas.drawCircle(const Offset(180, 403), 6, p);
        canvas.drawCircle(const Offset(210, 403), 6, p);
        canvas.drawLine(const Offset(170, 436), const Offset(178, 424), p);
        canvas.drawLine(const Offset(220, 436), const Offset(212, 424), p);
        canvas.drawLine(const Offset(178, 424), const Offset(212, 424), p);
        for (final (x, y) in const [(260.0, 40.0), (20.0, 330.0), (380.0, 600.0)]) {
          canvas.drawPath(_star(x, y, 6), p);
        }
      case 'mahragan':
        const hs = [60.0, 120.0, 90.0, 160.0, 70.0, 140.0, 100.0, 50.0, 130.0];
        for (var i = 0; i < 9; i++) {
          final x = 24.0 + i * 44;
          canvas.drawLine(Offset(x, 760 - hs[i]), Offset(x, 760), p);
        }
        for (var k = 0; k < 4; k++) {
          final y = 120.0 + k * 130;
          canvas.drawPath(
              Path()
                ..moveTo(-10, y)
                ..cubicTo(80, y - 40, 140, y + 40, 220, y)
                ..cubicTo(300, y - 40, 360, y - 40, 410, y),
              p);
        }
      case 'tarab':
        _crescent(canvas, p, 300, 110, 46);
        for (final (x, y, r) in const [(80.0, 70.0, 10.0), (180.0, 150.0, 6.0), (40.0, 260.0, 8.0), (350.0, 260.0, 7.0), (220.0, 380.0, 9.0), (90.0, 470.0, 6.0), (330.0, 520.0, 10.0), (170.0, 600.0, 7.0)]) {
          canvas.drawPath(_sparkle(x, y, r), p);
        }
        final dot = Paint()..color = p.color;
        for (final (x, y) in const [(130.0, 40.0), (250.0, 60.0), (20.0, 180.0), (370.0, 400.0), (60.0, 640.0)]) {
          canvas.drawCircle(Offset(x, y), 1.6, dot);
        }
      case 'oud':
        const c = Offset(300, 560);
        for (final r in const [90.0, 70.0, 50.0, 30.0]) {
          canvas.drawCircle(c, r, p);
        }
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6;
          canvas.drawPath(
              Path()
                ..moveTo(c.dx + 30 * math.cos(a), c.dy + 30 * math.sin(a))
                ..quadraticBezierTo(c.dx + 60 * math.cos(a + .26), c.dy + 60 * math.sin(a + .26),
                    c.dx + 90 * math.cos(a), c.dy + 90 * math.sin(a)),
              p);
        }
        for (var k = 0; k < 7; k++) {
          final y = 60.0 + k * 62;
          canvas.drawPath(
              Path()
                ..moveTo(-10, y)
                ..cubicTo(90, y + 18, 180, y - 14, 260, y + 6)
                ..cubicTo(340, y + 26, 380, y + 20, 410, y),
              p);
        }
      case 'andalus':
        for (var row = 0; row < 10; row++) {
          for (var col = 0; col < 5; col++) {
            final x = 20.0 + col * 88 + (row.isOdd ? 44 : 0);
            final y = 40.0 + row * 88;
            _octostar(canvas, p, x, y, 26);
          }
        }
      case 'dusk':
        canvas.drawCircle(const Offset(290, 420), 60, p);
        for (var k = 0; k < 4; k++) {
          final y = 420.0 + k * 14;
          canvas.drawLine(Offset(230.0 + k * 4, y), Offset(350.0 - k * 4, y), p);
        }
        for (var k = 0; k < 5; k++) {
          final y = 520.0 + k * 34;
          canvas.drawPath(
              Path()
                ..moveTo(-10, y)
                ..cubicTo(70, y - 40, 150, y - 30, 210, y - 6)
                ..cubicTo(270, y + 18, 330, y - 44, 410, y - 10),
              p);
        }
        final dot = Paint()..color = p.color;
        for (final (x, y) in const [(60.0, 80.0), (150.0, 40.0), (330.0, 110.0), (220.0, 170.0), (40.0, 230.0), (360.0, 300.0)]) {
          canvas.drawCircle(Offset(x, y), 1.8, dot);
        }
    }
    canvas.restore();
  }

  static Path _star(double cx, double cy, double r) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rr = i.isEven ? r : r * .45;
      final pt = Offset(cx + rr * math.cos(a), cy + rr * math.sin(a));
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    return path..close();
  }

  static Path _sparkle(double x, double y, double r) => Path()
    ..moveTo(x, y - r)
    ..quadraticBezierTo(x, y, x + r, y)
    ..quadraticBezierTo(x, y, x, y + r)
    ..quadraticBezierTo(x, y, x - r, y)
    ..quadraticBezierTo(x, y, x, y - r)
    ..close();

  static void _cloud(Canvas c, Paint p, double x, double y, double k) {
    c.drawPath(
        Path()
          ..moveTo(x - 40 * k, y)
          ..quadraticBezierTo(x - 40 * k, y - 18 * k, x - 20 * k, y - 16 * k)
          ..quadraticBezierTo(x - 10 * k, y - 34 * k, x + 8 * k, y - 22 * k)
          ..quadraticBezierTo(x + 30 * k, y - 32 * k, x + 34 * k, y - 12 * k)
          ..quadraticBezierTo(x + 46 * k, y - 8 * k, x + 40 * k, y)
          ..close(),
        p);
  }

  static void _crescent(Canvas c, Paint p, double x, double y, double r) {
    final outer = Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    final inner = Path()..addOval(Rect.fromCircle(center: Offset(x + r * .42, y - r * .12), radius: r * .82));
    c.drawPath(Path.combine(PathOperation.difference, outer, inner), p);
  }

  static void _octostar(Canvas c, Paint p, double x, double y, double r) {
    final a = r * .7071;
    final sq = Rect.fromCenter(center: Offset(x, y), width: 2 * a, height: 2 * a);
    c.drawRect(sq, p);
    c.save();
    c.translate(x, y);
    c.rotate(math.pi / 4);
    c.drawRect(Rect.fromCenter(center: Offset.zero, width: 2 * a, height: 2 * a), p);
    c.restore();
    c.drawCircle(Offset(x, y), r * .28, p);
  }

  @override
  bool shouldRepaint(covariant MotifPainter old) => old.t.id != t.id || old.cover != cover;
}
