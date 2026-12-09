import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../finance_board_page.dart';
import '../logic/finance_api.dart';
import '../logic/finance_models.dart';
import 'finance_charts.dart';

/// 大盘指数：同花顺风格的紧凑行情网格，展示项可勾选。
class FinanceIndexPage extends StatefulWidget {
  const FinanceIndexPage({super.key, required this.repository});

  final FinanceRepository repository;

  @override
  State<FinanceIndexPage> createState() => _FinanceIndexPageState();
}

class _FinanceIndexPageState extends State<FinanceIndexPage> {
  static const String _visibleKey = 'finance_index_visible_v1';
  static const Color _up = Color(0xFFD93B48);
  static const Color _down = Color(0xFF2E9E5B);

  final Set<String> _visible = <String>{};
  List<FinanceQuote> _quotes = const <FinanceQuote>[];
  bool _loading = false;
  bool _stale = false;
  DateTime? _asOf;
  String? _error;

  @override
  void initState() {
    super.initState();
    _visible.addAll(
      kFinanceInstruments
          .where((item) => item.defaultVisible)
          .map((item) => item.id),
    );
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      final json = await LocalStore.readMap(_visibleKey);
      final ids = json?['ids'];
      if (ids is List) {
        final selected = ids.whereType<String>().toSet();
        if (mounted) {
          setState(() => _visible
            ..clear()
            ..addAll(
              [
                ...kFinanceInstruments
                    .where((item) => selected.contains(item.id))
                    .map((item) => item.id),
                // 后加入的标的对老用户默认可见，不覆盖其他勾选。
                'ndx',
                'spx',
                'ks11',
                'n225',
                'hstech',
                'dividend_low_vol',
              ],
            ));
        }
      }
    } catch (_) {
      // 偏好损坏时沿用默认展示项。
    }
    if (mounted) await _load();
  }

  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    // 已有缓存或不在 A 股更新窗口时静默取缓存，不闪刷新动画。
    final silent =
        !force && (_quotes.isNotEmpty || !FinanceTradingClock.inUpdateWindow());
    if (!silent) setState(() => _loading = true);
    final result =
        await widget.repository.quotes(kFinanceInstruments, force: force);
    if (!mounted) return;
    setState(() {
      _quotes = result.data;
      _stale = result.stale;
      _asOf = result.asOf;
      _error = result.error;
      _loading = false;
    });
  }

  Future<void> _manage() async {
    final ids = await showDialog<List<String>>(
      context: context,
      builder: (_) => _IndexPicker(initial: Set<String>.of(_visible)),
    );
    if (ids == null || !mounted) return;
    final next = ids.toSet();
    await LocalStore.writeMap(_visibleKey, {'ids': ids});
    if (!mounted) return;
    setState(() => _visible
      ..clear()
      ..addAll(next));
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
                    tr('行情数据'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey('finance-index-manage'),
                  tooltip: tr('选择展示指数'),
                  icon: const Icon(Icons.visibility_outlined, size: 19),
                  visualDensity: VisualDensity.compact,
                  constraints: compactIconConstraints,
                  padding: EdgeInsets.zero,
                  onPressed: _manage,
                ),
                IconButton(
                  key: const ValueKey('finance-index-refresh'),
                  tooltip: tr('刷新'),
                  icon: const Icon(Icons.refresh, size: 19),
                  visualDensity: VisualDensity.compact,
                  constraints: compactIconConstraints,
                  padding: EdgeInsets.zero,
                  onPressed: () => _load(force: true),
                ),
              ],
            ),
            FinanceDataStamp(
              asOf: _asOf,
              stale: _stale && _quotes.isNotEmpty,
              error: _error,
            ),
            if (_stale && _quotes.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SmallHint(
                  text: tr('行情获取失败，点右上角刷新重试'),
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            if (_loading && _quotes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (!_loading && _quotes.isEmpty && !_stale)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 60),
                child: Center(
                  child: SmallHint(
                    text: tr('暂无行情数据，点右上角刷新重试'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            for (final group in <String>['A股指数', '风格指数', '全球与商品'])
              if (kFinanceInstruments.any(
                  (item) => item.group == group && _visible.contains(item.id)))
                _group(group),
            const SizedBox(height: 6),
            SmallHint(text: tr('数据来源：东方财富公开行情接口')),
            SmallHint(text: tr('交易时段自动更新，其他时间读缓存；点右上角强制刷新')),
          ],
        ),
      ),
    );
  }

  Widget _group(String group) {
    final items = kFinanceInstruments
        .where((item) => item.group == group && _visible.contains(item.id))
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SectionCard(
        title: tr(group),
        dense: true,
        children: <Widget>[
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final crossAxisCount = width >= 480 ? 3 : 2;
              const gap = 8.0;
              final itemWidth =
                  (width - gap * (crossAxisCount - 1)) / crossAxisCount;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: <Widget>[
                  for (final item in items)
                    SizedBox(
                      width: itemWidth,
                      child: _quoteCard(item),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _quoteCard(FinanceInstrument instrument) {
    final quote = _quoteOf(instrument);
    final color = quote == null
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : quote.up
            ? _up
            : quote.down
                ? _down
                : Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      key: ValueKey('finance-quote-${instrument.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => FinanceChartSheet.show(
        context,
        instrument: instrument,
        repository: widget.repository,
        quote: quote,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context)
              .colorScheme
              .surfaceContainerHighest
              .withOpacity(0.35),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    tr(instrument.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(
                  Icons.show_chart,
                  size: 13,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant
                      .withOpacity(0.55),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              quote == null ? '--' : _price(quote.price),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              quote == null
                  ? '--'
                  : '${quote.changePercent >= 0 ? '+' : ''}'
                      '${quote.changePercent.toStringAsFixed(2)}%  '
                      '${quote.change >= 0 ? '+' : ''}'
                      '${quote.change.toStringAsFixed(_digits(quote.price))}',
              maxLines: 1,
              style: TextStyle(fontSize: 11.5, color: color),
            ),
          ],
        ),
      ),
    );
  }

  FinanceQuote? _quoteOf(FinanceInstrument instrument) {
    for (final quote in _quotes) {
      if (quote.market == _marketOf(instrument.secid) &&
          quote.code == instrument.secid.split('.').last) {
        return quote;
      }
    }
    return null;
  }

  int _marketOf(String secid) => int.tryParse(secid.split('.').first) ?? 1;

  /// 现价小数位：低价 ETF 三位，其余两位；涨跌额与现价位数保持一致。
  int _digits(double value) => value >= 1000 ? 2 : (value < 10 ? 3 : 2);

  String _price(double value) => value.toStringAsFixed(_digits(value));
}

class _IndexPicker extends StatefulWidget {
  const _IndexPicker({required this.initial});

  final Set<String> initial;

  @override
  State<_IndexPicker> createState() => _IndexPickerState();
}

class _IndexPickerState extends State<_IndexPicker> {
  late final Set<String> _selected = Set<String>.of(widget.initial);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('选择展示指数')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final item in kFinanceInstruments)
              CheckboxListTile(
                key: ValueKey('finance-visible-${item.id}'),
                value: _selected.contains(item.id),
                title: Text(tr(item.name)),
                subtitle: Text(tr(item.group)),
                dense: true,
                onChanged: (value) => setState(() {
                  if (value == true) {
                    _selected.add(item.id);
                  } else if (_selected.length > 1) {
                    _selected.remove(item.id);
                  }
                }),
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
          key: const ValueKey('finance-visible-confirm'),
          onPressed: () => Navigator.of(context).pop(_selected.toList()),
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}
