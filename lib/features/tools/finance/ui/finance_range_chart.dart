import 'package:flutter/material.dart';

import '../logic/finance_models.dart';

/// 收盘价折线 + 用户设定的上下区间线，纯自绘、无第三方图表依赖。
class FinanceRangeChart extends StatelessWidget {
  const FinanceRangeChart({
    super.key,
    required this.points,
    required this.upper,
    required this.lower,
    this.height = 190,
  });

  final List<FinanceHistoryPoint> points;
  final double upper;
  final double lower;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _FinanceRangePainter(
          points: points,
          upper: upper,
          lower: lower,
          lineColor: theme.colorScheme.primary,
          gridColor: theme.colorScheme.outlineVariant.withOpacity(0.5),
          labelColor: theme.colorScheme.onSurfaceVariant,
          bandColor: theme.colorScheme.primary.withOpacity(0.07),
          upperColor: const Color(0xFFD93B48),
          lowerColor: const Color(0xFF2E9E5B),
          emptyText: '暂无历史数据',
          fontFamily: theme.textTheme.bodySmall?.fontFamily,
        ),
      ),
    );
  }
}

class _FinanceRangePainter extends CustomPainter {
  _FinanceRangePainter({
    required this.points,
    required this.upper,
    required this.lower,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
    required this.bandColor,
    required this.upperColor,
    required this.lowerColor,
    required this.emptyText,
    required this.fontFamily,
  });

  final List<FinanceHistoryPoint> points;
  final double upper;
  final double lower;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final Color bandColor;
  final Color upperColor;
  final Color lowerColor;
  final String emptyText;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width < 40 || size.height < 40) {
      _text(canvas, Offset(12, size.height / 2 - 6), emptyText, labelColor, 11);
      return;
    }
    const left = 8.0;
    const right = 56.0;
    const top = 10.0;
    const bottom = 20.0;
    final chartW = size.width - left - right;
    final chartH = size.height - top - bottom;
    if (chartW <= 0 || chartH <= 0) return;

    var min = points.map((p) => p.close).reduce((a, b) => a < b ? a : b);
    var max = points.map((p) => p.close).reduce((a, b) => a > b ? a : b);
    min = min < lower ? min : lower;
    max = max > upper ? max : upper;
    final span =
        (max - min).abs() < 1e-6 ? max.abs().clamp(1.0, 1e9) : max - min;
    min -= span * 0.08;
    max += span * 0.08;

    double yOf(double value) =>
        top + chartH - ((value - min) / (max - min)).clamp(0.0, 1.0) * chartH;
    double xOf(int index) =>
        left +
        (points.length == 1
            ? chartW / 2
            : index / (points.length - 1) * chartW);

    // 区间带
    final bandTop = yOf(upper);
    final bandBottom = yOf(lower);
    canvas.drawRect(
      Rect.fromLTWH(left, bandTop, chartW, bandBottom - bandTop),
      Paint()..color = bandColor,
    );

    // 横向网格与刻度
    for (var i = 0; i <= 3; i++) {
      final value = min + (max - min) * i / 3;
      final y = yOf(value);
      canvas.drawLine(
        Offset(left, y),
        Offset(left + chartW, y),
        Paint()..color = gridColor,
      );
      _text(
        canvas,
        Offset(left + chartW + 6, y - 6),
        value.toStringAsFixed(value >= 1000 ? 0 : 2),
        labelColor,
        9,
      );
    }

    // 上下标准线
    _dashedLine(canvas, left, left + chartW, yOf(upper), upperColor);
    _dashedLine(canvas, left, left + chartW, yOf(lower), lowerColor);

    // 收盘价折线
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final offset = Offset(xOf(i), yOf(points[i].close));
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );

    // 末点
    final last = Offset(xOf(points.length - 1), yOf(points.last.close));
    canvas.drawCircle(last, 3, Paint()..color = lineColor);

    _text(
      canvas,
      Offset(left, size.height - 14),
      points.first.date,
      labelColor,
      9,
    );
    final lastLabel = points.last.date;
    _text(
      canvas,
      Offset(left + chartW - lastLabel.length * 5.2, size.height - 14),
      lastLabel,
      labelColor,
      9,
    );
  }

  void _dashedLine(Canvas canvas, double x1, double x2, double y, Color color) {
    const dash = 5.0;
    var x = x1;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    while (x < x2) {
      canvas.drawLine(Offset(x, y), Offset((x + dash).clamp(x1, x2), y), paint);
      x += dash * 2;
    }
  }

  void _text(
      Canvas canvas, Offset offset, String text, Color color, double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontFamily: fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(_FinanceRangePainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.upper != upper ||
      oldDelegate.lower != lower ||
      oldDelegate.lineColor != lineColor;
}
