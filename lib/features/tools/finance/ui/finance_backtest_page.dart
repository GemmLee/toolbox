import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../finance_board_page.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';
import 'finance_backtest_chart.dart';

/// 一条可回测的资产。现金不占权重，由其余资产自动倒数。
class _Asset {
  const _Asset({
    required this.id,
    required this.name,
    required this.secid,
    this.type = '股票指数',
    this.cash = false,
    this.custom = false,
  });

  final String id;
  final String name;
  final String secid;
  final String type;
  final bool cash;
  final bool custom;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'secid': secid,
        'type': type,
        'cash': cash,
      };

  factory _Asset.fromJson(Map<String, dynamic> json) => _Asset(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        secid: json['secid']?.toString() ?? '',
        type: json['type']?.toString() ?? '股票指数',
        cash: json['cash'] == true,
        custom: true,
      );
}

const List<_Asset> _kAssets = <_Asset>[
  _Asset(id: 'stock', name: '股票（沪深300）', secid: '1.000300'),
  _Asset(id: 'bond', name: '债券（上证国债）', secid: '1.000012'),
  _Asset(id: 'gold', name: '黄金（伦敦金）', secid: '122.XAU', type: '商品'),
  _Asset(id: 'ndx', name: '纳斯达克100', secid: '100.NDX', type: '海外指数'),
  _Asset(id: 'spx', name: '标普500', secid: '100.SPX', type: '海外指数'),
  _Asset(id: 'dividend', name: '红利（中证红利）', secid: '1.000922'),
  _Asset(id: 'cash', name: '现金', secid: 'cash', type: '现金', cash: true),
];

/// 添加资产时可选的指数 / 标的。
const List<_Asset> _kAssetChoices = <_Asset>[
  _Asset(id: 'c_a500', name: '中证A500', secid: '1.000510'),
  _Asset(id: 'c_a100', name: '中证A100', secid: '1.000903'),
  _Asset(id: 'c_hs300', name: '沪深300', secid: '1.000300'),
  _Asset(id: 'c_zz500', name: '中证500', secid: '1.000905'),
  _Asset(id: 'c_zz1000', name: '中证1000', secid: '1.000852'),
  _Asset(id: 'c_dividend', name: '中证红利', secid: '1.000922'),
  _Asset(id: 'c_bond', name: '上证国债', secid: '1.000012', type: '债券'),
  _Asset(id: 'c_ndx', name: '纳斯达克100', secid: '100.NDX', type: '海外指数'),
  _Asset(id: 'c_spx', name: '标普500', secid: '100.SPX', type: '海外指数'),
  _Asset(id: 'c_hsi', name: '恒生指数', secid: '100.HSI', type: '海外指数'),
  _Asset(id: 'c_gold', name: '伦敦金', secid: '122.XAU', type: '商品'),
];

const List<String> _kAssetTypes = <String>[
  '股票指数',
  '债券',
  '海外指数',
  '商品',
];

class _Strategy {
  const _Strategy({
    required this.id,
    required this.name,
    required this.weights,
    required this.benchmark,
    this.custom = false,
  });

  final String id;
  final String name;

  /// assetId -> 权重百分比，不含现金。
  final Map<String, double> weights;
  final String benchmark;
  final bool custom;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'weights': weights,
        'benchmark': benchmark,
      };

  factory _Strategy.fromJson(Map<String, dynamic> json) {
    final parsed = <String, double>{};
    final items = json['weights'];
    if (items is Map) {
      items.forEach((key, value) {
        if (key is String && value is num) parsed[key] = value.toDouble();
      });
    }
    return _Strategy(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? tr('自定义策略'),
      weights: parsed,
      benchmark: json['benchmark']?.toString() ?? '1.000300',
      custom: true,
    );
  }
}

const List<_Strategy> _kStrategies = <_Strategy>[
  _Strategy(
    id: 'permanent',
    name: '永久投资组合',
    weights: <String, double>{'stock': 25, 'bond': 25, 'gold': 25},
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
    weights: <String, double>{'stock': 30, 'bond': 40, 'gold': 15},
    benchmark: '1.000300',
  ),
  _Strategy(
    id: 'global_60',
    name: '全球股债',
    weights: <String, double>{'ndx': 30, 'spx': 30, 'bond': 30},
    benchmark: '1.000300',
  ),
];

/// 策略回测：下拉选择策略，自定义资产权重，现金自动取剩余比例。
class FinanceBacktestPage extends StatefulWidget {
  const FinanceBacktestPage({super.key, required this.repository});

  final FinanceRepository repository;

  @override
  State<FinanceBacktestPage> createState() => _FinanceBacktestPageState();
}

class _FinanceBacktestPageState extends State<FinanceBacktestPage> {
  static const String _weightsKey = 'finance_backtest_weights_v1';
  static const String _strategiesKey = 'finance_backtest_strategies_v2';
  static const String _assetsKey = 'finance_backtest_assets_v1';
  static const int _kDays = 500;

  String _strategyId = 'permanent';
  Map<String, double> _weights =
      Map<String, double>.of(_kStrategies.first.weights);
  String _benchmark = _kStrategies.first.benchmark;
  List<_Asset> _assets = _kAssets;
  List<_Strategy> _strategies = _kStrategies;
  BacktestResult? _result;
  bool _loading = true;
  String? _error;

  List<_Asset> get _nonCashAssets =>
      _assets.where((asset) => !asset.cash).toList(growable: false);

  double get _cashWeight {
    final used = _weights.values.fold<double>(0, (sum, value) => sum + value);
    final cash = 100 - used;
    return cash > 0.05 ? cash : 0;
  }

  List<_Strategy> get _allStrategies => <_Strategy>[
        ..._kStrategies,
        ..._strategies.where((item) => item.custom),
      ];

  _Strategy? get _currentStrategy {
    for (final item in _allStrategies) {
      if (item.id == _strategyId) return item;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      final strategyJson = await LocalStore.readMap(_strategiesKey);
      final items = strategyJson?['items'];
      if (items is List) {
        final parsed = <_Strategy>[
          for (final item in items)
            if (item is Map<String, dynamic>) _Strategy.fromJson(item),
        ];
        if (parsed.isNotEmpty) _strategies = parsed;
      }
      final assetJson = await LocalStore.readMap(_assetsKey);
      final assetItems = assetJson?['items'];
      if (assetItems is List) {
        final parsed = <_Asset>[
          for (final item in assetItems)
            if (item is Map<String, dynamic>) _Asset.fromJson(item),
        ];
        if (parsed.isNotEmpty) {
          _assets = <_Asset>[..._kAssets, ...parsed];
        }
      }
      final json = await LocalStore.readMap(_weightsKey);
      final rawWeights = json?['weights'];
      if (rawWeights is Map) {
        final parsed = <String, double>{};
        rawWeights.forEach((key, value) {
          if (key is String && key != 'cash' && value is num) {
            parsed[key] = value.toDouble();
          }
        });
        if (parsed.isNotEmpty) _weights = parsed;
      }
      _weights.removeWhere(
        (key, value) => !_assets.any((asset) => asset.id == key),
      );
      final savedId = json?['strategyId']?.toString();
      if (savedId != null && _allStrategies.any((item) => item.id == savedId)) {
        _strategyId = savedId;
      }
      final benchmark = json?['benchmark']?.toString();
      if (benchmark != null && benchmark.isNotEmpty) _benchmark = benchmark;
    } catch (_) {
      // 偏好损坏时沿用内置策略。
    }
    if (mounted) await _run();
  }

  Future<void> _saveState() async {
    try {
      await Future.wait(<Future<void>>[
        LocalStore.writeMap(_weightsKey, <String, dynamic>{
          'weights': _weights,
          'strategyId': _strategyId,
          'benchmark': _benchmark,
        }),
        LocalStore.writeMap(_strategiesKey, <String, dynamic>{
          'items': _strategies.map((item) => item.toJson()).toList(),
        }),
        LocalStore.writeMap(_assetsKey, <String, dynamic>{
          'items': _assets
              .where((asset) => asset.custom)
              .map((asset) => asset.toJson())
              .toList(),
        }),
      ]);
    } catch (_) {
      // 保存失败不影响本次回测。
    }
  }

  Future<void> _applyStrategy(String id) async {
    for (final item in _allStrategies) {
      if (item.id == id) {
        setState(() {
          _strategyId = id;
          _weights = Map<String, double>.of(item.weights);
          _benchmark = item.benchmark;
        });
        await _saveState();
        await _run();
        return;
      }
    }
  }

  Future<void> _saveStrategy(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final strategy = _Strategy(
      id: id,
      name: trimmed,
      weights: Map<String, double>.of(_weights),
      benchmark: _benchmark,
      custom: true,
    );
    setState(() {
      _strategies = <_Strategy>[..._strategies, strategy];
      _strategyId = id;
    });
    await _saveState();
  }

  Future<void> _deleteStrategy(_Strategy strategy) async {
    setState(() {
      _strategies =
          _strategies.where((item) => item.id != strategy.id).toList();
      if (_strategyId == strategy.id) _strategyId = _kStrategies.first.id;
    });
    await _saveState();
  }

  Future<void> _setWeight(String assetId, double value) async {
    final others = _weights.entries
        .where((entry) => entry.key != assetId)
        .fold<double>(0, (sum, entry) => sum + entry.value);
    final max = (100 - others).clamp(0.0, 100.0);
    setState(() => _weights[assetId] = value.clamp(0.0, max));
    await _saveState();
  }

  Future<void> _addAsset() async {
    final added = await showDialog<_Asset>(
      context: context,
      builder: (_) => const _AssetPicker(),
    );
    if (added == null || !mounted) return;
    if (_assets.any((asset) => asset.secid == added.secid)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('该资产已添加'))),
      );
      return;
    }
    setState(() {
      _assets = <_Asset>[..._assets, added];
      _weights[added.id] = 0;
    });
    await _saveState();
  }

  Future<void> _removeAsset(_Asset asset) async {
    setState(() {
      _assets = _assets.where((item) => item.id != asset.id).toList();
      _weights.remove(asset.id);
      _strategies = _strategies
          .map(
            (item) => _Strategy(
              id: item.id,
              name: item.name,
              weights: Map<String, double>.of(item.weights)..remove(asset.id),
              benchmark: item.benchmark,
              custom: item.custom,
            ),
          )
          .toList();
    });
    await _saveState();
    await _run();
  }

  Future<void> _run() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final activeAssets = _assets
        .where((asset) => !asset.cash && (_weights[asset.id] ?? 0) > 0)
        .toList(growable: false);
    if (activeAssets.isEmpty && _cashWeight <= 0) {
      setState(() {
        _loading = false;
        _error = tr('请至少选择一个标的');
        _result = null;
      });
      return;
    }
    final secids = <String>{
      for (final asset in activeAssets) asset.secid,
      _benchmark,
    };
    final results = await Future.wait(
      secids.map((secid) => widget.repository.history(secid, limit: _kDays)),
    );
    if (!mounted) return;

    final series = <String, List<FinanceHistoryPoint>>{};
    final benchmarkSeries = <FinanceHistoryPoint>[];
    var i = 0;
    for (final secid in secids) {
      series[secid] = results[i].data;
      if (secid == _benchmark) benchmarkSeries.addAll(results[i].data);
      i++;
    }
    final aligned = alignCloses(series);
    final legs = <BacktestLeg>[
      for (final asset in activeAssets)
        BacktestLeg(
          id: asset.id,
          secid: asset.secid,
          weight: _weights[asset.id] ?? 0,
        ),
      if (_cashWeight > 0)
        BacktestLeg(
          id: 'cash',
          secid: 'cash',
          weight: _cashWeight,
          cash: true,
        ),
    ];
    final benchCloses = <String, double>{
      for (final point in benchmarkSeries) point.date: point.close,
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
            title: tr('策略'),
            dense: true,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: DropdownButton<String>(
                      key: const ValueKey('finance-backtest-strategy'),
                      value:
                          _allStrategies.any((item) => item.id == _strategyId)
                              ? _strategyId
                              : _kStrategies.first.id,
                      isExpanded: true,
                      items: <DropdownMenuItem<String>>[
                        for (final item in _allStrategies)
                          DropdownMenuItem<String>(
                            key: ValueKey('finance-backtest-${item.id}'),
                            value: item.id,
                            child: Text(
                              tr(item.name),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) _applyStrategy(value);
                      },
                    ),
                  ),
                  if (_currentStrategy?.custom == true)
                    IconButton(
                      key: const ValueKey('finance-backtest-delete-strategy'),
                      tooltip: tr('删除策略'),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      visualDensity: VisualDensity.compact,
                      constraints: compactIconConstraints,
                      padding: EdgeInsets.zero,
                      onPressed: () => _deleteStrategy(_currentStrategy!),
                    ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('finance-backtest-save-strategy'),
                  onPressed: () async {
                    final name = await showDialog<String>(
                      context: context,
                      builder: (_) => const _StrategyNameDialog(),
                    );
                    if (name != null) await _saveStrategy(name);
                  },
                  icon: const Icon(Icons.save_outlined, size: 17),
                  label: Text(tr('另存为我的策略')),
                  style: compactActionButtonStyle(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: tr('资产权重'),
            dense: true,
            children: <Widget>[
              for (final asset in _nonCashAssets) _weightRow(asset),
              _cashRow(),
              Row(
                children: <Widget>[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('finance-backtest-add-asset'),
                      onPressed: _addAsset,
                      icon: const Icon(Icons.add, size: 17),
                      label: Text(tr('添加资产')),
                      style: compactActionButtonStyle(),
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    key: const ValueKey('finance-backtest-reset'),
                    onPressed: () => _applyStrategy(_strategyId),
                    icon: const Icon(Icons.restore, size: 17),
                    label: Text(tr('恢复当前策略')),
                    style: compactActionButtonStyle(),
                  ),
                ],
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
                      child: _stat(tr('基准'), tr(_benchmarkName())),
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
    for (final asset in _assets) {
      if (asset.secid == _benchmark) return asset.name;
    }
    return '沪深300';
  }

  Widget _legend(String label, Color color) => Row(
        children: <Widget>[
          Container(width: 12, height: 3, color: color),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      );

  Widget _weightRow(_Asset asset) {
    final value = _weights[asset.id] ?? 0;
    final others = _weights.entries
        .where((entry) => entry.key != asset.id)
        .fold<double>(0, (sum, entry) => sum + entry.value);
    final max = (100 - others).clamp(0.0, 100.0);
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
              value: value.clamp(0, max),
              min: 0,
              max: max <= 0 ? 1 : max,
              divisions: 20,
              label: '${value.round()}%',
              onChanged: max <= 0 ? null : (next) => _setWeight(asset.id, next),
            ),
          ),
          SizedBox(
            width: 38,
            child: Text(
              '${value.round()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
          if (asset.custom)
            IconButton(
              tooltip: tr('移除资产'),
              icon: const Icon(Icons.close, size: 15),
              visualDensity: VisualDensity.compact,
              constraints: compactIconConstraints,
              padding: EdgeInsets.zero,
              onPressed: () => _removeAsset(asset),
            ),
        ],
      ),
    );
  }

  Widget _cashRow() => Padding(
        key: const ValueKey('finance-backtest-asset-cash'),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: <Widget>[
            const SizedBox(
                width: 108, child: Text('现金', style: TextStyle(fontSize: 12))),
            const Expanded(child: SizedBox.shrink()),
            SizedBox(
              width: 38,
              child: Text(
                '${_cashWeight.round()}%',
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
      );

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

class _StrategyNameDialog extends StatefulWidget {
  const _StrategyNameDialog();

  @override
  State<_StrategyNameDialog> createState() => _StrategyNameDialogState();
}

class _StrategyNameDialogState extends State<_StrategyNameDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('另存为我的策略')),
        content: TextField(
          key: const ValueKey('finance-backtest-strategy-name'),
          controller: _controller,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('策略名称')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: Text(tr('保存')),
          ),
        ],
      );
}

class _AssetPicker extends StatefulWidget {
  const _AssetPicker();

  @override
  State<_AssetPicker> createState() => _AssetPickerState();
}

class _AssetPickerState extends State<_AssetPicker> {
  String _type = _kAssetTypes.first;
  _Asset? _selected = _kAssetChoices.first;

  @override
  Widget build(BuildContext context) {
    final choices =
        _kAssetChoices.where((asset) => asset.type == _type).toList();
    return AlertDialog(
      title: Text(tr('添加资产')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DropdownButton<String>(
              key: const ValueKey('finance-backtest-asset-type'),
              value: _type,
              isExpanded: true,
              items: <DropdownMenuItem<String>>[
                for (final type in _kAssetTypes)
                  DropdownMenuItem<String>(
                    value: type,
                    child: Text(tr(type)),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _type = value;
                  final next = _kAssetChoices.where((a) => a.type == value);
                  _selected = next.isEmpty ? null : next.first;
                });
              },
            ),
            DropdownButton<_Asset>(
              key: const ValueKey('finance-backtest-asset-choice'),
              value: _selected != null && choices.contains(_selected)
                  ? _selected
                  : null,
              isExpanded: true,
              items: <DropdownMenuItem<_Asset>>[
                for (final asset in choices)
                  DropdownMenuItem<_Asset>(
                    value: asset,
                    child: Text(tr(asset.name)),
                  ),
              ],
              onChanged: (value) => setState(() => _selected = value),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('取消')),
        ),
        FilledButton(
          key: const ValueKey('finance-backtest-asset-confirm'),
          onPressed: _selected == null
              ? null
              : () => Navigator.of(context).pop(
                    _Asset(
                      id: 'custom_${_selected!.secid.replaceAll('.', '_')}',
                      name: _selected!.name,
                      secid: _selected!.secid,
                      type: _selected!.type,
                      custom: true,
                    ),
                  ),
          child: Text(tr('添加')),
        ),
      ],
    );
  }
}
