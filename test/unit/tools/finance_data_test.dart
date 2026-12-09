import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/core/storage/local_store.dart';
import 'package:toolbox/features/tools/finance/logic/finance_api.dart';
import 'package:toolbox/features/tools/finance/logic/finance_models.dart';

import '../../support/test_env.dart';

class _FakeSource extends FinanceDataSource {
  _FakeSource({this.fail = false, this.historyLastDate});

  final bool fail;

  /// 复现用：同一天早晚两次刷新给出不同涨跌家数。
  int breadthUp = 3000;

  /// 复现用：指定上证日线最后一根的日期，模拟已生成当日 K 线。
  final String? historyLastDate;

  @override
  Future<List<FinanceQuote>> quotes(List<FinanceInstrument> instruments) async {
    if (fail) throw StateError('offline');
    return instruments
        .map(
          (item) => FinanceQuote(
            code: item.secid.split('.').last,
            name: item.name,
            market: int.tryParse(item.secid.split('.').first) ?? 1,
            price: 100,
            change: 1,
            changePercent: 1,
            turnover: 1e10,
          ),
        )
        .toList();
  }

  @override
  Future<List<FinanceIndustry>> industries() async {
    if (fail) throw StateError('offline');
    return const <FinanceIndustry>[
      FinanceIndustry(
        name: '电子',
        changePercent: 2.1,
        upCount: 80,
        downCount: 20,
        mainFlow: 1e8,
        turnover: 2e10,
      ),
    ];
  }

  @override
  Future<List<FinanceEtfFlow>> etfFlows() async {
    if (fail) throw StateError('offline');
    return const <FinanceEtfFlow>[
      FinanceEtfFlow(
        code: '510300',
        name: '沪深300ETF',
        price: 4,
        changePercent: 1,
        mainNet: 2e8,
      ),
    ];
  }

  @override
  Future<List<FinanceHistoryPoint>> history(String secid,
      {int limit = 250, int klt = 101}) async {
    if (fail) throw StateError('offline');
    final points = List<FinanceHistoryPoint>.generate(
      30,
      (i) => FinanceHistoryPoint(
        date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
        open: 99.0 + i,
        close: 100.0 + i,
        high: 102.0 + i,
        low: 98.0 + i,
        amount: 1e11,
      ),
    );
    if (historyLastDate != null) {
      points.last = FinanceHistoryPoint(
        date: historyLastDate!,
        open: 100,
        close: 101,
        high: 102,
        low: 99,
        amount: 1e11,
      );
    }
    return points;
  }

  @override
  Future<List<FinanceTrendPoint>> trends(String secid) async {
    if (fail) throw StateError('offline');
    return const <FinanceTrendPoint>[
      FinanceTrendPoint(time: '09:30', price: 100, average: 100),
      FinanceTrendPoint(time: '09:31', price: 101, average: 100.5),
    ];
  }

  @override
  Future<FinanceBreadth> marketBreadth() async {
    if (fail) throw StateError('offline');
    return FinanceBreadth(up: breadthUp, down: 2800, flat: 120);
  }

  @override
  Future<List<FinanceHistoryPoint>> etfFlowHistory(String secid,
      {int limit = 60}) async {
    if (fail) throw StateError('offline');
    return List<FinanceHistoryPoint>.generate(
      10,
      (i) => FinanceHistoryPoint(
        date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
        close: 1e8 * (i - 5),
      ),
    );
  }

  @override
  Future<List<FinanceHistoryPoint>> marketTurnover(int days) async {
    if (fail) throw StateError('offline');
    return List<FinanceHistoryPoint>.generate(
      20,
      (i) => FinanceHistoryPoint(
        date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
        close: 1.6e12,
        amount: 1.6e12,
      ),
    );
  }
}

class _CountingSource extends _FakeSource {
  int quoteCalls = 0;
  int trendCalls = 0;
  final List<List<String>> quoteBatches = <List<String>>[];

  @override
  Future<List<FinanceQuote>> quotes(List<FinanceInstrument> instruments) async {
    quoteCalls++;
    quoteBatches.add(instruments.map((item) => item.secid).toList());
    return super.quotes(instruments);
  }

  @override
  Future<List<FinanceTrendPoint>> trends(String secid) async {
    trendCalls++;
    return const <FinanceTrendPoint>[
      FinanceTrendPoint(time: '2026-12-04 09:30', price: 100, average: 100),
      FinanceTrendPoint(time: '2026-12-04 09:31', price: 101, average: 100.5),
    ];
  }
}

List<FinanceHistoryPoint> _series(double start, double step) =>
    List<FinanceHistoryPoint>.generate(
      20,
      (i) => FinanceHistoryPoint(
        date: '2026-02-${(i + 1).toString().padLeft(2, '0')}',
        close: start + step * i,
      ),
    );

/// 返回 5000 条连续日线，验证长序列缓存按 limit 裁尾。
class _LongHistorySource extends _FakeSource {
  @override
  Future<List<FinanceHistoryPoint>> history(String secid,
          {int limit = 250, int klt = 101}) async =>
      List<FinanceHistoryPoint>.generate(
        limit,
        (i) {
          final date = DateTime(2020, 1, 1).add(Duration(days: i));
          final stamp = '${date.year}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';
          return FinanceHistoryPoint(date: stamp, close: 100 + i.toDouble());
        },
        growable: false,
      );
}

void main() {
  installCleanEnv();

  test('行情模型能解析接口里的字符串数字', () {
    final quote = FinanceQuote.fromJson(const <String, dynamic>{
      'code': '000001',
      'name': '上证指数',
      'market': 1,
      'price': '3664.02',
      'change': '-3.74',
      'changePercent': '-0.1',
      'turnover': '728719919026.6',
    });
    expect(quote.price, 3664.02);
    expect(quote.down, isTrue);
    expect(quote.turnover, greaterThan(0));
  });

  test('网络失败时退回缓存并标记 stale', () async {
    final repo = FinanceRepository(source: _FakeSource());
    final first = await repo.quotes(const <FinanceInstrument>[
      FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
    ]);
    expect(first.hasData, isTrue);
    expect(first.stale, isFalse);

    final offline = FinanceRepository(source: _FakeSource(fail: true));
    final cached = await offline.quotes(
      const <FinanceInstrument>[
        FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
      ],
      force: true,
    );
    expect(cached.hasData, isTrue);
    expect(cached.stale, isTrue);
    expect(cached.error, contains('offline'));
    expect(cached.data.single.name, '上证');
  });

  test('历史日线按 limit 返回并可用于分位', () async {
    final repo = FinanceRepository(source: _FakeSource());
    final result = await repo.history('0.399006', limit: 30);
    expect(result.data, hasLength(30));
    final closes = result.data.map((p) => p.close).toList();
    final current = closes.last;
    final percentile = closes.where((v) => v <= current).length / closes.length;
    expect(percentile, closeTo(1, 0.001));
    expect(result.asOf, isNotNull);
    expect(result.data.last.amount, 1e11);
  });

  test('历史缓存存完整序列，切换区间按 limit 裁尾生效', () async {
    // 模拟接口返回 5000 条完整日线；仓库缓存一份，各 limit 从尾部截取。
    final repo = FinanceRepository(
      source: _LongHistorySource(),
    );
    final short = await repo.history('1.000300', limit: 250);
    final long = await repo.history('1.000300', limit: 1250);
    expect(short.data, hasLength(250));
    expect(long.data, hasLength(1250));
    // 长区间的起点更早、终点一致，说明切换区间确实改变数据窗口。
    expect(long.data.first.date.compareTo(short.data.first.date), lessThan(0));
    expect(long.data.last.date, short.data.last.date);
  });

  test('双指数比值按日期对齐并可算分位', () {
    final numerator = <FinanceHistoryPoint>[
      const FinanceHistoryPoint(date: '2026-01-01', close: 200),
      const FinanceHistoryPoint(date: '2026-01-02', close: 240),
      const FinanceHistoryPoint(date: '2026-01-03', close: 300),
    ];
    final denominator = <FinanceHistoryPoint>[
      const FinanceHistoryPoint(date: '2026-01-01', close: 100),
      const FinanceHistoryPoint(date: '2026-01-03', close: 150),
      const FinanceHistoryPoint(date: '2026-01-04', close: 200),
    ];
    final ratio = buildRatioSeries(numerator, denominator);
    expect(ratio, hasLength(2));
    expect(ratio.first.close, 2);
    expect(ratio.last.close, 2);
    expect(percentileOf(const <double>[1, 2, 3], 2), closeTo(66.7, 0.1));
  });

  test('分时与两市成交额历史走缓存兜底', () async {
    final repo = FinanceRepository(source: _FakeSource());
    final trends = await repo.trends('0.399006');
    expect(trends.data, hasLength(2));
    expect(trends.stale, isFalse);
    final turnover = await repo.turnoverHistory(20);
    expect(turnover.data, hasLength(20));
    expect(turnover.data.every((p) => p.close == 1.6e12), isTrue);
  });

  test('交易时段窗口按市场区分，伦敦金全天', () {
    expect(FinanceTradingClock.inUpdateWindow(DateTime(2026, 12, 4, 9, 20)),
        isTrue);
    expect(FinanceTradingClock.inUpdateWindow(DateTime(2026, 12, 4, 12, 0)),
        isFalse);
    expect(FinanceTradingClock.inUpdateWindow(DateTime(2026, 12, 4, 15, 20)),
        isTrue);
    expect(FinanceTradingClock.inUpdateWindow(DateTime(2026, 12, 5, 10, 0)),
        isFalse);
    // 港股尾盘、美股夜间开盘、黄金全天。
    expect(
        FinanceTradingClock.inUpdateWindow(
            DateTime(2026, 12, 4, 15, 30), FinanceSession.hk),
        isTrue);
    expect(
        FinanceTradingClock.inUpdateWindow(
            DateTime(2026, 12, 4, 22, 0), FinanceSession.us),
        isTrue);
    expect(
        FinanceTradingClock.inUpdateWindow(
            DateTime(2026, 12, 6, 10, 0), FinanceSession.metal),
        isTrue);
    // 批量标的只要有一个在窗口内即允许刷新。
    expect(
        FinanceTradingClock.anyInWindow(<FinanceSession>[
          FinanceSession.aShare,
          FinanceSession.metal,
        ], DateTime(2026, 12, 5, 10, 0)),
        isTrue);
  });

  test('伦敦金替换 COMEX 黄金并新增纳指标普', () {
    expect(instrumentById('gold')!.secid, '122.XAU');
    expect(instrumentById('gold')!.name, '伦敦金');
    expect(instrumentById('ndx')!.secid, '100.NDX');
    expect(instrumentById('spx')!.secid, '100.SPX');
    expect(sessionOfSecid('122.XAU'), FinanceSession.metal);
  });

  test('恒生科技使用东财港股指数代码 124.HSTECH', () {
    expect(instrumentById('hstech')!.secid, '124.HSTECH');
    expect(sessionOfSecid('124.HSTECH'), FinanceSession.hk);
  });

  test('回测纯函数按日期对齐并产出净值与回撤', () {
    final aligned = alignCloses(<String, List<FinanceHistoryPoint>>{
      'stock': _series(100, 1),
      'bond': _series(100, 0.2),
    });
    expect(aligned, hasLength(20));
    final result = runBacktest(
      aligned: aligned,
      legs: const <BacktestLeg>[
        BacktestLeg(id: 's', secid: 'stock', weight: 50),
        BacktestLeg(id: 'b', secid: 'bond', weight: 50),
      ],
      benchmarkCloses: <String, double>{
        for (final p in _series(100, 0.5)) p.date: p.close,
      },
    );
    expect(result.points, hasLength(20));
    expect(result.benchmark, hasLength(20));
    expect(result.points.last.value, greaterThan(1));
    expect(result.maxDrawdown, lessThanOrEqualTo(0));
    expect(result.totalReturn, greaterThan(0));
  });

  test('最大回撤区间定位峰值、谷底与修复点', () {
    final points = <BacktestPoint>[
      const BacktestPoint(date: 'd0', value: 1.00, drawdown: 0),
      const BacktestPoint(date: 'd1', value: 1.20, drawdown: 0),
      const BacktestPoint(date: 'd2', value: 0.90, drawdown: -0.25),
      const BacktestPoint(date: 'd3', value: 0.80, drawdown: -0.3333),
      const BacktestPoint(date: 'd4', value: 1.10, drawdown: -0.0833),
      const BacktestPoint(date: 'd5', value: 1.25, drawdown: 0),
    ];
    final span = findMaxDrawdownSpan(points);
    expect(span, isNotNull);
    expect(span!.peak, 1);
    expect(span.trough, 3);
    expect(span.recovery, 5);
    expect(
      findMaxDrawdownSpan(const <BacktestPoint>[
        BacktestPoint(date: 'd0', value: 1, drawdown: 0),
        BacktestPoint(date: 'd1', value: 1.1, drawdown: 0),
      ]),
      isNull,
    );
    final unfinished = findMaxDrawdownSpan(points.sublist(0, 5));
    expect(unfinished, isNotNull);
    expect(unfinished!.recovery, isNull);
  });

  test('MACD 与 KDJ 指标按参数产出有限序列', () {
    final closes = List<double>.generate(
      40,
      (i) => 100 + i * 0.5 + (i % 3) * 0.2,
    );
    final macdPoints = macd(closes, fast: 5, slow: 10, signal: 4);
    expect(macdPoints, hasLength(40));
    expect(macdPoints.last.dif, greaterThan(0));
    expect(
      macdPoints.every(
          (p) => p.dif.isFinite && p.dea.isFinite && p.histogram.isFinite),
      isTrue,
    );
    expect(
        macdPoints.last.histogram,
        closeTo(
          (macdPoints.last.dif - macdPoints.last.dea) * 2,
          1e-9,
        ));

    final candles = List<FinanceHistoryPoint>.generate(
      20,
      (i) => FinanceHistoryPoint(
        date: '2026-12-${(i + 1).toString().padLeft(2, '0')}',
        open: 100 + i * 0.4,
        close: 101 + i * 0.5,
        high: 102 + i * 0.5,
        low: 99 + i * 0.4,
      ),
    );
    final kdjPoints = kdj(candles, n: 7, m1: 2, m2: 3);
    expect(kdjPoints, hasLength(20));
    final last = kdjPoints.last;
    expect(last.k >= 0 && last.k <= 100, isTrue);
    expect(last.d >= 0 && last.d <= 100, isTrue);
    expect(last.j, closeTo(3 * last.k - 2 * last.d, 1e-9));
    expect(kdjPoints.every((p) => p.k.isFinite && p.d.isFinite), isTrue);
  });

  test('分时成交量随 JSON 往返保留', () {
    final point = FinanceTrendPoint.fromJson(const <String, dynamic>{
      'time': '09:30',
      'price': 100,
      'average': 100,
      'volume': 12345,
    });
    expect(point.volume, 12345);
    expect(FinanceTrendPoint.fromJson(point.toJson()).volume, 12345);
  });

  test('移动均线按周期计算，前 n-1 项为空', () {
    final ma = movingAverage(const <double>[1, 2, 3, 4, 5], 3);
    expect(ma[0], isNull);
    expect(ma[1], isNull);
    expect(ma[2], closeTo(2, 0.0001));
    expect(ma[3], closeTo(3, 0.0001));
    expect(ma[4], closeTo(4, 0.0001));
  });

  test('现金腿按年化累计且回撤为空', () {
    final series = List<FinanceHistoryPoint>.generate(
      253,
      (i) => FinanceHistoryPoint(
        date: '2026-03-${(i + 1).toString().padLeft(2, '0')}',
        close: 100,
      ),
    );
    final aligned = alignCloses(<String, List<FinanceHistoryPoint>>{
      'cash': series,
    });
    final result = runBacktest(
      aligned: aligned,
      legs: const <BacktestLeg>[
        BacktestLeg(id: 'c', secid: 'cash', weight: 100, cash: true),
      ],
      benchmarkCloses: const <String, double>{},
    );
    expect(result.points.last.value, closeTo(1.02, 0.001));
    expect(result.maxDrawdown, 0);
  });

  test('非交易时段读缓存且刷新可强制联网', () async {
    final source = _FakeSource();
    final repo = FinanceRepository(
      source: source,
      now: () => DateTime(2026, 12, 4, 18, 30),
    );
    final first = await repo.quotes(const <FinanceInstrument>[
      FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
    ]);
    expect(first.stale, isFalse);

    final cached = await repo.quotes(const <FinanceInstrument>[
      FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
    ]);
    expect(cached.stale, isTrue);
    expect(cached.error, contains('非交易时段'));

    final forced = await repo.quotes(
      const <FinanceInstrument>[
        FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
      ],
      force: true,
    );
    expect(forced.stale, isFalse);
  });

  test('缓存停在上一交易日时，新交易日进入自动刷新行情和分时', () async {
    const instruments = <FinanceInstrument>[
      FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
    ];
    final source = _CountingSource();
    final previous = FinanceRepository(
      source: source,
      now: () => DateTime(2026, 12, 4, 14, 30),
    );
    await previous.quotes(instruments, force: true);
    await previous.trends('1.000001', force: true);
    expect(source.quoteCalls, 1);
    expect(source.trendCalls, 1);

    // 下一交易日盘中：即使缓存仍是昨天的，也应主动取最新数据。
    final today = FinanceRepository(
      source: source,
      now: () => DateTime(2026, 12, 7, 10, 0),
    );
    final quotes = await today.quotes(instruments);
    final trends = await today.trends('1.000001');
    expect(source.quoteCalls, 2);
    expect(source.trendCalls, 2);
    expect(quotes.stale, isFalse);
    expect(trends.stale, isFalse);
  });

  test('全球与商品按各自交易时段独立自动刷新', () async {
    const instruments = <FinanceInstrument>[
      FinanceInstrument(id: 'sh', name: '上证', secid: '1.000001', group: ''),
      FinanceInstrument(
          id: 'ndx',
          name: '纳指',
          secid: '100.NDX',
          group: '',
          session: FinanceSession.us),
    ];
    final source = _CountingSource();
    final repo = FinanceRepository(
      source: source,
      maxCacheAge: const Duration(minutes: 30),
      now: () => DateTime(2026, 12, 4, 14, 30),
    );
    // A 股时段首拉：按 session 拆成两批。
    await repo.quotes(instruments);
    expect(source.quoteCalls, 2);
    expect(source.quoteBatches.first, contains('1.000001'));
    expect(source.quoteBatches.last, contains('100.NDX'));

    // 夜间 22:30：A 股已收盘只读缓存，美股在窗口自动取最新。
    final nightRepo = FinanceRepository(
      source: source,
      now: () => DateTime(2026, 12, 4, 22, 30),
    );
    final night = await nightRepo.quotes(instruments);
    expect(night.hasData, isTrue);
    expect(source.quoteCalls, 3);
    expect(source.quoteBatches.last, <String>['100.NDX']);
  });

  test('涨跌家数写入本地交易日快照，同日覆盖内置历史', () async {
    final repo = FinanceRepository(
      source: _FakeSource(),
      now: () => DateTime(2026, 12, 4, 14, 30),
    );
    final breadth = await repo.breadth();
    expect(breadth.data.single.total, 5920);
    final history = await repo.breadthHistory();
    expect(history.data.length, 60);
    expect(history.data.last.date, '2026-12-04');
    expect(history.data.last.up, 3000);
  });

  test('同一天早晚两次刷新只保留一条快照，后写覆盖前写', () async {
    final source = _FakeSource();
    source.breadthUp = 1000;
    final morningRepo = FinanceRepository(
      source: source,
      now: () => DateTime(2026, 12, 4, 9, 35),
    );
    await morningRepo.breadth(force: true);

    source.breadthUp = 5200;
    final eveningRepo = FinanceRepository(
      source: source,
      now: () => DateTime(2026, 12, 4, 15, 5),
    );
    await eveningRepo.breadth(force: true);

    final history = await eveningRepo.breadthHistory();
    final sameDay = history.data.where((p) => p.date == '2026-12-04').toList();
    expect(sameDay, hasLength(1));
    expect(sameDay.single.up, 5200);
  });

  test('历史里同日不同格式的重复快照，后写覆盖前写且只留一条', () async {
    // 模拟旧版本遗留：同一天一条纯日期、一条带时间戳，按日归一化后应合并。
    await LocalStore.writeMap('finance_breadth_history_v1', <String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'date': '2026-12-04',
          'up': 1000,
          'down': 2800,
          'flat': 120,
        },
        <String, dynamic>{
          'date': '2026-12-04 15:05',
          'up': 5200,
          'down': 2800,
          'flat': 120,
        },
      ],
    });
    final repo = FinanceRepository(source: _FakeSource());
    final history = await repo.breadthHistory();
    final sameDay =
        history.data.where((p) => p.date.startsWith('2026-12-04')).toList();
    expect(sameDay, hasLength(1));
    expect(sameDay.single.up, 5200);
  });

  test('内置涨跌历史仅含 A 股交易日，休息日刷新不追加快照', () async {
    final historyRepo = FinanceRepository(source: _FakeSource());
    final seeded = await historyRepo.breadthHistory();
    expect(seeded.data.length, 60);
    expect(seeded.data.first.date, '2026-09-04');
    expect(seeded.data.last.date, '2026-12-04');
    expect(seeded.data.any((point) => point.date == '2026-06-05'), isFalse);
    expect(seeded.data.any((point) => point.date == '2026-10-01'), isFalse);
    expect(seeded.data.any((point) => point.date == '2026-12-05'), isFalse);
    expect(
      seeded.data.singleWhere((point) => point.date == '2026-11-27').up,
      5380,
    );

    final repo = FinanceRepository(
      source: _FakeSource(),
      now: () => DateTime(2026, 12, 5, 10, 30), // 周六
    );
    final result = await repo.breadth(force: true);
    expect(result.hasData, isTrue);
    expect(result.stale, isFalse);
    final history = await repo.breadthHistory();
    expect(history.data.any((point) => point.date == '2026-12-05'), isFalse);
    expect(history.data.last.date, '2026-12-04');
  });

  test('内置区间之后的工作日强制刷新会写入当日快照', () async {
    // 内置 seed 截止 2026-12-04，之后的交易日依赖上证日线核对交易日。
    // force 拉到含当日 K 线时才写入，修复「日线缓存停在昨日导致历史不更新」。
    final repo = FinanceRepository(
      source: _FakeSource(historyLastDate: '2026-12-07'),
      now: () => DateTime(2026, 12, 7, 10, 30), // 周一，工作日
    );
    final result = await repo.breadth(force: true);
    expect(result.hasData, isTrue);
    expect(result.stale, isFalse);
    final history = await repo.breadthHistory();
    expect(history.data.any((p) => p.date == '2026-12-07'), isTrue);
  });

  test('节假日强制刷新也不写入涨跌家数快照', () async {
    final repo = FinanceRepository(
      source: _FakeSource(),
      now: () => DateTime(2026, 10, 1, 10, 30), // 国庆休市
    );
    await repo.breadth(force: true);
    final history = await repo.breadthHistory();
    expect(history.data.any((point) => point.date == '2026-10-01'), isFalse);
  });

  test('南方红利低波50可作为行情与回测标的', () {
    final instrument = instrumentById('dividend_low_vol');
    expect(instrument, isNotNull);
    expect(instrument!.secid, '1.515450');
    expect(instrument.group, '风格指数');
  });

  test('ETF 资金流历史可单独读取', () async {
    final repo = FinanceRepository(source: _FakeSource());
    final result = await repo.etfFlowHistory('1.510300');
    expect(result.data, hasLength(10));
    expect(result.data.first.close, -5e8);
  });

  test('分时零轴以昨收为基准，缺失时退化为今开或现价减涨跌额', () {
    FinanceQuote quote({
      double price = 100,
      double change = 2,
      double prevClose = 0,
      double openPrice = 0,
    }) =>
        FinanceQuote(
          code: '000001',
          name: '上证指数',
          market: 1,
          price: price,
          change: change,
          changePercent: 2,
          turnover: 1e10,
          prevClose: prevClose,
          openPrice: openPrice,
        );

    // 昨收字段优先。
    expect(
      quote(prevClose: 98, openPrice: 97, price: 100, change: 1).baselinePrice,
      98,
    );
    // 无昨收字段时，现价减涨跌额仍是昨收，优先于今开。
    expect(
      quote(prevClose: 0, openPrice: 97, price: 100, change: 2).baselinePrice,
      98,
    );
    // 涨跌额也缺失时用今开替代。
    expect(
      quote(prevClose: 0, openPrice: 97, price: 100, change: 0).baselinePrice,
      97,
    );
    // 全部缺失才用现价。
    expect(
      quote(prevClose: 0, openPrice: 0, price: 100, change: 0).baselinePrice,
      100,
    );
  });

  test('FinanceQuote JSON 往返保留昨收与今开', () {
    const quote = FinanceQuote(
      code: '000922',
      name: '中证红利',
      market: 1,
      price: 10,
      change: 0.2,
      changePercent: 2,
      turnover: 1e9,
      prevClose: 9.8,
      openPrice: 9.9,
    );
    final restored = FinanceQuote.fromJson(quote.toJson());
    expect(restored.prevClose, 9.8);
    expect(restored.openPrice, 9.9);
    expect(restored.baselinePrice, 9.8);
  });
}
