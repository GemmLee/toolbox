import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/mini_segmented.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';

/// A 股口径：红涨绿跌。
const Color _upColor = Color(0xFFD93B48);
const Color _downColor = Color(0xFF2E9E5B);
const Color _difColor = Color(0xFFF5B400);
const Color _deaColor = Color(0xFF3D8BFD);
const Color _kColor = Color(0xFFF5B400);
const Color _dColor = Color(0xFF3D8BFD);
const Color _jColor = Color(0xFFB06BE8);

/// 图表显示的指标与 K 线样式，用户可在图表页里简单设置。
class FinanceChartSettings {
  const FinanceChartSettings({
    this.maPeriods = const <int>[5, 10, 20],
    this.showMa = true,
    this.showMacd = true,
    this.showKdj = false,
    this.showMacdFs = true,
    this.showAverage = true,
    this.trendAxisFull = false,
    this.macdFast = 12,
    this.macdSlow = 26,
    this.macdSignal = 9,
    this.macdFsFast = 12,
    this.macdFsSlow = 26,
    this.macdFsSignal = 9,
    this.macdScale = 2,
    this.macdFsScale = 2,
    this.kdjN = 9,
    this.kdjM1 = 3,
    this.kdjM2 = 3,
    this.hollowUp = false,
    this.hollowDown = false,
    this.swapColors = false,
    this.upColorValue,
    this.downColorValue,
  });

  static const String key = 'finance_chart_display_v1';

  final List<int> maPeriods;
  final bool showMa;
  final bool showMacd;
  final bool showKdj;
  final bool showMacdFs;

  /// 分时图均价线（淡色参考线）显隐。
  final bool showAverage;

  /// 分时横轴：false=开盘到当前更新时间，true=完整交易时段。
  final bool trendAxisFull;
  final int macdFast;
  final int macdSlow;
  final int macdSignal;
  final int macdFsFast;
  final int macdFsSlow;
  final int macdFsSignal;

  /// MACD / MACDFS 红绿柱高度倍率，只影响柱子，不改 DIFF/DEA 数值。
  final double macdScale;
  final double macdFsScale;
  final int kdjN;
  final int kdjM1;
  final int kdjM2;
  final bool hollowUp;
  final bool hollowDown;
  final bool swapColors;
  final int? upColorValue;
  final int? downColorValue;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'maPeriods': maPeriods,
        'showMa': showMa,
        'showMacd': showMacd,
        'showKdj': showKdj,
        'showMacdFs': showMacdFs,
        'showAverage': showAverage,
        'trendAxisFull': trendAxisFull,
        'macdFast': macdFast,
        'macdSlow': macdSlow,
        'macdSignal': macdSignal,
        'macdFsFast': macdFsFast,
        'macdFsSlow': macdFsSlow,
        'macdFsSignal': macdFsSignal,
        'macdScale': macdScale,
        'macdFsScale': macdFsScale,
        'kdjN': kdjN,
        'kdjM1': kdjM1,
        'kdjM2': kdjM2,
        'hollowUp': hollowUp,
        'hollowDown': hollowDown,
        'swapColors': swapColors,
        'upColor': upColorValue,
        'downColor': downColorValue,
      };

  static int _int(dynamic value, int fallback) =>
      (value is num ? value.toInt() : int.tryParse(value?.toString() ?? '')) ??
      fallback;

  static List<int> _periods(dynamic value) {
    if (value is! List || value.length < 3) return const <int>[5, 10, 20];
    return <int>[
      for (final item in value.take(3)) _int(item, 5).clamp(2, 250),
    ];
  }

  factory FinanceChartSettings.fromJson(Map<String, dynamic> json) =>
      FinanceChartSettings(
        maPeriods: _periods(json['maPeriods']),
        showMa: json['showMa'] != false,
        showMacd: json['showMacd'] != false,
        showKdj: json['showKdj'] == true,
        showMacdFs: json['showMacdFs'] != false,
        showAverage: json['showAverage'] != false,
        trendAxisFull: json['trendAxisFull'] == true,
        macdFast: _int(json['macdFast'], 12).clamp(2, 100),
        macdSlow: _int(json['macdSlow'], 26).clamp(3, 200),
        macdSignal: _int(json['macdSignal'], 9).clamp(2, 100),
        // 老偏好没有 MACDFS 独立参数，沿用原 MACD 参数保持表现不变。
        macdFsFast:
            _int(json['macdFsFast'], _int(json['macdFast'], 12)).clamp(2, 100),
        macdFsSlow:
            _int(json['macdFsSlow'], _int(json['macdSlow'], 26)).clamp(3, 200),
        macdFsSignal: _int(json['macdFsSignal'], _int(json['macdSignal'], 9))
            .clamp(2, 100),
        macdScale: 2,
        macdFsScale: 2,
        kdjN: _int(json['kdjN'], 9).clamp(2, 100),
        kdjM1: _int(json['kdjM1'], 3).clamp(1, 100),
        kdjM2: _int(json['kdjM2'], 3).clamp(1, 100),
        hollowUp: json['hollowUp'] == true,
        hollowDown: json['hollowDown'] == true,
        swapColors: json['swapColors'] == true,
        upColorValue:
            json['upColor'] is num ? (json['upColor'] as num).toInt() : null,
        downColorValue: json['downColor'] is num
            ? (json['downColor'] as num).toInt()
            : null,
      );

  static Future<FinanceChartSettings> load() async {
    try {
      final json = await LocalStore.readMap(key);
      if (json != null) return FinanceChartSettings.fromJson(json);
    } catch (_) {
      // 偏好损坏时用默认值。
    }
    return const FinanceChartSettings();
  }

  Future<void> save() async {
    try {
      await LocalStore.writeMap(key, toJson());
    } catch (_) {
      // 保存失败不影响本次展示。
    }
  }

  FinanceChartSettings withTrendAxis(bool full) => FinanceChartSettings(
        maPeriods: maPeriods,
        showMa: showMa,
        showMacd: showMacd,
        showKdj: showKdj,
        showMacdFs: showMacdFs,
        showAverage: showAverage,
        trendAxisFull: full,
        macdFast: macdFast,
        macdSlow: macdSlow,
        macdSignal: macdSignal,
        macdFsFast: macdFsFast,
        macdFsSlow: macdFsSlow,
        macdFsSignal: macdFsSignal,
        macdScale: macdScale,
        macdFsScale: macdFsScale,
        kdjN: kdjN,
        kdjM1: kdjM1,
        kdjM2: kdjM2,
        hollowUp: hollowUp,
        hollowDown: hollowDown,
        swapColors: swapColors,
        upColorValue: upColorValue,
        downColorValue: downColorValue,
      );

  /// 老偏好只有 swapColors，新偏好直接记住用户挑选的颜色。
  Color get upColor =>
      Color(upColorValue ?? (swapColors ? _downColor.value : _upColor.value));
  Color get downColor =>
      Color(downColorValue ?? (swapColors ? _upColor.value : _downColor.value));
}

/// K 线横轴只保留月日，省去年份。
String _shortDate(String date) => date.length >= 10 ? date.substring(5) : date;

/// 低价标的（如红利低波 ETF）波动主要体现在小数点后两三位，纵轴显示三位。
int _priceDigits(Iterable<double> values) {
  var max = 0.0;
  for (final value in values) {
    if (value.abs() > max) max = value.abs();
  }
  if (max >= 1000) return 0;
  return max < 10 ? 3 : 2;
}

String _formatPrice(double value, int digits) =>
    value.toStringAsFixed(digits > 2 && value.abs() >= 10 ? 2 : digits);

String _formatVolume(double value) {
  if (value >= 1e8) return '${(value / 1e8).toStringAsFixed(2)}亿';
  if (value >= 1e4) return '${(value / 1e4).toStringAsFixed(2)}万';
  return value.toStringAsFixed(0);
}

/// 顶部数据时点条：显示数据自身日期，而不是「刚才取数」的时间。
class FinanceDataStamp extends StatelessWidget {
  const FinanceDataStamp({
    super.key,
    required this.asOf,
    required this.stale,
    this.extra,
    this.error,
  });

  final DateTime? asOf;
  final bool stale;
  final String? extra;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label =
        asOf == null ? tr('数据日期 --') : trf('数据日期 {d}', {'d': _format(asOf!)});
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.calendar_today_outlined,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (stale) ...<Widget>[
            const SizedBox(width: 8),
            Tooltip(
              message: error ?? tr('行情获取失败，点右上角刷新重试'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tr('缓存'),
                  style: TextStyle(
                    fontSize: 10,
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          ],
          const Spacer(),
          if (extra != null)
            Text(
              extra!,
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  static String format(DateTime? time) => time == null ? '--' : _format(time);

  static String _format(DateTime time) =>
      '${time.year}-${time.month.toString().padLeft(2, '0')}-'
      '${time.day.toString().padLeft(2, '0')} '
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
}

/// 通用柱状走势：点按某一天高亮，并在下方显示该日数值。
/// 默认按金额（亿）显示；传 [divisor] = 1、[unit] = 家 可画涨跌家数。
class FinanceTurnoverChart extends StatefulWidget {
  const FinanceTurnoverChart({
    super.key,
    required this.points,
    this.height = 120,
    this.divisor = 1e8,
    this.unit = '亿',
    this.accentColor,
    this.showAverage = false,
  });

  final List<FinanceHistoryPoint> points;
  final double height;
  final double divisor;
  final String unit;
  final Color? accentColor;
  final bool showAverage;

  @override
  State<FinanceTurnoverChart> createState() => _FinanceTurnoverChartState();
}

class _FinanceTurnoverChartState extends State<FinanceTurnoverChart> {
  int? _selected;

  String _value(double raw) {
    final scaled = raw / widget.divisor;
    if (widget.divisor == 1) return scaled.toStringAsFixed(0);
    return scaled.toStringAsFixed(scaled.abs() >= 100 ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = widget.points;
    final selected = _selected != null && _selected! < points.length
        ? _selected
        : (points.isEmpty ? null : points.length - 1);
    final point = selected == null ? null : points[selected];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            if (points.isEmpty) return;
            const left = 8.0;
            const right = 46.0;
            final width = context.size?.width ?? 0;
            final chartW = width - left - right;
            if (chartW <= 0) return;
            final slot = chartW / points.length;
            final index = ((details.localPosition.dx - left) / slot).floor();
            if (index < 0 || index >= points.length) return;
            setState(() => _selected = index);
          },
          child: SizedBox(
            height: widget.height,
            child: CustomPaint(
              size: Size.infinite,
              painter: _TurnoverPainter(
                points: points,
                selected: selected,
                barColor: theme.colorScheme.primary,
                accentColor: widget.accentColor ?? theme.colorScheme.primary,
                gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
                labelColor: theme.colorScheme.onSurfaceVariant,
                divisor: widget.divisor,
                unit: widget.unit,
                showAverage: widget.showAverage,
              ),
            ),
          ),
        ),
        if (point != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 8),
            child: Text(
              '${point.date}  ${_value(point.close)} ${widget.unit}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: widget.accentColor ?? theme.colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }
}

class _TurnoverPainter extends CustomPainter {
  _TurnoverPainter({
    required this.points,
    required this.selected,
    required this.barColor,
    required this.accentColor,
    required this.gridColor,
    required this.labelColor,
    required this.divisor,
    required this.unit,
    required this.showAverage,
  });

  final List<FinanceHistoryPoint> points;
  final int? selected;
  final Color barColor;
  final Color accentColor;
  final Color gridColor;
  final Color labelColor;
  final double divisor;
  final String unit;
  final bool showAverage;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width < 40 || size.height < 30) {
      _text(canvas, const Offset(8, 40), tr('暂无历史数据'), labelColor, 11);
      return;
    }
    const left = 8.0;
    const right = 46.0;
    const top = 6.0;
    const bottom = 16.0;
    final chartW = size.width - left - right;
    final chartH = size.height - top - bottom;
    if (chartW <= 0 || chartH <= 0) return;
    final max = points.map((p) => p.close).reduce((a, b) => a > b ? a : b);
    // 成交额纵轴固定从 0 起，避免放大区间波动造成误读。
    const base = 0.0;
    final span = (max - base).abs() < 1e-6 ? 1.0 : max - base;
    final slot = chartW / points.length;
    final barWidth = slot.clamp(1.0, 12.0);

    for (var i = 0; i <= 2; i++) {
      final y = top + chartH * i / 2;
      canvas.drawLine(
        Offset(left, y),
        Offset(left + chartW, y),
        Paint()..color = gridColor,
      );
      final value = max - span * i / 2;
      _text(
        canvas,
        Offset(left + chartW + 4, y - 5),
        '${(value / divisor).toStringAsFixed(0)}$unit',
        labelColor,
        9,
      );
    }
    if (showAverage) {
      final average =
          points.map((p) => p.close).reduce((a, b) => a + b) / points.length;
      final averageY =
          top + chartH - ((average - base) / span).clamp(0.0, 1.0) * chartH;
      _dashedLine(
        canvas,
        Offset(left, averageY),
        Offset(left + chartW, averageY),
        accentColor.withOpacity(0.75),
      );
      _text(canvas, Offset(left + 2, averageY - 11), tr('均值'), accentColor, 9);
    }
    for (var i = 0; i < points.length; i++) {
      final isSelected = selected == i;
      final value = points[i].close;
      final h = ((value - base) / span).clamp(0.0, 1.0) * chartH;
      final x = left + i * slot + (slot - barWidth) / 2;
      // 选中态只高亮柱子本身，不再铺一层底色。
      final width = isSelected ? (barWidth + 2).clamp(3.0, 14.0) : barWidth;
      final leftEdge = x - (width - barWidth) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(leftEdge, top + chartH - h, width, h),
          const Radius.circular(1),
        ),
        Paint()..color = isSelected ? accentColor : barColor.withOpacity(0.62),
      );
      if (isSelected) {
        canvas.drawCircle(
          Offset(leftEdge + width / 2, top + chartH - h - 3),
          2.2,
          Paint()..color = accentColor,
        );
      }
    }
    _text(canvas, Offset(left, size.height - 13), points.first.date, labelColor,
        9);
    final last = points.last.date;
    _text(
      canvas,
      Offset(left + chartW - last.length * 5.2, size.height - 13),
      last,
      labelColor,
      9,
    );
  }

  @override
  bool shouldRepaint(_TurnoverPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.selected != selected ||
      oldDelegate.showAverage != showAverage;
}

/// 涨跌家数历史折线图：红涨 / 灰平 / 绿跌三条线，点按某日显示当天家数。
class FinanceBreadthLineChart extends StatefulWidget {
  const FinanceBreadthLineChart({
    super.key,
    required this.points,
    this.height = 118,
    this.series = const <String>{'up'},
  });

  final List<FinanceBreadthPoint> points;
  final double height;
  final Set<String> series;

  @override
  State<FinanceBreadthLineChart> createState() =>
      _FinanceBreadthLineChartState();
}

class _FinanceBreadthLineChartState extends State<FinanceBreadthLineChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = widget.points;
    final selected = _selected != null && _selected! < points.length
        ? _selected
        : (points.isEmpty ? null : points.length - 1);
    final point = selected == null ? null : points[selected];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            if (points.isEmpty) return;
            const left = 8.0;
            const right = 8.0;
            final width = context.size?.width ?? 0;
            final chartW = width - left - right;
            if (chartW <= 0) return;
            final slot = chartW / (points.length - 1).clamp(1, 1 << 30);
            final index = ((details.localPosition.dx - left) / slot).round();
            if (index < 0 || index >= points.length) return;
            setState(() => _selected = index);
          },
          child: SizedBox(
            height: widget.height,
            child: CustomPaint(
              size: Size.infinite,
              painter: _BreadthLinePainter(
                points: points,
                selected: selected,
                upColor: const Color(0xFFD93B48),
                flatColor: theme.colorScheme.outlineVariant,
                downColor: const Color(0xFF2E9E5B),
                gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
                labelColor: theme.colorScheme.onSurfaceVariant,
                crossColor: theme.colorScheme.onSurface.withOpacity(0.55),
                series: widget.series,
              ),
            ),
          ),
        ),
        if (point != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 8),
            child: Text(
              '${point.date}  '
              '${trf('涨 {n}', {'n': point.up})}  '
              '${trf('平 {n}', {'n': point.flat})}  '
              '${trf('跌 {n}', {'n': point.down})}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
      ],
    );
  }
}

class _BreadthLinePainter extends CustomPainter {
  _BreadthLinePainter({
    required this.points,
    required this.selected,
    required this.upColor,
    required this.flatColor,
    required this.downColor,
    required this.gridColor,
    required this.labelColor,
    required this.crossColor,
    required this.series,
  });

  final List<FinanceBreadthPoint> points;
  final int? selected;
  final Color upColor;
  final Color flatColor;
  final Color downColor;
  final Color gridColor;
  final Color labelColor;
  final Color crossColor;
  final Set<String> series;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width < 40 || size.height < 30) {
      _text(canvas, const Offset(8, 40), tr('暂无历史数据'), labelColor, 11);
      return;
    }
    const left = 8.0;
    const right = 8.0;
    const top = 8.0;
    const bottom = 16.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;
    final max = points.map((p) {
      final values = <int>[
        if (series.contains('up')) p.up,
        if (series.contains('flat')) p.flat,
        if (series.contains('down')) p.down,
      ];
      return values.isEmpty ? 1 : values.reduce((a, b) => a > b ? a : b);
    }).reduce((a, b) => a > b ? a : b);
    final topValue = max <= 0 ? 1 : max * 1.05;
    double x(int i) =>
        left + (points.length == 1 ? w / 2 : i / (points.length - 1) * w);
    double y(int value) => top + h - (value / topValue).clamp(0.0, 1.0) * h;

    for (var i = 0; i <= 2; i++) {
      final value = topValue * i / 2;
      canvas.drawLine(
        Offset(left, y(value.round())),
        Offset(left + w, y(value.round())),
        Paint()..color = gridColor,
      );
      _text(canvas, Offset(left + w - 34, y(value.round()) - 11),
          value.round().toString(), labelColor, 9);
    }
    void line(List<int> values, Color color) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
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
          ..strokeWidth = 1.6
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round,
      );
    }

    if (series.contains('up')) {
      line(points.map((p) => p.up).toList(), upColor);
    }
    if (series.contains('flat')) {
      line(points.map((p) => p.flat).toList(), flatColor);
    }
    if (series.contains('down')) {
      line(points.map((p) => p.down).toList(), downColor);
    }
    if (selected != null && selected! < points.length) {
      final point = points[selected!];
      final cx = x(selected!);
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, top + h),
        Paint()
          ..color = crossColor
          ..strokeWidth = 0.8,
      );
      final pairs = <List<dynamic>>[
        if (series.contains('up')) <dynamic>[point.up, upColor],
        if (series.contains('flat')) <dynamic>[point.flat, flatColor],
        if (series.contains('down')) <dynamic>[point.down, downColor],
      ];
      for (final pair in pairs) {
        canvas.drawCircle(
          Offset(cx, y(pair[0] as int)),
          3.0,
          Paint()..color = pair[1] as Color,
        );
      }
    }
    _text(canvas, Offset(left, size.height - 13), points.first.date, labelColor,
        9);
    final last = points.last.date;
    _text(
      canvas,
      Offset(left + w - last.length * 5.2, size.height - 13),
      last,
      labelColor,
      9,
    );
  }

  @override
  bool shouldRepaint(_BreadthLinePainter old) =>
      old.points != points || old.selected != selected || old.series != series;
}

/// 指数图表页面：分时 / 日K / 周K / 月K 四选一。
class FinanceChartSheet extends StatefulWidget {
  const FinanceChartSheet({
    super.key,
    required this.instrument,
    required this.repository,
    required this.quote,
    this.initialMode = 'trends',
  });

  final FinanceInstrument instrument;
  final FinanceRepository repository;
  final FinanceQuote? quote;
  final String initialMode;

  static Future<void> show(
    BuildContext context, {
    required FinanceInstrument instrument,
    required FinanceRepository repository,
    required FinanceQuote? quote,
    String initialMode = 'trends',
  }) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FinanceChartSheet(
            instrument: instrument,
            repository: repository,
            quote: quote,
            initialMode: initialMode,
          ),
        ),
      );

  @override
  State<FinanceChartSheet> createState() => _FinanceChartSheetState();
}

/// ETF 资金流历史弹层：点某只 ETF 后才请求对应资金流日线。
class FinanceEtfHistorySheet extends StatefulWidget {
  const FinanceEtfHistorySheet({
    super.key,
    required this.etf,
    required this.repository,
  });

  final FinanceEtfFlow etf;
  final FinanceRepository repository;

  static Future<void> show(
    BuildContext context, {
    required FinanceEtfFlow etf,
    required FinanceRepository repository,
  }) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FinanceEtfHistorySheet(
            etf: etf,
            repository: repository,
          ),
        ),
      );

  @override
  State<FinanceEtfHistorySheet> createState() => _FinanceEtfHistorySheetState();
}

class _FinanceEtfHistorySheetState extends State<FinanceEtfHistorySheet> {
  List<FinanceHistoryPoint> _points = const <FinanceHistoryPoint>[];
  bool _loading = true;
  bool _stale = false;
  DateTime? _asOf;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    final secid = etfSecid(widget.etf.code);
    final result = await widget.repository.etfFlowHistory(secid, force: force);
    if (!mounted) return;
    setState(() {
      _points = result.data;
      _stale = result.stale;
      _asOf = result.asOf;
      _error = result.error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('finance-etf-history-close'),
          tooltip: tr('返回'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(widget.etf.name),
        actions: <Widget>[
          IconButton(
            key: const ValueKey('finance-etf-history-refresh'),
            tooltip: tr('刷新'),
            icon: const Icon(Icons.refresh, size: 19),
            visualDensity: VisualDensity.compact,
            constraints: compactIconConstraints,
            padding: EdgeInsets.zero,
            onPressed: () => _load(force: true),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              FinanceDataStamp(asOf: _asOf, stale: _stale, error: _error),
              if (_loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Expanded(
                  child: FinanceTurnoverChart(
                    key: const ValueKey('finance-etf-history-chart'),
                    points: _points,
                    height: 180,
                    unit: '亿',
                  ),
                ),
              SmallHint(text: tr('口径：每日主力资金净额，不等于基金申赎份额')),
            ],
          ),
        ),
      ),
    );
  }
}

/// ETF 代码到东方财富 secid 的映射。
String etfSecid(String code) =>
    code.startsWith('5') || code.startsWith('6') ? '1.$code' : '0.$code';

class _FinanceChartSheetState extends State<FinanceChartSheet> {
  late String _mode;
  List<FinanceTrendPoint> _trends = const <FinanceTrendPoint>[];
  List<FinanceHistoryPoint> _history = const <FinanceHistoryPoint>[];
  FinanceChartSettings _settings = const FinanceChartSettings();
  int _windowStart = 0;
  int _windowEnd = 0;
  int? _selectedCandle;
  int? _selectedTrend;
  bool _loading = true;
  bool _stale = false;
  DateTime? _asOf;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _load();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await FinanceChartSettings.load();
    if (mounted) setState(() => _settings = settings);
  }

  Future<void> _openSettings() async {
    final settings = await showDialog<FinanceChartSettings>(
      context: context,
      builder: (context) => _ChartSettingsDialog(initial: _settings),
    );
    if (settings == null || !mounted) return;
    setState(() => _settings = settings);
    await settings.save();
  }

  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    if (_mode == 'trends') {
      final result = await widget.repository.trends(
        widget.instrument.secid,
        force: force,
      );
      if (!mounted) return;
      setState(() {
        _trends = result.data;
        _selectedTrend = null;
        _stale = result.stale;
        _asOf = result.asOf;
        _loading = false;
      });
      return;
    }
    final klt =
        <String, int>{'day': 101, 'week': 102, 'month': 103}[_mode] ?? 101;
    final result = await widget.repository.history(
      widget.instrument.secid,
      limit: 500,
      klt: klt,
      force: force,
    );
    if (!mounted) return;
    setState(() {
      _windowStart = 0;
      _windowEnd = 0;
      _selectedCandle = null;
      _history = result.data;
      _stale = result.stale;
      _asOf = result.asOf;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final modes = <String>['trends', 'day', 'week', 'month'];
    final labels = <String, String>{
      'trends': tr('分时'),
      'day': tr('日K'),
      'week': tr('周K'),
      'month': tr('月K'),
    };
    // 顶部小数位：低价 ETF（如南方红利低波50）保留三位小数。
    var headValues = <double>[];
    if (_mode == 'trends' && _trends.isNotEmpty) {
      headValues = <double>[
        ..._trends.map((p) => p.price),
        ..._trends.map((p) => p.average),
      ];
    } else if (_history.isNotEmpty) {
      headValues = <double>[
        ..._inWindow(_history).expand((p) => <double>[p.high, p.low]),
      ];
    }
    if (widget.quote != null) {
      headValues = <double>[...headValues, widget.quote!.price];
    }
    final headDigits = _priceDigits(headValues);
    final latestPrice = _mode == 'trends' && _trends.isNotEmpty
        ? _trends.last.price
        : (_history.isNotEmpty ? _history.last.close : widget.quote?.price);
    final baseline = widget.quote?.baselinePrice ??
        (_history.length >= 2 ? _history[_history.length - 2].close : 0.0);
    final changePercent = widget.quote?.changePercent ??
        (latestPrice != null && baseline > 0
            ? (latestPrice - baseline) / baseline * 100
            : 0.0);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('finance-chart-close'),
          tooltip: tr('返回'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(tr(widget.instrument.name)),
        actions: <Widget>[
          IconButton(
            key: const ValueKey('finance-chart-refresh'),
            tooltip: tr('刷新'),
            icon: const Icon(Icons.refresh, size: 19),
            visualDensity: VisualDensity.compact,
            constraints: compactIconConstraints,
            padding: EdgeInsets.zero,
            onPressed: () => _load(force: true),
          ),
          IconButton(
            key: const ValueKey('finance-chart-settings'),
            tooltip: tr('指标与样式'),
            icon: const Icon(Icons.tune, size: 19),
            visualDensity: VisualDensity.compact,
            constraints: compactIconConstraints,
            padding: EdgeInsets.zero,
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: MiniSegmented<String>(
                                  options: <MiniSegmentedOption<String>>[
                                    for (final mode in modes)
                                      MiniSegmentedOption<String>(
                                        value: mode,
                                        label: labels[mode]!,
                                        key: ValueKey('finance-chart-$mode'),
                                      ),
                                  ],
                                  selected: _mode,
                                  onChanged: (value) {
                                    if (value == _mode) return;
                                    setState(() => _mode = value);
                                    _load();
                                  },
                                ),
                              ),
                            ),
                            // 分时横轴尺度只用一个小按钮切换：图标表示点击后的目标状态。
                            if (_mode == 'trends') ...<Widget>[
                              const SizedBox(width: 2),
                              IconButton(
                                key:
                                    const ValueKey('finance-trend-axis-toggle'),
                                tooltip: _settings.trendAxisFull
                                    ? tr('至当前')
                                    : tr('全交易'),
                                icon: Icon(
                                  _settings.trendAxisFull
                                      ? Icons.unfold_less
                                      : Icons.unfold_more,
                                  size: 18,
                                ),
                                visualDensity: VisualDensity.compact,
                                constraints: compactIconConstraints,
                                padding: EdgeInsets.zero,
                                onPressed: () {
                                  final next = _settings
                                      .withTrendAxis(!_settings.trendAxisFull);
                                  setState(() => _settings = next);
                                  next.save();
                                },
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        FinanceDataStamp(asOf: _asOf, stale: _stale),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _quoteSummary(latestPrice, changePercent, headDigits),
                ],
              ),
              if (_loading)
                const SizedBox(
                  height: 240,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_mode == 'trends')
                _trendChart()
              else
                _candleChart(),
              const SizedBox(height: 6),
              SmallHint(
                text: trf(
                  '数据来源：东方财富公开行情接口 · {t}',
                  {'t': FinanceDataStamp.format(_asOf)},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 各市场完整交易时段的分钟数，用于分时图「全交易」横轴尺度。
  static int _trendSessionSlots(FinanceSession session) {
    switch (session) {
      case FinanceSession.aShare:
        return 240;
      case FinanceSession.hk:
        return 330;
      case FinanceSession.us:
        return 390;
      case FinanceSession.metal:
        return 1440;
    }
  }

  /// 图表右上角闲置区：一行大字当前价，一行小字涨跌幅。
  Widget _quoteSummary(double? price, double percent, int digits) {
    final scheme = Theme.of(context).colorScheme;
    final color = percent > 0
        ? const Color(0xFFD93B48)
        : (percent < 0 ? const Color(0xFF2E9E5B) : scheme.onSurfaceVariant);
    return SizedBox(
      width: 118,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              price == null ? '--' : _formatPrice(price, digits),
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w700,
                color: color,
                height: 1.1,
              ),
            ),
            Text(
              '${percent >= 0 ? '+' : ''}${percent.toStringAsFixed(2)}%',
              style: TextStyle(fontSize: 14, color: color, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _trendChart() {
    if (_trends.isEmpty) {
      return SizedBox(
        height: 200,
        child: Center(child: SmallHint(text: tr('该标的暂无分时数据，可切换日K'))),
      );
    }
    final prices = _trends.map((p) => p.price).toList(growable: false);
    final theme = Theme.of(context);
    // 全交易时间尺度：横轴按该市场完整交易分钟数分布，未更新时间落在右侧空白。
    final axisSlots = _settings.trendAxisFull
        ? _trendSessionSlots(widget.instrument.session)
        : null;
    final macdFs = macd(
      prices,
      fast: _settings.macdFsFast,
      slow: _settings.macdFsSlow,
      signal: _settings.macdFsSignal,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FinanceTrendChart(
          points: prices,
          average: _trends.map((p) => p.average).toList(),
          volumes: _trends.map((p) => p.volume).toList(),
          times: _trends.map((p) => p.time).toList(),
          baseline: widget.quote?.baselinePrice ?? prices.first,
          upColor: _settings.upColor,
          downColor: _settings.downColor,
          gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
          labelColor: theme.colorScheme.onSurfaceVariant,
          firstLabel: _lastFive(_trends.first.time),
          lastLabel: _lastFive(_trends.last.time),
          showAverage: _settings.showAverage,
          neutralColor: theme.colorScheme.onSurface.withOpacity(0.45),
          // 均价线略带透明，压在低点/高点标注之下不抢眼。
          averageColor: const Color(0xE6D9A300),
          axisSlots: axisSlots,
          height: 250,
          onSelectedChanged: (index) {
            if (mounted && index != _selectedTrend) {
              setState(() => _selectedTrend = index);
            }
          },
        ),
        if (_settings.showMacdFs) ...<Widget>[
          const SizedBox(height: 4),
          _macdPane(macdFs, tr('MACDFS'),
              scale: _settings.macdFsScale,
              selected: _selectedTrend,
              axisSlots: axisSlots),
        ],
      ],
    );
  }

  Widget _candleChart() {
    if (_history.isEmpty) {
      return SizedBox(
        height: 200,
        child: Center(child: SmallHint(text: tr('暂无历史数据'))),
      );
    }
    final closes = _history.map((p) => p.close).toList(growable: false);
    final visibleCloses = _inWindow(closes);
    final visibleHistory = _inWindow(_history);
    final digits = _priceDigits([
      ...visibleHistory.expand((p) => <double>[p.high, p.low]),
      ...visibleCloses,
    ]);
    // 选中的 K 线落在当前窗口内时，下方成交量与指标都跟着显示选中值。
    int? selectedInWindow;
    final selected = _selectedCandle;
    if (selected != null &&
        visibleHistory.isNotEmpty &&
        selected >= _windowStart &&
        selected < _windowStart + visibleHistory.length) {
      selectedInWindow = selected - _windowStart;
    }
    final maColors = <Color>[_difColor, _deaColor, _jColor];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_settings.showMa)
          Row(
            children: <Widget>[
              for (var i = 0; i < _settings.maPeriods.length; i++) ...<Widget>[
                _maLegend(
                  'MA${_settings.maPeriods[i]}',
                  maColors[i % maColors.length],
                ),
                const SizedBox(width: 10),
              ],
            ],
          ),
        const SizedBox(height: 2),
        SizedBox(
          height: 230,
          child: FinanceCandleChart(
            points: _history,
            settings: _settings,
            priceDigits: digits,
            onSelectedChanged: (index) {
              if (mounted && index != _selectedCandle) {
                setState(() => _selectedCandle = index);
              }
            },
            onWindowChanged: (start, end) {
              if (start == _windowStart && end == _windowEnd) return;
              if (mounted) {
                setState(() {
                  _windowStart = start;
                  _windowEnd = end;
                });
              }
            },
          ),
        ),
        const SizedBox(height: 4),
        _volumePane(visibleHistory, selectedInWindow),
        if (_settings.showMacd) ...<Widget>[
          const SizedBox(height: 4),
          _macdPane(
            macd(
              visibleCloses,
              fast: _settings.macdFast,
              slow: _settings.macdSlow,
              signal: _settings.macdSignal,
            ),
            'MACD',
            scale: _settings.macdScale,
            selected: selectedInWindow,
            barCenters: true,
          ),
        ],
        if (_settings.showKdj) ...<Widget>[
          const SizedBox(height: 4),
          _kdjPane(
            kdj(
              visibleHistory,
              n: _settings.kdjN,
              m1: _settings.kdjM1,
              m2: _settings.kdjM2,
            ),
            selected: selectedInWindow,
          ),
        ],
      ],
    );
  }

  /// 副图指标跟随主图的缩放/拖动窗口，未窗口化时返回全序列。
  List<T> _inWindow<T>(List<T> source) {
    if (_windowEnd <= _windowStart || source.isEmpty) return source;
    final end = _windowEnd.clamp(0, source.length);
    final start = _windowStart.clamp(0, end);
    return end > start ? source.sublist(start, end) : source;
  }

  /// 成交量副图：标题加粗置顶，数值跟在标题后；选中 K 线时读选中日。
  Widget _volumePane(List<FinanceHistoryPoint> points, int? selected) {
    final theme = Theme.of(context);
    final index = selected != null && selected < points.length
        ? selected
        : (points.isEmpty ? null : points.length - 1);
    final point = index == null ? null : points[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(tr('成交量'),
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(width: 8),
            if (point != null)
              _metric(
                tr('量'),
                _formatVolume(point.volume),
                point.close >= point.open
                    ? _settings.upColor
                    : _settings.downColor,
              ),
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 52,
          child: CustomPaint(
            size: Size.infinite,
            painter: _VolumePainter(
              points: points,
              selected: index,
              upColor: _settings.upColor,
              downColor: _settings.downColor,
              gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
            ),
          ),
        ),
      ],
    );
  }

  Widget _macdPane(
    List<MacdPoint> values,
    String label, {
    double scale = 1,
    int? selected,
    int? axisSlots,
    bool barCenters = false,
  }) {
    final index = selected != null && selected < values.length
        ? selected
        : (values.isEmpty ? null : values.length - 1);
    final current = index == null ? null : values[index];
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(label,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(width: 8),
            if (current != null) ...<Widget>[
              _metric(tr('MACD'), current.histogram.toStringAsFixed(2),
                  theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              _metric('DIFF', current.dif.toStringAsFixed(2), _difColor),
              const SizedBox(width: 8),
              _metric('DEA', current.dea.toStringAsFixed(2), _deaColor),
            ],
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 62,
          child: CustomPaint(
            size: Size.infinite,
            painter: _MacdPainter(
              values: values,
              selected: index,
              scale: scale,
              axisSlots: axisSlots,
              barCenters: barCenters,
              upColor: _settings.upColor,
              downColor: _settings.downColor,
              difColor: _difColor,
              deaColor: _deaColor,
              gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
            ),
          ),
        ),
      ],
    );
  }

  Widget _kdjPane(List<KdjPoint> values, {int? selected}) {
    final index = selected != null && selected < values.length
        ? selected
        : (values.isEmpty ? null : values.length - 1);
    final current = index == null ? null : values[index];
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text('KDJ',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(width: 8),
            if (current != null) ...<Widget>[
              _metric('K', current.k.toStringAsFixed(1), _kColor),
              const SizedBox(width: 8),
              _metric('D', current.d.toStringAsFixed(1), _dColor),
              const SizedBox(width: 8),
              _metric('J', current.j.toStringAsFixed(1), _jColor),
            ],
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 62,
          child: CustomPaint(
            size: Size.infinite,
            painter: _KdjPainter(
              values: values,
              selected: index,
              kColor: _kColor,
              dColor: _dColor,
              jColor: _jColor,
              gridColor: theme.colorScheme.outlineVariant.withOpacity(0.45),
            ),
          ),
        ),
      ],
    );
  }

  Widget _metric(String name, String value, Color color) => RichText(
        key: ValueKey('finance-metric-$name'),
        text: TextSpan(
          children: <TextSpan>[
            TextSpan(
              text: '$name: ',
              style: TextStyle(
                  fontSize: 9.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                  fontSize: 9.5, color: color, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );

  static String _lastFive(String value) =>
      value.length > 5 ? value.substring(value.length - 5) : value;

  Widget _maLegend(String label, Color color) => Row(
        children: <Widget>[
          Container(width: 10, height: 2, color: color),
          const SizedBox(width: 3),
          Text(label, style: TextStyle(fontSize: 10, color: color)),
        ],
      );
}

/// K 线：缩放、拖动平移、十字线 OHLC、MA5/10/20 均线与成交量副图。
class FinanceCandleChart extends StatefulWidget {
  const FinanceCandleChart({
    super.key,
    required this.points,
    this.settings = const FinanceChartSettings(),
    this.priceDigits = 2,
    this.onRangeChanged,
    this.onWindowChanged,
    this.onSelectedChanged,
  });

  final List<FinanceHistoryPoint> points;
  final FinanceChartSettings settings;
  final int priceDigits;
  final void Function(double high, double low)? onRangeChanged;
  final void Function(int start, int end)? onWindowChanged;
  final void Function(int?)? onSelectedChanged;

  @override
  State<FinanceCandleChart> createState() => _FinanceCandleChartState();
}

class _FinanceCandleChartState extends State<FinanceCandleChart> {
  // 放大下限：至少保留 30 根，避免只剩一两根时失去 K 线形态。
  static const int _minVisible = 30;
  static const int _maxVisible = 500;
  int? _selected;
  int _visible = 120;
  int _end = 0; // 可见窗口右端（不含）；0 表示最新一根
  bool _scaling = false; // 缩放中，冻结横滑；拖动模式则由手掌按钮切换
  bool _dragMode = false;
  int _scaleStartVisible = 120;
  final GlobalKey _chartKey = GlobalKey();

  int get _length => widget.points.length;
  int get _effectiveEnd => _end <= 0 ? _length : _end.clamp(1, _length);
  int get _start => (_effectiveEnd - _visible).clamp(0, _length - 1);

  List<FinanceHistoryPoint> get _window {
    if (_length == 0) return const <FinanceHistoryPoint>[];
    return widget.points.sublist(_start, _effectiveEnd);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportRange());
  }

  @override
  void didUpdateWidget(covariant FinanceCandleChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportRange());
    }
  }

  void _reportRange() {
    final window = _window;
    if (window.isEmpty) return;
    if (widget.onRangeChanged != null) {
      var high = window.first.high;
      var low = window.first.low;
      for (final point in window) {
        if (point.high > high) high = point.high;
        if (point.low < low) low = point.low;
      }
      widget.onRangeChanged!(high, low);
    }
    widget.onWindowChanged?.call(_start, _effectiveEnd);
  }

  void _selectFromDx(double dx, double width) {
    if (_length == 0) return;
    const left = 8.0;
    const right = 52.0;
    final chartW = width - left - right;
    if (chartW <= 0) return;
    final window = _window;
    final slot = chartW / window.length;
    final index = ((dx - left) / slot).floor();
    if (index < 0 || index >= window.length) return;
    final next = _start + index;
    if (next == _selected) return;
    setState(() => _selected = next);
    widget.onSelectedChanged?.call(next);
  }

  /// 点击切换：已有光标时取消，否则在该位置出现光标。
  void _toggleSelectFromDx(double dx, double width) {
    if (_selected != null) {
      setState(() => _selected = null);
      widget.onSelectedChanged?.call(null);
      return;
    }
    _selectFromDx(dx, width);
  }

  int _clampVisible(int value) => value.clamp(
        _minVisible < _length ? _minVisible : 1,
        _maxVisible < _length ? _maxVisible : _length,
      );

  void _zoom(double factor) {
    if (_length == 0 || factor <= 0) return;
    setState(() {
      _visible = _clampVisible((_visible * factor).round());
      if (_end > 0 && _end < _visible) _end = _visible;
    });
    _reportRange();
  }

  void _onScaleStart(ScaleStartDetails _) {
    _scaling = true;
    _scaleStartVisible = _visible;
  }

  void _onScale(ScaleUpdateDetails details) {
    if (_length == 0) return;
    // 仅在光标消失时启用缩放，单指不做缩放，避免拖到端点后误放大。
    if (details.pointerCount < 2) return;
    var ratio = details.scale;
    if ((ratio - 1).abs() < 0.01 &&
        (details.horizontalScale - 1).abs() >= 0.01) {
      ratio = details.horizontalScale;
    }
    if (ratio <= 0) return;
    final next = _clampVisible((_scaleStartVisible / ratio).round());
    if (next != _visible) {
      setState(() => _visible = next);
      _reportRange();
    }
  }

  void _onScaleEnd(ScaleEndDetails _) {
    _scaling = false;
  }

  void _pan(double dx, double width) {
    if (_length == 0 || _scaling) return;
    const left = 8.0;
    const right = 52.0;
    final chartW = width - left - right;
    if (chartW <= 0) return;
    // 已到最左端再向右拖、或已到最新端再向左拖，都不应改变窗口。
    if ((dx > 0 && _effectiveEnd <= _visible) ||
        (dx < 0 && _effectiveEnd >= _length)) {
      return;
    }
    final slot = chartW / _visible;
    final shift = (dx / slot).round();
    if (shift == 0) return;
    setState(() {
      _end = (_effectiveEnd - shift)
          .clamp(_visible < _length ? _visible : 1, _length);
    });
    _reportRange();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final window = _window;
    // 光标仅在用户点选/长按时出现，取消后不再画十字线；副图各自回落到最新值。
    final selected =
        _selected != null && _selected! >= _start && _selected! < _effectiveEnd
            ? _selected
            : null;

    // 均线基于全序列计算再取当前窗口，避免缩放时 MA 抖动。
    final closes = widget.points.map((p) => p.close).toList(growable: false);
    final periods = widget.settings.maPeriods;
    final mas = <List<double?>>[
      for (final period in periods) movingAverage(closes, period),
    ];
    List<double?> slice(List<double?> source) => window.isEmpty
        ? const <double?>[]
        : source.sublist(_start, _effectiveEnd);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Align(
          alignment: Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                key: const ValueKey('finance-kline-drag-toggle'),
                tooltip: _dragMode ? tr('退出拖动') : tr('拖动模式'),
                icon: Icon(
                  Icons.pan_tool_alt,
                  size: 17,
                  color:
                      _dragMode ? Theme.of(context).colorScheme.primary : null,
                ),
                visualDensity: VisualDensity.compact,
                constraints: compactIconConstraints,
                padding: EdgeInsets.zero,
                onPressed: () => setState(() => _dragMode = !_dragMode),
              ),
              IconButton(
                key: const ValueKey('finance-kline-zoom-out'),
                tooltip: tr('缩小'),
                icon: const Icon(Icons.zoom_out, size: 17),
                visualDensity: VisualDensity.compact,
                constraints: compactIconConstraints,
                padding: EdgeInsets.zero,
                onPressed: () => _zoom(1.3),
              ),
              IconButton(
                key: const ValueKey('finance-kline-zoom-in'),
                tooltip: tr('放大'),
                icon: const Icon(Icons.zoom_in, size: 17),
                visualDensity: VisualDensity.compact,
                constraints: compactIconConstraints,
                padding: EdgeInsets.zero,
                onPressed: () => _zoom(0.75),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              // 光标出现时禁用双指缩放（留给长按拖动光标）；光标消失后才可缩放。
              final canScale = !_dragMode && _selected == null;
              return GestureDetector(
                key: _chartKey,
                behavior: HitTestBehavior.opaque,
                onScaleStart: canScale ? _onScaleStart : null,
                onScaleUpdate: canScale ? _onScale : null,
                onScaleEnd: canScale ? _onScaleEnd : null,
                onHorizontalDragUpdate: _dragMode
                    ? (details) => _pan(details.delta.dx, width)
                    : null,
                // 点击切换光标显隐；长按出现并拖动光标。
                onTapUp: (details) =>
                    _toggleSelectFromDx(details.localPosition.dx, width),
                onLongPressStart: (details) =>
                    _selectFromDx(details.localPosition.dx, width),
                onLongPressMoveUpdate: (details) =>
                    _selectFromDx(details.localPosition.dx, width),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _CandlePainter(
                    points: window,
                    selected: selected == null ? null : selected - _start,
                    maLines: <List<double?>>[
                      for (final line in mas) slice(line),
                    ],
                    showMa: widget.settings.showMa,
                    priceDigits: widget.priceDigits,
                    hollowUp: widget.settings.hollowUp,
                    hollowDown: widget.settings.hollowDown,
                    upColor: widget.settings.upColor,
                    downColor: widget.settings.downColor,
                    maColors: const <Color>[
                      Color(0xFFF5B400),
                      Color(0xFF3D8BFD),
                      Color(0xFFB06BE8),
                    ],
                    gridColor:
                        theme.colorScheme.outlineVariant.withOpacity(0.45),
                    labelColor: theme.colorScheme.onSurfaceVariant,
                    crossColor: theme.colorScheme.onSurface.withOpacity(0.45),
                    surfaceColor: theme.colorScheme.surface.withOpacity(0.86),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 分时走势图：点按或单指左右拖动选中某一分钟，画十字光标与该点读数。
class FinanceTrendChart extends StatefulWidget {
  const FinanceTrendChart({
    super.key,
    required this.points,
    required this.average,
    required this.volumes,
    required this.times,
    required this.baseline,
    required this.upColor,
    required this.downColor,
    required this.gridColor,
    required this.labelColor,
    required this.firstLabel,
    required this.lastLabel,
    required this.showAverage,
    required this.neutralColor,
    required this.averageColor,
    this.axisSlots,
    this.height = 250,
    this.onSelectedChanged,
  });

  final List<double> points;
  final List<double> average;
  final List<double> volumes;
  final List<String> times;
  final double baseline;
  final Color upColor;
  final Color downColor;
  final Color gridColor;
  final Color labelColor;
  final String firstLabel;
  final String lastLabel;
  final bool showAverage;
  final Color neutralColor;
  final Color averageColor;

  /// 全交易时间尺度下的横轴格数；为空时按已有数据铺满。
  final int? axisSlots;
  final double height;
  final void Function(int?)? onSelectedChanged;

  @override
  State<FinanceTrendChart> createState() => _FinanceTrendChartState();
}

class _FinanceTrendChartState extends State<FinanceTrendChart> {
  int? _selected;

  void _selectFromDx(double dx, double width) {
    if (widget.points.isEmpty) return;
    const left = 8.0;
    const right = 52.0;
    final chartW = width - left - right;
    if (chartW <= 0) return;
    final count = widget.points.length;
    final slots = (widget.axisSlots ?? count) - 1;
    if (slots <= 0) return;
    final index = (((dx - left) / chartW) * slots).round().clamp(0, count - 1);
    if (index != _selected) setState(() => _selected = index);
    widget.onSelectedChanged?.call(index);
  }

  /// 点击切换：已有光标时取消，否则在该位置出现光标。
  void _toggleSelectFromDx(double dx, double width) {
    if (_selected != null) {
      setState(() => _selected = null);
      widget.onSelectedChanged?.call(null);
      return;
    }
    _selectFromDx(dx, width);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 点击切换光标显隐；长按出现并拖动光标。
          onTapUp: (details) =>
              _toggleSelectFromDx(details.localPosition.dx, width),
          onLongPressStart: (details) =>
              _selectFromDx(details.localPosition.dx, width),
          onLongPressMoveUpdate: (details) =>
              _selectFromDx(details.localPosition.dx, width),
          child: SizedBox(
            height: widget.height,
            child: CustomPaint(
              size: Size.infinite,
              painter: _LinePainter(
                points: widget.points,
                average: widget.average,
                volumes: widget.volumes,
                baseline: widget.baseline,
                upColor: widget.upColor,
                downColor: widget.downColor,
                gridColor: widget.gridColor,
                labelColor: widget.labelColor,
                firstLabel: widget.firstLabel,
                lastLabel: widget.lastLabel,
                showAverage: widget.showAverage,
                neutralColor: widget.neutralColor,
                averageColor: widget.averageColor,
                axisSlots: widget.axisSlots,
                selected: _selected,
                selectedTime:
                    _selected != null && _selected! < widget.times.length
                        ? widget.times[_selected!]
                        : null,
                crossColor: theme.colorScheme.onSurface.withOpacity(0.45),
                surfaceColor: theme.colorScheme.surface.withOpacity(0.86),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.average,
    required this.volumes,
    required this.baseline,
    required this.upColor,
    required this.downColor,
    required this.gridColor,
    required this.labelColor,
    required this.firstLabel,
    required this.lastLabel,
    this.showAverage = true,
    this.neutralColor = const Color(0xFF757575),
    this.averageColor = const Color(0xE6D9A300),
    this.axisSlots,
    this.selected,
    this.selectedTime,
    this.crossColor = const Color(0x80666666),
    this.surfaceColor = const Color(0xE6FFFFFF),
  });

  final List<double> points;
  final List<double> average;
  final List<double> volumes;
  final double baseline;
  final Color upColor;
  final Color downColor;
  final Color gridColor;
  final Color labelColor;
  final bool showAverage;
  final Color neutralColor;
  final Color averageColor;
  final int? axisSlots;
  final String firstLabel;
  final String lastLabel;
  final int? selected;
  final String? selectedTime;
  final Color crossColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 52.0;
    const top = 10.0;
    const bottom = 20.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;
    final volH = h * 0.18;
    final priceH = h - volH - 6;
    final data = <double>[...points, ...average];
    final all = <double>[...data, baseline];
    var min = all.reduce((a, b) => a < b ? a : b);
    var max = all.reduce((a, b) => a > b ? a : b);
    final span = (max - min).abs() < 1e-6 ? 1.0 : max - min;
    // 数据整段落在 0 轴一侧时，另一侧只留极小余量且不分配刻度，
    // 避免没有数据的一侧空出大块画布、刻度挤在有数据的一侧。
    final hasAbove = data.any((v) => v > baseline);
    final hasBelow = data.any((v) => v < baseline);
    max = hasAbove ? max + span * 0.06 : baseline + span * 0.01;
    min = hasBelow ? min - span * 0.06 : baseline - span * 0.01;
    final digits = _priceDigits(all);
    final slots = (axisSlots ?? points.length) - 1;
    double x(int i) =>
        left + (points.length == 1 || slots <= 0 ? w / 2 : i / slots * w);
    double y(double v) =>
        top + priceH - ((v - min) / (max - min)).clamp(0.0, 1.0) * priceH;

    // 刻度固定含昨收 0%，图内右侧另标相对昨收的涨跌幅度。
    // 0 轴上下按各自空间分配档数：哪边空间小就少画几档；整段在一侧时另一侧不画刻度。
    const totalSteps = 4;
    final aboveSpan = max - baseline;
    final belowSpan = baseline - min;
    var aboveSteps = 0;
    var belowSteps = 0;
    if (hasAbove && hasBelow) {
      final fullSpan = aboveSpan + belowSpan;
      aboveSteps = (totalSteps * aboveSpan / fullSpan).round().clamp(1, 3);
      belowSteps = totalSteps - aboveSteps;
    } else if (hasAbove) {
      aboveSteps = totalSteps;
    } else if (hasBelow) {
      belowSteps = totalSteps;
    } else {
      // 全部持平：仅在 0 轴上下各画一档。
      aboveSteps = 1;
      belowSteps = 1;
    }
    final ticks = <double>[
      for (var i = aboveSteps; i >= 1; i--)
        baseline + aboveSpan * i / aboveSteps,
      baseline,
      for (var i = 1; i <= belowSteps; i++)
        baseline - belowSpan * i / belowSteps,
    ];
    for (final value in ticks) {
      canvas.drawLine(
        Offset(left, y(value)),
        Offset(left + w, y(value)),
        Paint()..color = gridColor,
      );
      _text(canvas, Offset(left + w + 5, y(value) - 6),
          _formatPrice(value, digits), labelColor, 9);
      if (baseline > 0) {
        final pct = (value - baseline) / baseline * 100;
        final pctText = '${pct > 0 ? '+' : ''}${pct.toStringAsFixed(2)}%';
        _rightText(canvas, left + w - 4, y(value) - 6, pctText,
            labelColor.withOpacity(0.8), 9);
      }
    }
    if (baseline > 0) {
      // 昨收 0 轴用淡虚线，避免和价格刻度网格一样抢眼。
      final zeroPaint = Paint()
        ..color = labelColor.withOpacity(0.35)
        ..strokeWidth = 0.8
        ..isAntiAlias = true;
      final zeroY = y(baseline);
      for (var dx = left; dx < left + w; dx += 8) {
        canvas.drawLine(
          Offset(dx, zeroY),
          Offset((dx + 4).clamp(left, left + w), zeroY),
          zeroPaint,
        );
      }
    }
    // 分时成交量副图：分钟成交量来自 trends2 的第 6 个字段。
    var maxVol = 0.0;
    for (final volume in volumes) {
      if (volume > maxVol) maxVol = volume;
    }
    if (maxVol > 0) {
      final volTop = top + priceH + 6;
      final volSlots = axisSlots ?? points.length;
      final slot = w / (volSlots < 1 ? 1 : volSlots);
      final body = slot.clamp(1.0, 5.0);
      for (var i = 0; i < points.length; i++) {
        final volume = i < volumes.length ? volumes[i] : 0;
        final barH = (volume / maxVol * volH).clamp(0.0, volH);
        // 分时成交量按该分钟相对上一分钟（首分钟相对昨收）的涨跌着色；
        // 持平时用中性灰，不红不绿。
        final previous = i > 0 ? points[i - 1] : baseline;
        final delta = points[i] - previous;
        final barColor =
            delta > 1e-9 ? upColor : (delta < -1e-9 ? downColor : neutralColor);
        canvas.drawRect(
          Rect.fromLTWH(
            x(i) - body / 2,
            volTop + volH - barH,
            body,
            barH,
          ),
          Paint()..color = barColor.withOpacity(0.55),
        );
      }
      // 与 K 线成交量副图一致：标题加粗置顶，数值跟在标题后。
      final volIndex = selected != null && selected! < volumes.length
          ? selected!
          : (volumes.isEmpty ? null : volumes.length - 1);
      final volText = volIndex == null ? '' : _formatVolume(volumes[volIndex]);
      _text(canvas, Offset(left + 2, volTop + 1), tr('成交量'), labelColor, 10,
          fontWeight: FontWeight.w700);
      if (volText.isNotEmpty) {
        _text(canvas, Offset(left + 42, volTop + 2), volText, labelColor, 9);
      }
    }

    if (showAverage) {
      _drawPath(canvas, x, y, average, averageColor, 1.2);
    }
    // 分时线以昨收（0 轴）为界：上方红、下方绿。
    _drawBaselineSplit(canvas, x, y, points);
    if (points.isNotEmpty) {
      var highIndex = 0;
      var lowIndex = 0;
      for (var i = 1; i < points.length; i++) {
        if (points[i] > points[highIndex]) highIndex = i;
        if (points[i] < points[lowIndex]) lowIndex = i;
      }
      _drawExtremeAnnotation(
        canvas,
        Offset(x(highIndex), y(points[highIndex])),
        _formatPrice(points[highIndex], digits),
        labelColor,
        left,
        left + w,
        top,
        top + priceH,
      );
      _drawExtremeAnnotation(
        canvas,
        Offset(x(lowIndex), y(points[lowIndex])),
        _formatPrice(points[lowIndex], digits),
        labelColor,
        left,
        left + w,
        top,
        top + priceH,
      );
    }
    // 十字光标：竖线取该分钟，水平线取该分钟价格；读数贴图像内侧边缘。
    if (selected != null && selected! >= 0 && selected! < points.length) {
      final cx = x(selected!);
      final cy = y(points[selected!]);
      final cross = Paint()
        ..color = crossColor
        ..strokeWidth = 0.8;
      canvas.drawLine(Offset(cx, top), Offset(cx, top + priceH), cross);
      canvas.drawLine(Offset(left, cy), Offset(left + w, cy), cross);
      final pct = baseline > 0 ? (points[selected!] / baseline - 1) * 100 : 0.0;
      final reading = TextPainter(
        text: TextSpan(
          text: '${_formatPrice(points[selected!], digits)}\n'
              '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(2)}%',
          style: TextStyle(
            color: labelColor,
            fontSize: 10,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      final boxW = reading.width + 10;
      final boxH = reading.height + 8;
      final panelOnRight = selected! < points.length / 2;
      final boxX = panelOnRight ? left + w - boxW - 4 : left + 4;
      final boxY = (cy - boxH / 2).clamp(top + 2, top + priceH - boxH - 2);
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(boxX, boxY, boxW, boxH),
        const Radius.circular(4),
      );
      canvas.drawRRect(box, Paint()..color = surfaceColor);
      canvas.drawRRect(
        box,
        Paint()
          ..color = gridColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
      reading.paint(canvas, Offset(boxX + 5, boxY + 4));
    }
    if (selected != null && selectedTime != null) {
      final raw = selectedTime!;
      final label = raw.length > 5 ? raw.substring(raw.length - 5) : raw;
      _text(
        canvas,
        Offset(left + (w - label.length * 5.2) / 2, size.height - 14),
        label,
        labelColor,
        9,
      );
    } else {
      _text(canvas, Offset(left, size.height - 14), firstLabel, labelColor, 9);
      _text(canvas, Offset(left + w - lastLabel.length * 5.2, size.height - 14),
          lastLabel, labelColor, 9);
    }
  }

  /// 以昨收价切分分时线：线段整体在 0 轴上方画红、下方画绿，
  /// 跨过 0 轴的那一小段用线性插值在交界处换色。
  void _drawBaselineSplit(
    Canvas canvas,
    double Function(int) x,
    double Function(double) y,
    List<double> values,
  ) {
    if (values.isEmpty) return;
    if (values.length == 1) {
      canvas.drawCircle(
        Offset(x(0), y(values.first)),
        1.8,
        Paint()..color = values.first >= baseline ? upColor : downColor,
      );
      return;
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round;
    for (var i = 0; i + 1 < values.length; i++) {
      final a = values[i];
      final b = values[i + 1];
      final aboveA = a >= baseline;
      final aboveB = b >= baseline;
      final start = Offset(x(i), y(a));
      final end = Offset(x(i + 1), y(b));
      if (aboveA == aboveB) {
        canvas.drawLine(
            start, end, paint..color = aboveA ? upColor : downColor);
        continue;
      }
      final t = (b - a).abs() < 1e-9
          ? 0.0
          : ((baseline - a) / (b - a)).clamp(0.0, 1.0);
      final crossing = Offset(
        start.dx + (end.dx - start.dx) * t,
        y(baseline),
      );
      canvas.drawLine(
          start, crossing, paint..color = aboveA ? upColor : downColor);
      canvas.drawLine(
          crossing, end, paint..color = aboveA ? downColor : upColor);
    }
  }

  void _drawPath(
      Canvas canvas,
      double Function(int) x,
      double Function(double) y,
      List<double> values,
      Color color,
      double width) {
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
  bool shouldRepaint(_LinePainter old) =>
      old.points != points ||
      old.average != average ||
      old.volumes != volumes ||
      old.baseline != baseline ||
      old.showAverage != showAverage ||
      old.averageColor != averageColor ||
      old.axisSlots != axisSlots ||
      old.selected != selected ||
      old.selectedTime != selectedTime ||
      old.crossColor != crossColor ||
      old.surfaceColor != surfaceColor;
}

class _MacdPainter extends CustomPainter {
  _MacdPainter({
    required this.values,
    this.selected,
    this.scale = 1,
    this.axisSlots,
    this.barCenters = false,
    required this.upColor,
    required this.downColor,
    required this.difColor,
    required this.deaColor,
    required this.gridColor,
  });

  final List<MacdPoint> values;
  final int? selected;
  final double scale;

  /// 分时全交易尺度下与主图共用横轴格数，保证柱、线与光标横向对齐。
  final int? axisSlots;

  /// K 线副图按每根实体的中心对齐，分时副图按分钟点对齐。
  final bool barCenters;
  final Color upColor;
  final Color downColor;
  final Color difColor;
  final Color deaColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 52.0;
    const top = 12.0;
    const bottom = 14.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (values.isEmpty || w <= 0 || h <= 0) return;
    var maxAbs = 0.0;
    for (final point in values) {
      for (final value in <double>[
        point.dif.abs(),
        point.dea.abs(),
        point.histogram.abs() / 2 * scale,
      ]) {
        if (value > maxAbs) maxAbs = value;
      }
    }
    if (maxAbs <= 0) maxAbs = 1;
    final zeroY = top + h / 2;
    double y(double value) =>
        zeroY - (value / maxAbs).clamp(-1.0, 1.0) * (h / 2);
    final slots = (axisSlots ?? values.length) - 1;
    double x(int i) => barCenters
        ? left + (i + 0.5) * w / values.length
        : left + (slots <= 0 ? w / 2 : i / slots * w);
    final slot = barCenters
        ? w / values.length
        : w / (axisSlots ?? values.length).clamp(1, 1 << 30);
    final body = slot.clamp(1.0, 6.0);

    for (final offset in <double>[top, zeroY, top + h]) {
      canvas.drawLine(
        Offset(left, offset),
        Offset(left + w, offset),
        Paint()..color = gridColor,
      );
    }
    for (var i = 0; i < values.length; i++) {
      final value = values[i].histogram / 2 * scale;
      final base = zeroY;
      final target = y(value);
      canvas.drawRect(
        Rect.fromLTWH(
          x(i) - body / 2,
          target < base ? target : base,
          body,
          (target - base).abs().clamp(0.6, h),
        ),
        Paint()..color = value >= 0 ? upColor : downColor,
      );
    }
    void line(double Function(MacdPoint) read, Color color) {
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final offset = Offset(x(i), y(read(values[i])));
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
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke,
      );
    }

    line((point) => point.dif, difColor);
    line((point) => point.dea, deaColor);
    if (selected != null && selected! >= 0 && selected! < values.length) {
      final cx = x(selected!);
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, top + h),
        Paint()
          ..color = gridColor
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_MacdPainter old) =>
      old.values != values ||
      old.selected != selected ||
      old.scale != scale ||
      old.axisSlots != axisSlots ||
      old.barCenters != barCenters ||
      old.upColor != upColor ||
      old.downColor != downColor ||
      old.difColor != difColor ||
      old.deaColor != deaColor;
}

class _KdjPainter extends CustomPainter {
  _KdjPainter({
    required this.values,
    this.selected,
    required this.kColor,
    required this.dColor,
    required this.jColor,
    required this.gridColor,
  });

  final List<KdjPoint> values;
  final int? selected;
  final Color kColor;
  final Color dColor;
  final Color jColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 52.0;
    const top = 12.0;
    const bottom = 14.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (values.isEmpty || w <= 0 || h <= 0) return;
    double y(double value) => top + h - (value.clamp(0.0, 100.0) / 100) * h;
    for (final value in <double>[0, 50, 100]) {
      canvas.drawLine(
        Offset(left, y(value)),
        Offset(left + w, y(value)),
        Paint()..color = gridColor,
      );
    }
    final slot = w / values.length;
    void line(double Function(KdjPoint) read, Color color) {
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final offset = Offset(left + i * slot + slot / 2, y(read(values[i])));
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
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke,
      );
    }

    line((point) => point.k, kColor);
    line((point) => point.d, dColor);
    line((point) => point.j, jColor);
    if (selected != null && selected! >= 0 && selected! < values.length) {
      final cx = left + selected! * slot + slot / 2;
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, top + h),
        Paint()
          ..color = gridColor
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_KdjPainter old) =>
      old.values != values ||
      old.selected != selected ||
      old.kColor != kColor ||
      old.dColor != dColor ||
      old.jColor != jColor ||
      old.gridColor != gridColor;
}

/// 成交量独立副图：柱色按当日涨跌，选中 K 线时画同步竖线。
class _VolumePainter extends CustomPainter {
  _VolumePainter({
    required this.points,
    required this.selected,
    required this.upColor,
    required this.downColor,
    required this.gridColor,
  });

  final List<FinanceHistoryPoint> points;
  final int? selected;
  final Color upColor;
  final Color downColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 52.0;
    const top = 4.0;
    const bottom = 6.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (points.isEmpty || w <= 0 || h <= 0) return;

    final slot = w / points.length;
    final body = (slot * 0.72).clamp(0.6, 9.0);
    final maxVol = points.map((p) => p.volume).reduce((a, b) => a > b ? a : b);
    canvas.drawLine(
      Offset(left, top + h),
      Offset(left + w, top + h),
      Paint()..color = gridColor,
    );
    if (maxVol > 0) {
      for (var i = 0; i < points.length; i++) {
        final point = points[i];
        final barH = (point.volume / maxVol * h).clamp(0.0, h);
        canvas.drawRect(
          Rect.fromLTWH(
            left + i * slot + (slot - body) / 2,
            top + h - barH,
            body,
            barH,
          ),
          Paint()
            ..color = (point.close >= point.open ? upColor : downColor)
                .withOpacity(0.55),
        );
      }
    }
    if (selected != null && selected! >= 0 && selected! < points.length) {
      final cx = left + selected! * slot + slot / 2;
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, top + h),
        Paint()
          ..color = gridColor
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_VolumePainter old) =>
      old.points != points ||
      old.selected != selected ||
      old.upColor != upColor ||
      old.downColor != downColor ||
      old.gridColor != gridColor;
}

class _CandlePainter extends CustomPainter {
  _CandlePainter({
    required this.points,
    required this.selected,
    required this.maLines,
    required this.showMa,
    required this.priceDigits,
    required this.hollowUp,
    required this.hollowDown,
    required this.upColor,
    required this.downColor,
    required this.maColors,
    required this.gridColor,
    required this.labelColor,
    required this.crossColor,
    required this.surfaceColor,
  });

  final List<FinanceHistoryPoint> points;
  final int? selected;
  final List<List<double?>> maLines;
  final bool showMa;
  final int priceDigits;
  final bool hollowUp;
  final bool hollowDown;
  final Color upColor;
  final Color downColor;
  final List<Color> maColors;
  final Color gridColor;
  final Color labelColor;
  final Color crossColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 52.0;
    const top = 10.0;
    const bottom = 16.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (points.isEmpty || w <= 0 || h <= 0) {
      _text(canvas, const Offset(8, 30), tr('暂无历史数据'), labelColor, 11);
      return;
    }

    final priceH = h;

    var min = points.map((p) => p.low).reduce((a, b) => a < b ? a : b);
    var max = points.map((p) => p.high).reduce((a, b) => a > b ? a : b);
    final maValues = <double>[
      for (final line in maLines) ...line.whereType<double>(),
    ];
    if (maValues.isNotEmpty) {
      min = maValues.reduce((a, b) => a < b ? a : b) < min
          ? maValues.reduce((a, b) => a < b ? a : b)
          : min;
      max = maValues.reduce((a, b) => a > b ? a : b) > max
          ? maValues.reduce((a, b) => a > b ? a : b)
          : max;
    }
    final span = (max - min).abs() < 1e-6 ? 1.0 : max - min;
    min -= span * 0.05;
    max += span * 0.05;
    double y(double v) =>
        top + priceH - ((v - min) / (max - min)).clamp(0.0, 1.0) * priceH;
    final slot = w / points.length;
    // 相邻 K 线之间留一点空隙；实体宽度随可视根数变化，放大时明显变宽。
    final body = (slot * 0.72).clamp(0.6, 28.0);

    // 价格网格与刻度
    for (var i = 0; i <= 3; i++) {
      final value = min + (max - min) * i / 3;
      canvas.drawLine(
        Offset(left, y(value)),
        Offset(left + w, y(value)),
        Paint()..color = gridColor,
      );
      _text(canvas, Offset(left + w + 5, y(value) - 6),
          _formatPrice(value, priceDigits), labelColor, 9);
    }

    // K 线实体与影线
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final rising = point.close >= point.open;
      final color = rising ? upColor : downColor;
      final cx = left + i * slot + slot / 2;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1;
      final topY = y(point.open > point.close ? point.open : point.close);
      final bottomY = y(point.open > point.close ? point.close : point.open);
      final rect = Rect.fromLTWH(
        cx - body / 2,
        topY,
        body,
        (bottomY - topY).clamp(1.0, priceH),
      );
      final hollow = rising ? hollowUp : hollowDown;
      if (hollow) {
        // 空心实体内部不画影线，避免中间那根竖线。
        canvas.drawLine(Offset(cx, y(point.high)), Offset(cx, topY), paint);
        canvas.drawLine(Offset(cx, bottomY), Offset(cx, y(point.low)), paint);
        canvas.drawRect(
          rect,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1,
        );
      } else {
        canvas.drawLine(
          Offset(cx, y(point.high)),
          Offset(cx, y(point.low)),
          paint,
        );
        canvas.drawRect(rect, paint);
      }
    }

    // 均线
    void drawMa(List<double?> values, Color color) {
      final path = Path();
      var started = false;
      for (var i = 0; i < values.length; i++) {
        final value = values[i];
        if (value == null) continue;
        final offset = Offset(left + i * slot + slot / 2, y(value));
        if (!started) {
          path.moveTo(offset.dx, offset.dy);
          started = true;
        } else {
          path.lineTo(offset.dx, offset.dy);
        }
      }
      if (started) {
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..strokeWidth = 1.1
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    if (showMa) {
      for (var i = 0; i < maLines.length; i++) {
        drawMa(maLines[i], maColors[i % maColors.length]);
      }
    }

    // 可视区最高/最低：从极值点引出短水平线，在图内标注数值。
    if (points.isNotEmpty) {
      var highIndex = 0;
      var lowIndex = 0;
      for (var i = 1; i < points.length; i++) {
        if (points[i].high > points[highIndex].high) highIndex = i;
        if (points[i].low < points[lowIndex].low) lowIndex = i;
      }
      _drawExtremeAnnotation(
        canvas,
        Offset(left + highIndex * slot + slot / 2, y(points[highIndex].high)),
        _formatPrice(points[highIndex].high, priceDigits),
        labelColor,
        left,
        left + w,
        top,
        top + priceH,
      );
      _drawExtremeAnnotation(
        canvas,
        Offset(left + lowIndex * slot + slot / 2, y(points[lowIndex].low)),
        _formatPrice(points[lowIndex].low, priceDigits),
        labelColor,
        left,
        left + w,
        top,
        top + priceH,
      );
    }

    // 十字线与选中读数：读数落在图内，避免和右侧坐标轴重叠。
    if (selected != null && selected! < points.length) {
      final cx = left + selected! * slot + slot / 2;
      final cy = y(points[selected!].close);
      final cross = Paint()
        ..color = crossColor
        ..strokeWidth = 0.8;
      canvas.drawLine(Offset(cx, top), Offset(cx, top + priceH), cross);
      canvas.drawLine(Offset(left, cy), Offset(left + w, cy), cross);
      final current = points[selected!];
      final reading = TextPainter(
        text: TextSpan(
          text: '${current.date}\n'
              '开 ${_formatPrice(current.open, priceDigits)}  '
              '高 ${_formatPrice(current.high, priceDigits)}\n'
              '低 ${_formatPrice(current.low, priceDigits)}  '
              '收 ${_formatPrice(current.close, priceDigits)}',
          style: TextStyle(
            color: labelColor,
            fontSize: 9,
            height: 1.35,
            fontWeight: FontWeight.w500,
          ),
        ),
        textAlign: TextAlign.left,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - 10);
      final boxW = reading.width + 10;
      final boxH = reading.height + 8;
      // 选中点在左半边时读数贴右边框内侧；中间按右半边算，贴左边框。
      final panelOnRight = selected! < points.length / 2;
      final boxX = panelOnRight ? left + w - boxW - 4 : left + 4;
      final boxY = (cy - boxH / 2).clamp(top + 2, top + priceH - boxH - 2);
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(boxX, boxY, boxW, boxH),
        const Radius.circular(4),
      );
      canvas.drawRRect(box, Paint()..color = surfaceColor);
      canvas.drawRRect(
        box,
        Paint()
          ..color = gridColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
      reading.paint(canvas, Offset(boxX + 5, boxY + 4));
    }

    // 横轴多标几个日期，省去年份；窄屏时退回首尾两个。
    final short = points.map((p) => _shortDate(p.date)).toList();
    final narrow = w < 230 || short.length < 3;
    final indices = narrow
        ? <int>[0, short.length - 1]
        : <int>[0, short.length ~/ 3, short.length * 2 ~/ 3, short.length - 1];
    final seen = <int>{};
    for (final i in indices) {
      if (!seen.add(i)) continue;
      final label = short[i];
      final textW = label.length * 5.2;
      var dx =
          left + (points.length == 1 ? w / 2 : i / (points.length - 1) * w);
      if (i == 0) {
        dx = left;
      } else if (i == points.length - 1) {
        dx = left + w - textW;
      } else {
        dx -= textW / 2;
      }
      _text(canvas, Offset(dx, size.height - 13), label, labelColor, 9);
    }
  }

  @override
  bool shouldRepaint(_CandlePainter old) =>
      old.points != points ||
      old.selected != selected ||
      old.maLines != maLines ||
      old.showMa != showMa ||
      old.priceDigits != priceDigits ||
      old.hollowUp != hollowUp ||
      old.hollowDown != hollowDown ||
      old.upColor != upColor ||
      old.downColor != downColor ||
      old.labelColor != labelColor ||
      old.crossColor != crossColor ||
      old.surfaceColor != surfaceColor;
}

class _ChartSettingsDialog extends StatefulWidget {
  const _ChartSettingsDialog({required this.initial});

  final FinanceChartSettings initial;

  @override
  State<_ChartSettingsDialog> createState() => _ChartSettingsDialogState();
}

class _ChartSettingsDialogState extends State<_ChartSettingsDialog> {
  late final List<TextEditingController> _ma = <TextEditingController>[
    for (final period in widget.initial.maPeriods)
      TextEditingController(text: '$period'),
  ];
  late final TextEditingController _fast =
      TextEditingController(text: '${widget.initial.macdFast}');
  late final TextEditingController _slow =
      TextEditingController(text: '${widget.initial.macdSlow}');
  late final TextEditingController _signal =
      TextEditingController(text: '${widget.initial.macdSignal}');
  late final TextEditingController _fsFast =
      TextEditingController(text: '${widget.initial.macdFsFast}');
  late final TextEditingController _fsSlow =
      TextEditingController(text: '${widget.initial.macdFsSlow}');
  late final TextEditingController _fsSignal =
      TextEditingController(text: '${widget.initial.macdFsSignal}');
  late final TextEditingController _kdjN =
      TextEditingController(text: '${widget.initial.kdjN}');
  late final TextEditingController _kdjM1 =
      TextEditingController(text: '${widget.initial.kdjM1}');
  late final TextEditingController _kdjM2 =
      TextEditingController(text: '${widget.initial.kdjM2}');

  late bool _showMa = widget.initial.showMa;
  late bool _showMacd = widget.initial.showMacd;
  late bool _showKdj = widget.initial.showKdj;
  late bool _showMacdFs = widget.initial.showMacdFs;
  late bool _showAverage = widget.initial.showAverage;
  late bool _hollowUp = widget.initial.hollowUp;
  late bool _hollowDown = widget.initial.hollowDown;
  late int _upColorValue = widget.initial.upColor.value;
  late int _downColorValue = widget.initial.downColor.value;

  int _number(TextEditingController controller, int fallback) =>
      int.tryParse(controller.text.trim()) ?? fallback;

  @override
  void dispose() {
    for (final controller in _ma) {
      controller.dispose();
    }
    _fast.dispose();
    _slow.dispose();
    _signal.dispose();
    _fsFast.dispose();
    _fsSlow.dispose();
    _fsSignal.dispose();
    _kdjN.dispose();
    _kdjM1.dispose();
    _kdjM2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      title: Text(tr('指标与样式'),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _toggleChip(
                  tr('均价线'),
                  _showAverage,
                  'finance-chart-toggle-average',
                  () => setState(() => _showAverage = !_showAverage)),
              const SizedBox(height: 8),
              _toggleChip(
                  '${tr('MACDFS')} 2倍率（DIFF-DEA）',
                  _showMacdFs,
                  'finance-chart-toggle-macdfs',
                  () => setState(() => _showMacdFs = !_showMacdFs)),
              if (_showMacdFs)
                _paramFields(
                    <TextEditingController>[_fsFast, _fsSlow, _fsSignal],
                    <String>[tr('快线'), tr('慢线'), tr('信号')],
                    'macdfs'),
              const SizedBox(height: 8),
              _toggleChip(tr('均线'), _showMa, 'finance-chart-toggle-ma',
                  () => setState(() => _showMa = !_showMa)),
              if (_showMa)
                _paramFields(_ma, <String>['MA1', 'MA2', 'MA3'], 'ma'),
              const SizedBox(height: 8),
              _toggleChip(
                  '${tr('MACD')} 2倍率（DIFF-DEA）',
                  _showMacd,
                  'finance-chart-toggle-macd',
                  () => setState(() => _showMacd = !_showMacd)),
              if (_showMacd)
                _paramFields(<TextEditingController>[_fast, _slow, _signal],
                    <String>[tr('快线'), tr('慢线'), tr('信号')], 'macd'),
              const SizedBox(height: 8),
              _toggleChip(tr('KDJ'), _showKdj, 'finance-chart-toggle-kdj',
                  () => setState(() => _showKdj = !_showKdj)),
              if (_showKdj)
                _paramFields(<TextEditingController>[_kdjN, _kdjM1, _kdjM2],
                    <String>[tr('周期'), tr('K 平滑'), tr('D 平滑')], 'kdj'),
              const SizedBox(height: 12),
              _candleStyleRow(
                tr('看涨'),
                _upColorValue,
                _hollowUp,
                (color) => setState(() => _upColorValue = color),
                (hollow) => setState(() => _hollowUp = hollow),
              ),
              _candleStyleRow(
                tr('看跌'),
                _downColorValue,
                _hollowDown,
                (color) => setState(() => _downColorValue = color),
                (hollow) => setState(() => _hollowDown = hollow),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('取消')),
        ),
        FilledButton(
          key: const ValueKey('finance-chart-settings-confirm'),
          onPressed: () => Navigator.of(context).pop(
            FinanceChartSettings(
              maPeriods: <int>[
                for (final controller in _ma)
                  _number(controller, 5).clamp(2, 250),
              ],
              showMa: _showMa,
              showMacd: _showMacd,
              showKdj: _showKdj,
              showMacdFs: _showMacdFs,
              showAverage: _showAverage,
              macdFast: _number(_fast, 12).clamp(2, 100),
              macdSlow: _number(_slow, 26).clamp(3, 200),
              macdSignal: _number(_signal, 9).clamp(2, 100),
              macdFsFast: _number(_fsFast, 12).clamp(2, 100),
              macdFsSlow: _number(_fsSlow, 26).clamp(3, 200),
              macdFsSignal: _number(_fsSignal, 9).clamp(2, 100),
              macdScale: 2,
              macdFsScale: 2,
              kdjN: _number(_kdjN, 9).clamp(2, 100),
              kdjM1: _number(_kdjM1, 3).clamp(1, 100),
              kdjM2: _number(_kdjM2, 3).clamp(1, 100),
              hollowUp: _hollowUp,
              hollowDown: _hollowDown,
              upColorValue: _upColorValue,
              downColorValue: _downColorValue,
            ),
          ),
          child: Text(tr('保存')),
        ),
      ],
    );
  }

  /// 参数组开关：文字本身即按钮，选中只加底色，不额外画指示条。
  Widget _toggleChip(
    String label,
    bool selected,
    String keyName,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: ValueKey(keyName),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary.withOpacity(0.14)
                : scheme.onSurface.withOpacity(0.05),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  /// 参数输入框：固定宽高、圆角矩形，放不下时自动换行。
  Widget _paramFields(
    List<TextEditingController> controllers,
    List<String> captions,
    String prefix,
  ) =>
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6, left: 2),
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (var i = 0; i < controllers.length; i++)
              SizedBox(
                width: 78,
                height: 44,
                child: TextField(
                  key: ValueKey('finance-chart-field-$prefix-$i'),
                  controller: controllers[i],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    labelText: captions[i],
                    labelStyle: const TextStyle(fontSize: 11),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _candleStyleRow(
    String label,
    int colorValue,
    bool hollow,
    ValueChanged<int> onColor,
    ValueChanged<bool> onHollow,
  ) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: <Widget>[
            SizedBox(
                width: 30,
                child: Text(label, style: const TextStyle(fontSize: 11.5))),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () async {
                final picked = await _pickColor(context, colorValue);
                if (picked != null) onColor(picked);
              },
              child: Container(
                width: 26,
                height: 20,
                decoration: BoxDecoration(
                  color: Color(colorValue),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 104,
              child: MiniSegmented<bool>(
                expanded: true,
                height: 26,
                options: <MiniSegmentedOption<bool>>[
                  MiniSegmentedOption<bool>(
                    value: true,
                    label: tr('空心'),
                    key: const ValueKey('finance-chart-hollow'),
                  ),
                  MiniSegmentedOption<bool>(
                    value: false,
                    label: tr('实心'),
                    key: const ValueKey('finance-chart-solid'),
                  ),
                ],
                selected: hollow,
                onChanged: onHollow,
              ),
            ),
          ],
        ),
      );

  Future<int?> _pickColor(BuildContext context, int current) => showDialog<int>(
        context: context,
        builder: (context) => AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          title: Text(tr('选择颜色'),
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          content: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              for (final value in <int>[
                _upColor.value,
                _downColor.value,
                0xFFF5B400,
                0xFF3D8BFD,
                0xFFB06BE8,
                0xFF8E8E93,
                0xFFFFFFFF,
                0xFF000000,
              ])
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(value),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Color(value),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: value == current
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                        width: value == current ? 2 : 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('取消')),
            ),
          ],
        ),
      );
}

void _dashedLine(Canvas canvas, Offset start, Offset end, Color color) {
  const dash = 5.0;
  const gap = 4.0;
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1
    ..style = PaintingStyle.stroke;
  var dx = start.dx;
  while (dx < end.dx) {
    final next = (dx + dash).clamp(start.dx, end.dx);
    canvas.drawLine(Offset(dx, start.dy), Offset(next, end.dy), paint);
    dx += dash + gap;
  }
}

/// 高/低点标注：短水平引线 + 箭头指向极值，数值放在空间较大的一侧。
void _drawExtremeAnnotation(
  Canvas canvas,
  Offset point,
  String text,
  Color color,
  double left,
  double right,
  double top,
  double bottom,
) {
  final label = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  var toRight = point.dx <= (left + right) / 2;
  if (toRight && right - point.dx < label.width + 22) toRight = false;
  if (!toRight && point.dx - left < label.width + 22) toRight = true;
  final dir = toRight ? 1.0 : -1.0;
  final lineEnd = Offset(point.dx + dir * 15, point.dy);
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1;
  canvas.drawLine(point, lineEnd, paint);
  canvas.drawLine(
    point,
    Offset(point.dx + dir * 5, point.dy - 3),
    paint,
  );
  canvas.drawLine(
    point,
    Offset(point.dx + dir * 5, point.dy + 3),
    paint,
  );
  var textX = toRight ? lineEnd.dx + 3 : lineEnd.dx - 3 - label.width;
  textX = textX.clamp(left, right - label.width);
  final textY = (point.dy - label.height / 2).clamp(top, bottom - label.height);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(textX - 2, textY - 1, label.width + 4, label.height + 2),
      const Radius.circular(3),
    ),
    Paint()..color = color.withOpacity(0.12),
  );
  label.paint(canvas, Offset(textX, textY));
}

void _text(
  Canvas canvas,
  Offset offset,
  String text,
  Color color,
  double size, {
  FontWeight fontWeight = FontWeight.normal,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: size, fontWeight: fontWeight),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, offset);
}

/// 右对齐文字：用于图内右侧刻度，避免文字压到主图边界。
void _rightText(Canvas canvas, double right, double top, String text,
    Color color, double size) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: size),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, Offset(right - painter.width, top));
}
