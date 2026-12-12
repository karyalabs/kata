import 'package:flutter/widgets.dart';

/// Only the example uses these tokens. The binding owns no colors or fonts.
class Palette {
  const Palette(this.dark);
  final bool dark;
  static const _paper = Color(0xfffafaf9);
  static const _ink = Color(0xff171717);

  Color get paper => dark ? _ink : _paper;
  Color get ink => dark ? _paper : _ink;
  Color get rule => dark ? const Color(0xff373737) : const Color(0xffddddda);
  Color get muted => dark ? const Color(0xffb2b2b0) : const Color(0xff626260);
  Color get action => dark ? const Color(0xff86b2ff) : const Color(0xff125bdf);
  Color get surface => dark ? const Color(0xff121212) : const Color(0xffffffff);
  Color get panel => dark ? const Color(0xff222222) : const Color(0xfff1f1ef);
}

TextStyle heading(double size) => TextStyle(
  fontFamily: 'Geist',
  fontSize: size,
  fontVariations: const [FontVariation.weight(450)],
  height: 1.08,
  letterSpacing: -size * .045,
);

/// The brackets remain visible in both states. Only selection adds the dot.
class ChoiceMark extends CustomPainter {
  const ChoiceMark(this.color, this.selected);
  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.scale(size.width / 96, size.height / 96);
    for (final x in [5.0, 81.0]) {
      final edge = x == 5 ? x : 67.0;
      canvas.drawRect(Rect.fromLTWH(x, 6, 10, 84), paint);
      canvas.drawRect(Rect.fromLTWH(edge, 6, 24, 9), paint);
      canvas.drawRect(Rect.fromLTWH(edge, 81, 24, 9), paint);
    }
    if (selected) canvas.drawCircle(const Offset(48, 48), 18, paint);
  }

  @override
  bool shouldRepaint(ChoiceMark old) =>
      old.color != color || old.selected != selected;
}

class ThemeMark extends CustomPainter {
  const ThemeMark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final circle = Offset.zero & size;
    final paint = Paint()..color = color;
    canvas.drawArc(circle, 1.570796, 3.141593, true, paint);
    canvas.drawOval(
      circle,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(ThemeMark old) => old.color != color;
}
