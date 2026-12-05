import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/mini_segmented.dart';
import '../finance_board_page.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';
import 'finance_backtest_chart.dart';

/// 一条可回测的资产：黄金 / 股票 / 债券 / 现金 / 纳指 / 标普。
class _Asset {
  const _Asset({
    required this.id,
    required this.name,
    required this.secid,
    this.cash = false,
  });

  final String id;
  final String name;
  final String secid;
  final bool cash;
}

const List<_Asset> _kAssets = <_Asset>[
  _Asset(id: 'stock', name: '股票（沪深300）', secid: '1.000300'),
  _Asset(id: 'bond', name: '债券（上证国债）', secid: '1.000012'),
  _Asset(id: 'gold', name: '黄金（伦敦金）', secid: '122.XAU'),
  _Asset(id: 'cash', name: '现金', secid: 'cash', cash: true),
  _Asset(id: 'ndx', name: '纳斯达克100', secid: '100.NDX'),
  _Asset(id: 'spx', name: '标普500', secid: '100.SPX'),
  _Asset(id: 'dividend', name: '红利（中证红利）', secid: '1.000922'),
];

class _Strategy {
  const _Strategy({
    required this.id,
    required this.name,
    required this.weights,
    required this.benchmark,
  });

  final String id;
  final String name;

  /// assetId -> 权重百分比
  final Map<String, double> weights;
  final String benchmark;
}

const List<_Strategy> _kStrategies = <_Strategy>[
  _Strategy(
    id: 'permanent',
    name: '永久投资组合',
    weights: <String, double>{
      'stock': 25,
      'bond': 25,
      'gold': 25,
      'cash': 25,
    },
    benchmark: '1.000300',
  ),
  _Strategy(
    id: 'sixty_forty',
    name: '股债六四',
    weights: <String, double>{'stock': 60, 'bond': 40},
    benchmark: '1.000300',
  ),
  _Strategy(
    id: 'all_weather_lite',
    name: '简化全天候',
    weights: <String, double>{
      'stock': 30,
      'bond': 40,
      'gold': 15,
      'cash': 15,
    },
    benchmark: '1.000300',
  ),
  _Strategy(
    id: 'global_60',
    name: '全球股债',
    weights: <String, double>{
      'ndx': 30,
      'spx': 30,
      'bond': 30,
      'cash': 10,
    },
    benchmark: '1.000300',
  ),
];

/// 策略回测：选择标的权重或内置策略，计算净值曲线、最大回撤并与基准比较。
class FinanceBacktestPage extends StatefulWidget {
  const FinanceBacktestPage({
    super.key,
    required this.repository,
  });

  final FinanceRepository repository;

  @override
  State<FinanceBacktestPage> createState() => _FinanceBacktestPageState();
}

class _FinanceBacktestPageState extends State<FinanceBacktestPage> {
  static const String _weightsKey = 'finance_backtest_weights_v1';
  static const int _kDays = 500;

  String _strategyId = 'permanent';
  Map<String, double> _weights =
      Map<String, double>.of(_kStrategies.first.weights);
  String _benchmark = _kStrategies.first.benchmark;
  BacktestResult? _result;
  List<FinanceHistoryPoint> _benchmarkSeries = const <FinanceHistoryPoint>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      final json = await LocalStore.readMap(_weightsKey);
      final items = json?['weights'];
      if (items is Map) {
        final parsed = <String, double>{};
        items.forEach((key, value) {
          if (key is String && value is num) parsed[key] = value.toDouble();
        });
        if (parsed.isNotEmpty && mounted) {
          setState(() => _weights = parsed);
        }
      }
    } catch (_) {
      // 偏好损坏时沿用内置策略。
    }
    if (mounted) await _run();
  }

  Future<void> _saveWeights() async {
    try {
      await LocalStore.writeMap(_weightsKey, <String, dynamic>{
        'weights': _weights,
      });
    } catch (_) {
      // 保存失败不影响本次回测。
    }
  }

  Future<void> _applyStrategy(String id) async {
    for (final item in _kStrategies) {
      if (item.id == id) {
        setState(() {
          _strategyId = id;
          _weights = Map<String, double>.of(item.weights);
          _benchmark = item.benchmark;
        });
        await _saveWeights();
        await _run();
        return;
      }
    }
  }

  Future<void> _setWeight(String assetId, double value) async {
    setState(() => _weights[assetId] = value);
    await _saveWeights();
  }

  Future<void> _run() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final activeAssets =
        _kAssets.where((a) => (_weights[a.id] ?? 0) > 0).toList();
    if (activeAssets.isEmpty) {
      setState(() {
        _loading = false;
        _error = tr('请至少选择一个标的');
        _result = null;
      });
      return;
    }
    final secids = <String>{
      for (final asset in activeAssets)
        if (!asset.cash) asset.secid,
      _benchmark,
    };
    final results = await Future.wait(
      secids.map((secid) => widget.repository.history(secid, limit: _kDays)),
    );
    if (!mounted) return;

    final series = <String, List<FinanceHistoryPoint>>{};
    var i = 0;
    for (final secid in secids) {
      series[secid] = results[i].data;
      if (secid == _benchmark) _benchmarkSeries = results[i].data;
      i++;
    }
    final aligned = alignCloses(series);
    final legs = <BacktestLeg>[
      for (final asset in activeAssets)
        BacktestLeg(
          id: asset.id,
          secid: asset.secid,
          weight: _weights[asset.id] ?? 0,
          cash: asset.cash,
        ),
    ];
    final benchCloses = <String, double>{
      for (final point in _benchmarkSeries) point.date: point.close,
    };
    final result = runBacktest(
      aligned: aligned,
      legs: legs,
      benchmarkCloses: benchCloses,
    );
    setState(() {
      _result = result;
      _loading = false;
      if (result.points.isEmpty) {
        _error = tr('标的历史数据不足，无法回测');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FinanceKeepAlive(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  tr('策略回测'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const ValueKey('finance-backtest-run'),
                tooltip: tr('刷新'),
                icon: const Icon(Icons.refresh, size: 19),
                visualDensity: VisualDensity.compact,
                constraints: compactIconConstraints,
                padding: EdgeInsets.zero,
                onPressed: () => _run(),
              ),
            ],
          ),
          SmallHint(
            text: tr('按日线固定权重逐日再平衡，现金按年化 2% 累计；历史回测不代表未来收益'),
          ),
          const SizedBox(height: 8),
          SectionCard(
            title: tr('内置策略'),
            dense: true,
            children: <Widget>[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: MiniSegmented<String>(
                  options: <MiniSegmentedOption<String>>[
                    for (final strategy in _kStrategies)
                      MiniSegmentedOption<String>(
                        value: strategy.id,
                        label: tr(strategy.name),
                        key: ValueKey('finance-backtest-${strategy.id}'),
                      ),
                  ],
                  selected: _strategyId,
                  onChanged: _applyStrategy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: tr('资产权重'),
            dense: true,
            children: <Widget>[
              for (final asset in _kAssets) _weightRow(asset),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('finance-backtest-reset'),
                  onPressed: () => _applyStrategy(_strategyId),
                  icon: const Icon(Icons.restore, size: 17),
                  label: Text(tr('恢复当前策略')),
                  style: compactActionButtonStyle(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: tr('回测结果'),
            dense: true,
            children: <Widget>[
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: SmallHint(
                      text: _error!,
                      textAlign: TextAlign.center,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                )
              else if (_result == null)
                const SizedBox.shrink()
              else ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _stat(tr('累计收益'),
                          '${_result!.totalReturn.toStringAsFixed(1)}%'),
                    ),
                    Expanded(
                      child: _stat(tr('年化收益'),
                          '${_result!.annualReturn.toStringAsFixed(1)}%'),
                    ),
                    Expanded(
                      child: _stat(
                        tr('最大回撤'),
                        '${_result!.maxDrawdown.toStringAsFixed(1)}%',
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _stat(tr('年化波动'),
                          '${_result!.volatility.toStringAsFixed(1)}%'),
                    ),
                    Expanded(
                      child:
                          _stat(tr('夏普比率'), _result!.sharpe.toStringAsFixed(2)),
                    ),
                    Expanded(
                      child: _stat(
                        tr('基准'),
                        tr(_benchmarkName()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    _legend(tr('组合'), Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 12),
                    _legend(tr('基准'), Theme.of(context).colorScheme.outline),
                  ],
                ),
                const SizedBox(height: 4),
                FinanceBacktestChart(
                  key: const ValueKey('finance-backtest-chart'),
                  points: _result!.points,
                  benchmark: _result!.benchmark,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  String _benchmarkName() {
    final found = _kAssets.where((a) => a.secid == _benchmark);
    if (found.isNotEmpty) return found.first.name;
    return '沪深300';
  }

  Widget _legend(String label, Color color) => Row(
        children: <Widget>[
          Container(
            width: 12,
            height: 3,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      );

  Widget _weightRow(_Asset asset) {
    final value = _weights[asset.id] ?? 0;
    return Padding(
      key: ValueKey('finance-backtest-asset-${asset.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 108,
            child: Text(
              tr(asset.name),
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(0, 100),
              min: 0,
              max: 100,
              divisions: 20,
              label: '${value.round()}%',
              onChanged: (next) => _setWeight(asset.id, next),
            ),
          ),
          SizedBox(
            width: 42,
            child: Text(
              '${value.round()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ],
      ),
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
}
