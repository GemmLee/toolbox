import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/mini_segmented.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';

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
  });

  final List<FinanceHistoryPoint> points;
  final double height;
  final double divisor;
  final String unit;
  final Color? accentColor;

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
  });

  final List<FinanceHistoryPoint> points;
  final int? selected;
  final Color barColor;
  final Color accentColor;
  final Color gridColor;
  final Color labelColor;
  final double divisor;
  final String unit;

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
    final min = points.map((p) => p.close).reduce((a, b) => a < b ? a : b);
    final base = min < 0 ? 0.0 : min * 0.85;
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
    for (var i = 0; i < points.length; i++) {
      final isSelected = selected == i;
      final value = points[i].close;
      final h = ((value - base) / span).clamp(0.0, 1.0) * chartH;
      final x = left + i * slot + (slot - barWidth) / 2;
      if (isSelected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 2, top - 2, barWidth + 4, chartH + 4),
            const Radius.circular(3),
          ),
          Paint()..color = accentColor.withOpacity(0.16),
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top + chartH - h, barWidth, h),
          const Radius.circular(1),
        ),
        Paint()..color = isSelected ? accentColor : barColor.withOpacity(0.62),
      );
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
      oldDelegate.points != points || oldDelegate.selected != selected;
}

/// 指数图表弹层：分时 / 日K / 周K / 月K 四选一。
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
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FinanceChartSheet(
          instrument: instrument,
          repository: repository,
          quote: quote,
          initialMode: initialMode,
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
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FinanceEtfHistorySheet(
          etf: etf,
          repository: repository,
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.58,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      widget.etf.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('finance-etf-history-refresh'),
                    tooltip: tr('刷新'),
                    icon: const Icon(Icons.refresh, size: 19),
                    visualDensity: VisualDensity.compact,
                    constraints: compactIconConstraints,
                    padding: EdgeInsets.zero,
                    onPressed: () => _load(force: true),
                  ),
                  IconButton(
                    key: const ValueKey('finance-etf-history-close'),
                    tooltip: tr('关闭'),
                    icon: const Icon(Icons.close, size: 19),
                    visualDensity: VisualDensity.compact,
                    constraints: compactIconConstraints,
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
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
  bool _loading = true;
  bool _stale = false;
  DateTime? _asOf;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _load();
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
      limit: 120,
      klt: klt,
      force: force,
    );
    if (!mounted) return;
    setState(() {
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.68,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr(widget.instrument.name),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (widget.quote != null)
                          Text(
                            '${widget.quote!.price.toStringAsFixed(2)}  '
                            '${widget.quote!.changePercent >= 0 ? '+' : ''}'
                            '${widget.quote!.changePercent.toStringAsFixed(2)}%',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: widget.quote!.up
                                  ? const Color(0xFFD93B48)
                                  : const Color(0xFF2E9E5B),
                            ),
                          ),
                      ],
                    ),
                  ),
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
                    key: const ValueKey('finance-chart-close'),
                    tooltip: tr('关闭'),
                    icon: const Icon(Icons.close, size: 19),
                    visualDensity: VisualDensity.compact,
                    constraints: compactIconConstraints,
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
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
              const SizedBox(height: 8),
              FinanceDataStamp(asOf: _asOf, stale: _stale),
              if (_loading)
                const Expanded(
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

  Widget _trendChart() {
    if (_trends.isEmpty) {
      return Expanded(
        child: Center(
          child: SmallHint(text: tr('该标的暂无分时数据，可切换日K')),
        ),
      );
    }
    return Expanded(
      child: CustomPaint(
        size: Size.infinite,
        painter: _LinePainter(
          points: _trends.map((p) => p.price).toList(),
          average: _trends.map((p) => p.average).toList(),
          baseline: widget.quote?.price ?? 0,
          lineColor: Theme.of(context).colorScheme.primary,
          gridColor:
              Theme.of(context).colorScheme.outlineVariant.withOpacity(0.45),
          labelColor: Theme.of(context).colorScheme.onSurfaceVariant,
          firstLabel:
              _trends.first.time.substring(_trends.first.time.length - 5),
          lastLabel: _trends.last.time.substring(_trends.last.time.length - 5),
        ),
      ),
    );
  }

  Widget _candleChart() {
    if (_history.isEmpty) {
      return Expanded(
        child: Center(child: SmallHint(text: tr('暂无历史数据'))),
      );
    }
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              _maLegend(tr('MA5'), const Color(0xFFF5B400)),
              const SizedBox(width: 10),
              _maLegend(tr('MA10'), const Color(0xFF3D8BFD)),
              const SizedBox(width: 10),
              _maLegend(tr('MA20'), const Color(0xFFB06BE8)),
            ],
          ),
          const SizedBox(height: 2),
          Expanded(child: FinanceCandleChart(points: _history)),
        ],
      ),
    );
  }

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
    this.showVolume = true,
  });

  final List<FinanceHistoryPoint> points;
  final bool showVolume;

  @override
  State<FinanceCandleChart> createState() => _FinanceCandleChartState();
}

class _FinanceCandleChartState extends State<FinanceCandleChart> {
  static const int _minVisible = 12;
  static const int _maxVisible = 250;
  int? _selected;
  int _visible = 60;
  int _end = 0; // 可见窗口右端（不含）；0 表示最新一根

  int get _length => widget.points.length;
  int get _effectiveEnd => _end <= 0 ? _length : _end.clamp(1, _length);
  int get _start => (_effectiveEnd - _visible).clamp(0, _length - 1);

  List<FinanceHistoryPoint> get _window {
    if (_length == 0) return const <FinanceHistoryPoint>[];
    return widget.points.sublist(_start, _effectiveEnd);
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
    setState(() => _selected = _start + index);
  }

  void _onScale(ScaleUpdateDetails details) {
    if (_length == 0) return;
    final next = (_visible / details.scale).round().clamp(
          _minVisible < _length ? _minVisible : 1,
          _maxVisible < _length ? _maxVisible : _length,
        );
    if (next != _visible) setState(() => _visible = next);
  }

  void _pan(double dx, double width) {
    if (_length == 0) return;
    const left = 8.0;
    const right = 52.0;
    final chartW = width - left - right;
    if (chartW <= 0) return;
    final slot = chartW / _visible;
    final shift = (dx / slot).round();
    if (shift == 0) return;
    setState(() {
      _end = (_effectiveEnd - shift)
          .clamp(_visible < _length ? _visible : 1, _length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final window = _window;
    final selected =
        _selected != null && _selected! >= _start && _selected! < _effectiveEnd
            ? _selected
            : (window.isEmpty ? null : _effectiveEnd - 1);
    final point = selected == null ? null : widget.points[selected];

    // 均线基于全序列计算再取当前窗口，避免缩放时 MA 抖动。
    final closes = widget.points.map((p) => p.close).toList(growable: false);
    final ma5 = movingAverage(closes, 5);
    final ma10 = movingAverage(closes, 10);
    final ma20 = movingAverage(closes, 20);
    List<double?> slice(List<double?> source) => window.isEmpty
        ? const <double?>[]
        : source.sublist(_start, _effectiveEnd);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (_) {},
                onScaleUpdate: _onScale,
                onHorizontalDragUpdate: (details) =>
                    _pan(details.delta.dx, width),
                onTapDown: (details) =>
                    _selectFromDx(details.localPosition.dx, width),
                onLongPressMoveUpdate: (details) =>
                    _selectFromDx(details.localPosition.dx, width),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _CandlePainter(
                    points: window,
                    selected: selected == null ? null : selected - _start,
                    ma5: slice(ma5),
                    ma10: slice(ma10),
                    ma20: slice(ma20),
                    showVolume: widget.showVolume,
                    upColor: const Color(0xFFD93B48),
                    downColor: const Color(0xFF2E9E5B),
                    ma5Color: const Color(0xFFF5B400),
                    ma10Color: const Color(0xFF3D8BFD),
                    ma20Color: const Color(0xFFB06BE8),
                    gridColor:
                        theme.colorScheme.outlineVariant.withOpacity(0.45),
                    labelColor: theme.colorScheme.onSurfaceVariant,
                    crossColor: theme.colorScheme.onSurface.withOpacity(0.45),
                  ),
                ),
              );
            },
          ),
        ),
        if (point != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 8),
            child: Text(
              '${point.date}  开 ${point.open.toStringAsFixed(2)}  '
              '高 ${point.high.toStringAsFixed(2)}  '
              '低 ${point.low.toStringAsFixed(2)}  '
              '收 ${point.close.toStringAsFixed(2)}',
              style: TextStyle(
                  fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 2, left: 8),
          child: SmallHint(
            text: tr('双指缩放 · 左右拖动平移 · 点按看 OHLC'),
          ),
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.average,
    required this.baseline,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
    required this.firstLabel,
    required this.lastLabel,
  });

  final List<double> points;
  final List<double> average;
  final double baseline;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final String firstLabel;
  final String lastLabel;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 52.0;
    const top = 10.0;
    const bottom = 20.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;
    final all = <double>[...points, ...average, baseline];
    var min = all.reduce((a, b) => a < b ? a : b);
    var max = all.reduce((a, b) => a > b ? a : b);
    final span = (max - min).abs() < 1e-6 ? 1.0 : max - min;
    min -= span * 0.06;
    max += span * 0.06;
    double x(int i) =>
        left + (points.length == 1 ? w / 2 : i / (points.length - 1) * w);
    double y(double v) =>
        top + h - ((v - min) / (max - min)).clamp(0.0, 1.0) * h;

    for (var i = 0; i <= 3; i++) {
      final value = min + (max - min) * i / 3;
      canvas.drawLine(
        Offset(left, y(value)),
        Offset(left + w, y(value)),
        Paint()..color = gridColor,
      );
      _text(canvas, Offset(left + w + 5, y(value) - 6),
          value.toStringAsFixed(2), labelColor, 9);
    }
    if (baseline > 0) {
      canvas.drawLine(
        Offset(left, y(baseline)),
        Offset(left + w, y(baseline)),
        Paint()
          ..color = labelColor
          ..strokeWidth = 0.8
          ..isAntiAlias = true,
      );
    }
    _drawPath(canvas, x, y, average, gridColor, 1.0);
    _drawPath(canvas, x, y, points, lineColor, 1.8);
    _text(canvas, Offset(left, size.height - 14), firstLabel, labelColor, 9);
    _text(canvas, Offset(left + w - lastLabel.length * 5.2, size.height - 14),
        lastLabel, labelColor, 9);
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
      old.points != points || old.average != average;
}

class _CandlePainter extends CustomPainter {
  _CandlePainter({
    required this.points,
    required this.selected,
    required this.ma5,
    required this.ma10,
    required this.ma20,
    required this.showVolume,
    required this.upColor,
    required this.downColor,
    required this.ma5Color,
    required this.ma10Color,
    required this.ma20Color,
    required this.gridColor,
    required this.labelColor,
    required this.crossColor,
  });

  final List<FinanceHistoryPoint> points;
  final int? selected;
  final List<double?> ma5;
  final List<double?> ma10;
  final List<double?> ma20;
  final bool showVolume;
  final Color upColor;
  final Color downColor;
  final Color ma5Color;
  final Color ma10Color;
  final Color ma20Color;
  final Color gridColor;
  final Color labelColor;
  final Color crossColor;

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

    final volH = showVolume ? h * 0.18 : 0.0;
    final priceH = h - volH - (showVolume ? 6 : 0);
    final priceBottom = top + priceH;

    var min = points.map((p) => p.low).reduce((a, b) => a < b ? a : b);
    var max = points.map((p) => p.high).reduce((a, b) => a > b ? a : b);
    final maValues = <double>[
      ...ma5.whereType<double>(),
      ...ma10.whereType<double>(),
      ...ma20.whereType<double>(),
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
    final body = slot.clamp(1.2, 9.0);

    // 价格网格与刻度
    for (var i = 0; i <= 3; i++) {
      final value = min + (max - min) * i / 3;
      canvas.drawLine(
        Offset(left, y(value)),
        Offset(left + w, y(value)),
        Paint()..color = gridColor,
      );
      _text(canvas, Offset(left + w + 5, y(value) - 6),
          value.toStringAsFixed(value >= 1000 ? 0 : 2), labelColor, 9);
    }

    // K 线实体与影线
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final rising = point.close >= point.open;
      final color = rising ? upColor : downColor;
      final cx = left + i * slot + slot / 2;
      final paint = Paint()..color = color;
      canvas.drawLine(
        Offset(cx, y(point.high)),
        Offset(cx, y(point.low)),
        paint..strokeWidth = 1,
      );
      final topY = y(point.open > point.close ? point.open : point.close);
      final bottomY = y(point.open > point.close ? point.close : point.open);
      canvas.drawRect(
        Rect.fromLTWH(
            cx - body / 2, topY, body, (bottomY - topY).clamp(1.0, priceH)),
        paint,
      );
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

    drawMa(ma5, ma5Color);
    drawMa(ma10, ma10Color);
    drawMa(ma20, ma20Color);

    // 成交量副图
    if (showVolume) {
      final volTop = priceBottom + 6;
      final maxVol =
          points.map((p) => p.volume).reduce((a, b) => a > b ? a : b);
      canvas.drawLine(
        Offset(left, volTop + volH),
        Offset(left + w, volTop + volH),
        Paint()..color = gridColor,
      );
      if (maxVol > 0) {
        for (var i = 0; i < points.length; i++) {
          final point = points[i];
          final barH = (point.volume / maxVol * volH).clamp(0.0, volH);
          canvas.drawRect(
            Rect.fromLTWH(
              left + i * slot + (slot - body) / 2,
              volTop + volH - barH,
              body,
              barH,
            ),
            Paint()
              ..color = (point.close >= point.open ? upColor : downColor)
                  .withOpacity(0.55),
          );
        }
      }
      _text(canvas, Offset(left + 2, volTop + 1), tr('成交量'), labelColor, 8);
    }

    // 十字线
    if (selected != null && selected! < points.length) {
      final cx = left + selected! * slot + slot / 2;
      final cy = y(points[selected!].close);
      final cross = Paint()
        ..color = crossColor
        ..strokeWidth = 0.8;
      canvas.drawLine(Offset(cx, top), Offset(cx, top + priceH), cross);
      canvas.drawLine(Offset(left, cy), Offset(left + w, cy), cross);
      _text(canvas, Offset(left + w + 5, cy - 6),
          points[selected!].close.toStringAsFixed(2), labelColor, 9);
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
  bool shouldRepaint(_CandlePainter old) =>
      old.points != points ||
      old.selected != selected ||
      old.ma5 != ma5 ||
      old.ma10 != ma10 ||
      old.ma20 != ma20 ||
      old.showVolume != showVolume;
}

void _text(
    Canvas canvas, Offset offset, String text, Color color, double size) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: size),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, offset);
}
