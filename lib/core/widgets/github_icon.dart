import 'package:flutter/material.dart';

/// GitHub 官方 mark 图标（自绘，无外部依赖）。
class GitHubIcon extends StatelessWidget {
  const GitHubIcon({super.key, this.size = 18, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GitHubPainter(color ?? Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

class _GitHubPainter extends CustomPainter {
  _GitHubPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas
      ..save()
      ..scale(scale)
      ..drawPath(_mark, Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_GitHubPainter old) => old.color != color;
}

/// GitHub mark 路径（24×24）。
final Path _mark = Path()
  ..moveTo(12, 0.3)
  ..cubicTo(5.4, 0.3, 0, 5.7, 0, 12.3)
  ..cubicTo(0, 17.6, 3.4, 22.1, 8.2, 23.7)
  ..cubicTo(8.8, 23.8, 9, 23.4, 9, 23.1)
  ..lineTo(9, 21.1)
  ..cubicTo(5.7, 21.8, 5, 19.6, 5, 19.6)
  ..cubicTo(4.5, 18.2, 3.7, 17.8, 3.7, 17.8)
  ..cubicTo(2.6, 17.1, 3.8, 16.9, 3.8, 16.9)
  ..cubicTo(5, 17, 5.6, 18.1, 5.6, 18.1)
  ..cubicTo(6.7, 19.9, 8.4, 19.4, 9.1, 19.1)
  ..cubicTo(9.2, 18.3, 9.5, 17.8, 9.8, 17.5)
  ..cubicTo(7.1, 17.2, 4.3, 16.1, 4.3, 11.6)
  ..cubicTo(4.3, 10.3, 4.8, 9.2, 5.5, 8.4)
  ..cubicTo(5.4, 8.1, 5.1, 7.2, 5.6, 6.0)
  ..cubicTo(5.6, 6.0, 6.6, 5.7, 8.8, 7.2)
  ..cubicTo(9.7, 7.0, 10.7, 6.9, 11.7, 6.9)
  ..cubicTo(12.7, 6.9, 13.7, 7.0, 14.6, 7.2)
  ..cubicTo(16.8, 5.7, 17.8, 6.0, 17.8, 6.0)
  ..cubicTo(18.3, 7.2, 18, 8.1, 17.9, 8.4)
  ..cubicTo(18.6, 9.2, 19.1, 10.3, 19.1, 11.6)
  ..cubicTo(19.1, 16.1, 16.3, 17.2, 13.6, 17.5)
  ..cubicTo(14, 17.9, 14.4, 18.6, 14.4, 19.7)
  ..lineTo(14.4, 23.1)
  ..cubicTo(14.4, 23.4, 14.6, 23.8, 15.2, 23.7)
  ..cubicTo(20, 22.1, 23.4, 17.6, 23.4, 12.3)
  ..cubicTo(23.4, 5.7, 18, 0.3, 12, 0.3)
  ..close();
