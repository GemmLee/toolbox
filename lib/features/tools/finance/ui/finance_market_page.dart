import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../finance_board_page.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';
import 'finance_charts.dart';

/// 市场行情：全市场成交额、涨跌广度、情绪、ETF 资金流与历史走势。
class FinanceMarketPage extends StatefulWidget {
  const FinanceMarketPage({super.key, required this.repository});

  final FinanceRepository repository;

  @override
  State<FinanceMarketPage> createState() => _FinanceMarketPageState();
}

class _FinanceMarketPageState extends State<FinanceMarketPage> {
  static const Color _up = Color(0xFFD93B48);
  static const Color _down = Color(0xFF2E9E5B);

  List<FinanceIndustry> _industries = const <FinanceIndustry>[];
  List<FinanceEtfFlow> _etfs = const <FinanceEtfFlow>[];
  List<FinanceQuote> _marketQuotes = const <FinanceQuote>[];
  List<FinanceHistoryPoint> _turnoverHistory = const <FinanceHistoryPoint>[];
  List<FinanceBreadthPoint> _breadthHistory = const <FinanceBreadthPoint>[];
  String _breadthSeries = 'all';
  FinanceBreadth? _breadth;
  bool _loading = false;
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
    // 非交易时段仓库只读缓存，异步读盘期间也不需要显示整页 loading。
    if (force || FinanceTradingClock.inUpdateWindow()) {
      setState(() => _loading = true);
    }
    final results = await Future.wait(<Future<dynamic>>[
      widget.repository.industries(force: force),
      widget.repository.etfs(force: force),
      widget.repository.marketQuotes(force: force),
      widget.repository.turnoverHistory(40, force: force),
      widget.repository.breadth(force: force),
    ]);
    final breadthHistory = await widget.repository.breadthHistory();
    if (!mounted) return;
    final industries = results[0] as FinanceResult<FinanceIndustry>;
    final etfs = results[1] as FinanceResult<FinanceEtfFlow>;
    final marketQuotes = results[2] as FinanceResult<FinanceQuote>;
    final turnover = results[3] as FinanceResult<FinanceHistoryPoint>;
    final breadth = results[4] as FinanceResult<FinanceBreadth>;
    setState(() {
      _industries = industries.data;
      _etfs = etfs.data;
      _marketQuotes = marketQuotes.data;
      _turnoverHistory = turnover.data;
      _breadth = breadth.data.isEmpty ? null : breadth.data.first;
      _breadthHistory = breadthHistory.data;
      _stale = industries.stale ||
          etfs.stale ||
          marketQuotes.stale ||
          turnover.stale ||
          breadth.stale;
      final quoteAsOf = marketQuotes.asOf;
      final turnoverAsOf = turnover.asOf;
      _asOf = turnoverAsOf == null
          ? quoteAsOf
          : quoteAsOf == null || turnoverAsOf.isAfter(quoteAsOf)
              ? turnoverAsOf
              : quoteAsOf;
      _error = marketQuotes.error ?? turnover.error ?? breadth.error;
      _loading = false;
    });
  }

  int get _totalUp =>
      _breadth?.up ??
      _industries.fold<int>(0, (sum, item) => sum + item.upCount);
  int get _totalDown =>
      _breadth?.down ??
      _industries.fold<int>(0, (sum, item) => sum + item.downCount);
  int get _totalFlat => _breadth?.flat ?? 0;

  /// 全市场成交额 = 沪市 + 深证综指 + 北交所，单位元。
  /// 优先用历史 K 线同一口径的最近交易日数据，避免实时快照与历史柱子对不上。
  double get _turnover {
    if (_turnoverHistory.isNotEmpty) return _turnoverHistory.last.close;
    return _marketQuotes.fold<double>(
      0,
      (sum, item) => sum + item.turnover,
    );
  }

  double get _avgChange => _industries.isEmpty
      ? 0
      : _industries.fold<double>(0, (sum, item) => sum + item.changePercent) /
          _industries.length;

  /// 情绪分：60% 涨跌家数广度 + 40% 行业平均涨跌幅（-3%~+3% 映射到 0~1）。
  /// 纯本地计算，口径写在页面上，不宣称是任何机构的官方指数。
  int get _sentiment {
    if (_industries.isEmpty) return 50;
    final breadth = _totalUp / (_totalUp + _totalDown).clamp(1, 1 << 30);
    final strength = ((_avgChange + 3) / 6).clamp(0.0, 1.0);
    return (breadth * 60 + strength * 40).round().clamp(0, 100);
  }

  String get _sentimentLabel {
    final score = _sentiment;
    if (score < 20) return tr('冰点');
    if (score < 40) return tr('低迷');
    if (score < 60) return tr('中性');
    if (score < 80) return tr('活跃');
    return tr('亢奋');
  }

  @override
  Widget build(BuildContext context) {
    return FinanceKeepAlive(
      child: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    tr('市场概览'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey('finance-market-refresh'),
                  tooltip: tr('刷新'),
                  icon: const Icon(Icons.refresh, size: 19),
                  visualDensity: VisualDensity.compact,
                  constraints: compactIconConstraints,
                  padding: EdgeInsets.zero,
                  onPressed: () => _load(force: true),
                ),
              ],
            ),
            FinanceDataStamp(asOf: _asOf, stale: _stale, error: _error),
            if (_loading && _marketQuotes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              ),
            _summaryCard(),
            const SizedBox(height: 10),
            _turnoverCard(),
            const SizedBox(height: 10),
            _breadthCard(),
            const SizedBox(height: 10),
            _etfCard(),
            const SizedBox(height: 6),
            SmallHint(text: tr('交易时段自动更新，其他时间读缓存；右上角刷新可强制更新')),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard() {
    return SectionCard(
      title: tr('成交额与情绪'),
      dense: true,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _stat(
                tr('全市场成交额'),
                _turnover > 0
                    ? '${(_turnover / 1e8).toStringAsFixed(0)} 亿'
                    : '--',
              ),
            ),
            Expanded(
              child: _stat(
                tr('市场情绪'),
                _industries.isEmpty ? '--' : '$_sentiment · $_sentimentLabel',
              ),
            ),
            Expanded(
              child: _stat(
                tr('行业均涨'),
                _industries.isEmpty
                    ? '--'
                    : '${_avgChange >= 0 ? '+' : ''}${_avgChange.toStringAsFixed(2)}%',
                color: _avgChange > 0
                    ? _up
                    : _avgChange < 0
                        ? _down
                        : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _turnoverCard() {
    final history = _turnoverHistory;
    final latest = history.isEmpty ? 0 : history.last.close;
    return SectionCard(
      title: tr('成交额历史'),
      dense: true,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _stat(
                tr('最近交易日'),
                history.isEmpty
                    ? '--'
                    : '${(latest / 1e8).toStringAsFixed(0)} 亿',
              ),
            ),
            Expanded(
              child: _stat(
                tr('区间均值'),
                history.isEmpty
                    ? '--'
                    : '${(history.map((p) => p.close).reduce((a, b) => a + b) / history.length / 1e8).toStringAsFixed(0)} 亿',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FinanceTurnoverChart(
          key: const ValueKey('finance-turnover-chart'),
          points: history,
          showAverage: true,
        ),
        const SizedBox(height: 4),
        SmallHint(text: tr('口径：沪市 + 深市 + 北交所成交额，按交易日统计')),
      ],
    );
  }

  Widget _stat(String label, String value, {Color? color}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SmallHint(text: label),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      );

  Widget _breadthCard() {
    final total = _totalUp + _totalDown + _totalFlat;
    final ratio = total == 0 ? 0.5 : _totalUp / total;
    final flatColor = Theme.of(context).colorScheme.outlineVariant;
    // 三段宽度与上方数字一一对应：上涨 / 平盘 / 下跌，颜色按 A 股红涨绿跌。
    // 直接按家数占全市场比例计算，不受上方文字宽度影响。
    final flex = <int>[_totalUp, _totalFlat, _totalDown];
    final colors = <Color>[_up, flatColor, _down];
    return SectionCard(
      title: tr('涨跌行情'),
      dense: true,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Text(
                trf('上涨 {n} 家', {'n': _totalUp}),
                style: const TextStyle(fontSize: 13, color: _up),
              ),
            ),
            Expanded(
              child: Text(
                trf('平 {n}', {'n': _totalFlat}),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: flatColor,
                ),
              ),
            ),
            Expanded(
              child: Text(
                trf('下跌 {n} 家', {'n': _totalDown}),
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 13, color: _down),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return SizedBox(
                height: 8,
                child: total == 0
                    ? Container(color: flatColor)
                    : Row(
                        children: <Widget>[
                          for (var i = 0; i < flex.length; i++)
                            if (flex[i] > 0)
                              Container(
                                width: width * flex[i] / total,
                                height: 8,
                                color: colors[i],
                              ),
                        ],
                      ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        SmallHint(
          text: trf(
            '沪深北全市场 {n} 家 · 上涨占比 {p}% · 历史仅交易日快照（内置历史 + 本地累积）',
            {'n': total, 'p': (ratio * 100).toStringAsFixed(1)},
          ),
        ),
        const SizedBox(height: 8),
        FinanceBreadthLineChart(
          key: const ValueKey('finance-breadth-chart'),
          points: _breadthHistory,
          height: 118,
          series: _breadthSeries,
        ),
        Row(
          children: <Widget>[
            const Spacer(),
            PopupMenuButton<String>(
              key: const ValueKey('finance-breadth-series'),
              tooltip: tr('选择展示项'),
              icon: const Icon(Icons.tune, size: 17),
              padding: EdgeInsets.zero,
              constraints: compactIconConstraints,
              onSelected: (value) => setState(() => _breadthSeries = value),
              itemBuilder: (context) => <PopupMenuEntry<String>>[
                for (final entry in <MapEntry<String, String>>[
                  const MapEntry<String, String>('all', '全部'),
                  const MapEntry<String, String>('up', '上涨'),
                  const MapEntry<String, String>('flat', '平盘'),
                  const MapEntry<String, String>('down', '下跌'),
                ])
                  PopupMenuItem<String>(
                    value: entry.key,
                    height: 36,
                    child: Text(
                      tr(entry.value),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _etfCard() {
    final maxAbs = _etfs.isEmpty
        ? 1.0
        : _etfs.map((etf) => etf.mainNet.abs()).reduce((a, b) => a > b ? a : b);
    return SectionCard(
      title: tr('宽基 ETF 资金流'),
      dense: true,
      children: <Widget>[
        if (_etfs.isEmpty)
          SmallHint(text: tr('暂无资金流数据'))
        else
          for (final etf in _etfs)
            InkWell(
              key: ValueKey('finance-etf-${etf.code}'),
              onTap: () => FinanceEtfHistorySheet.show(
                context,
                etf: etf,
                repository: widget.repository,
              ),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        etf.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    SizedBox(
                      width: 82,
                      height: 20,
                      child: Stack(
                        alignment: Alignment.centerRight,
                        children: <Widget>[
                          Positioned(
                            right: 0,
                            child: Container(
                              width: (etf.mainNet.abs() / maxAbs * 70)
                                  .clamp(3.0, 70.0)
                                  .toDouble(),
                              height: 14,
                              decoration: BoxDecoration(
                                color: (etf.mainNet >= 0 ? _up : _down)
                                    .withOpacity(0.18),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                          Text(
                            '${(etf.mainNet / 1e8).toStringAsFixed(2)} 亿',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: etf.mainNet > 0
                                  ? _up
                                  : etf.mainNet < 0
                                      ? _down
                                      : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 4),
        SmallHint(text: tr('口径：当日主力资金净额，不等于基金申赎份额；点按可看历史')),
      ],
    );
  }
}
