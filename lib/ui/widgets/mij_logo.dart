import 'package:flutter/material.dart';

import '../../theme/themes.dart';

/// The MijWiz mark: an M and a W drawn as two mijwiz pipes joined at the bottom.
class MijIconPainter extends CustomPainter {
  MijIconPainter(this.color, {this.strokeWidth = 10});

  final Color color;
  final double strokeWidth;

  static Path markPath() => Path()
    ..moveTo(16, 70)
    ..lineTo(16, 30)
    ..lineTo(29, 50)
    ..lineTo(42, 30)
    ..lineTo(42, 70)
    ..quadraticBezierTo(42, 81, 50, 81)
    ..quadraticBezierTo(58, 81, 58, 70)
    ..lineTo(58, 30)
    ..moveTo(58, 70)
    ..lineTo(71, 50)
    ..lineTo(84, 70)
    ..lineTo(84, 30);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(markPath(), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MijIconPainter old) => old.color != color || old.strokeWidth != strokeWidth;
}

class MijIcon extends StatelessWidget {
  const MijIcon({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(size * 0.26)),
      child: CustomPaint(painter: MijIconPainter(t.onAccent)),
    );
  }
}

/// Icon + "MijWiz" + "مِجوِز" (logo option 13).
class MijLockup extends StatelessWidget {
  const MijLockup({super.key, this.iconSize = 72});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MijIcon(size: iconSize),
          SizedBox(width: iconSize * 0.25),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('MijWiz',
                  style: TextStyle(
                      fontSize: iconSize * 0.48, fontWeight: FontWeight.w900, color: t.text, height: 1.1)),
              Text('مِجوِز',
                  style: TextStyle(
                      fontSize: iconSize * 0.32, fontWeight: FontWeight.w800, color: t.accent, height: 1.3)),
            ],
          ),
        ],
      ),
    );
  }
}
