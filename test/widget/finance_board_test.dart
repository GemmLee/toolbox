import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/features/tools/finance/finance_board_page.dart';
import 'package:toolbox/features/tools/finance/logic/finance_api.dart';
import 'package:toolbox/features/tools/finance/logic/finance_models.dart';

import '../support/test_env.dart';

class _FakeSource extends FinanceDataSource {
  @override
  Future<List<FinanceQuote>> quotes(
          List<FinanceInstrument> instruments) async =>
      instruments.map(
        (item) {
          // 低价 ETF 用三位小数，涨跌额需与现价位数对齐。
          final lowPrice = item.id == 'dividend_low_vol';
          return FinanceQuote(
            code: item.secid.split('.').last,
            name: item.name,
            market: int.tryParse(item.secid.split('.').first) ?? 1,
            price: lowPrice ? 1.515 : 100,
            change: lowPrice ? -0.01 : 1,
            changePercent: lowPrice ? -0.66 : 1.2,
            turnover: 2e10,
          );
        },
      ).toList();

  @override
  Future<List<FinanceIndustry>> industries() async => const <FinanceIndustry>[
        FinanceIndustry(
          name: '电子',
          changePercent: 2.1,
          upCount: 80,
          downCount: 20,
          mainFlow: 1e8,
          turnover: 2e10,
        ),
      ];

  @override
  Future<List<FinanceEtfFlow>> etfFlows() async => const <FinanceEtfFlow>[
        FinanceEtfFlow(
          code: '510300',
          name: '沪深300ETF',
          price: 4,
          changePercent: 1,
          mainNet: 2e8,
        ),
      ];

  @override
  Future<List<FinanceHistoryPoint>> history(String secid,
          {int limit = 250, int klt = 101}) async =>
      List<FinanceHistoryPoint>.generate(
        30,
        (i) => FinanceHistoryPoint(
          date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
          close: 100.0 + i,
        ),
      );

  @override
  Future<List<FinanceTrendPoint>> trends(String secid) async =>
      const <FinanceTrendPoint>[
        FinanceTrendPoint(time: '09:30', price: 100, average: 100),
        FinanceTrendPoint(time: '09:31', price: 101, average: 100.5),
      ];

  @override
  Future<FinanceBreadth> marketBreadth() async =>
      const FinanceBreadth(up: 3000, down: 2800, flat: 120);

  @override
  Future<List<FinanceHistoryPoint>> etfFlowHistory(String secid,
          {int limit = 60}) async =>
      List<FinanceHistoryPoint>.generate(
        8,
        (i) => FinanceHistoryPoint(
          date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
          close: 1e8 * (i - 3),
        ),
      );

  @override
  Future<List<FinanceHistoryPoint>> marketTurnover(int days) async =>
      List<FinanceHistoryPoint>.generate(
        20,
        (i) => FinanceHistoryPoint(
          date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
          close: 1.6e12,
          amount: 1.6e12,
        ),
      );
}

void main() {
  installCleanEnv();

  testWidgets('金融看板四页、指数卡片与回测可展示', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(MaterialApp(
      home: FinanceBoardPage(
        repository: FinanceRepository(source: _FakeSource()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('金融看板'), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-tab-index')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-tab-market')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-tab-indicator')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-tab-backtest')), findsOneWidget);

    // 大盘指数：上证卡片与来源标注。
    expect(find.byKey(const ValueKey('finance-quote-sh')), findsOneWidget);
    // 南方红利低波现价三位小数，涨跌额也显示三位（-0.010）。
    expect(find.textContaining('-0.010'), findsOneWidget);
    expect(find.textContaining('东方财富公开行情接口'), findsWidgets);
    expect(find.textContaining('数据日期'), findsOneWidget);

    // 点击指数卡片进入独立的分时 / K 线页面。
    await tester.tap(find.byKey(const ValueKey('finance-quote-sh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('finance-chart-trends')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-chart-day')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('finance-chart-settings')), findsOneWidget);
    // 分时横轴尺度切换：周期行旁的小按钮，点击在至当前 / 全交易间切换。
    final axisToggle = find.byKey(const ValueKey('finance-trend-axis-toggle'));
    expect(axisToggle, findsOneWidget);
    await tester.tap(axisToggle);
    await tester.pumpAndSettle();
    expect(axisToggle, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('finance-chart-day')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('finance-chart-month')), findsOneWidget);
    // K 线支持均线、成交量、MACD/KDJ 与缩放/拖动切换。
    expect(find.text('MA5'), findsOneWidget);
    expect(find.text('MA10'), findsOneWidget);
    expect(find.text('MA20'), findsOneWidget);
    expect(find.text('MACD'), findsOneWidget);
    // 副图数值在标题后一行展示，不重复绘制标题。
    expect(find.byKey(const ValueKey('finance-metric-MACD')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-metric-DIFF')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-metric-DEA')), findsOneWidget);
    expect(find.textContaining('双指水平缩放'), findsNothing);
    expect(find.byKey(const ValueKey('finance-kline-zoom-in')), findsOneWidget);
    final hand = find.byKey(const ValueKey('finance-kline-drag-toggle'));
    expect(hand, findsOneWidget);
    await tester.tap(hand);
    await tester.pumpAndSettle();
    expect(hand, findsOneWidget);

    // 指标与样式面板：参数组是按钮开关，选中才出现输入框；配色项不被折叠。
    await tester.tap(find.byKey(const ValueKey('finance-chart-settings')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('finance-chart-toggle-ma')), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-chart-toggle-average')),
        findsOneWidget);
    expect(find.text('MA1'), findsOneWidget);
    expect(find.text('看涨'), findsOneWidget);
    expect(find.text('看跌'), findsOneWidget);
    expect(find.text('空心'), findsNWidgets(2));
    expect(find.text('实心'), findsNWidgets(2));
    expect(find.byType(SwitchListTile), findsNothing);
    await tester.tap(find.byKey(const ValueKey('finance-chart-toggle-ma')));
    await tester.pumpAndSettle();
    expect(find.text('MA1'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('月K'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('finance-chart-close')));
    await tester.pumpAndSettle();

    // 切到市场行情：成交额、涨跌家数与情绪。
    await tester.tap(find.byKey(const ValueKey('finance-tab-market')));
    await tester.pumpAndSettle();
    expect(find.text('市场概览'), findsOneWidget);
    expect(find.textContaining('上涨 3000 家'), findsOneWidget);
    expect(find.textContaining('沪深300ETF'), findsOneWidget);
    expect(find.text('成交额'), findsOneWidget);
    expect(find.text('市场风格'), findsNothing);
    expect(find.byKey(const ValueKey('finance-breadth-chart')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('finance-breadth-tag-up')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('finance-breadth-tag-down')), findsOneWidget);

    // 柱状图点选某一天后，下方读数切换到对应日期。
    final chartRect =
        tester.getRect(find.byKey(const ValueKey('finance-turnover-chart')));
    await tester.tapAt(Offset(chartRect.left + 20, chartRect.top + 30));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-01-01'), findsOneWidget);

    // ETF 行点按后才加载资金流历史。
    await tester.tap(find.byKey(const ValueKey('finance-etf-510300')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('finance-etf-history-chart')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('finance-etf-history-close')));
    await tester.pumpAndSettle();

    // 切到指标测算：双指数比值分位与区间走势。
    await tester.tap(find.byKey(const ValueKey('finance-tab-indicator')));
    await tester.pumpAndSettle();
    expect(find.text('历史分位'), findsOneWidget);
    expect(find.text('100.0%'), findsOneWidget);
    expect(find.text('自制组合'), findsOneWidget);
    // 经典组合切换条已移除，不再展示预置组合。
    expect(
        find.byKey(const ValueKey('finance-preset-cy_dividend')), findsNothing);
    expect(find.byKey(const ValueKey('finance-indicator-numerator')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('finance-indicator-denominator')),
        findsOneWidget);

    // 时间尺度改成 1 年后自动重算；另存为只保留图标与三个字。
    expect(find.byKey(const ValueKey('finance-indicator-range-5年')),
        findsOneWidget);
    // 时间尺度放在「区间走势」卡片里，位于测算结果之后。
    expect(
        tester
            .getCenter(find.byKey(const ValueKey('finance-indicator-range-5年')))
            .dy,
        greaterThan(tester.getCenter(find.text('测算结果')).dy));
    await tester.tap(find.byKey(const ValueKey('finance-indicator-range-1年')));
    await tester.pumpAndSettle();
    expect(find.text('参数修改后自动重算，无需点刷新'), findsNothing);
    expect(
        find.byKey(const ValueKey('finance-indicator-save')), findsOneWidget);
    expect(find.text('另存为'), findsOneWidget);

    // 自制组合带结果缓存，另存后可立即从「我的组合」切回。
    await tester.tap(find.byKey(const ValueKey('finance-indicator-save')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('finance-preset-name')), '测试组合');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('finance-indicator-presets')));
    await tester.pumpAndSettle();
    expect(find.text('测试组合'), findsOneWidget);
    await tester.tap(find.text('测试组合'));
    await tester.pumpAndSettle();
    expect(find.text('测试组合'), findsNothing);

    // 切到策略回测：内置策略、资产权重与净值曲线。
    await tester.tap(find.byKey(const ValueKey('finance-tab-backtest')));
    await tester.pumpAndSettle();
    expect(find.text('策略'), findsOneWidget);
    expect(find.text('永久投资组合'), findsOneWidget);
    expect(find.text('资产权重'), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-backtest-strategy')),
        findsOneWidget);
    // 历史数据由大盘指数统一驱动，回测页不再单独放刷新按钮。
    expect(find.byKey(const ValueKey('finance-backtest-run')), findsNothing);
    expect(find.text('另存为'), findsOneWidget);
    expect(find.byKey(const ValueKey('finance-backtest-asset-stock')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('finance-backtest-asset-bond')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('finance-backtest-asset-gold')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('finance-backtest-asset-ndx')), findsNothing);
    expect(find.byKey(const ValueKey('finance-backtest-asset-cash')),
        findsOneWidget);
    // 回测时间尺度可选。
    expect(find.byKey(const ValueKey('finance-backtest-range-1年')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('finance-backtest-range-5年')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('finance-backtest-chart')), findsOneWidget);

    // 下拉切换到股债六四策略后曲线仍在。
    await tester.tap(find.byKey(const ValueKey('finance-backtest-strategy')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('股债六四').last);
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('finance-backtest-chart')), findsOneWidget);

    // 基准可独立切换，切换后重算并更新图例。
    final benchmarkFinder =
        find.byKey(const ValueKey('finance-backtest-benchmark'));
    expect(benchmarkFinder, findsOneWidget);
    final benchmarkDropdown =
        tester.widget<DropdownButton<String>>(benchmarkFinder);
    benchmarkDropdown.onChanged!('1.000001');
    await tester.pumpAndSettle();
    expect(find.text('上证指数'), findsWidgets);
    expect(
        find.byKey(const ValueKey('finance-backtest-chart')), findsOneWidget);
  });
}
