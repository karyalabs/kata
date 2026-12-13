import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Original landscape prints drawn locally so navigation never waits for art.
class Poster extends CustomPainter {
  Poster(String title)
    : seed = title.codeUnits.fold<int>(0, (sum, unit) => sum + unit);

  final int seed;

  static const _skies = [
    Color(0xffff9164),
    Color(0xff89dec5),
    Color(0xffaeb2ff),
    Color(0xffffcc79),
    Color(0xff78c3fb),
    Color(0xfff4a4c4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    const ink = Color(0xff111426);
    final sky = _skies[seed % _skies.length];
    final paint = Paint()..color = sky;
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = const Color(0xfffff5ce);
    canvas.drawCircle(
      Offset(size.width * (.22 + random.nextDouble() * .56), size.height * .36),
      size.height * (.15 + random.nextDouble() * .17),
      paint,
    );

    for (var layer = 0; layer < 5; layer++) {
      final ridge = Path()..moveTo(0, size.height);
      final base = .52 + layer * .11;
      final phase = random.nextDouble() * math.pi * 2;
      final frequency = 3 + random.nextDouble() * 6;
      for (var i = 0; i <= 80; i++) {
        final x = i / 80;
        final y =
            base +
            math.sin(x * frequency + phase) * .13 +
            random.nextDouble() * .025;
        ridge.lineTo(x * size.width, y * size.height);
      }
      ridge.lineTo(size.width, size.height);
      paint.color = Color.lerp(sky, ink, (layer + 1) / 5)!;
      canvas.drawPath(ridge, paint);
    }
  }

  @override
  bool shouldRepaint(Poster oldDelegate) => seed != oldDelegate.seed;
}
