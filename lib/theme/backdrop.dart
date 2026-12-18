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

/// The theme's background colour with its drawings behind [child]; in the
/// holiday theme a light snow falls too.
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
          if (t.id == 'holiday' && !still) const IgnorePointer(child: RepaintBoundary(child: Snowfall())),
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
        'holiday' => .16,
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
      case 'holiday':
        for (final (x, y, k) in const [(330.0, 170.0, 1.1), (60.0, 300.0, .7), (310.0, 420.0, .8), (90.0, 520.0, 1.0), (250.0, 620.0, .6), (40.0, 90.0, .5)]) {
          _tree(canvas, p, x, y, k);
        }
        for (final (x, y, r) in const [(200.0, 80.0, 9.0), (150.0, 250.0, 6.0), (360.0, 300.0, 7.0), (190.0, 470.0, 8.0), (30.0, 420.0, 6.0), (350.0, 560.0, 9.0), (150.0, 610.0, 6.0)]) {
          _flake(canvas, p, x, y, r);
        }
        for (final (x, y) in const [(260.0, 40.0), (120.0, 150.0), (230.0, 330.0), (20.0, 220.0), (380.0, 500.0)]) {
          canvas.drawPath(_star(x, y, 5), p);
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

  static void _tree(Canvas c, Paint p, double x, double y, double s) {
    c.drawPath(
        Path()
          ..moveTo(x, y - 60 * s)
          ..lineTo(x - 20 * s, y - 28 * s)
          ..lineTo(x - 11 * s, y - 28 * s)
          ..lineTo(x - 28 * s, y + 2 * s)
          ..lineTo(x - 15 * s, y + 2 * s)
          ..lineTo(x - 36 * s, y + 34 * s)
          ..lineTo(x + 36 * s, y + 34 * s)
          ..lineTo(x + 15 * s, y + 2 * s)
          ..lineTo(x + 28 * s, y + 2 * s)
          ..lineTo(x + 11 * s, y - 28 * s)
          ..lineTo(x + 20 * s, y - 28 * s)
          ..close(),
        p);
    c.drawPath(
        Path()
          ..moveTo(x - 6 * s, y + 34 * s)
          ..lineTo(x - 6 * s, y + 48 * s)
          ..lineTo(x + 6 * s, y + 48 * s)
          ..lineTo(x + 6 * s, y + 34 * s),
        p);
    c.drawPath(
        Path()
          ..moveTo(x - 12 * s, y - 12 * s)
          ..relativeQuadraticBezierTo(12 * s, 8 * s, 26 * s, 2 * s),
        p);
    c.drawPath(
        Path()
          ..moveTo(x - 22 * s, y + 18 * s)
          ..relativeQuadraticBezierTo(20 * s, 10 * s, 42 * s, 0),
        p);
    c.drawPath(_star(x, y - 68 * s, 7 * s), p);
  }

  static void _flake(Canvas c, Paint p, double x, double y, double r) {
    for (var i = 0; i < 3; i++) {
      final a = i * math.pi / 3;
      final d = Offset(r * math.cos(a), r * math.sin(a));
      c.drawLine(Offset(x, y) - d, Offset(x, y) + d, p);
    }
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

/// A light, slow snowfall for the holiday theme.
class Snowfall extends StatefulWidget {
  const Snowfall({super.key});

  @override
  State<Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<Snowfall> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 30))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _SnowPainter(_c, context.mij.text));
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.anim, this.color) : super(repaint: anim);

  final Animation<double> anim;
  final Color color;

  // x (0–1), speed (falls per 30 s), phase, size
  static final List<(double, double, double, double)> _flakes = () {
    final r = math.Random(3);
    return List.generate(18, (_) => (r.nextDouble(), 2.0 + r.nextInt(3), r.nextDouble(), 1.5 + r.nextDouble() * 1.5));
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color.withValues(alpha: .45);
    for (final (x, speed, phase, r) in _flakes) {
      final f = (anim.value * speed + phase) % 1.0;
      final y = -10 + f * (size.height + 20);
      final dx = math.sin((f + phase) * math.pi * 4) * 6;
      canvas.drawCircle(Offset(x * size.width + dx, y), r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter old) => false;
}
