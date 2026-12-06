import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/mini_segmented.dart';
import '../finance_board_page.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';
import 'finance_charts.dart';
import 'finance_range_chart.dart';

/// 用户保存的自制相对价值组合，附带一份计算结果缓存，切回时立即可见。
class _IndicatorPreset {
  const _IndicatorPreset({
    required this.id,
    required this.name,
    required this.numerator,
    required this.denominator,
    required this.upper,
    required this.lower,
    required this.days,
    this.range = '5年',
    this.ratio = const <FinanceHistoryPoint>[],
    this.asOfMs,
  });

  final String id;
  final String name;
  final String numerator;
  final String denominator;
  final double upper;
  final double lower;
  final int days;
  final String range;
  final List<FinanceHistoryPoint> ratio;
  final int? asOfMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'numerator': numerator,
        'denominator': denominator,
        'upper': upper,
        'lower': lower,
        'days': days,
        'range': range,
        'ratio': ratio.map((point) => point.toJson()).toList(growable: false),
        'asOf': asOfMs,
      };

  factory _IndicatorPreset.fromJson(Map<String, dynamic> json) =>
      _IndicatorPreset(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        numerator: json['numerator']?.toString() ?? '0.399006',
        denominator: json['denominator']?.toString() ?? '1.000922',
        upper: (json['upper'] as num?)?.toDouble() ?? 10,
        lower: (json['lower'] as num?)?.toDouble() ?? -10,
        days: (json['days'] as num?)?.toInt() ?? 250,
        range: json['range']?.toString() ??
            _rangeOfDays((json['days'] as num?)?.toInt() ?? 250),
        ratio: _readPoints(json['ratio']),
        asOfMs: (json['asOf'] as num?)?.toInt(),
      );
}

List<FinanceHistoryPoint> _readPoints(dynamic items) {
  if (items is! List) return const <FinanceHistoryPoint>[];
  final points = <FinanceHistoryPoint>[];
  for (final item in items) {
    if (item is Map) {
      points.add(FinanceHistoryPoint.fromJson(Map<String, dynamic>.from(item)));
    }
  }
  return points;
}

DateTime? _readDate(dynamic value) {
  if (value is! num) return null;
  final date = DateTime.fromMillisecondsSinceEpoch(value.toInt());
  return date.year < 2000 ? null : date;
}

/// 指标测算时间尺度，与策略回测保持一致。
const Map<String, int> kIndicatorRanges = <String, int>{
  '1年': 250,
  '3年': 750,
  '5年': 1250,
  '全部': 5000,
};

int _daysOfRange(String range) => kIndicatorRanges[range] ?? 250;

String _rangeOfDays(int days) {
  if (days <= 250) return '1年';
  if (days <= 750) return '3年';
  if (days <= 1250) return '5年';
  return '全部';
}

class FinanceIndicatorPage extends StatefulWidget {
  const FinanceIndicatorPage({super.key, required this.repository});

  final FinanceRepository repository;

  @override
  State<FinanceIndicatorPage> createState() => _FinanceIndicatorPageState();
}

class _FinanceIndicatorPageState extends State<FinanceIndicatorPage> {
  static const String _presetsKey = 'finance_indicator_presets_v3';
  static const String _stateKey = 'finance_indicator_current_v1';
  static const Color _up = Color(0xFFD93B48);
  static const Color _down = Color(0xFF2E9E5B);

  final TextEditingController _upper = TextEditingController(text: '10');
  final TextEditingController _lower = TextEditingController(text: '-10');

  List<_IndicatorPreset> _saved = const <_IndicatorPreset>[];
  List<FinanceHistoryPoint> _ratio = const <FinanceHistoryPoint>[];
  String _numerator = '0.399006';
  String _denominator = '1.000922';
  String _range = '5年';
  bool _loading = false;
  bool _stale = false;
  DateTime? _asOf;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _loadPresets();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _upper.dispose();
    _lower.dispose();
    super.dispose();
  }

  Future<void> _loadPresets() async {
    List<_IndicatorPreset> saved = const <_IndicatorPreset>[];
    try {
      final json = await LocalStore.readMap(_presetsKey);
      final items = json?['items'];
      if (items is List) {
        saved = <_IndicatorPreset>[
          for (final item in items)
            if (item is Map<String, dynamic>) _IndicatorPreset.fromJson(item),
        ];
      }
    } catch (_) {
      // 偏好损坏时沿用默认参数。
    }
    try {
      final json = await LocalStore.readMap(_stateKey);
      if (json != null && mounted) {
        final cached = _readPoints(json['ratio']);
        setState(() {
          _saved = saved;
          final numerator = json['numerator']?.toString();
          final denominator = json['denominator']?.toString();
          if (numerator != null && numerator.isNotEmpty) _numerator = numerator;
          if (denominator != null && denominator.isNotEmpty) {
            _denominator = denominator;
          }
          final upper = (json['upper'] as num?)?.toDouble();
          final lower = (json['lower'] as num?)?.toDouble();
          final range = json['range']?.toString();
          if (upper != null) _upper.text = '$upper';
          if (lower != null) _lower.text = '$lower';
          if (range != null && kIndicatorRanges.containsKey(range)) {
            _range = range;
          }
          _ratio = cached;
          _asOf = _readDate(json['asOf']);
          _loading = cached.isEmpty && FinanceTradingClock.inUpdateWindow();
        });
      } else if (mounted) {
        setState(() => _saved = saved);
      }
    } catch (_) {
      if (mounted) setState(() => _saved = saved);
    }
    await _load(quiet: _ratio.isNotEmpty);
  }

  /// 参数改动 0.45 秒后自动重算，避免每敲一个字符就打接口。
  void _scheduleLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _load());
  }

  Future<void> _changeRange(String value) async {
    if (value == _range || !kIndicatorRanges.containsKey(value)) return;
    setState(() => _range = value);
    await _saveCurrentState();
    await _load(quiet: _ratio.isNotEmpty);
  }

  Future<void> _apply(_IndicatorPreset preset) async {
    if (!mounted) return;
    _debounce?.cancel();
    setState(() {
      _numerator = preset.numerator;
      _denominator = preset.denominator;
      _upper.text = '${preset.upper}';
      _lower.text = '${preset.lower}';
      _range = kIndicatorRanges.containsKey(preset.range)
          ? preset.range
          : _rangeOfDays(preset.days);
      _ratio = preset.ratio;
      _asOf = preset.asOfMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(preset.asOfMs!);
      _loading = preset.ratio.isEmpty;
      _error = null;
    });
    await _load(quiet: preset.ratio.isNotEmpty);
  }

  Future<void> _load({bool force = false, bool quiet = false}) async {
    if (!mounted) return;
    _debounce?.cancel();
    if ((!quiet || _ratio.isEmpty) &&
        (force || FinanceTradingClock.inUpdateWindow())) {
      setState(() => _loading = true);
    }
    final days = _daysOfRange(_range);
    final results = await Future.wait(<Future<dynamic>>[
      widget.repository.history(_numerator, limit: days, force: force),
      widget.repository.history(_denominator, limit: days, force: force),
    ]);
    if (!mounted) return;
    final a = results[0] as FinanceResult<FinanceHistoryPoint>;
    final b = results[1] as FinanceResult<FinanceHistoryPoint>;
    final ratio = buildRatioSeries(a.data, b.data);
    setState(() {
      _ratio = ratio;
      _stale = a.stale || b.stale;
      _asOf = a.asOf;
      _error = a.error ?? b.error;
      _loading = false;
    });
    await _saveCurrentState();
  }

  Future<void> _saveCurrentState() async {
    try {
      await LocalStore.writeMap(_stateKey, <String, dynamic>{
        'numerator': _numerator,
        'denominator': _denominator,
        'upper': double.tryParse(_upper.text.trim()) ?? 10,
        'lower': double.tryParse(_lower.text.trim()) ?? -10,
        'days': _daysOfRange(_range),
        'range': _range,
        'ratio': _ratio.map((point) => point.toJson()).toList(growable: false),
        'asOf': _asOf?.millisecondsSinceEpoch,
      });
    } catch (_) {
      // 缓存写失败不影响展示。
    }
  }

  Future<void> _savePreset() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NameDialog(),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final preset = _IndicatorPreset(
      id: 'user_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      numerator: _numerator,
      denominator: _denominator,
      upper: double.tryParse(_upper.text.trim()) ?? 10,
      lower: double.tryParse(_lower.text.trim()) ?? -10,
      days: _daysOfRange(_range),
      range: _range,
      ratio: List<FinanceHistoryPoint>.of(_ratio),
      asOfMs: _asOf?.millisecondsSinceEpoch,
    );
    final next = <_IndicatorPreset>[..._saved, preset];
    setState(() => _saved = next);
    await LocalStore.writeMap(_presetsKey, {
      'items': next.map((item) => item.toJson()).toList(growable: false),
    });
  }

  Future<void> _manageSaved() async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (context) => _SavedPresetDialog(presets: _saved),
    );
    if (result == null || result.length < 2 || !mounted) return;
    final action = result[0];
    final id = result[1];
    if (action == 'apply') {
      for (final preset in _saved) {
        if (preset.id == id) {
          await _apply(preset);
          return;
        }
      }
      return;
    }
    final next = _saved.where((item) => item.id != id).toList();
    await LocalStore.writeMap(_presetsKey, {
      'items': next.map((item) => item.toJson()).toList(growable: false),
    });
    if (mounted) setState(() => _saved = next);
  }

  /// 区间中心取历史均值，上下界按百分比偏移，与比值量纲无关。
  double get _center {
    if (_ratio.isEmpty) return 0;
    return _ratio.map((p) => p.close).reduce((a, b) => a + b) / _ratio.length;
  }

  double get _upperValue =>
      _center * (1 + (double.tryParse(_upper.text.trim()) ?? 10) / 100);

  double get _lowerValue =>
      _center * (1 + (double.tryParse(_lower.text.trim()) ?? -10) / 100);

  double? get _current => _ratio.isEmpty ? null : _ratio.last.close;

  double get _percentile {
    final current = _current;
    if (current == null) return 0;
    return percentileOf(
      _ratio.map((p) => p.close).toList(growable: false),
      current,
    );
  }

  String get _zone {
    final current = _current;
    if (current == null) return '--';
    if (current >= _upperValue) return tr('高于上界');
    if (current <= _lowerValue) return tr('低于下界');
    return tr('区间内');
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
                  tr('相对价值测算'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const ValueKey('finance-indicator-presets'),
                tooltip: tr('我的组合'),
                icon: const Icon(Icons.folder_open_outlined, size: 19),
                visualDensity: VisualDensity.compact,
                constraints: compactIconConstraints,
                padding: EdgeInsets.zero,
                onPressed: _manageSaved,
              ),
            ],
          ),
          FinanceDataStamp(asOf: _asOf, stale: _stale, error: _error),
          SectionCard(
            title: tr('自制组合'),
            dense: true,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: _instrumentPicker(
                      keyName: 'numerator',
                      label: tr('分子'),
                      value: _numerator,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _instrumentPicker(
                      keyName: 'denominator',
                      label: tr('分母'),
                      value: _denominator,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(child: _field(_upper, tr('上界 %'), redrawOnly: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _field(_lower, tr('下界 %'), redrawOnly: true)),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: MiniSegmented<String>(
                  options: <MiniSegmentedOption<String>>[
                    for (final entry in kIndicatorRanges.entries)
                      MiniSegmentedOption<String>(
                        value: entry.key,
                        label: tr(entry.key),
                        key: ValueKey('finance-indicator-range-${entry.key}'),
                      ),
                  ],
                  selected: _range,
                  onChanged: _changeRange,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('finance-indicator-save'),
                  onPressed: _savePreset,
                  icon: const Icon(Icons.save_outlined, size: 17),
                  label: Text(tr('另存为')),
                  style: compactActionButtonStyle(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: tr('测算结果'),
            dense: true,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                      child: _stat(
                          tr('当前比值'),
                          _current == null
                              ? '--'
                              : _current!.toStringAsFixed(3))),
                  Expanded(
                      child: _stat(
                          tr('历史分位'),
                          _ratio.isEmpty
                              ? '--'
                              : '${_percentile.toStringAsFixed(1)}%')),
                  Expanded(
                    child: _stat(
                      tr('区间状态'),
                      _zone,
                      color: _zone == tr('高于上界')
                          ? _up
                          : _zone == tr('低于下界')
                              ? _down
                              : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SmallHint(
                text: trf(
                  '{a} / {b} · 上界 {u} · 下界 {l} · 分位为当前比值在近 {n} 个交易日中的百分位',
                  {
                    'a': instrumentName(_numerator),
                    'b': instrumentName(_denominator),
                    'u': _upperValue.toStringAsFixed(3),
                    'l': _lowerValue.toStringAsFixed(3),
                    'n': '${_ratio.length}',
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: tr('区间走势'),
            dense: true,
            children: <Widget>[
              if (_loading && _ratio.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                FinanceRangeChart(
                  points: _ratio,
                  upper: _upperValue,
                  lower: _lowerValue,
                ),
              SmallHint(text: tr('口径：两指数同日收盘价之比，区间按历史均值百分比偏移')),
              SmallHint(text: tr('数据来源：东方财富历史日线')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _instrumentPicker({
    required String keyName,
    required String label,
    required String value,
  }) {
    return DropdownButtonFormField<String>(
      key: ValueKey('finance-indicator-$keyName'),
      value: kFinanceInstruments.any((i) => i.secid == value)
          ? value
          : kFinanceInstruments.first.secid,
      isDense: true,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      ),
      items: <DropdownMenuItem<String>>[
        for (final instrument in kFinanceInstruments)
          DropdownMenuItem<String>(
            value: instrument.secid,
            child: Text(
              tr(instrument.name),
              style: const TextStyle(fontSize: 12),
            ),
          ),
      ],
      onChanged: (next) {
        if (next == null || next == value) return;
        setState(() {
          if (keyName == 'numerator') {
            _numerator = next;
          } else {
            _denominator = next;
          }
        });
        _scheduleLoad();
      },
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool redrawOnly = false,
  }) =>
      TextField(
        key: ValueKey('finance-indicator-$label'),
        controller: controller,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: true),
        onChanged: (_) => redrawOnly ? setState(() {}) : _scheduleLoad(),
        onSubmitted: (_) => redrawOnly ? setState(() {}) : _load(),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          labelStyle: const TextStyle(fontSize: 11.5),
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

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('另存为我的组合')),
        content: TextField(
          key: const ValueKey('finance-preset-name'),
          controller: _controller,
          autofocus: true,
          maxLength: 20,
          decoration: InputDecoration(
            labelText: tr('组合名称'),
            isDense: true,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
            child: Text(tr('保存')),
          ),
        ],
      );
}

class _SavedPresetDialog extends StatelessWidget {
  const _SavedPresetDialog({required this.presets});

  final List<_IndicatorPreset> presets;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('我的组合')),
        content: presets.isEmpty
            ? SizedBox(
                width: 240,
                child: SmallHint(
                  text: tr('还没有保存的组合'),
                  textAlign: TextAlign.center,
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final preset in presets)
                      ListTile(
                        dense: true,
                        title: Text(preset.name),
                        subtitle: Text(
                          '${instrumentName(preset.numerator)} / '
                          '${instrumentName(preset.denominator)} · '
                          '${preset.upper.toInt()}% / ${preset.lower.toInt()}%',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: tr('删除'),
                          onPressed: () => Navigator.of(context)
                              .pop(<String>['delete', preset.id]),
                        ),
                        onTap: () => Navigator.of(context)
                            .pop(<String>['apply', preset.id]),
                      ),
                  ],
                ),
              ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('关闭')),
          ),
        ],
      );
}

String instrumentName(String secid) {
  for (final item in kFinanceInstruments) {
    if (item.secid == secid) return item.name;
  }
  return secid;
}
