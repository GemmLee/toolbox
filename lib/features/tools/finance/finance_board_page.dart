import 'package:flutter/material.dart';

import '../../../core/settings/tool_texts.dart';
import '../../../core/widgets/mini_segmented.dart';
import 'logic/finance_api.dart';
import 'ui/finance_backtest_page.dart';
import 'ui/finance_index_page.dart';
import 'ui/finance_indicator_page.dart';
import 'ui/finance_market_page.dart';

/// 金融看板：大盘指数 / 市场行情 / 指标测算三个独立页签，可左右滑动。
class FinanceBoardPage extends StatefulWidget {
  const FinanceBoardPage({super.key, this.repository});

  /// 测试注入点：默认使用东方财富公开接口的仓库实现。
  final FinanceRepository? repository;

  @override
  State<FinanceBoardPage> createState() => _FinanceBoardPageState();
}

class _FinanceBoardPageState extends State<FinanceBoardPage> {
  final PageController _page = PageController();
  late final FinanceRepository _repository =
      widget.repository ?? FinanceRepository();
  int _index = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _goTo(int index) {
    if (index == _index) return;
    _page.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    const tabs = <String>['index', 'market', 'indicator', 'backtest'];
    final labels = <String, String>{
      'index': tr('大盘指数'),
      'market': tr('市场行情'),
      'indicator': tr('指标测算'),
      'backtest': tr('策略回测'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(tr('金融看板'))),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MiniSegmented<String>(
                key: const ValueKey('finance-board-tabs'),
                options: <MiniSegmentedOption<String>>[
                  for (final tab in tabs)
                    MiniSegmentedOption<String>(
                      value: tab,
                      label: labels[tab]!,
                      key: ValueKey('finance-tab-$tab'),
                    ),
                ],
                selected: tabs[_index],
                onChanged: (tab) => _goTo(tabs.indexOf(tab)),
              ),
            ),
          ),
          Expanded(
            child: PageView(
              controller: _page,
              onPageChanged: (index) => setState(() => _index = index),
              children: <Widget>[
                FinanceIndexPage(repository: _repository),
                FinanceMarketPage(repository: _repository),
                FinanceIndicatorPage(repository: _repository),
                FinanceBacktestPage(repository: _repository),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 三页各自保留滚动位置与筛选状态。
class FinanceKeepAlive extends StatefulWidget {
  const FinanceKeepAlive({super.key, required this.child});

  final Widget child;

  @override
  State<FinanceKeepAlive> createState() => _FinanceKeepAliveState();
}

class _FinanceKeepAliveState extends State<FinanceKeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
