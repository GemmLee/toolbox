import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../logic/finance_models.dart';

/// 回测净值 + 回撤双图：上区画组合与基准净值，下区画组合回撤填充。
class FinanceBacktestChart extends StatelessWidget {
  const FinanceBacktestChart({
    super.key,
    required this.points,
    required this.benchmark,
    this.height = 240,
  });

  final List<BacktestPoint> points;
  final List<BacktestPoint> benchmark;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _BacktestPainter(
          points: points,
          benchmark: benchmark,
          lineColor: theme.colorScheme.primary,
          benchColor: theme.colorScheme.outline,
          drawdownColor: theme.colorScheme.error,
          gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
          labelColor: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _BacktestPainter extends CustomPainter {
  _BacktestPainter({
    required this.points,
    required this.benchmark,
    required this.lineColor,
    required this.benchColor,
    required this.drawdownColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<BacktestPoint> points;
  final List<BacktestPoint> benchmark;
  final Color lineColor;
  final Color benchColor;
  final Color drawdownColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width < 60 || size.height < 80) {
      _text(canvas, const Offset(8, 30), tr('暂无回测数据'), labelColor, 11);
      return;
    }
    const left = 8.0;
    const right = 44.0;
    const top = 8.0;
    const bottom = 16.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;

    final navH = h * 0.66;
    final ddTop = top + navH + 6;
    final ddH = h - navH - 6;

    final navValues = <double>[
      ...points.map((p) => p.value),
      ...benchmark.map((p) => p.value),
    ];
    var navMin = navValues.reduce((a, b) => a < b ? a : b);
    var navMax = navValues.reduce((a, b) => a > b ? a : b);
    final navSpan = (navMax - navMin).abs() < 1e-6 ? 1.0 : navMax - navMin;
    navMin -= navSpan * 0.05;
    navMax += navSpan * 0.05;
    final worstDd =
        points.map((p) => p.drawdown).reduce((a, b) => a < b ? a : b);
    final ddFloor = worstDd < 0 ? worstDd : -0.01;

    double x(int i) =>
        left + (points.length == 1 ? w / 2 : i / (points.length - 1) * w);
    double navY(double v) =>
        top + navH - ((v - navMin) / (navMax - navMin)).clamp(0.0, 1.0) * navH;
    double ddY(double v) => ddTop + (v / ddFloor).clamp(0.0, 1.0) * ddH;

    // 净值网格线
    for (var i = 0; i <= 2; i++) {
      final value = navMin + (navMax - navMin) * i / 2;
      canvas.drawLine(
        Offset(left, navY(value)),
        Offset(left + w, navY(value)),
        Paint()..color = gridColor,
      );
      _text(canvas, Offset(left + w + 4, navY(value) - 5),
          value.toStringAsFixed(2), labelColor, 9);
    }
    canvas.drawLine(
      Offset(left, ddY(0)),
      Offset(left + w, ddY(0)),
      Paint()..color = gridColor,
    );

    // 基准净值（虚线感：细线）
    if (benchmark.isNotEmpty) {
      _drawLine(
        canvas,
        benchmark.map((p) => p.value).toList(),
        benchColor,
        1.2,
        navY,
        x,
      );
    }
    _drawLine(
      canvas,
      points.map((p) => p.value).toList(),
      lineColor,
      1.8,
      navY,
      x,
    );

    // 回撤填充
    final ddPath = Path();
    for (var i = 0; i < points.length; i++) {
      final offset = Offset(x(i), ddY(points[i].drawdown));
      if (i == 0) {
        ddPath.moveTo(offset.dx, ddY(0));
        ddPath.lineTo(offset.dx, offset.dy);
      } else {
        ddPath.lineTo(offset.dx, offset.dy);
      }
    }
    ddPath.lineTo(x(points.length - 1), ddY(0));
    ddPath.close();
    canvas.drawPath(
      ddPath,
      Paint()
        ..color = drawdownColor.withOpacity(0.25)
        ..style = PaintingStyle.fill,
    );
    _drawLine(
      canvas,
      points.map((p) => p.drawdown).toList(),
      drawdownColor,
      1.0,
      ddY,
      x,
    );
    _text(canvas, Offset(left + w + 4, ddY(ddFloor) - 4),
        '${(ddFloor * 100).toStringAsFixed(0)}%', labelColor, 9);

    final first = points.first.date;
    final last = points.last.date;
    _text(canvas, Offset(left, size.height - 13), first, labelColor, 9);
    _text(
      canvas,
      Offset(left + w - last.length * 5.2, size.height - 13),
      last,
      labelColor,
      9,
    );
  }

  void _drawLine(
    Canvas canvas,
    List<double> values,
    Color color,
    double width,
    double Function(double) y,
    double Function(int) x,
  ) {
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final offset = Offset(x(i), y(values[i]));
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BacktestPainter old) =>
      old.points != points || old.benchmark != benchmark;
}

void _text(
  Canvas canvas,
  Offset offset,
  String text,
  Color color,
  double size,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: size),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, offset);
}
